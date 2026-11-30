# C3 GitHub client: fetches repository metadata and README, returns a record or a failure.
# Endpoint paths, headers and response shapes are Unverified (assumption) U1.
$ErrorActionPreference = 'Stop'

function Get-GitHubSource {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][System.Collections.IDictionary]$Config)

    $token = Get-DocSyncCredential -Name 'DOCSYNC_GITHUB_TOKEN'
    if ($null -eq $token) { return (New-DocSyncSourceFailure -Source 'github' -Category 'missing_credential') }

    # Built locally, immediately before the calls; never stored in the record or result.
    $headers = @{
        'Authorization'        = 'Bearer ' + $token
        'Accept'               = 'application/vnd.github+json'
        'X-GitHub-Api-Version' = '2022-11-28'
    }
    $repoUri = 'https://api.github.com/repos/' + $Config.GitHubOwner + '/' + $Config.GitHubRepository

    $repo = Invoke-DocSyncHttp -Uri $repoUri -Headers $headers -TimeoutSec $Config.TimeoutSec
    if (-not $repo.Ok) {
        return (New-DocSyncSourceFailure -Source 'github' -Category $repo.Category -StatusCode $repo.StatusCode -Detail $repo.Detail)
    }
    if (-not ($repo.Body -is [System.Management.Automation.PSCustomObject])) {
        return (New-DocSyncSourceFailure -Source 'github' -Category 'invalid_response' -StatusCode $repo.StatusCode)
    }

    $readmeResponse = Invoke-DocSyncHttp -Uri ($repoUri + '/readme') -Headers $headers -TimeoutSec $Config.TimeoutSec
    $readme = $null
    if ($readmeResponse.Ok) {
        $readmeBody = $readmeResponse.Body
        if (-not ($readmeBody -is [System.Management.Automation.PSCustomObject]) -or
            [string]$readmeBody.encoding -cne 'base64' -or
            -not ($readmeBody.content -is [string])) {
            return (New-DocSyncSourceFailure -Source 'github' -Category 'invalid_response' -StatusCode $readmeResponse.StatusCode)
        }
        try {
            $readme = (New-Object System.Text.UTF8Encoding($false)).GetString([System.Convert]::FromBase64String($readmeBody.content))
        }
        catch [System.FormatException] {
            return (New-DocSyncSourceFailure -Source 'github' -Category 'invalid_response' -StatusCode $readmeResponse.StatusCode)
        }
    }
    elseif ($readmeResponse.Category -cne 'not_found') {
        # DC-7: only a README 404 means "Not Available"; any other failure fails the source.
        return (New-DocSyncSourceFailure -Source 'github' -Category $readmeResponse.Category -StatusCode $readmeResponse.StatusCode -Detail $readmeResponse.Detail)
    }

    $description = $null
    if ($repo.Body.description -is [string]) { $description = $repo.Body.description }
    $defaultBranch = $null
    if ($repo.Body.default_branch -is [string]) { $defaultBranch = $repo.Body.default_branch }

    $data = [ordered]@{
        Repository    = $Config.GitHubOwner + '/' + $Config.GitHubRepository
        Description   = $description
        DefaultBranch = $defaultBranch
        Readme        = $readme
    }
    return @{ Source = 'github'; Success = $true; FailureCategory = $null; Data = $data }
}
