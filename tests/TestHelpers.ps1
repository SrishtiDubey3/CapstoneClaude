# Shared test helpers (KAN-4, Q1). Dot-source from BeforeAll in every *.Tests.ps1 file.
# - Pester version guard (5.7.1 only)
# - module import, fixture loader, network guard
# - DOCSYNC_* environment save/restore with synthetic sentinel values (never real credentials)
# - stdout/stderr capture through [Console]::SetOut/SetError
# Sentinel values deliberately contain '#' so they can't match token-like secret-scan patterns.

if ($null -eq (Get-Module Pester) -or (Get-Module Pester).Version -ne [version]'5.7.1') {
    throw ('Pester 5.7.1 is required; loaded: ' + (Get-Module Pester).Version)
}

$script:RepoRoot = (Resolve-Path (Join-Path -Path $PSScriptRoot -ChildPath '..')).Path
$script:FixtureRoot = Join-Path -Path $PSScriptRoot -ChildPath 'fixtures'
$script:EntryScript = Join-Path -Path $script:RepoRoot -ChildPath 'src\Sync-Documentation.ps1'
Import-Module (Join-Path -Path $script:RepoRoot -ChildPath 'src\DocSync\DocSync.psm1') -Force

$script:DocSyncEnvNames = @(
    'DOCSYNC_GITHUB_TOKEN', 'DOCSYNC_JIRA_EMAIL', 'DOCSYNC_JIRA_API_TOKEN',
    'DOCSYNC_CONFLUENCE_EMAIL', 'DOCSYNC_CONFLUENCE_API_TOKEN'
)
$script:Sentinel = [ordered]@{
    DOCSYNC_GITHUB_TOKEN         = 'FAKE#NOT#A#SECRET#GH#7f3a'
    DOCSYNC_JIRA_EMAIL           = 'fake#jira#sentinel@example.invalid'
    DOCSYNC_JIRA_API_TOKEN       = 'FAKE#NOT#A#SECRET#JIRA#91c2'
    DOCSYNC_CONFLUENCE_EMAIL     = 'fake#conf#sentinel@example.invalid'
    DOCSYNC_CONFLUENCE_API_TOKEN = 'FAKE#NOT#A#SECRET#CONF#55d0'
}

# Strings that must never appear in stdout, stderr or any file: every sentinel value plus the
# Basic-auth encodings that the clients build from them.
function Get-SentinelPatterns {
    $values = New-Object System.Collections.Generic.List[string]
    foreach ($value in $script:Sentinel.Values) { $values.Add($value) }
    foreach ($pair in @(@('DOCSYNC_JIRA_EMAIL', 'DOCSYNC_JIRA_API_TOKEN'), @('DOCSYNC_CONFLUENCE_EMAIL', 'DOCSYNC_CONFLUENCE_API_TOKEN'))) {
        $plain = $script:Sentinel[$pair[0]] + ':' + $script:Sentinel[$pair[1]]
        $values.Add([Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($plain)))
    }
    $values.Add('FAKE#NOT#A#SECRET')
    return $values.ToArray()
}

function Save-DocSyncEnv {
    $saved = @{}
    foreach ($name in $script:DocSyncEnvNames) { $saved[$name] = [Environment]::GetEnvironmentVariable($name) }
    return $saved
}

function Restore-DocSyncEnv {
    param([hashtable]$Saved)
    foreach ($name in $script:DocSyncEnvNames) { [Environment]::SetEnvironmentVariable($name, $Saved[$name]) }
}

function Set-DocSyncSentinelEnv {
    foreach ($name in $script:DocSyncEnvNames) { [Environment]::SetEnvironmentVariable($name, $script:Sentinel[$name]) }
}

function Clear-DocSyncEnv {
    foreach ($name in $script:DocSyncEnvNames) { [Environment]::SetEnvironmentVariable($name, $null) }
}

# Network guard (AC-D5): any real web call made from inside the module fails the scenario.
# Call from BeforeAll; test-level mocks defined later take precedence.
function Install-NetworkGuard {
    Mock Invoke-WebRequest -ModuleName DocSync { throw 'network disabled in tests' }
    Mock Invoke-RestMethod -ModuleName DocSync { throw 'network disabled in tests' }
}

function Get-FixturePath { param([string]$RelativePath) return (Join-Path -Path $script:FixtureRoot -ChildPath $RelativePath) }

function Get-FixtureText {
    param([string]$RelativePath)
    return [IO.File]::ReadAllText((Get-FixturePath $RelativePath), (New-Object Text.UTF8Encoding($false)))
}

function Get-Fixture {
    param([string]$RelativePath)
    return (ConvertFrom-Json -InputObject (Get-FixtureText $RelativePath))
}

function ConvertFrom-JsonText { param([string]$Json) return (ConvertFrom-Json -InputObject $Json) }

# A valid configuration object as returned by Read-DocSyncConfig (for client unit tests).
function New-TestConfigObject {
    param([hashtable]$Override = @{})
    $config = [ordered]@{
        GitHubOwner = 'example-org'; GitHubRepository = 'example-repo'
        JiraBaseUrl = 'https://example.invalid'; JiraIssueKey = 'KAN-4'; JiraAcceptanceCriteriaField = $null
        ConfluenceBaseUrl = 'https://example.invalid'; ConfluencePageId = '123456'
        OutputPath = 'unused.md'; TimeoutSec = 30
    }
    foreach ($key in $Override.Keys) { $config[$key] = $Override[$key] }
    return $config
}

# Writes a configuration JSON file; $Override replaces keys, $Remove drops keys.
function New-TestConfigFile {
    param(
        [Parameter(Mandatory = $true)][string]$Directory,
        [hashtable]$Override = @{},
        [string[]]$Remove = @(),
        [string]$FileName = 'docsync.config.json'
    )
    $values = [ordered]@{
        githubOwner = 'example-org'; githubRepository = 'example-repo'
        jiraBaseUrl = 'https://example.invalid'; jiraIssueKey = 'KAN-4'
        confluenceBaseUrl = 'https://example.invalid'; confluencePageId = '123456'
        outputPath = 'project-documentation.md'
    }
    foreach ($key in $Override.Keys) { $values[$key] = $Override[$key] }
    foreach ($key in $Remove) { $values.Remove($key) }
    if (-not (Test-Path -LiteralPath $Directory)) { New-Item -ItemType Directory -Path $Directory | Out-Null }
    $path = Join-Path -Path $Directory -ChildPath $FileName
    [IO.File]::WriteAllText($path, (ConvertTo-Json -InputObject $values -Depth 5), (New-Object Text.UTF8Encoding($false)))
    return $path
}

function New-HttpOk { param($Body) return @{ Ok = $true; StatusCode = 200; Body = $Body } }

function New-HttpFailure {
    param([string]$Category, $StatusCode = $null, [string]$Detail = $null)
    $d = $null; if ($Detail) { $d = $Detail }
    return @{ Ok = $false; StatusCode = $StatusCode; Category = $Category; Detail = $d }
}

# HTTP plan for the mocked Invoke-DocSyncHttp seam: keys github-repo, github-readme, jira, confluence.
function Set-HttpPlan {
    param([hashtable]$Override = @{})
    $script:HttpPlan = @{
        'github-repo'   = (New-HttpOk (Get-Fixture 'github/repo.json'))
        'github-readme' = (New-HttpOk (Get-Fixture 'github/readme.json'))
        'jira'          = (New-HttpOk (Get-Fixture 'jira/issue.json'))
        'confluence'    = (New-HttpOk (Get-Fixture 'confluence/page.json'))
    }
    foreach ($key in $Override.Keys) { $script:HttpPlan[$key] = $Override[$key] }
}

function Resolve-MockHttp {
    param([string]$Uri)
    if ($Uri -like 'https://api.github.com/repos/*/readme') { return $script:HttpPlan['github-readme'] }
    if ($Uri -like 'https://api.github.com/repos/*') { return $script:HttpPlan['github-repo'] }
    if ($Uri -like '*/rest/api/3/issue/*') { return $script:HttpPlan['jira'] }
    if ($Uri -like '*/wiki/api/v2/pages/*') { return $script:HttpPlan['confluence'] }
    throw ('unexpected URI in test: ' + $Uri)
}

# Runs Invoke-DocSyncCli in-process with stdout/stderr captured.
function Invoke-CapturedCli {
    param([AllowEmptyString()][string]$ConfigPath)
    $out = New-Object IO.StringWriter; $err = New-Object IO.StringWriter
    $oldOut = [Console]::Out; $oldErr = [Console]::Error
    [Console]::SetOut($out); [Console]::SetError($err)
    try { $code = Invoke-DocSyncCli -ConfigPath $ConfigPath }
    finally { [Console]::SetOut($oldOut); [Console]::SetError($oldErr) }
    $stdout = $out.ToString()
    $lines = @($stdout -split "`r?`n" | Where-Object { $_.Length -gt 0 })
    $summary = $null
    if ($lines.Count -eq 1) { $summary = ConvertFrom-Json -InputObject $lines[0] }
    return @{ Code = $code; Out = $stdout; Err = $err.ToString(); Lines = $lines; Summary = $summary }
}

# Runs any scriptblock with [Console]::Error captured; returns @{ Value; Err }.
function Invoke-WithStderr {
    param([scriptblock]$Script)
    $err = New-Object IO.StringWriter; $oldErr = [Console]::Error
    [Console]::SetError($err)
    try { $value = & $Script } finally { [Console]::SetError($oldErr) }
    return @{ Value = $value; Err = $err.ToString() }
}

# Starts a real powershell.exe child (Bypass is mandatory, DR-3) with DOCSYNC_* removed.
function Invoke-DocSyncProcess {
    param([string[]]$Arguments = @())
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = 'powershell.exe'
    $quoted = @('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', ('"' + $script:EntryScript + '"'))
    foreach ($argument in $Arguments) { $quoted += ('"' + $argument + '"') }
    $psi.Arguments = $quoted -join ' '
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.RedirectStandardInput = $true
    $psi.CreateNoWindow = $true
    foreach ($name in $script:DocSyncEnvNames) { if ($psi.EnvironmentVariables.ContainsKey($name)) { $psi.EnvironmentVariables.Remove($name) } }
    $process = [System.Diagnostics.Process]::Start($psi)
    $process.StandardInput.Close()
    $stdoutTask = $process.StandardOutput.ReadToEndAsync()
    $stderrTask = $process.StandardError.ReadToEndAsync()
    if (-not $process.WaitForExit(120000)) { $process.Kill(); throw 'child powershell.exe timed out' }
    $process.WaitForExit()
    $stdout = $stdoutTask.Result
    $lines = @($stdout -split "`r?`n" | Where-Object { $_.Length -gt 0 })
    $summary = $null
    if ($lines.Count -eq 1) { $summary = ConvertFrom-Json -InputObject $lines[0] }
    return @{ Code = $process.ExitCode; Out = $stdout; Err = $stderrTask.Result; Lines = $lines; Summary = $summary }
}

function Get-FileSha256 { param([string]$Path) return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash }

# Every line of a document that is exactly one of the six real section markers.
function Get-MarkerLines {
    param([string]$Text)
    return @(($Text -split "`n") | Where-Object { $_ -cmatch '^<!-- docsync:(section (github|jira|confluence):(begin|end)|document v1) -->$' })
}
