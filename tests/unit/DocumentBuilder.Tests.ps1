# Q7 - C7 Document builder (pure; no HTTP mock needed): AC-001, AC-002, AC-005, AC-012, AC-D3, AC-D10, Q-001; DR-6, CR-1 and CR-2 regressions
BeforeAll {
    . (Join-Path $PSScriptRoot '..\TestHelpers.ps1')
    Install-NetworkGuard
    $script:Utf8 = New-Object Text.UTF8Encoding($false)

    function Get-GitHubRecord {
        $repo = Get-Fixture 'github/repo.json'
        $readme = $script:Utf8.GetString([Convert]::FromBase64String((Get-Fixture 'github/readme.json').content))
        return [ordered]@{ Repository = 'example-org/example-repo'; Description = $repo.description; DefaultBranch = $repo.default_branch; Readme = $readme }
    }
    function Get-JiraRecord {
        param([string]$Fixture = 'jira/issue.json', [string]$Field = $null)
        $issue = Get-Fixture $Fixture
        $fieldValue = $null
        if ($Field) { $fieldValue = $issue.fields.$Field }
        return [ordered]@{ Key = $issue.key; Summary = $issue.fields.summary; Status = $issue.fields.status.name; Description = $issue.fields.description; AcceptanceCriteriaField = $fieldValue }
    }
    function Get-ConfluenceRecord {
        $page = Get-Fixture 'confluence/page.json'
        return [ordered]@{ Title = $page.title; Body = (ConvertFrom-JsonText $page.body.atlas_doc_format.value) }
    }
    function New-FullDocument {
        return New-DocSyncDocument -Sections ([ordered]@{
                github     = New-GitHubSectionBody -Data (Get-GitHubRecord)
                jira       = New-JiraSectionBody -Data (Get-JiraRecord)
                confluence = New-ConfluenceSectionBody -Data (Get-ConfluenceRecord)
            })
    }
    function New-PlaceholderDocument {
        return New-DocSyncDocument -Sections ([ordered]@{
                github = (New-UnavailableSectionBody -Source github); jira = (New-UnavailableSectionBody -Source jira); confluence = (New-UnavailableSectionBody -Source confluence)
            })
    }
}

Describe 'Document generation (AC-001, AC-D3, AC-D9)' {
    It 'matches the hand-authored golden document byte for byte (UTF-8, no BOM, LF, one trailing LF)' {
        $expected = [IO.File]::ReadAllBytes((Get-FixturePath 'expected/all-success.md'))
        $actual = $script:Utf8.GetBytes((New-FullDocument))
        [Convert]::ToBase64String($actual) | Should -BeExactly ([Convert]::ToBase64String($expected))
    }

    It 'renders identical output twice and contains no timestamps or summary values (AC-D3, Q-009, Q-011)' {
        $first = New-FullDocument
        Start-Sleep -Milliseconds 1100
        $second = New-FullDocument
        $second | Should -BeExactly $first
        $first | Should -Not -Match '\d{4}-\d{2}-\d{2}|\d{1,2}:\d{2}:\d{2}'
        $first | Should -Not -Match 'successful|unsuccessful|not_attempted|outputUpdated|exitCode|failureCategory'
        $first.Contains("`r") | Should -BeFalse
    }

    It 'emits each marker exactly once in fixed order' {
        Get-MarkerLines (New-FullDocument) | Should -Be @(
            '<!-- docsync:document v1 -->',
            '<!-- docsync:section github:begin -->', '<!-- docsync:section github:end -->',
            '<!-- docsync:section jira:begin -->', '<!-- docsync:section jira:end -->',
            '<!-- docsync:section confluence:begin -->', '<!-- docsync:section confluence:end -->')
    }
}

Describe 'Section bodies (AC-002, A-4, A-8)' {
    It 'renders every missing optional field as the literal Not Available and adds no omission note' {
        $gh = New-GitHubSectionBody -Data ([ordered]@{ Repository = 'o/r'; Description = $null; DefaultBranch = '  '; Readme = $null })
        $gh | Should -BeExactly ("## GitHub Repository`n`n- **Repository:** o/r`n- **Default branch:** Not Available`n`n### Description`n`nNot Available`n`n### README`n`nNot Available")
        $jira = New-JiraSectionBody -Data ([ordered]@{ Key = 'KAN-4'; Summary = 'S'; Status = 'To Do'; Description = $null; AcceptanceCriteriaField = $null })
        $jira | Should -BeExactly ("## Jira Issue`n`n- **Key:** KAN-4`n- **Summary:** S`n- **Status:** To Do`n`n### Description`n`nNot Available`n`n### Acceptance Criteria`n`nNot Available")
        $conf = New-ConfluenceSectionBody -Data ([ordered]@{ Title = 'T'; Body = $null })
        $conf | Should -BeExactly ("## Confluence Page`n`n- **Title:** T`n`n### Content`n`nNot Available")
    }

    It 'renders the Source unavailable placeholder (Q-013, AC-012)' {
        New-UnavailableSectionBody -Source jira | Should -BeExactly "## Jira Issue`n`nSource unavailable"
    }

    It 'turns newlines in single-line values into spaces' {
        $conf = New-ConfluenceSectionBody -Data ([ordered]@{ Title = "Line one`r`nLine two"; Body = $null })
        $conf | Should -Match '(?m)^- \*\*Title:\*\* Line one Line two$'
    }
}

Describe 'Select-JiraAcceptanceCriteria precedence (AC-D10, Q-015)' {
    It 'uses a non-empty string field even when the description has a label (field wins)' {
        $data = Get-JiraRecord -Fixture 'jira/issue-acfield.json' -Field 'customfield_10042'
        (Select-JiraAcceptanceCriteria -Data $data -FieldConfigured $true).Markdown | Should -BeExactly "#### Field criteria`n`n- Field criterion one"
    }

    It 'CR-2 regression: demotes headings in a plain-string field by 3 levels' {
        $data = [ordered]@{ Key = 'K-1'; Summary = 'S'; Status = 'X'; Description = $null; AcceptanceCriteriaField = "# H1`n`ntext`n`n## H2" }
        (Select-JiraAcceptanceCriteria -Data $data -FieldConfigured $true).Markdown | Should -BeExactly "#### H1`n`ntext`n`n##### H2"
        $body = New-JiraSectionBody -Data $data
        @(($body -split "`n") | Where-Object { $_ -match '^#{1,2} ' -and $_ -cne '## Jira Issue' }).Count | Should -Be 0
    }

    It 'uses a non-empty ADF field value' {
        $field = ConvertFrom-JsonText '{"type":"doc","content":[{"type":"paragraph","content":[{"type":"text","text":"adf criterion"}]}]}'
        $data = Get-JiraRecord; $data.AcceptanceCriteriaField = $field
        (Select-JiraAcceptanceCriteria -Data $data -FieldConfigured $true).Markdown | Should -BeExactly 'adf criterion'
    }

    It 'falls back to the description label when the field is <Label>' -TestCases @(
        @{ Label = 'not configured'; Configured = $false; Value = $null }
        @{ Label = 'an empty string'; Configured = $true; Value = '' }
        @{ Label = 'whitespace'; Configured = $true; Value = "  `n " }
        @{ Label = 'an unsupported type'; Configured = $true; Value = 42 }
    ) {
        $data = Get-JiraRecord; $data.AcceptanceCriteriaField = $Value
        (Select-JiraAcceptanceCriteria -Data $data -FieldConfigured $Configured).Markdown | Should -BeExactly "- First criterion`n- Second criterion"
    }

    It 'returns Not Available when neither the field nor a labelled section exists' {
        $data = Get-JiraRecord -Fixture 'jira/issue-minimal.json'
        $result = Select-JiraAcceptanceCriteria -Data $data -FieldConfigured $false
        $result.Markdown | Should -BeExactly 'Not Available'
        $result.Omitted | Should -BeFalse
    }
}

Describe 'Marker protection in generated documents (DR-6, CR-1)' {
    It 'keeps the document valid when source text contains a <Label>' -TestCases @(
        @{ Label = 'mixed-case look-alike'; Inject = '<!-- DOCSYNC:section jira:end -->' }
        @{ Label = 'real marker'; Inject = '<!-- docsync:section jira:begin -->' }
        @{ Label = 'U+FEFF-split marker (CR-1 regression)'; Inject = ('<!-- ' + [char]0xFEFF + 'docsync:section jira:begin -->') }
    ) {
        $para = '{"type":"doc","content":[{"type":"paragraph","content":[{"type":"text","text":' + (ConvertTo-Json -InputObject $Inject) + '}]}]}'
        $gh = New-GitHubSectionBody -Data ([ordered]@{ Repository = 'o/r'; Description = $Inject; DefaultBranch = 'main'; Readme = $Inject })
        $conf = New-ConfluenceSectionBody -Data ([ordered]@{ Title = 'T'; Body = (ConvertFrom-JsonText $para) })
        $doc = New-DocSyncDocument -Sections ([ordered]@{ github = $gh; jira = (New-UnavailableSectionBody -Source jira); confluence = $conf })
        (ConvertFrom-DocSyncDocument -Text $doc).IsValid | Should -BeTrue
        (Get-MarkerLines $doc).Count | Should -Be 7
    }
}

Describe 'ConvertFrom-DocSyncDocument validity rules (Q-001)' {
    BeforeAll { $script:Valid = New-FullDocument }

    It 'accepts a generated document and returns the three section bodies' {
        $parsed = ConvertFrom-DocSyncDocument -Text $script:Valid
        $parsed.IsValid | Should -BeTrue
        @($parsed.Sections.Keys) | Should -Be @('github', 'jira', 'confluence')
        $parsed.Sections['jira'] | Should -BeExactly (New-JiraSectionBody -Data (Get-JiraRecord))
    }

    It 'accepts <Label>' -TestCases @(@{ Label = 'CRLF line endings'; Kind = 'crlf' }, @{ Label = 'a placeholder-only document (A-5)'; Kind = 'placeholder' }, @{ Label = 'extra text outside the sections'; Kind = 'outside' }) {
        switch ($Kind) {
            'crlf' { $text = $script:Valid.Replace("`n", "`r`n") }
            'placeholder' { $text = New-PlaceholderDocument }
            'outside' { $text = $script:Valid + "trailing text outside markers`n" }
        }
        (ConvertFrom-DocSyncDocument -Text $text).IsValid | Should -BeTrue
    }

    It 'accepts bytes with a UTF-8 BOM' {
        $bytes = [byte[]](@(0xEF, 0xBB, 0xBF) + $script:Utf8.GetBytes($script:Valid))
        (ConvertFrom-DocSyncDocument -Bytes $bytes).IsValid | Should -BeTrue
    }

    It 'rejects <Label>' -TestCases @(
        @{ Label = 'a missing header line'; Kind = 'noheader' }
        @{ Label = 'a header in the wrong case'; Kind = 'header-case' }
        @{ Label = 'a missing section'; Kind = 'missing' }
        @{ Label = 'a duplicated section'; Kind = 'duplicate' }
        @{ Label = 'out-of-order sections'; Kind = 'order' }
        @{ Label = 'an unknown docsync marker'; Kind = 'unknown' }
        @{ Label = 'a mixed-case look-alike marker line (DR-6)'; Kind = 'mixed' }
        @{ Label = 'an empty section body'; Kind = 'emptybody' }
        @{ Label = 'an empty text'; Kind = 'empty' }
        @{ Label = 'whitespace only'; Kind = 'ws' }
        @{ Label = 'plain Markdown'; Kind = 'plain' }
    ) {
        $v = $script:Valid
        switch ($Kind) {
            'noheader' { $text = $v.Replace("<!-- docsync:document v1 -->`n", '') }
            'header-case' { $text = $v.Replace('<!-- docsync:document v1 -->', '<!-- DocSync:document v1 -->') }
            'missing' { $text = $v.Replace('<!-- docsync:section jira:end -->', '') }
            'duplicate' { $text = $v + "<!-- docsync:section jira:begin -->`n## X`n<!-- docsync:section jira:end -->`n" }
            'order' { $text = "<!-- docsync:document v1 -->`n<!-- docsync:section jira:begin -->`nj`n<!-- docsync:section jira:end -->`n<!-- docsync:section github:begin -->`ng`n<!-- docsync:section github:end -->`n<!-- docsync:section confluence:begin -->`nc`n<!-- docsync:section confluence:end -->`n" }
            'unknown' { $text = $v + "<!-- docsync:extra -->`n" }
            'mixed' { $text = $v + "<!-- DOCSYNC:section jira:end -->`n" }
            'emptybody' { $text = "<!-- docsync:document v1 -->`n<!-- docsync:section github:begin -->`n   `n<!-- docsync:section github:end -->`n<!-- docsync:section jira:begin -->`nj`n<!-- docsync:section jira:end -->`n<!-- docsync:section confluence:begin -->`nc`n<!-- docsync:section confluence:end -->`n" }
            'empty' { $text = '' }
            'ws' { $text = "  `n`n " }
            'plain' { $text = "# My notes`n`nNot generated by DocSync.`n" }
        }
        (ConvertFrom-DocSyncDocument -Text $text).IsValid | Should -BeFalse
    }

    It 'rejects bytes that are not valid UTF-8 and an empty byte array' {
        $bytes = [byte[]]($script:Utf8.GetBytes($script:Valid) + @(0xFF, 0xFE, 0xC3))
        (ConvertFrom-DocSyncDocument -Bytes $bytes).IsValid | Should -BeFalse
        (ConvertFrom-DocSyncDocument -Bytes ([byte[]]@())).IsValid | Should -BeFalse
    }
}
