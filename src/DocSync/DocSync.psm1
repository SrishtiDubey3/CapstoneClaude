# DocSync module loader. Dot-sources the components in a fixed order and exports the
# public functions. Contains no logic.
$ErrorActionPreference = 'Stop'

$componentFiles = @(
    'Output.ps1'             # C9
    'Config.ps1'             # C1
    'Http.ps1'               # C2
    'GitHubClient.ps1'       # C3
    'JiraClient.ps1'         # C4
    'ConfluenceClient.ps1'   # C5
    'MarkdownConverter.ps1'  # C6
    'DocumentBuilder.ps1'    # C7
    'SyncEngine.ps1'         # C8
    'Cli.ps1'                # C10
)
foreach ($componentFile in $componentFiles) {
    . (Join-Path -Path $PSScriptRoot -ChildPath $componentFile)
}

Export-ModuleMember -Function @(
    # C9 Summary & output
    'Write-DocSyncStdout', 'Write-DocSyncDiagnostic', 'Get-DocSyncExitCode',
    'New-DocSyncSummary', 'ConvertTo-DocSyncSummaryJson',
    # C1 Config
    'Read-DocSyncConfig', 'Get-DocSyncCredential',
    # C2 HTTP helper
    'Invoke-DocSyncHttp', 'Test-DocSyncRateLimited', 'Get-DocSyncFailureCategory',
    # C3, C4, C5 clients
    'Get-GitHubSource', 'Get-JiraSource', 'Get-ConfluenceSource',
    # C6 Markdown converter
    'ConvertFrom-Adf', 'Get-AdfLabelledSection', 'ConvertTo-NormalizedMarkdown',
    'Step-MarkdownHeading', 'Protect-DocSyncMarker',
    # C7 Document builder
    'New-GitHubSectionBody', 'New-JiraSectionBody', 'New-ConfluenceSectionBody',
    'New-UnavailableSectionBody', 'New-DocSyncDocument', 'ConvertFrom-DocSyncDocument',
    'Select-JiraAcceptanceCriteria',
    # C8 Sync engine
    'Invoke-DocSync', 'Read-ExistingOutput', 'Merge-DocSyncSections', 'Write-DocSyncFileSafely',
    # C10 CLI
    'Invoke-DocSyncCli'
)
