# Q5 - C5 Confluence client: AC-010, AC-002, AC-003, AC-D11
BeforeAll {
    . (Join-Path $PSScriptRoot '..\TestHelpers.ps1')
    Install-NetworkGuard
    $script:SavedEnv = Save-DocSyncEnv
}
AfterAll { Restore-DocSyncEnv $script:SavedEnv }

Describe 'Get-ConfluenceSource' {
    BeforeEach {
        Set-DocSyncSentinelEnv
        Set-HttpPlan
        Mock Invoke-DocSyncHttp -ModuleName DocSync { Resolve-MockHttp -Uri $Uri }
    }

    It 'returns the page title and the parsed ADF body (AC-010)' {
        $r = (Invoke-WithStderr { Get-ConfluenceSource -Config (New-TestConfigObject) }).Value
        $r.Success | Should -BeTrue
        $r.Data.Title | Should -BeExactly 'Synthetic Documentation Page'
        $r.Data.Body.type | Should -BeExactly 'doc'
        @($r.Data.Body.content).Count | Should -Be 7
        Should -Invoke Invoke-DocSyncHttp -ModuleName DocSync -Times 1 -Exactly -ParameterFilter {
            $Uri -ceq 'https://example.invalid/wiki/api/v2/pages/123456?body-format=atlas_doc_format'
        }
    }

    It 'treats a missing body as optional (AC-002)' {
        Set-HttpPlan @{ 'confluence' = (New-HttpOk (Get-Fixture 'confluence/page-nobody.json')) }
        $r = (Invoke-WithStderr { Get-ConfluenceSource -Config (New-TestConfigObject) }).Value
        $r.Success | Should -BeTrue
        $r.Data.Body | Should -BeNullOrEmpty
    }

    It 'gives invalid_response for <Label> (U5 defensiveness)' -TestCases @(
        @{ Label = 'a missing title'; Json = '{"id":"1"}' }
        @{ Label = 'an unparseable body string'; Json = '{"title":"T","body":{"atlas_doc_format":{"value":"{not json"}}}' }
        @{ Label = 'a body value that is already an object'; Json = '{"title":"T","body":{"atlas_doc_format":{"value":{"type":"doc"}}}}' }
        @{ Label = 'a body value that parses to a non-object'; Json = '{"title":"T","body":{"atlas_doc_format":{"value":"42"}}}' }
    ) {
        Set-HttpPlan @{ 'confluence' = (New-HttpOk (ConvertFrom-JsonText $Json)) }
        $r = (Invoke-WithStderr { Get-ConfluenceSource -Config (New-TestConfigObject) }).Value
        $r.Success | Should -BeFalse
        $r.FailureCategory | Should -BeExactly 'invalid_response'
    }

    It 'passes through the HTTP failure category with the redirect diagnostic (AC-003, DR-5)' {
        Set-HttpPlan @{ 'confluence' = (New-HttpFailure 'api_error' $null 'redirect_not_followed') }
        $run = Invoke-WithStderr { Get-ConfluenceSource -Config (New-TestConfigObject) }
        $run.Value.FailureCategory | Should -BeExactly 'api_error'
        $run.Err.Trim() | Should -BeExactly 'DocSync: confluence: api_error (redirect not followed or request not completed)'
    }

    It 'reports missing_credential with no request when <Name> is missing (AC-D11)' -TestCases @(@{ Name = 'DOCSYNC_CONFLUENCE_EMAIL' }, @{ Name = 'DOCSYNC_CONFLUENCE_API_TOKEN' }) {
        [Environment]::SetEnvironmentVariable($Name, $null)
        $r = (Invoke-WithStderr { Get-ConfluenceSource -Config (New-TestConfigObject) }).Value
        $r.FailureCategory | Should -BeExactly 'missing_credential'
        Should -Invoke Invoke-DocSyncHttp -ModuleName DocSync -Times 0 -Exactly
    }
}
