# Q9 - C9 Summary & output: AC-015, AC-D1, AC-D6, AC-D7
BeforeAll {
    . (Join-Path $PSScriptRoot '..\TestHelpers.ps1')
    Install-NetworkGuard
}

Describe 'Get-DocSyncExitCode (AC-D7, DC-1, DC-5)' {
    It 'maps <Outcome> to <Code>' -TestCases @(
        @{ Outcome = 'success'; Code = 0 }, @{ Outcome = 'partial'; Code = 1 }, @{ Outcome = 'failed'; Code = 2 },
        @{ Outcome = 'config_invalid'; Code = 3 }, @{ Outcome = 'output_refused'; Code = 3 },
        @{ Outcome = 'output_write_failed'; Code = 2 }, @{ Outcome = 'unexpected_error'; Code = 2 }
    ) {
        Get-DocSyncExitCode -Outcome $Outcome | Should -Be $Code
    }

    It 'throws for an unknown outcome' {
        { Get-DocSyncExitCode -Outcome 'nonsense' } | Should -Throw
    }
}

Describe 'ConvertTo-DocSyncSummaryJson (AC-015)' {
    It 'serializes the architecture C9 schema example exactly, including rate_limited, key order and depth' {
        $result = @{
            Outcome = 'partial'
            Sources = [ordered]@{
                github     = @{ Status = 'unsuccessful'; FailureCategory = 'rate_limited' }
                jira       = @{ Status = 'unsuccessful'; FailureCategory = 'authentication_failed' }
                confluence = @{ Status = 'successful'; FailureCategory = $null }
            }
            ErrorFields = [string[]]@(); OutputUpdated = $true
        }
        $expected = '{"outcome":"partial","exitCode":1,"sources":{"github":{"status":"unsuccessful","failureCategory":"rate_limited"},"jira":{"status":"unsuccessful","failureCategory":"authentication_failed"},"confluence":{"status":"successful","failureCategory":null}},"errorFields":[],"outputUpdated":true}'
        ConvertTo-DocSyncSummaryJson -Result $result | Should -BeExactly $expected
    }

    It 'keeps a single error field as a JSON array and marks every source not_attempted for config_invalid (AC-D6)' {
        $result = & (Get-Module DocSync) { New-DocSyncResult }
        $result.Outcome = 'config_invalid'
        $result.ErrorFields = [string[]]@('timeout')
        $expected = '{"outcome":"config_invalid","exitCode":3,"sources":{"github":{"status":"not_attempted","failureCategory":null},"jira":{"status":"not_attempted","failureCategory":null},"confluence":{"status":"not_attempted","failureCategory":null}},"errorFields":["timeout"],"outputUpdated":false}'
        ConvertTo-DocSyncSummaryJson -Result $result | Should -BeExactly $expected
    }

    It 'marks every source not_attempted for output_refused' {
        $result = & (Get-Module DocSync) { New-DocSyncResult }
        $result.Outcome = 'output_refused'
        $json = ConvertFrom-Json (ConvertTo-DocSyncSummaryJson -Result $result)
        $json.exitCode | Should -Be 3
        foreach ($source in 'github', 'jira', 'confluence') { $json.sources.$source.status | Should -BeExactly 'not_attempted' }
    }
}

Describe 'Output writers (AC-D1)' {
    It 'Write-DocSyncStdout writes only the text to stdout and Write-DocSyncDiagnostic writes a prefixed line to stderr' {
        $out = New-Object IO.StringWriter; $err = New-Object IO.StringWriter
        $oldOut = [Console]::Out; $oldErr = [Console]::Error
        [Console]::SetOut($out); [Console]::SetError($err)
        try {
            Write-DocSyncStdout -Text '{"a":1}'
            Write-DocSyncDiagnostic -Message 'jira: timeout'
        }
        finally { [Console]::SetOut($oldOut); [Console]::SetError($oldErr) }
        $out.ToString() | Should -BeExactly ('{"a":1}' + [Environment]::NewLine)
        $err.ToString() | Should -BeExactly ('DocSync: jira: timeout' + [Environment]::NewLine)
    }
}
