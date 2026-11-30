# C5 Confluence client: fetches the page title and its ADF body. Endpoint and response
# shape are Unverified (assumption) U5.
$ErrorActionPreference = 'Stop'

function Get-ConfluenceSource {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][System.Collections.IDictionary]$Config)

    $email = Get-DocSyncCredential -Name 'DOCSYNC_CONFLUENCE_EMAIL'
    $apiToken = Get-DocSyncCredential -Name 'DOCSYNC_CONFLUENCE_API_TOKEN'
    if ($null -eq $email -or $null -eq $apiToken) {
        return (New-DocSyncSourceFailure -Source 'confluence' -Category 'missing_credential')
    }

    # Built locally, immediately before the call; never stored in the record or result.
    $basic = [System.Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($email + ':' + $apiToken))
    $headers = @{ 'Authorization' = 'Basic ' + $basic; 'Accept' = 'application/json' }
    $uri = $Config.ConfluenceBaseUrl + '/wiki/api/v2/pages/' + $Config.ConfluencePageId + '?body-format=atlas_doc_format'

    $response = Invoke-DocSyncHttp -Uri $uri -Headers $headers -TimeoutSec $Config.TimeoutSec
    if (-not $response.Ok) {
        return (New-DocSyncSourceFailure -Source 'confluence' -Category $response.Category -StatusCode $response.StatusCode -Detail $response.Detail)
    }

    $page = $response.Body
    if (-not ($page -is [System.Management.Automation.PSCustomObject]) -or
        -not ($page.title -is [string]) -or [string]::IsNullOrWhiteSpace($page.title)) {
        return (New-DocSyncSourceFailure -Source 'confluence' -Category 'invalid_response' -StatusCode $response.StatusCode)
    }

    # The body is optional. When present, the ADF is a JSON string that must parse to an object.
    $adf = $null
    $bodyValue = $page.body.atlas_doc_format.value
    if ($null -ne $bodyValue) {
        if (-not ($bodyValue -is [string])) {
            return (New-DocSyncSourceFailure -Source 'confluence' -Category 'invalid_response' -StatusCode $response.StatusCode)
        }
        if (-not [string]::IsNullOrWhiteSpace($bodyValue)) {
            try { $adf = ConvertFrom-Json -InputObject $bodyValue }
            catch { return (New-DocSyncSourceFailure -Source 'confluence' -Category 'invalid_response' -StatusCode $response.StatusCode) }
            if (-not ($adf -is [System.Management.Automation.PSCustomObject])) {
                return (New-DocSyncSourceFailure -Source 'confluence' -Category 'invalid_response' -StatusCode $response.StatusCode)
            }
        }
    }

    $data = [ordered]@{ Title = $page.title; Body = $adf }
    return @{ Source = 'confluence'; Success = $true; FailureCategory = $null; Data = $data }
}
