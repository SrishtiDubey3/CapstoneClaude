# C9 Summary & output: summary object, JSON serialization, exit codes, and the only
# stdout and stderr writers.
$ErrorActionPreference = 'Stop'

$script:DocSyncSourceNames = @('github', 'jira', 'confluence')

function Write-DocSyncStdout {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][AllowEmptyString()][string]$Text)
    [Console]::Out.WriteLine($Text)
}

function Write-DocSyncDiagnostic {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][AllowEmptyString()][string]$Message)
    [Console]::Error.WriteLine('DocSync: ' + $Message)
}

function Get-DocSyncExitCode {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$Outcome)
    switch -CaseSensitive ($Outcome) {
        'success'             { return 0 }
        'partial'             { return 1 }
        'failed'              { return 2 }
        'config_invalid'      { return 3 }
        'output_refused'      { return 3 }
        'output_write_failed' { return 2 }
        'unexpected_error'    { return 2 }
    }
    throw [System.ArgumentException]::new("Unknown DocSync outcome '$Outcome'.")
}

# Internal: a run result with every source not_attempted (used by C8 and C10).
function New-DocSyncResult {
    [CmdletBinding()]
    param()
    $sources = [ordered]@{}
    foreach ($name in $script:DocSyncSourceNames) {
        $sources[$name] = @{ Status = 'not_attempted'; FailureCategory = $null }
    }
    return @{ Outcome = $null; Sources = $sources; ErrorFields = [string[]]@(); OutputUpdated = $false }
}

# Internal: a sanitized source failure record plus its fixed-template stderr diagnostic.
# Only the source name, the category and (optionally) the HTTP status code are emitted.
function New-DocSyncSourceFailure {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Source,
        [Parameter(Mandatory = $true)][string]$Category,
        [AllowNull()][object]$StatusCode = $null,
        [AllowNull()][AllowEmptyString()][string]$Detail = $null
    )
    $message = $Source + ': ' + $Category
    if ($Detail -ceq 'redirect_not_followed') {
        $message += ' (redirect not followed or request not completed)'
    }
    elseif ($null -ne $StatusCode) {
        $message += ' (HTTP ' + [int]$StatusCode + ')'
    }
    Write-DocSyncDiagnostic -Message $message
    return @{ Source = $Source; Success = $false; FailureCategory = $Category; Data = $null }
}

function New-DocSyncSummary {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][System.Collections.IDictionary]$Result)
    $sources = [ordered]@{}
    foreach ($name in $script:DocSyncSourceNames) {
        $state = $Result.Sources[$name]
        $sources[$name] = [ordered]@{
            status          = [string]$state.Status
            failureCategory = $state.FailureCategory
        }
    }
    $errorFields = [string[]]@()
    if ($null -ne $Result.ErrorFields) { $errorFields = [string[]]@($Result.ErrorFields) }
    return [ordered]@{
        outcome       = [string]$Result.Outcome
        exitCode      = (Get-DocSyncExitCode -Outcome $Result.Outcome)
        sources       = $sources
        errorFields   = $errorFields
        outputUpdated = [bool]$Result.OutputUpdated
    }
}

function ConvertTo-DocSyncSummaryJson {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][System.Collections.IDictionary]$Result)
    $summary = New-DocSyncSummary -Result $Result
    return (ConvertTo-Json -InputObject $summary -Depth 5 -Compress)
}
