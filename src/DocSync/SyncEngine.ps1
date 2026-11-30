# C8 Sync engine: orchestrates one run (config, output pre-check, sources, merge, guarded
# safe write), applies the partial-failure and all-failed rules, and returns a result object.
# Writes nothing to stdout.
$ErrorActionPreference = 'Stop'

function Test-DocSyncBytesEqual {
    [CmdletBinding()]
    param([AllowNull()][byte[]]$Left, [AllowNull()][byte[]]$Right)
    if ($null -eq $Left -or $null -eq $Right) { return ($null -eq $Left -and $null -eq $Right) }
    if ($Left.Length -ne $Right.Length) { return $false }
    return ([System.Convert]::ToBase64String($Left) -ceq [System.Convert]::ToBase64String($Right))
}

function Read-ExistingOutput {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$Path)
    if (-not [System.IO.File]::Exists($Path)) { return @{ State = 'absent'; Bytes = $null; Sections = $null } }
    try {
        $bytes = [System.IO.File]::ReadAllBytes($Path)
    }
    catch {
        # DC-6: an unreadable file is refused like any other non-DocSync file.
        return @{ State = 'invalid'; Bytes = $null; Sections = $null }
    }
    $parsed = ConvertFrom-DocSyncDocument -Bytes $bytes
    if (-not $parsed.IsValid) { return @{ State = 'invalid'; Bytes = $bytes; Sections = $null } }
    return @{ State = 'valid'; Bytes = $bytes; Sections = $parsed.Sections }
}

# Pure: data-flow step 5.
function Merge-DocSyncSections {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][System.Collections.IDictionary]$Results,
        [Parameter(Mandatory = $true)][System.Collections.IDictionary]$Existing
    )
    $bodies = [ordered]@{}
    foreach ($source in @('github', 'jira', 'confluence')) {
        $result = $Results[$source]
        if ($null -ne $result -and $result.Success) {
            switch ($source) {
                'github'     { $bodies[$source] = New-GitHubSectionBody -Data $result.Data }
                'jira'       { $bodies[$source] = New-JiraSectionBody -Data $result.Data }
                'confluence' { $bodies[$source] = New-ConfluenceSectionBody -Data $result.Data }
            }
        }
        elseif ($Existing.State -ceq 'valid') {
            $bodies[$source] = $Existing.Sections[$source]
        }
        else {
            $bodies[$source] = New-UnavailableSectionBody -Source $source
        }
    }
    return $bodies
}

function Write-DocSyncFileSafely {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][byte[]]$Bytes,
        [AllowNull()][byte[]]$ExpectedBytes = $null
    )
    # 1. Guard re-check (DR-7): the target must be unchanged since the pre-check.
    $targetChanged = $false
    $exists = [System.IO.File]::Exists($Path)
    if ($null -eq $ExpectedBytes) {
        $targetChanged = $exists
    }
    elseif (-not $exists) {
        $targetChanged = $true
    }
    else {
        try { $current = [System.IO.File]::ReadAllBytes($Path) }
        catch { $current = $null }
        $targetChanged = -not (Test-DocSyncBytesEqual -Left $current -Right $ExpectedBytes)
    }
    if ($targetChanged) {
        Write-DocSyncDiagnostic -Message 'output: target changed since pre-check; not written'
        return @{ Written = $false; Reason = 'target_changed' }
    }

    # 2. Temp file in the same directory; 3. Replace (existing) or Move (absent).
    $directory = [System.IO.Path]::GetDirectoryName($Path)
    $name = [System.IO.Path]::GetFileName($Path)
    $random = [System.IO.Path]::GetRandomFileName().Replace('.', '')
    $tempPath = [System.IO.Path]::Combine($directory, '.' + $name + '.' + $random + '.tmp')
    try {
        [System.IO.File]::WriteAllBytes($tempPath, $Bytes)
        if ($null -eq $ExpectedBytes) {
            [System.IO.File]::Move($tempPath, $Path)
        }
        else {
            # DR-1: never pass $null as the backup argument.
            [System.IO.File]::Replace($tempPath, $Path, [NullString]::Value)
        }
        return @{ Written = $true; Reason = $null }
    }
    catch {
        $errorType = $_.Exception.GetType().FullName
        # 4. Keep the temp file only when an existing target has disappeared (it may then hold
        #    the only copy of the content); otherwise remove it.
        if ($null -ne $ExpectedBytes -and -not [System.IO.File]::Exists($Path) -and [System.IO.File]::Exists($tempPath)) {
            Write-DocSyncDiagnostic -Message ("output: write failed (" + $errorType + "); target missing, content kept in temporary file '" + [System.IO.Path]::GetFileName($tempPath) + "'")
        }
        else {
            if ([System.IO.File]::Exists($tempPath)) {
                try { [System.IO.File]::Delete($tempPath) }
                catch { Write-DocSyncDiagnostic -Message ("output: could not remove temporary file '" + [System.IO.Path]::GetFileName($tempPath) + "'") }
            }
            Write-DocSyncDiagnostic -Message ("output: write failed (" + $errorType + "); existing file left unchanged")
        }
        return @{ Written = $false; Reason = 'write_error' }
    }
}

# Runs one synchronization. -Result is optional; the CLI passes its own result object so that
# source states reached before an unexpected exception are still reported.
function Invoke-DocSync {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$ConfigPath,
        [System.Collections.IDictionary]$Result = $null
    )
    if ($null -eq $Result) { $Result = New-DocSyncResult }

    # Step 1: configuration. Invalid -> no HTTP, no output I/O, exit 3.
    $configResult = Read-DocSyncConfig -Path $ConfigPath
    if (-not $configResult.IsValid) {
        foreach ($field in $configResult.ErrorFields) { Write-DocSyncDiagnostic -Message ("config: invalid field '" + $field + "'") }
        $Result.ErrorFields = [string[]]$configResult.ErrorFields
        $Result.Outcome = 'config_invalid'
        return $Result
    }
    $config = $configResult.Config

    # Step 2: output-path pre-check (DC-1, DC-6). Refusal happens before any HTTP request.
    $existing = Read-ExistingOutput -Path $config.OutputPath
    if ($existing.State -ceq 'invalid') {
        Write-DocSyncDiagnostic -Message 'output: existing file is not a valid DocSync document; refusing to overwrite'
        $Result.Outcome = 'output_refused'
        return $Result
    }

    # Step 3: sources in fixed order, each isolated.
    $results = [ordered]@{}
    $successCount = 0
    foreach ($source in @('github', 'jira', 'confluence')) {
        try {
            switch ($source) {
                'github'     { $sourceResult = Get-GitHubSource -Config $config }
                'jira'       { $sourceResult = Get-JiraSource -Config $config }
                'confluence' { $sourceResult = Get-ConfluenceSource -Config $config }
            }
        }
        catch {
            Write-DocSyncDiagnostic -Message ($source + ': unexpected_error (' + $_.Exception.GetType().FullName + ')')
            $sourceResult = @{ Source = $source; Success = $false; FailureCategory = 'unexpected_error'; Data = $null }
        }
        $results[$source] = $sourceResult
        if ($sourceResult.Success) {
            $successCount++
            $Result.Sources[$source] = @{ Status = 'successful'; FailureCategory = $null }
        }
        else {
            $Result.Sources[$source] = @{ Status = 'unsuccessful'; FailureCategory = $sourceResult.FailureCategory }
        }
    }

    # Step 4: all failed -> no write (A-1), exit 2.
    if ($successCount -eq 0) {
        $Result.Outcome = 'failed'
        return $Result
    }

    # Steps 5-6: merge and render.
    $bodies = Merge-DocSyncSections -Results $results -Existing $existing
    $document = New-DocSyncDocument -Sections $bodies
    $bytes = (New-Object System.Text.UTF8Encoding($false)).GetBytes($document)

    # Step 7: identical bytes -> no write; otherwise guarded safe write.
    if ($existing.State -ceq 'valid' -and (Test-DocSyncBytesEqual -Left $bytes -Right $existing.Bytes)) {
        $Result.OutputUpdated = $false
    }
    else {
        $write = Write-DocSyncFileSafely -Path $config.OutputPath -Bytes $bytes -ExpectedBytes $existing.Bytes
        if (-not $write.Written) {
            $Result.Outcome = 'output_write_failed'
            return $Result
        }
        $Result.OutputUpdated = $true
    }

    # Step 8.
    if ($successCount -eq 3) { $Result.Outcome = 'success' } else { $Result.Outcome = 'partial' }
    return $Result
}
