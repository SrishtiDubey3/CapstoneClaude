# Q11 - Real child process: powershell.exe -NoProfile -ExecutionPolicy Bypass -File src\Sync-Documentation.ps1 (Bypass is mandatory, DR-3).
# Only cases that make no HTTP request. AC-D1, AC-D2, AC-D6, AC-D7, AC-D8, AC-D11.
BeforeAll {
    . (Join-Path $PSScriptRoot '..\TestHelpers.ps1')
    function Assert-OneJsonDocument {
        param($Run)
        $Run.Out.Trim().Length | Should -BeGreaterThan 0
        $Run.Lines.Count | Should -Be 1
        $Run.Summary | Should -Not -BeNullOrEmpty
        $Run.Summary.exitCode | Should -Be $Run.Code
    }
}

Describe 'Sync-Documentation.ps1 in a child process' {
    It 'invalid configuration: exit 3, one JSON line, all not_attempted, field names only (AC-D6)' {
        $dir = Join-Path $TestDrive 'invalid'
        $config = New-TestConfigFile -Directory $dir -Override @{ jiraBaseUrl = 'http://example.invalid'; timeout = 2.5 } -Remove @('jiraIssueKey')
        $run = Invoke-DocSyncProcess -Arguments @('-ConfigPath', $config)
        $run.Code | Should -Be 3
        Assert-OneJsonDocument $run
        $run.Summary.outcome | Should -BeExactly 'config_invalid'
        @($run.Summary.errorFields) | Should -Be @('jiraBaseUrl', 'jiraIssueKey', 'timeout')
        foreach ($s in 'github', 'jira', 'confluence') { $run.Summary.sources.$s.status | Should -BeExactly 'not_attempted' }
        $run.Err | Should -Match "DocSync: config: invalid field 'timeout'"
    }

    It 'no -ConfigPath: exit 3 without prompting (AC-D2)' {
        $run = Invoke-DocSyncProcess
        $run.Code | Should -Be 3
        Assert-OneJsonDocument $run
        @($run.Summary.errorFields) | Should -Be @('configFile')
    }

    It 'a non-DocSync output file: exit 3, file byte-identical (AC-D8)' {
        $dir = Join-Path $TestDrive 'refuse'
        $config = New-TestConfigFile -Directory $dir
        $output = Join-Path $dir 'project-documentation.md'
        [IO.File]::WriteAllText($output, "Important hand-written content`n")
        $before = Get-FileSha256 $output
        $run = Invoke-DocSyncProcess -Arguments @('-ConfigPath', $config)
        $run.Code | Should -Be 3
        Assert-OneJsonDocument $run
        $run.Summary.outcome | Should -BeExactly 'output_refused'
        Get-FileSha256 $output | Should -BeExactly $before
    }

    It 'all DOCSYNC_* variables cleared: exit 2, every source missing_credential, no file created, no network (AC-D7, AC-D11)' {
        $dir = Join-Path $TestDrive 'nocreds'
        $config = New-TestConfigFile -Directory $dir
        $run = Invoke-DocSyncProcess -Arguments @('-ConfigPath', $config)
        $run.Code | Should -Be 2
        Assert-OneJsonDocument $run
        $run.Summary.outcome | Should -BeExactly 'failed'
        foreach ($s in 'github', 'jira', 'confluence') { $run.Summary.sources.$s.failureCategory | Should -BeExactly 'missing_credential' }
        Test-Path -LiteralPath (Join-Path $dir 'project-documentation.md') | Should -BeFalse
        @(Get-ChildItem -LiteralPath $dir -Force | ForEach-Object Name) | Should -Be @('docsync.config.json')
    }
}
