# Q5 - C4 Jira client: AC-014, AC-003, AC-D11
BeforeAll {
    . (Join-Path $PSScriptRoot '..\TestHelpers.ps1')
    Install-NetworkGuard
    $script:SavedEnv = Save-DocSyncEnv
}
AfterAll { Restore-DocSyncEnv $script:SavedEnv }

Describe 'Get-JiraSource' {
    BeforeEach {
        Set-DocSyncSentinelEnv
        Set-HttpPlan
        Mock Invoke-DocSyncHttp -ModuleName DocSync { Resolve-MockHttp -Uri $Uri }
    }

    It 'returns key, summary, status and the ADF description (AC-014)' {
        $r = (Invoke-WithStderr { Get-JiraSource -Config (New-TestConfigObject) }).Value
        $r.Success | Should -BeTrue
        $r.Data.Key | Should -BeExactly 'KAN-4'
        $r.Data.Summary | Should -BeExactly 'Implement DocSync'
        $r.Data.Status | Should -BeExactly 'To Do'
        $r.Data.Description.type | Should -BeExactly 'doc'
        $r.Data.AcceptanceCriteriaField | Should -BeNullOrEmpty
    }

    It 'requests only summary, description and status when no AC field is configured, with Basic auth' {
        $null = Get-JiraSource -Config (New-TestConfigObject)
        $expectedAuth = 'Basic ' + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($script:Sentinel['DOCSYNC_JIRA_EMAIL'] + ':' + $script:Sentinel['DOCSYNC_JIRA_API_TOKEN']))
        Should -Invoke Invoke-DocSyncHttp -ModuleName DocSync -Times 1 -Exactly -ParameterFilter {
            $Uri -ceq 'https://example.invalid/rest/api/3/issue/KAN-4?fields=summary,description,status' -and
            $Headers['Authorization'] -ceq $expectedAuth -and $Headers['Accept'] -ceq 'application/json'
        }
    }

    It 'adds the configured AC field to the fields query and returns its raw value' {
        Set-HttpPlan @{ 'jira' = (New-HttpOk (Get-Fixture 'jira/issue-acfield.json')) }
        $r = (Invoke-WithStderr { Get-JiraSource -Config (New-TestConfigObject @{ JiraAcceptanceCriteriaField = 'customfield_10042' }) }).Value
        $r.Data.AcceptanceCriteriaField | Should -BeExactly "# Field criteria`n`n- Field criterion one"
        Should -Invoke Invoke-DocSyncHttp -ModuleName DocSync -Times 1 -Exactly -ParameterFilter { $Uri -ceq 'https://example.invalid/rest/api/3/issue/KAN-4?fields=summary,description,status,customfield_10042' }
    }

    It 'treats a missing description as optional (AC-002)' {
        Set-HttpPlan @{ 'jira' = (New-HttpOk (Get-Fixture 'jira/issue-minimal.json')) }
        $r = (Invoke-WithStderr { Get-JiraSource -Config (New-TestConfigObject) }).Value
        $r.Success | Should -BeTrue
        $r.Data.Description | Should -BeNullOrEmpty
    }

    It 'gives invalid_response when <Label> is missing' -TestCases @(
        @{ Label = 'key'; Json = '{"fields":{"summary":"S","status":{"name":"To Do"}}}' }
        @{ Label = 'summary'; Json = '{"key":"KAN-4","fields":{"status":{"name":"To Do"}}}' }
        @{ Label = 'status'; Json = '{"key":"KAN-4","fields":{"summary":"S"}}' }
        @{ Label = 'fields'; Json = '{"key":"KAN-4"}' }
    ) {
        Set-HttpPlan @{ 'jira' = (New-HttpOk (ConvertFrom-JsonText $Json)) }
        $r = (Invoke-WithStderr { Get-JiraSource -Config (New-TestConfigObject) }).Value
        $r.Success | Should -BeFalse
        $r.FailureCategory | Should -BeExactly 'invalid_response'
    }

    It 'passes through the HTTP failure category (AC-003)' {
        Set-HttpPlan @{ 'jira' = (New-HttpFailure 'not_found' 404) }
        $run = Invoke-WithStderr { Get-JiraSource -Config (New-TestConfigObject) }
        $run.Value.FailureCategory | Should -BeExactly 'not_found'
        $run.Err.Trim() | Should -BeExactly 'DocSync: jira: not_found (HTTP 404)'
    }

    It 'reports missing_credential with no request when <Name> is missing (AC-D11)' -TestCases @(@{ Name = 'DOCSYNC_JIRA_EMAIL' }, @{ Name = 'DOCSYNC_JIRA_API_TOKEN' }) {
        [Environment]::SetEnvironmentVariable($Name, '')
        $r = (Invoke-WithStderr { Get-JiraSource -Config (New-TestConfigObject) }).Value
        $r.FailureCategory | Should -BeExactly 'missing_credential'
        Should -Invoke Invoke-DocSyncHttp -ModuleName DocSync -Times 0 -Exactly
    }

    It 'names only the field ID when the AC field has an unsupported type (DC-9)' {
        Set-HttpPlan @{ 'jira' = (New-HttpOk (ConvertFrom-JsonText '{"key":"KAN-4","fields":{"summary":"S","status":{"name":"To Do"},"customfield_10042":12345}}')) }
        $run = Invoke-WithStderr { Get-JiraSource -Config (New-TestConfigObject @{ JiraAcceptanceCriteriaField = 'customfield_10042' }) }
        $run.Value.Success | Should -BeTrue
        $run.Err | Should -Match "acceptance criteria field 'customfield_10042' has an unsupported value type"
        $run.Err | Should -Not -Match '12345'
    }
}
