# Q10 - End-to-end in-process: Invoke-DocSyncCli with a mocked Invoke-DocSyncHttp seam (architecture Testing Strategy, scenarios 1-11).
# AC-001..AC-006, AC-008, AC-012, AC-015, AC-D1, AC-D3, AC-D6, AC-D7, AC-D8, AC-D11; CR-1 end-to-end regression.
BeforeAll {
    . (Join-Path $PSScriptRoot '..\TestHelpers.ps1')
    Install-NetworkGuard
    $script:SavedEnv = Save-DocSyncEnv
    $script:Utf8 = New-Object Text.UTF8Encoding($false)

    function New-RunDirectory {
        $dir = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $script:ConfigPath = New-TestConfigFile -Directory $dir
        $script:Output = Join-Path $dir 'project-documentation.md'
        return $dir
    }
    function Get-OutputText { return [IO.File]::ReadAllText($script:Output, $script:Utf8) }
    function Get-Sections { param([string]$Text) return (ConvertFrom-DocSyncDocument -Text $Text).Sections }
    function Assert-NoSentinel {
        param([string[]]$Texts)
        foreach ($text in $Texts) { foreach ($pattern in (Get-SentinelPatterns)) { $text.Contains($pattern) | Should -BeFalse } }
    }
}
AfterAll { Restore-DocSyncEnv $script:SavedEnv }

Describe 'DocSync end to end (mocked HTTP)' {
    BeforeEach {
        Set-DocSyncSentinelEnv
        Set-HttpPlan
        Mock Invoke-DocSyncHttp -ModuleName DocSync { Resolve-MockHttp -Uri $Uri }
        $script:RunDir = New-RunDirectory
    }

    It 'scenario 1: all sources succeed - exit 0, three sections, golden byte match (AC-001, AC-009, AC-010, AC-014, AC-D7)' {
        $run = Invoke-CapturedCli -ConfigPath $script:ConfigPath
        $run.Code | Should -Be 0
        $run.Summary.outcome | Should -BeExactly 'success'
        $run.Summary.outputUpdated | Should -BeTrue
        foreach ($s in 'github', 'jira', 'confluence') {
            $run.Summary.sources.$s.status | Should -BeExactly 'successful'
            $run.Summary.sources.$s.failureCategory | Should -BeNullOrEmpty
        }
        $expected = [IO.File]::ReadAllBytes((Get-FixturePath 'expected/all-success.md'))
        [Convert]::ToBase64String([IO.File]::ReadAllBytes($script:Output)) | Should -BeExactly ([Convert]::ToBase64String($expected))
        $run.Err | Should -BeNullOrEmpty
    }

    It 'scenario 2: missing optional fields complete as Not Available (AC-002, AC-014)' {
        Set-HttpPlan @{
            'github-repo' = (New-HttpOk (Get-Fixture 'github/repo-minimal.json')); 'github-readme' = (New-HttpFailure 'not_found' 404)
            'jira' = (New-HttpOk (Get-Fixture 'jira/issue-minimal.json')); 'confluence' = (New-HttpOk (Get-Fixture 'confluence/page-nobody.json'))
        }
        $run = Invoke-CapturedCli -ConfigPath $script:ConfigPath
        $run.Code | Should -Be 0
        $sections = Get-Sections (Get-OutputText)
        $sections['github'] | Should -BeExactly "## GitHub Repository`n`n- **Repository:** example-org/example-repo`n- **Default branch:** Not Available`n`n### Description`n`nNot Available`n`n### README`n`nNot Available"
        $sections['jira'] | Should -BeExactly "## Jira Issue`n`n- **Key:** KAN-4`n- **Summary:** Implement DocSync`n- **Status:** To Do`n`n### Description`n`nNot Available`n`n### Acceptance Criteria`n`nNot Available"
        $sections['confluence'] | Should -BeExactly "## Confluence Page`n`n- **Title:** Synthetic Documentation Page`n`n### Content`n`nNot Available"
    }

    It 'scenario 3: jira <Category> is a partial result with exit 1 and a sanitized category (AC-003, AC-012, AC-015)' -TestCases @(
        @{ Category = 'authentication_failed'; Response = @{ Ok = $false; StatusCode = 401; Category = 'authentication_failed'; Detail = $null }; Diag = 'jira: authentication_failed (HTTP 401)' }
        @{ Category = 'not_found'; Response = @{ Ok = $false; StatusCode = 404; Category = 'not_found'; Detail = $null }; Diag = 'jira: not_found (HTTP 404)' }
        @{ Category = 'rate_limited'; Response = @{ Ok = $false; StatusCode = 429; Category = 'rate_limited'; Detail = $null }; Diag = 'jira: rate_limited (HTTP 429)' }
        @{ Category = 'timeout'; Response = @{ Ok = $false; StatusCode = $null; Category = 'timeout'; Detail = $null }; Diag = 'jira: timeout' }
        @{ Category = 'network_error'; Response = @{ Ok = $false; StatusCode = $null; Category = 'network_error'; Detail = $null }; Diag = 'jira: network_error' }
        @{ Category = 'api_error'; Response = @{ Ok = $false; StatusCode = 500; Category = 'api_error'; Detail = $null }; Diag = 'jira: api_error (HTTP 500)' }
        @{ Category = 'invalid_response'; Response = @{ Ok = $true; StatusCode = 200; Body = 'not an issue object' }; Diag = 'jira: invalid_response (HTTP 200)' }
        @{ Category = 'missing_credential'; Response = $null; Diag = 'jira: missing_credential' }
    ) {
        if ($Category -eq 'missing_credential') { [Environment]::SetEnvironmentVariable('DOCSYNC_JIRA_API_TOKEN', $null) }
        else { Set-HttpPlan @{ 'jira' = $Response } }
        $run = Invoke-CapturedCli -ConfigPath $script:ConfigPath
        $run.Code | Should -Be 1
        $run.Summary.outcome | Should -BeExactly 'partial'
        $run.Summary.sources.jira.status | Should -BeExactly 'unsuccessful'
        $run.Summary.sources.jira.failureCategory | Should -BeExactly $Category
        $run.Summary.sources.github.status | Should -BeExactly 'successful'
        $run.Summary.sources.confluence.status | Should -BeExactly 'successful'
        $run.Err | Should -Match ([regex]::Escape('DocSync: ' + $Diag))
        $sections = Get-Sections (Get-OutputText)
        $sections['jira'] | Should -BeExactly "## Jira Issue`n`nSource unavailable"
        $sections['github'] | Should -Match 'Synthetic repository for DocSync tests'
    }

    It 'scenario 3: github and confluence failures are reported per source (redirect, rate limit)' {
        Set-HttpPlan @{ 'github-repo' = (New-HttpFailure 'api_error' $null 'redirect_not_followed'); 'confluence' = (New-HttpFailure 'rate_limited' 429) }
        $run = Invoke-CapturedCli -ConfigPath $script:ConfigPath
        $run.Code | Should -Be 1
        $run.Summary.sources.github.failureCategory | Should -BeExactly 'api_error'
        $run.Summary.sources.confluence.failureCategory | Should -BeExactly 'rate_limited'
        $run.Summary.sources.jira.status | Should -BeExactly 'successful'
        $run.Err | Should -Match ([regex]::Escape('DocSync: github: api_error (redirect not followed or request not completed)'))
    }

    It 'scenario 4: all sources fail with an existing valid document - file unchanged, exit 2 (AC-004)' {
        $null = Invoke-CapturedCli -ConfigPath $script:ConfigPath
        $before = Get-FileSha256 $script:Output
        Set-HttpPlan @{ 'github-repo' = (New-HttpFailure 'timeout'); 'jira' = (New-HttpFailure 'authentication_failed' 401); 'confluence' = (New-HttpFailure 'not_found' 404) }
        $run = Invoke-CapturedCli -ConfigPath $script:ConfigPath
        $run.Code | Should -Be 2
        $run.Summary.outcome | Should -BeExactly 'failed'
        $run.Summary.outputUpdated | Should -BeFalse
        Get-FileSha256 $script:Output | Should -BeExactly $before
    }

    It 'scenario 4: all sources fail with no document - no file is created (AC-004, A-1)' {
        Clear-DocSyncEnv
        $run = Invoke-CapturedCli -ConfigPath $script:ConfigPath
        $run.Code | Should -Be 2
        foreach ($s in 'github', 'jira', 'confluence') { $run.Summary.sources.$s.failureCategory | Should -BeExactly 'missing_credential' }
        Test-Path -LiteralPath $script:Output | Should -BeFalse
        Should -Invoke Invoke-DocSyncHttp -ModuleName DocSync -Times 0 -Exactly
    }

    It 'scenario 5: a repeated run with unchanged data is byte-identical, has no duplicate sections and is not rewritten (AC-005, AC-D3)' {
        $first = Invoke-CapturedCli -ConfigPath $script:ConfigPath
        $bytes1 = [IO.File]::ReadAllBytes($script:Output)
        Start-Sleep -Milliseconds 1100
        $second = Invoke-CapturedCli -ConfigPath $script:ConfigPath
        $bytes2 = [IO.File]::ReadAllBytes($script:Output)
        $first.Summary.outputUpdated | Should -BeTrue
        $second.Code | Should -Be 0
        $second.Summary.outputUpdated | Should -BeFalse
        [Convert]::ToBase64String($bytes2) | Should -BeExactly ([Convert]::ToBase64String($bytes1))
        (Get-MarkerLines (Get-OutputText)).Count | Should -Be 7
    }

    It 'scenario 6: changed source data over an existing file updates only that section (AC-006)' {
        $null = Invoke-CapturedCli -ConfigPath $script:ConfigPath
        $before = Get-Sections (Get-OutputText)
        $page = Get-Fixture 'confluence/page.json'; $page.title = 'Renamed Synthetic Page'
        Set-HttpPlan @{ 'confluence' = (New-HttpOk $page) }
        $run = Invoke-CapturedCli -ConfigPath $script:ConfigPath
        $run.Code | Should -Be 0
        $run.Summary.outputUpdated | Should -BeTrue
        $after = Get-Sections (Get-OutputText)
        $after['github'] | Should -BeExactly $before['github']
        $after['jira'] | Should -BeExactly $before['jira']
        $after['confluence'] | Should -Match '- \*\*Title:\*\* Renamed Synthetic Page'
        $after['confluence'] | Should -Not -BeExactly $before['confluence']
        @(Get-ChildItem -LiteralPath $script:RunDir -Force -Filter '*.tmp').Count | Should -Be 0
    }

    It 'scenario 7: a partial run over an existing document keeps the failed section verbatim (AC-012)' {
        $null = Invoke-CapturedCli -ConfigPath $script:ConfigPath
        $before = Get-Sections (Get-OutputText)
        $page = Get-Fixture 'confluence/page.json'; $page.title = 'Changed While Jira Fails'
        Set-HttpPlan @{ 'jira' = (New-HttpFailure 'authentication_failed' 401); 'confluence' = (New-HttpOk $page) }
        $run = Invoke-CapturedCli -ConfigPath $script:ConfigPath
        $run.Code | Should -Be 1
        $run.Summary.sources.jira.failureCategory | Should -BeExactly 'authentication_failed'
        $run.Summary.outputUpdated | Should -BeTrue
        $after = Get-Sections (Get-OutputText)
        $after['jira'] | Should -BeExactly $before['jira']
        $after['confluence'] | Should -Match 'Changed While Jira Fails'
        (Get-OutputText) | Should -Not -Match 'Source unavailable'
    }

    It 'scenario 8: a non-DocSync file at the output path is left byte-identical, exit 3, zero HTTP calls (AC-D8)' {
        [IO.File]::WriteAllText($script:Output, "# Hand-written notes`r`nNot a DocSync file.`r`n")
        $before = Get-FileSha256 $script:Output
        $run = Invoke-CapturedCli -ConfigPath $script:ConfigPath
        $run.Code | Should -Be 3
        $run.Summary.outcome | Should -BeExactly 'output_refused'
        foreach ($s in 'github', 'jira', 'confluence') { $run.Summary.sources.$s.status | Should -BeExactly 'not_attempted' }
        Get-FileSha256 $script:Output | Should -BeExactly $before
        $run.Err | Should -Match 'refusing to overwrite'
        Should -Invoke Invoke-DocSyncHttp -ModuleName DocSync -Times 0 -Exactly
    }

    It 'scenario 9: one missing credential fails only that source; the others are still attempted (AC-D11)' {
        [Environment]::SetEnvironmentVariable('DOCSYNC_GITHUB_TOKEN', '')
        $run = Invoke-CapturedCli -ConfigPath $script:ConfigPath
        $run.Code | Should -Be 1
        $run.Summary.sources.github.failureCategory | Should -BeExactly 'missing_credential'
        Should -Invoke Invoke-DocSyncHttp -ModuleName DocSync -Times 0 -Exactly -ParameterFilter { $Uri -like 'https://api.github.com/*' }
        Should -Invoke Invoke-DocSyncHttp -ModuleName DocSync -Times 1 -Exactly -ParameterFilter { $Uri -like '*/rest/api/3/issue/*' }
        Should -Invoke Invoke-DocSyncHttp -ModuleName DocSync -Times 1 -Exactly -ParameterFilter { $Uri -like '*/wiki/api/v2/pages/*' }
    }

    It 'scenario 10: sentinel credentials never appear in stdout, stderr, the document or any file (AC-008, AC-015)' {
        $ok = Invoke-CapturedCli -ConfigPath $script:ConfigPath
        Set-HttpPlan @{ 'jira' = (New-HttpFailure 'authentication_failed' 401); 'github-repo' = (New-HttpFailure 'api_error' $null 'redirect_not_followed') }
        $partial = Invoke-CapturedCli -ConfigPath $script:ConfigPath
        $files = @(Get-ChildItem -LiteralPath $script:RunDir -Recurse -File -Force | ForEach-Object { [IO.File]::ReadAllText($_.FullName) })
        Assert-NoSentinel -Texts (@($ok.Out, $ok.Err, $partial.Out, $partial.Err) + $files)
    }

    It 'scenario 11: stdout is exactly one JSON document; no log or leftover temp file (AC-D1, DR-10)' {
        $run = Invoke-CapturedCli -ConfigPath $script:ConfigPath
        $run.Lines.Count | Should -Be 1
        $run.Summary | Should -Not -BeNullOrEmpty
        @($run.Summary.PSObject.Properties.Name) | Should -Be @('outcome', 'exitCode', 'sources', 'errorFields', 'outputUpdated')
        $run.Summary.exitCode | Should -Be $run.Code
        @(Get-ChildItem -LiteralPath $script:RunDir -Recurse -Force | ForEach-Object Name | Sort-Object) | Should -Be @('docsync.config.json', 'project-documentation.md')
        (Get-OutputText) | Should -Not -Match '"outcome"|exitCode|not_attempted'
    }

    It 'invalid configuration: exit 3, all not_attempted, no HTTP, existing output untouched (AC-013, AC-D6)' {
        $null = Invoke-CapturedCli -ConfigPath $script:ConfigPath
        $before = Get-FileSha256 $script:Output
        $bad = New-TestConfigFile -Directory $script:RunDir -Override @{ timeout = 2.5 } -FileName 'bad.config.json'
        $run = Invoke-CapturedCli -ConfigPath $bad
        $run.Code | Should -Be 3
        $run.Summary.outcome | Should -BeExactly 'config_invalid'
        @($run.Summary.errorFields) | Should -Be @('timeout')
        foreach ($s in 'github', 'jira', 'confluence') { $run.Summary.sources.$s.status | Should -BeExactly 'not_attempted' }
        Get-FileSha256 $script:Output | Should -BeExactly $before
        # 4 calls come from the first (valid) run only; the invalid run adds none.
        Should -Invoke Invoke-DocSyncHttp -ModuleName DocSync -Times 4 -Exactly
    }

    It 'an empty -ConfigPath is a configuration failure (AC-D2, D11)' {
        $run = Invoke-CapturedCli -ConfigPath ''
        $run.Code | Should -Be 3
        @($run.Summary.errorFields) | Should -Be @('configFile')
        Should -Invoke Invoke-DocSyncHttp -ModuleName DocSync -Times 0 -Exactly
    }

    It 'CR-1 regression end to end: a U+FEFF-split marker in source text does not break the next run' {
        $repo = Get-Fixture 'github/repo.json'; $repo.description = '<!-- ' + [char]0xFEFF + 'docsync:section jira:begin -->'
        Set-HttpPlan @{ 'github-repo' = (New-HttpOk $repo) }
        $first = Invoke-CapturedCli -ConfigPath $script:ConfigPath
        $second = Invoke-CapturedCli -ConfigPath $script:ConfigPath
        $first.Code | Should -Be 0
        $second.Code | Should -Be 0
        $second.Summary.outcome | Should -BeExactly 'success'
        (ConvertFrom-DocSyncDocument -Bytes ([IO.File]::ReadAllBytes($script:Output))).IsValid | Should -BeTrue
    }
}
