# Q3 - C1 Config: AC-013, AC-D4, AC-D6, AC-D11 (credential lookup)
BeforeAll {
    . (Join-Path $PSScriptRoot '..\TestHelpers.ps1')
    Install-NetworkGuard
    $script:SavedEnv = Save-DocSyncEnv
}
AfterAll { Restore-DocSyncEnv $script:SavedEnv }

Describe 'Read-DocSyncConfig' {
    It 'accepts a valid configuration and defaults the timeout to 30 (AC-013, AC-D6)' {
        $path = New-TestConfigFile -Directory (Join-Path $TestDrive 'valid')
        $result = Read-DocSyncConfig -Path $path
        $result.IsValid | Should -BeTrue
        @($result.ErrorFields).Count | Should -Be 0
        $result.Config.TimeoutSec | Should -Be 30
        $result.Config.TimeoutSec | Should -BeOfType [int]
        $result.Config.JiraAcceptanceCriteriaField | Should -BeNullOrEmpty
    }

    It 'resolves a relative outputPath against the config file directory and trims a trailing slash from base URLs' {
        $dir = Join-Path $TestDrive 'resolve'
        $path = New-TestConfigFile -Directory $dir -Override @{ jiraBaseUrl = 'https://example.invalid/'; confluenceBaseUrl = 'https://api.example.invalid/ex/confluence/abc/' }
        $result = Read-DocSyncConfig -Path $path
        $result.IsValid | Should -BeTrue
        $result.Config.OutputPath | Should -Be (Join-Path $dir 'project-documentation.md')
        $result.Config.JiraBaseUrl | Should -BeExactly 'https://example.invalid'
        $result.Config.ConfluenceBaseUrl | Should -BeExactly 'https://api.example.invalid/ex/confluence/abc'
    }

    It 'reports a missing mandatory key <Key> by name (AC-013)' -TestCases @(
        @{ Key = 'githubOwner' }, @{ Key = 'githubRepository' }, @{ Key = 'jiraBaseUrl' }, @{ Key = 'jiraIssueKey' },
        @{ Key = 'confluenceBaseUrl' }, @{ Key = 'confluencePageId' }, @{ Key = 'outputPath' }
    ) {
        $path = New-TestConfigFile -Directory (Join-Path $TestDrive ('missing-' + $Key)) -Remove @($Key)
        $result = Read-DocSyncConfig -Path $path
        $result.IsValid | Should -BeFalse
        @($result.ErrorFields) | Should -Be @($Key)
    }

    It 'rejects <Key> = <Label> (AC-013)' -TestCases @(
        @{ Key = 'githubOwner'; Value = '-bad-owner'; Label = 'leading hyphen' }
        @{ Key = 'githubRepository'; Value = '..'; Label = 'dot-dot' }
        @{ Key = 'githubRepository'; Value = 'a/b'; Label = 'slash' }
        @{ Key = 'jiraBaseUrl'; Value = 'http://example.invalid'; Label = 'http scheme' }
        @{ Key = 'jiraBaseUrl'; Value = 'https://someone@example.invalid'; Label = 'user-info' }
        @{ Key = 'confluenceBaseUrl'; Value = 'https://example.invalid/?q=1'; Label = 'query' }
        @{ Key = 'confluenceBaseUrl'; Value = 'https://example.invalid/#frag'; Label = 'fragment' }
        @{ Key = 'confluenceBaseUrl'; Value = 'not a url'; Label = 'not a URL' }
        @{ Key = 'jiraIssueKey'; Value = 'kan-4'; Label = 'lower-case key' }
        @{ Key = 'jiraIssueKey'; Value = "KAN-4`n"; Label = 'trailing newline' }
        @{ Key = 'confluencePageId'; Value = 123456; Label = 'a JSON number' }
        @{ Key = 'confluencePageId'; Value = '0123'; Label = 'leading zero' }
        @{ Key = 'jiraAcceptanceCriteriaField'; Value = ''; Label = 'empty string' }
        @{ Key = 'jiraAcceptanceCriteriaField'; Value = 'bad field'; Label = 'space' }
        @{ Key = 'outputPath'; Value = ''; Label = 'empty string' }
        @{ Key = 'outputPath'; Value = 'no-such-dir\out.md'; Label = 'missing parent directory' }
    ) {
        $path = New-TestConfigFile -Directory (Join-Path $TestDrive ('bad-' + [guid]::NewGuid().ToString('N'))) -Override @{ $Key = $Value }
        $result = Read-DocSyncConfig -Path $path
        $result.IsValid | Should -BeFalse
        @($result.ErrorFields) | Should -Contain $Key
    }

    It 'rejects an outputPath that is an existing directory' {
        $dir = Join-Path $TestDrive 'dirout'
        New-Item -ItemType Directory -Path (Join-Path $dir 'existing') -Force | Out-Null
        $path = New-TestConfigFile -Directory $dir -Override @{ outputPath = 'existing' }
        @((Read-DocSyncConfig -Path $path).ErrorFields) | Should -Contain 'outputPath'
    }

    It 'accepts timeout <Value> (AC-D6 boundary)' -TestCases @(@{ Value = 1 }, @{ Value = 300 }, @{ Value = 45 }) {
        $path = New-TestConfigFile -Directory (Join-Path $TestDrive ('t-ok-' + $Value)) -Override @{ timeout = $Value }
        $result = Read-DocSyncConfig -Path $path
        $result.IsValid | Should -BeTrue
        $result.Config.TimeoutSec | Should -Be $Value
    }

    It 'rejects timeout <Label> (AC-D6, DC-4)' -TestCases @(
        @{ Json = '0'; Label = '0' }, @{ Json = '301'; Label = '301' }, @{ Json = '2.5'; Label = '2.5' },
        @{ Json = '"30"'; Label = 'string "30"' }, @{ Json = 'true'; Label = 'true' }, @{ Json = 'null'; Label = 'null' },
        @{ Json = '-5'; Label = '-5' }
    ) {
        $dir = Join-Path $TestDrive ('t-bad-' + [guid]::NewGuid().ToString('N'))
        $path = New-TestConfigFile -Directory $dir
        $text = [IO.File]::ReadAllText($path).TrimEnd().TrimEnd('}') + ', "timeout": ' + $Json + '}'
        [IO.File]::WriteAllText($path, $text)
        $result = Read-DocSyncConfig -Path $path
        $result.IsValid | Should -BeFalse
        @($result.ErrorFields) | Should -Be @('timeout')
    }

    It 'reports configFile for <Label>' -TestCases @(
        @{ Label = 'a missing file'; Content = $null }
        @{ Label = 'non-JSON text'; Content = 'this is not json' }
        @{ Label = 'a JSON array'; Content = '[1,2]' }
    ) {
        $path = Join-Path $TestDrive ('cf-' + [guid]::NewGuid().ToString('N') + '.json')
        if ($null -ne $Content) { [IO.File]::WriteAllText($path, $Content) }
        $result = Read-DocSyncConfig -Path $path
        $result.IsValid | Should -BeFalse
        @($result.ErrorFields) | Should -Be @('configFile')
    }

    It 'ignores an unknown key and names only the key on stderr' {
        $path = New-TestConfigFile -Directory (Join-Path $TestDrive 'unknown') -Override @{ extraSetting = 'value-that-must-not-print' }
        $run = Invoke-WithStderr { Read-DocSyncConfig -Path $path }
        $run.Value.IsValid | Should -BeTrue
        $run.Err | Should -Match "unknown key 'extraSetting'"
        $run.Err | Should -Not -Match 'value-that-must-not-print'
    }
}

Describe 'Example configuration (AC-D4)' {
    BeforeAll { $script:ExamplePath = Join-Path $script:RepoRoot 'docsync.config.example.json' }

    It 'is valid JSON, contains every mandatory key and passes validation' {
        $json = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($script:ExamplePath))
        $names = @($json.PSObject.Properties.Name)
        foreach ($key in @('githubOwner', 'githubRepository', 'jiraBaseUrl', 'jiraIssueKey', 'confluenceBaseUrl', 'confluencePageId', 'outputPath')) {
            $names | Should -Contain $key
        }
        $json.outputPath | Should -BeExactly 'project-documentation.md'
        (Read-DocSyncConfig -Path $script:ExamplePath).IsValid | Should -BeTrue
    }

    It 'contains no credential-like keys or values' {
        $json = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($script:ExamplePath))
        foreach ($property in $json.PSObject.Properties) {
            $property.Name | Should -Not -Match '(?i)token|password|secret|apikey|api_key|credential|auth'
            [string]$property.Value | Should -Not -Match '(?i)(ghp_|github_pat_|ATATT|bearer|basic\s)'
            [string]$property.Value | Should -Not -Match '^[A-Za-z0-9+/=_-]{24,}$'
        }
    }
}

Describe 'Get-DocSyncCredential (AC-D11)' {
    It 'returns $null for an unset, empty or whitespace variable' {
        foreach ($value in @($null, '', '   ')) {
            [Environment]::SetEnvironmentVariable('DOCSYNC_GITHUB_TOKEN', $value)
            Get-DocSyncCredential -Name 'DOCSYNC_GITHUB_TOKEN' | Should -BeNullOrEmpty
        }
    }

    It 'returns the variable value when set' {
        Set-DocSyncSentinelEnv
        Get-DocSyncCredential -Name 'DOCSYNC_GITHUB_TOKEN' | Should -BeExactly $script:Sentinel['DOCSYNC_GITHUB_TOKEN']
    }
}
