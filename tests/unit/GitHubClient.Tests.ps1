# Q5 - C3 GitHub client: AC-009, AC-002, AC-003, AC-D11
BeforeAll {
    . (Join-Path $PSScriptRoot '..\TestHelpers.ps1')
    Install-NetworkGuard
    $script:SavedEnv = Save-DocSyncEnv
    $script:Config = New-TestConfigObject
}
AfterAll { Restore-DocSyncEnv $script:SavedEnv }

Describe 'Get-GitHubSource' {
    BeforeEach {
        Set-DocSyncSentinelEnv
        Set-HttpPlan
        Mock Invoke-DocSyncHttp -ModuleName DocSync { Resolve-MockHttp -Uri $Uri }
    }

    It 'returns the repository metadata and the decoded README (AC-009)' {
        $result = Invoke-WithStderr { Get-GitHubSource -Config $script:Config }
        $r = $result.Value
        $r.Success | Should -BeTrue
        $r.FailureCategory | Should -BeNullOrEmpty
        $r.Data.Repository | Should -BeExactly 'example-org/example-repo'
        $r.Data.Description | Should -BeExactly 'Synthetic repository for DocSync tests'
        $r.Data.DefaultBranch | Should -BeExactly 'main'
        $r.Data.Readme | Should -BeExactly "# Example Repo`n`nHello from the README.`n`n## Usage`n`nRun it.`n"
        $result.Err | Should -BeNullOrEmpty
    }

    It 'sends the assumed GitHub headers with the token and calls only the two read endpoints' {
        $null = Get-GitHubSource -Config $script:Config
        $expectedAuth = 'Bearer ' + $script:Sentinel['DOCSYNC_GITHUB_TOKEN']
        Should -Invoke Invoke-DocSyncHttp -ModuleName DocSync -Times 2 -Exactly
        Should -Invoke Invoke-DocSyncHttp -ModuleName DocSync -Times 1 -Exactly -ParameterFilter {
            $Uri -ceq 'https://api.github.com/repos/example-org/example-repo' -and $Headers['Authorization'] -ceq $expectedAuth -and
            $Headers['Accept'] -ceq 'application/vnd.github+json' -and $Headers['X-GitHub-Api-Version'] -ceq '2022-11-28' -and $TimeoutSec -eq 30
        }
        Should -Invoke Invoke-DocSyncHttp -ModuleName DocSync -Times 1 -Exactly -ParameterFilter { $Uri -ceq 'https://api.github.com/repos/example-org/example-repo/readme' }
    }

    It 'treats a missing description, default branch and README (404) as optional (AC-002, DC-7)' {
        Set-HttpPlan @{ 'github-repo' = (New-HttpOk (Get-Fixture 'github/repo-minimal.json')); 'github-readme' = (New-HttpFailure 'not_found' 404) }
        $r = (Invoke-WithStderr { Get-GitHubSource -Config $script:Config }).Value
        $r.Success | Should -BeTrue
        $r.Data.Description | Should -BeNullOrEmpty
        $r.Data.DefaultBranch | Should -BeNullOrEmpty
        $r.Data.Readme | Should -BeNullOrEmpty
    }

    It 'fails the source when the README request fails with <Category> (DC-7)' -TestCases @(
        @{ Category = 'api_error'; Code = 500 }, @{ Category = 'rate_limited'; Code = 429 }
    ) {
        Set-HttpPlan @{ 'github-readme' = (New-HttpFailure $Category $Code) }
        $r = (Invoke-WithStderr { Get-GitHubSource -Config $script:Config }).Value
        $r.Success | Should -BeFalse
        $r.FailureCategory | Should -BeExactly $Category
        $r.Data | Should -BeNullOrEmpty
    }

    It 'maps a repository failure to its category and writes a fixed-template diagnostic (AC-003)' {
        Set-HttpPlan @{ 'github-repo' = (New-HttpFailure 'authentication_failed' 401) }
        $run = Invoke-WithStderr { Get-GitHubSource -Config $script:Config }
        $run.Value.FailureCategory | Should -BeExactly 'authentication_failed'
        $run.Err.Trim() | Should -BeExactly 'DocSync: github: authentication_failed (HTTP 401)'
        Should -Invoke Invoke-DocSyncHttp -ModuleName DocSync -Times 1 -Exactly
    }

    It 'gives invalid_response for <Label>' -TestCases @(
        @{ Label = 'bad base64'; Body = '{"encoding":"base64","content":"!!!not-base64!!!"}' }
        @{ Label = 'encoding none (README over 1 MB)'; Body = '{"encoding":"none","content":""}' }
        @{ Label = 'missing content'; Body = '{"encoding":"base64"}' }
    ) {
        Set-HttpPlan @{ 'github-readme' = (New-HttpOk (ConvertFrom-JsonText $Body)) }
        $r = (Invoke-WithStderr { Get-GitHubSource -Config $script:Config }).Value
        $r.Success | Should -BeFalse
        $r.FailureCategory | Should -BeExactly 'invalid_response'
    }

    It 'gives invalid_response when the repository body is not a JSON object' {
        Set-HttpPlan @{ 'github-repo' = (New-HttpOk 'just a string') }
        (Invoke-WithStderr { Get-GitHubSource -Config $script:Config }).Value.FailureCategory | Should -BeExactly 'invalid_response'
    }

    It 'reports missing_credential and makes no request when the token is <Label> (AC-D11)' -TestCases @(@{ Label = 'unset'; Value = $null }, @{ Label = 'whitespace'; Value = '  ' }) {
        [Environment]::SetEnvironmentVariable('DOCSYNC_GITHUB_TOKEN', $Value)
        $r = (Invoke-WithStderr { Get-GitHubSource -Config $script:Config }).Value
        $r.Success | Should -BeFalse
        $r.FailureCategory | Should -BeExactly 'missing_credential'
        Should -Invoke Invoke-DocSyncHttp -ModuleName DocSync -Times 0 -Exactly
    }

    It 'never places the token or headers in the result (AC-008)' {
        $r = Get-GitHubSource -Config $script:Config
        $json = $r | ConvertTo-Json -Depth 6 -Compress
        foreach ($pattern in (Get-SentinelPatterns)) { $json.Contains($pattern) | Should -BeFalse }
        $json | Should -Not -Match 'Authorization|Bearer'
    }
}
