# C7 Document builder: pure functions. Renders section bodies, assembles the document with
# the Q-001 markers, parses and validates an existing document, and applies the Q-015
# acceptance-criteria precedence.
$ErrorActionPreference = 'Stop'

$script:DocSyncDocumentMarker = '<!-- docsync:document v1 -->'
$script:DocSyncNotAvailable = 'Not Available'
$script:DocSyncOmissionNote = '> Note: Some source content (macros, images or mentions) was omitted during conversion.'
$script:DocSyncSectionTitles = [ordered]@{
    github     = 'GitHub Repository'
    jira       = 'Jira Issue'
    confluence = 'Confluence Page'
}

function Get-DocSyncSectionMarker {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$Source, [Parameter(Mandatory = $true)][ValidateSet('begin', 'end')][string]$Edge)
    return '<!-- docsync:section ' + $Source + ':' + $Edge + ' -->'
}

# Single-line value: newlines become spaces, markers neutralized; missing -> Not Available.
function Format-DocSyncSingleLine {
    [CmdletBinding()]
    param([AllowNull()][object]$Value)
    if (-not ($Value -is [string]) -or [string]::IsNullOrWhiteSpace($Value)) { return $script:DocSyncNotAvailable }
    $line = ($Value -replace "`r`n|`r|`n", ' ').Trim()
    return (Protect-DocSyncMarker -Text $line)
}

# Multi-line source-derived Markdown: markers neutralized, normalized; empty -> Not Available.
function Format-DocSyncBlock {
    [CmdletBinding()]
    param([AllowNull()][AllowEmptyString()][string]$Markdown)
    $normalized = ConvertTo-NormalizedMarkdown -Text (Protect-DocSyncMarker -Text $Markdown)
    if ([string]::IsNullOrWhiteSpace($normalized)) { return $script:DocSyncNotAvailable }
    return $normalized
}

function Test-DocSyncAdfDocument {
    [CmdletBinding()]
    param([AllowNull()][object]$Value)
    return (($Value -is [System.Management.Automation.PSCustomObject]) -and ([string]$Value.type -ceq 'doc'))
}

function Select-JiraAcceptanceCriteria {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][System.Collections.IDictionary]$Data,
        [bool]$FieldConfigured = $false
    )
    # 1. The configured field, when non-empty (a string, or an ADF doc with content; DC-9).
    if ($FieldConfigured) {
        $fieldValue = $Data.AcceptanceCriteriaField
        if ($fieldValue -is [string]) {
            # CR-2: demote headings by 3 levels, like the README and the ADF path.
            $markdown = Format-DocSyncBlock -Markdown (Step-MarkdownHeading -Text (ConvertTo-NormalizedMarkdown -Text $fieldValue) -Offset 3)
            if ($markdown -cne $script:DocSyncNotAvailable) { return @{ Markdown = $markdown; Omitted = $false } }
        }
        elseif (Test-DocSyncAdfDocument -Value $fieldValue) {
            $converted = ConvertFrom-Adf -Document $fieldValue -HeadingOffset 3
            $markdown = Format-DocSyncBlock -Markdown $converted.Markdown
            if ($markdown -cne $script:DocSyncNotAvailable) { return @{ Markdown = $markdown; Omitted = $converted.Omitted } }
        }
    }
    # 2. The labelled section of the description.
    if ($Data.Description -is [System.Management.Automation.PSCustomObject]) {
        $section = Get-AdfLabelledSection -Document $Data.Description -Label 'acceptance criteria'
        if ($null -ne $section) {
            $converted = ConvertFrom-Adf -Document $section -HeadingOffset 3
            $markdown = Format-DocSyncBlock -Markdown $converted.Markdown
            if ($markdown -cne $script:DocSyncNotAvailable) { return @{ Markdown = $markdown; Omitted = $converted.Omitted } }
        }
    }
    # 3. Neither.
    return @{ Markdown = $script:DocSyncNotAvailable; Omitted = $false }
}

function New-GitHubSectionBody {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][System.Collections.IDictionary]$Data)
    $readme = $script:DocSyncNotAvailable
    if ($Data.Readme -is [string] -and -not [string]::IsNullOrWhiteSpace($Data.Readme)) {
        $demoted = Step-MarkdownHeading -Text (ConvertTo-NormalizedMarkdown -Text $Data.Readme) -Offset 3
        $readme = Format-DocSyncBlock -Markdown $demoted
    }
    $lines = @(
        '## ' + $script:DocSyncSectionTitles['github']
        ''
        ('- **Repository:** ' + (Format-DocSyncSingleLine -Value $Data.Repository))
        ('- **Default branch:** ' + (Format-DocSyncSingleLine -Value $Data.DefaultBranch))
        ''
        '### Description'
        ''
        (Format-DocSyncSingleLine -Value $Data.Description)
        ''
        '### README'
        ''
        $readme
    )
    return ($lines -join "`n")
}

function New-JiraSectionBody {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][System.Collections.IDictionary]$Data)
    $omitted = $false
    $description = $script:DocSyncNotAvailable
    if ($Data.Description -is [System.Management.Automation.PSCustomObject]) {
        $converted = ConvertFrom-Adf -Document $Data.Description -HeadingOffset 3
        $description = Format-DocSyncBlock -Markdown $converted.Markdown
        $omitted = $converted.Omitted
    }
    # A field that is not configured, or configured but not returned, is $null: both fall back.
    $criteria = Select-JiraAcceptanceCriteria -Data $Data -FieldConfigured ($null -ne $Data.AcceptanceCriteriaField)
    if ($criteria.Omitted) { $omitted = $true }

    $lines = @(
        '## ' + $script:DocSyncSectionTitles['jira']
        ''
        ('- **Key:** ' + (Format-DocSyncSingleLine -Value $Data.Key))
        ('- **Summary:** ' + (Format-DocSyncSingleLine -Value $Data.Summary))
        ('- **Status:** ' + (Format-DocSyncSingleLine -Value $Data.Status))
        ''
        '### Description'
        ''
        $description
        ''
        '### Acceptance Criteria'
        ''
        $criteria.Markdown
    )
    if ($omitted) { $lines += @('', $script:DocSyncOmissionNote) }
    return ($lines -join "`n")
}

function New-ConfluenceSectionBody {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][System.Collections.IDictionary]$Data)
    $omitted = $false
    $content = $script:DocSyncNotAvailable
    if ($Data.Body -is [System.Management.Automation.PSCustomObject]) {
        $converted = ConvertFrom-Adf -Document $Data.Body -HeadingOffset 3
        $content = Format-DocSyncBlock -Markdown $converted.Markdown
        $omitted = $converted.Omitted
    }
    $lines = @(
        '## ' + $script:DocSyncSectionTitles['confluence']
        ''
        ('- **Title:** ' + (Format-DocSyncSingleLine -Value $Data.Title))
        ''
        '### Content'
        ''
        $content
    )
    if ($omitted) { $lines += @('', $script:DocSyncOmissionNote) }
    return ($lines -join "`n")
}

function New-UnavailableSectionBody {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][ValidateSet('github', 'jira', 'confluence')][string]$Source)
    return ('## ' + $script:DocSyncSectionTitles[$Source] + "`n`nSource unavailable")
}

function New-DocSyncDocument {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][System.Collections.IDictionary]$Sections)
    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add($script:DocSyncDocumentMarker)
    $lines.Add('# Project Documentation')
    foreach ($source in $script:DocSyncSectionTitles.Keys) {
        $body = $Sections[$source]
        if (-not ($body -is [string]) -or [string]::IsNullOrWhiteSpace($body)) {
            throw [System.ArgumentException]::new("Section body for '$source' is missing or empty.")
        }
        $lines.Add('')
        $lines.Add((Get-DocSyncSectionMarker -Source $source -Edge 'begin'))
        $lines.Add($body)
        $lines.Add((Get-DocSyncSectionMarker -Source $source -Edge 'end'))
    }
    return ((ConvertTo-NormalizedMarkdown -Text ($lines -join "`n")) + "`n")
}

# Q-001 validity rules 1-5. -Bytes decodes strictly as UTF-8 (a leading BOM is tolerated).
function ConvertFrom-DocSyncDocument {
    [CmdletBinding(DefaultParameterSetName = 'Text')]
    param(
        [Parameter(Mandatory = $true, ParameterSetName = 'Text')][AllowNull()][AllowEmptyString()][string]$Text,
        [Parameter(Mandatory = $true, ParameterSetName = 'Bytes')][AllowNull()][AllowEmptyCollection()][byte[]]$Bytes
    )
    if ($PSCmdlet.ParameterSetName -ceq 'Bytes') {
        if ($null -eq $Bytes -or $Bytes.Length -eq 0) { return @{ IsValid = $false; Sections = $null } }
        try {
            $Text = (New-Object System.Text.UTF8Encoding($false, $true)).GetString($Bytes)
        }
        catch [System.Text.DecoderFallbackException] {
            return @{ IsValid = $false; Sections = $null }
        }
    }
    if ([string]::IsNullOrEmpty($Text)) { return @{ IsValid = $false; Sections = $null } }
    $Text = $Text.TrimStart([char]0xFEFF)
    if ([string]::IsNullOrWhiteSpace($Text)) { return @{ IsValid = $false; Sections = $null } }

    $lines = ($Text -replace "`r`n|`r", "`n") -split "`n"
    if ($lines[0] -cne $script:DocSyncDocumentMarker) { return @{ IsValid = $false; Sections = $null } }

    $expected = New-Object System.Collections.Generic.List[string]
    foreach ($source in $script:DocSyncSectionTitles.Keys) {
        $expected.Add((Get-DocSyncSectionMarker -Source $source -Edge 'begin'))
        $expected.Add((Get-DocSyncSectionMarker -Source $source -Edge 'end'))
    }
    $found = New-Object System.Collections.Generic.List[string]
    $positions = New-Object System.Collections.Generic.List[int]
    for ($i = 1; $i -lt $lines.Count; $i++) {
        $line = $lines[$i]
        if ($expected.Contains($line)) {
            $found.Add($line)
            $positions.Add($i)
        }
        elseif ($line -match '(?i)^<!--\s*docsync:') {
            return @{ IsValid = $false; Sections = $null }
        }
    }
    if ($found.Count -ne $expected.Count) { return @{ IsValid = $false; Sections = $null } }
    for ($k = 0; $k -lt $expected.Count; $k++) {
        if ($found[$k] -cne $expected[$k]) { return @{ IsValid = $false; Sections = $null } }
    }

    $sections = [ordered]@{}
    $index = 0
    foreach ($source in $script:DocSyncSectionTitles.Keys) {
        $begin = $positions[$index]
        $end = $positions[$index + 1]
        $index += 2
        if ($end - $begin -lt 2) { return @{ IsValid = $false; Sections = $null } }
        $body = $lines[($begin + 1)..($end - 1)] -join "`n"
        if ([string]::IsNullOrWhiteSpace($body)) { return @{ IsValid = $false; Sections = $null } }
        $sections[$source] = $body
    }
    return @{ IsValid = $true; Sections = $sections }
}
