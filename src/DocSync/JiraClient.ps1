# C4 Jira client: fetches key, summary, status, description (ADF) and the optional
# acceptance-criteria field. Endpoint and response shape are Unverified (assumption) U4.
$ErrorActionPreference = 'Stop'

function Get-JiraSource {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][System.Collections.IDictionary]$Config)

    $email = Get-DocSyncCredential -Name 'DOCSYNC_JIRA_EMAIL'
    $apiToken = Get-DocSyncCredential -Name 'DOCSYNC_JIRA_API_TOKEN'
    if ($null -eq $email -or $null -eq $apiToken) {
        return (New-DocSyncSourceFailure -Source 'jira' -Category 'missing_credential')
    }

    # Built locally, immediately before the call; never stored in the record or result.
    $basic = [System.Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($email + ':' + $apiToken))
    $headers = @{ 'Authorization' = 'Basic ' + $basic; 'Accept' = 'application/json' }

    $acField = $Config.JiraAcceptanceCriteriaField
    $fields = 'summary,description,status'
    if (-not [string]::IsNullOrEmpty($acField)) { $fields += ',' + $acField }
    $uri = $Config.JiraBaseUrl + '/rest/api/3/issue/' + $Config.JiraIssueKey + '?fields=' + $fields

    $response = Invoke-DocSyncHttp -Uri $uri -Headers $headers -TimeoutSec $Config.TimeoutSec
    if (-not $response.Ok) {
        return (New-DocSyncSourceFailure -Source 'jira' -Category $response.Category -StatusCode $response.StatusCode -Detail $response.Detail)
    }

    $body = $response.Body
    $issueFields = $null
    if ($body -is [System.Management.Automation.PSCustomObject]) { $issueFields = $body.fields }
    if (-not ($issueFields -is [System.Management.Automation.PSCustomObject])) {
        return (New-DocSyncSourceFailure -Source 'jira' -Category 'invalid_response' -StatusCode $response.StatusCode)
    }
    $key = $body.key
    $summary = $issueFields.summary
    $status = $null
    if ($issueFields.status -is [System.Management.Automation.PSCustomObject]) { $status = $issueFields.status.name }
    foreach ($mandatory in @($key, $summary, $status)) {
        if (-not ($mandatory -is [string]) -or [string]::IsNullOrWhiteSpace($mandatory)) {
            return (New-DocSyncSourceFailure -Source 'jira' -Category 'invalid_response' -StatusCode $response.StatusCode)
        }
    }

    $description = $null
    if ($issueFields.description -is [System.Management.Automation.PSCustomObject]) { $description = $issueFields.description }

    $acValue = $null
    if (-not [string]::IsNullOrEmpty($acField)) {
        $acProperty = $issueFields.PSObject.Properties[$acField]
        if ($null -ne $acProperty) { $acValue = $acProperty.Value }
        $isAdfDoc = ($acValue -is [System.Management.Automation.PSCustomObject]) -and ([string]$acValue.type -ceq 'doc')
        if ($null -ne $acValue -and -not ($acValue -is [string]) -and -not $isAdfDoc) {
            # DC-9: any other value type counts as empty; the diagnostic names only the field ID.
            Write-DocSyncDiagnostic -Message ("jira: acceptance criteria field '" + $acField + "' has an unsupported value type; treated as empty")
        }
    }

    $data = [ordered]@{
        Key                     = $key
        Summary                 = $summary
        Status                  = $status
        Description             = $description
        AcceptanceCriteriaField = $acValue
    }
    return @{ Source = 'jira'; Success = $true; FailureCategory = $null; Data = $data }
}
