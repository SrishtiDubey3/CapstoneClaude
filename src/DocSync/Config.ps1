# C1 Config: reads and validates the JSON configuration, applies the default timeout,
# resolves the output path, and reads credential environment variables on request.
# Makes no network calls. Credentials are never read from the configuration file.
$ErrorActionPreference = 'Stop'

$script:DocSyncConfigKeys = @(
    'githubOwner', 'githubRepository', 'jiraBaseUrl', 'jiraIssueKey',
    'jiraAcceptanceCriteriaField', 'confluenceBaseUrl', 'confluencePageId',
    'outputPath', 'timeout'
)

function New-DocSyncConfigFailure {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string[]]$Fields)
    return @{ IsValid = $false; ErrorFields = $Fields; Config = $null }
}

function Test-DocSyncConfigPattern {
    [CmdletBinding()]
    param([AllowNull()][object]$Value, [Parameter(Mandatory = $true)][string]$Pattern)
    return (($Value -is [string]) -and ($Value -cmatch $Pattern))
}

# Returns the base URL without trailing '/', or $null when it is not an absolute https URI
# free of user-info, query, fragment and whitespace.
function ConvertTo-DocSyncBaseUrl {
    [CmdletBinding()]
    param([AllowNull()][object]$Value)
    if (-not ($Value -is [string]) -or [string]::IsNullOrWhiteSpace($Value)) { return $null }
    if ($Value -match '\s' -or $Value.IndexOfAny([char[]]@('?', '#')) -ge 0) { return $null }
    $uri = $null
    if (-not [System.Uri]::TryCreate($Value, [System.UriKind]::Absolute, [ref]$uri)) { return $null }
    if ($uri.Scheme -cne 'https') { return $null }
    if (-not [string]::IsNullOrEmpty($uri.UserInfo)) { return $null }
    if (-not [string]::IsNullOrEmpty($uri.Query) -or -not [string]::IsNullOrEmpty($uri.Fragment)) { return $null }
    return $Value.TrimEnd('/')
}

function Read-DocSyncConfig {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][AllowEmptyString()][string]$Path)

    if ([string]::IsNullOrWhiteSpace($Path)) { return (New-DocSyncConfigFailure -Fields @('configFile')) }

    # A missing, unreadable or non-JSON file is reported as 'configFile'; never throws.
    try {
        $fullPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
        $text = [System.IO.File]::ReadAllText($fullPath, (New-Object System.Text.UTF8Encoding($false)))
        $json = ConvertFrom-Json -InputObject $text
    }
    catch {
        return (New-DocSyncConfigFailure -Fields @('configFile'))
    }
    if ($null -eq $json -or $json.GetType().FullName -ne 'System.Management.Automation.PSCustomObject') {
        return (New-DocSyncConfigFailure -Fields @('configFile'))
    }

    # Case-sensitive key lookup: key names must match exactly.
    $values = New-Object 'System.Collections.Generic.Dictionary[string,object]' ([System.StringComparer]::Ordinal)
    foreach ($property in $json.PSObject.Properties) { $values[$property.Name] = $property.Value }
    foreach ($name in $values.Keys) {
        if ($script:DocSyncConfigKeys -cnotcontains $name) {
            Write-DocSyncDiagnostic -Message ("config: unknown key '" + $name + "' ignored")
        }
    }
    $get = { param($key) if ($values.ContainsKey($key)) { $values[$key] } else { $null } }

    $errors = New-Object System.Collections.Generic.List[string]
    $configDir = [System.IO.Path]::GetDirectoryName($fullPath)

    $githubOwner = & $get 'githubOwner'
    if (-not (Test-DocSyncConfigPattern -Value $githubOwner -Pattern '^[A-Za-z0-9](?:[A-Za-z0-9-]{0,38})\z')) {
        $errors.Add('githubOwner')
    }

    $githubRepository = & $get 'githubRepository'
    if (-not (Test-DocSyncConfigPattern -Value $githubRepository -Pattern '^[A-Za-z0-9._-]{1,100}\z') -or
        $githubRepository -ceq '.' -or $githubRepository -ceq '..') {
        $errors.Add('githubRepository')
    }

    $jiraBaseUrl = ConvertTo-DocSyncBaseUrl -Value (& $get 'jiraBaseUrl')
    if ($null -eq $jiraBaseUrl) { $errors.Add('jiraBaseUrl') }

    $jiraIssueKey = & $get 'jiraIssueKey'
    if (-not (Test-DocSyncConfigPattern -Value $jiraIssueKey -Pattern '^[A-Z][A-Z0-9_]+-[1-9][0-9]*\z')) {
        $errors.Add('jiraIssueKey')
    }

    # Optional: absent or null means not configured.
    $acField = & $get 'jiraAcceptanceCriteriaField'
    if ($null -ne $acField -and -not (Test-DocSyncConfigPattern -Value $acField -Pattern '^[A-Za-z0-9_.]+\z')) {
        $errors.Add('jiraAcceptanceCriteriaField')
    }

    $confluenceBaseUrl = ConvertTo-DocSyncBaseUrl -Value (& $get 'confluenceBaseUrl')
    if ($null -eq $confluenceBaseUrl) { $errors.Add('confluenceBaseUrl') }

    $confluencePageId = & $get 'confluencePageId'
    if (-not (Test-DocSyncConfigPattern -Value $confluencePageId -Pattern '^[1-9][0-9]*\z')) {
        $errors.Add('confluencePageId')
    }

    # outputPath: relative paths resolve against the config file's directory. The parent
    # directory must exist and the path must not be an existing directory.
    $outputPath = $null
    $rawOutputPath = & $get 'outputPath'
    if ($rawOutputPath -is [string] -and -not [string]::IsNullOrWhiteSpace($rawOutputPath)) {
        try {
            $candidate = [System.IO.Path]::GetFullPath([System.IO.Path]::Combine($configDir, $rawOutputPath))
            $parent = [System.IO.Path]::GetDirectoryName($candidate)
            if (-not [string]::IsNullOrEmpty($parent) -and
                -not $candidate.EndsWith([string][System.IO.Path]::DirectorySeparatorChar) -and
                [System.IO.Directory]::Exists($parent) -and
                -not [System.IO.Directory]::Exists($candidate)) {
                $outputPath = $candidate
            }
        }
        catch {
            # An illegal path is a validation failure for 'outputPath', reported below.
            $outputPath = $null
        }
    }
    if ($null -eq $outputPath) { $errors.Add('outputPath') }

    # timeout: absent -> 30; otherwise a JSON number, whole, within 1..300 (DC-4).
    $timeoutSec = 30
    if ($values.ContainsKey('timeout')) {
        $timeout = $values['timeout']
        $isNumber = ($timeout -is [int]) -or ($timeout -is [long]) -or ($timeout -is [double]) -or ($timeout -is [decimal])
        if ($isNumber -and [math]::Floor($timeout) -eq $timeout -and $timeout -ge 1 -and $timeout -le 300) {
            $timeoutSec = [int]$timeout
        }
        else {
            $errors.Add('timeout')
        }
    }

    if ($errors.Count -gt 0) { return (New-DocSyncConfigFailure -Fields $errors.ToArray()) }

    $config = [ordered]@{
        GitHubOwner                 = $githubOwner
        GitHubRepository            = $githubRepository
        JiraBaseUrl                 = $jiraBaseUrl
        JiraIssueKey                = $jiraIssueKey
        JiraAcceptanceCriteriaField = $acField
        ConfluenceBaseUrl           = $confluenceBaseUrl
        ConfluencePageId            = $confluencePageId
        OutputPath                  = $outputPath
        TimeoutSec                  = $timeoutSec
    }
    return @{ IsValid = $true; ErrorFields = [string[]]@(); Config = $config }
}

# Returns the environment variable's value, or $null when unset, empty or whitespace.
# Never echoes the value.
function Get-DocSyncCredential {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$Name)
    $value = [System.Environment]::GetEnvironmentVariable($Name)
    if ([string]::IsNullOrWhiteSpace($value)) { return $null }
    return $value
}
