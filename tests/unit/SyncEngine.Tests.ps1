# Q8 - C8 Sync engine and safe writer: AC-004, AC-005, AC-006, AC-012, AC-D7, AC-D8, A-1; DR-1, DR-7
BeforeAll {
    . (Join-Path $PSScriptRoot '..\TestHelpers.ps1')
    Install-NetworkGuard
    $script:Utf8 = New-Object Text.UTF8Encoding($false)
    function New-ValidDocumentText {
        param([string]$Tag = 'one')
        return New-DocSyncDocument -Sections ([ordered]@{
                github     = "## GitHub Repository`n`ngithub $Tag"
                jira       = "## Jira Issue`n`njira $Tag"
                confluence = "## Confluence Page`n`nconfluence $Tag"
            })
    }
    function Get-TmpFiles { param([string]$Directory) return @(Get-ChildItem -LiteralPath $Directory -Force -Filter '*.tmp') }
    function New-SourceOk {
        param([string]$Source)
        switch ($Source) {
            'github' { $data = [ordered]@{ Repository = 'o/r'; Description = 'd'; DefaultBranch = 'main'; Readme = $null } }
            'jira' { $data = [ordered]@{ Key = 'KAN-4'; Summary = 's'; Status = 'To Do'; Description = $null; AcceptanceCriteriaField = $null } }
            'confluence' { $data = [ordered]@{ Title = 't'; Body = $null } }
        }
        return @{ Source = $Source; Success = $true; FailureCategory = $null; Data = $data }
    }
    function New-SourceFail { param([string]$Source, [string]$Category) return @{ Source = $Source; Success = $false; FailureCategory = $Category; Data = $null } }
}

Describe 'Merge-DocSyncSections (data-flow step 5, AC-012)' {
    It 'renders successes, keeps failed sections verbatim from a valid existing document, otherwise uses the placeholder' {
        $existing = @{ State = 'valid'; Sections = [ordered]@{ github = 'OLD-GH'; jira = "## Jira Issue`n`nOLD JIRA BODY"; confluence = 'OLD-CF' } }
        $results = [ordered]@{ github = (New-SourceOk 'github'); jira = (New-SourceFail 'jira' 'timeout'); confluence = (New-SourceOk 'confluence') }
        $bodies = Merge-DocSyncSections -Results $results -Existing $existing
        $bodies['github'] | Should -BeExactly (New-GitHubSectionBody -Data (New-SourceOk 'github').Data)
        $bodies['jira'] | Should -BeExactly "## Jira Issue`n`nOLD JIRA BODY"
        $bodies['confluence'] | Should -BeExactly (New-ConfluenceSectionBody -Data (New-SourceOk 'confluence').Data)

        $none = Merge-DocSyncSections -Results $results -Existing @{ State = 'absent'; Sections = $null }
        $none['jira'] | Should -BeExactly "## Jira Issue`n`nSource unavailable"
    }
}

Describe 'Read-ExistingOutput (AC-D8, DC-6)' {
    It 'classifies absent, valid, non-DocSync and empty files' {
        $dir = Join-Path $TestDrive 'reo'; New-Item -ItemType Directory -Path $dir | Out-Null
        (Read-ExistingOutput -Path (Join-Path $dir 'none.md')).State | Should -BeExactly 'absent'
        $valid = Join-Path $dir 'valid.md'; [IO.File]::WriteAllText($valid, (New-ValidDocumentText), $script:Utf8)
        $r = Read-ExistingOutput -Path $valid
        $r.State | Should -BeExactly 'valid'
        $r.Sections['jira'] | Should -BeExactly "## Jira Issue`n`njira one"
        $other = Join-Path $dir 'other.md'; [IO.File]::WriteAllText($other, "# Someone else's file`n")
        (Read-ExistingOutput -Path $other).State | Should -BeExactly 'invalid'
        $empty = Join-Path $dir 'empty.md'; [IO.File]::WriteAllBytes($empty, [byte[]]@())
        (Read-ExistingOutput -Path $empty).State | Should -BeExactly 'invalid'
    }
}

Describe 'Write-DocSyncFileSafely (DR-1, DR-7, DC-5)' {
    BeforeEach {
        $script:Dir = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $script:Dir | Out-Null
        $script:Target = Join-Path $script:Dir 'project-documentation.md'
        $script:OldBytes = $script:Utf8.GetBytes((New-ValidDocumentText 'old'))
        $script:NewBytes = $script:Utf8.GetBytes((New-ValidDocumentText 'new'))
    }

    It 'creates an absent target (Move) and leaves no temp file' {
        $r = Write-DocSyncFileSafely -Path $script:Target -Bytes $script:NewBytes -ExpectedBytes $null
        $r.Written | Should -BeTrue
        [Convert]::ToBase64String([IO.File]::ReadAllBytes($script:Target)) | Should -BeExactly ([Convert]::ToBase64String($script:NewBytes))
        (Get-TmpFiles $script:Dir).Count | Should -Be 0
    }

    It 'DR-1: replaces an existing target with a real, unmocked [IO.File]::Replace and leaves no temp file' {
        [IO.File]::WriteAllBytes($script:Target, $script:OldBytes)
        $r = Write-DocSyncFileSafely -Path $script:Target -Bytes $script:NewBytes -ExpectedBytes $script:OldBytes
        $r.Written | Should -BeTrue
        $r.Reason | Should -BeNullOrEmpty
        [Convert]::ToBase64String([IO.File]::ReadAllBytes($script:Target)) | Should -BeExactly ([Convert]::ToBase64String($script:NewBytes))
        (Get-TmpFiles $script:Dir).Count | Should -Be 0
    }

    It 'DR-7: does not write when the target changed after the pre-check' {
        [IO.File]::WriteAllText($script:Target, 'edited by someone else')
        $run = Invoke-WithStderr { Write-DocSyncFileSafely -Path $script:Target -Bytes $script:NewBytes -ExpectedBytes $script:OldBytes }
        $run.Value.Written | Should -BeFalse
        $run.Value.Reason | Should -BeExactly 'target_changed'
        [IO.File]::ReadAllText($script:Target) | Should -BeExactly 'edited by someone else'
        $run.Err | Should -Match 'target changed since pre-check; not written'
    }

    It 'DR-7: does not write when a file appeared after an absent pre-check' {
        [IO.File]::WriteAllText($script:Target, 'appeared')
        $r = (Invoke-WithStderr { Write-DocSyncFileSafely -Path $script:Target -Bytes $script:NewBytes -ExpectedBytes $null }).Value
        $r.Reason | Should -BeExactly 'target_changed'
        [IO.File]::ReadAllText($script:Target) | Should -BeExactly 'appeared'
    }

    It 'reports write_error for a read-only target, keeps the original and removes the temp file' {
        [IO.File]::WriteAllBytes($script:Target, $script:OldBytes)
        (Get-Item -LiteralPath $script:Target).IsReadOnly = $true
        try {
            $run = Invoke-WithStderr { Write-DocSyncFileSafely -Path $script:Target -Bytes $script:NewBytes -ExpectedBytes $script:OldBytes }
            $run.Value.Written | Should -BeFalse
            $run.Value.Reason | Should -BeExactly 'write_error'
            [Convert]::ToBase64String([IO.File]::ReadAllBytes($script:Target)) | Should -BeExactly ([Convert]::ToBase64String($script:OldBytes))
            (Get-TmpFiles $script:Dir).Count | Should -Be 0
            $run.Err | Should -Match 'write failed \(System\.[A-Za-z.]+\); existing file left unchanged'
        }
        finally { (Get-Item -LiteralPath $script:Target).IsReadOnly = $false }
    }
}

Describe 'Invoke-DocSync run order (AC-004, AC-D7, AC-D8, A-1)' {
    BeforeEach {
        $script:Dir = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $script:ConfigPath = New-TestConfigFile -Directory $script:Dir
        $script:Output = Join-Path $script:Dir 'project-documentation.md'
        Mock Get-GitHubSource -ModuleName DocSync { New-SourceOk 'github' }
        Mock Get-JiraSource -ModuleName DocSync { New-SourceOk 'jira' }
        Mock Get-ConfluenceSource -ModuleName DocSync { New-SourceOk 'confluence' }
    }

    It 'all sources failed: outcome failed, no file is created (AC-004, A-1)' {
        Mock Get-GitHubSource -ModuleName DocSync { New-SourceFail 'github' 'timeout' }
        Mock Get-JiraSource -ModuleName DocSync { New-SourceFail 'jira' 'not_found' }
        Mock Get-ConfluenceSource -ModuleName DocSync { New-SourceFail 'confluence' 'api_error' }
        $r = Invoke-DocSync -ConfigPath $script:ConfigPath
        $r.Outcome | Should -BeExactly 'failed'
        $r.OutputUpdated | Should -BeFalse
        Test-Path -LiteralPath $script:Output | Should -BeFalse
    }

    It 'refuses a non-DocSync output file before any source is called (AC-D8, DC-1)' {
        [IO.File]::WriteAllText($script:Output, "my own notes`n")
        $before = Get-FileSha256 $script:Output
        $r = (Invoke-WithStderr { Invoke-DocSync -ConfigPath $script:ConfigPath }).Value
        $r.Outcome | Should -BeExactly 'output_refused'
        foreach ($s in 'github', 'jira', 'confluence') { $r.Sources[$s].Status | Should -BeExactly 'not_attempted' }
        Get-FileSha256 $script:Output | Should -BeExactly $before
        Should -Invoke Get-GitHubSource -ModuleName DocSync -Times 0 -Exactly
        Should -Invoke Get-JiraSource -ModuleName DocSync -Times 0 -Exactly
        Should -Invoke Get-ConfluenceSource -ModuleName DocSync -Times 0 -Exactly
    }

    It 'does not rewrite identical bytes (AC-005)' {
        $first = Invoke-DocSync -ConfigPath $script:ConfigPath
        $first.OutputUpdated | Should -BeTrue
        $stamp = (Get-Item -LiteralPath $script:Output).LastWriteTimeUtc
        $second = Invoke-DocSync -ConfigPath $script:ConfigPath
        $second.Outcome | Should -BeExactly 'success'
        $second.OutputUpdated | Should -BeFalse
        (Get-Item -LiteralPath $script:Output).LastWriteTimeUtc | Should -Be $stamp
    }

    It 'isolates an unexpected exception in one source and continues with the others' {
        Mock Get-JiraSource -ModuleName DocSync { throw 'synthetic failure' }
        $run = Invoke-WithStderr { Invoke-DocSync -ConfigPath $script:ConfigPath }
        $run.Value.Outcome | Should -BeExactly 'partial'
        $run.Value.Sources['jira'].FailureCategory | Should -BeExactly 'unexpected_error'
        $run.Value.Sources['confluence'].Status | Should -BeExactly 'successful'
        $run.Err | Should -Match 'jira: unexpected_error \(System\.Management\.Automation\.RuntimeException\)'
        $run.Err | Should -Not -Match 'synthetic failure'
    }

    It 'reports output_write_failed when a valid existing target is read-only (DC-5)' {
        $null = Invoke-DocSync -ConfigPath $script:ConfigPath
        Mock Get-ConfluenceSource -ModuleName DocSync { $d = New-SourceOk 'confluence'; $d.Data.Title = 'changed'; $d }
        $before = Get-FileSha256 $script:Output
        (Get-Item -LiteralPath $script:Output).IsReadOnly = $true
        try {
            $r = (Invoke-WithStderr { Invoke-DocSync -ConfigPath $script:ConfigPath }).Value
            $r.Outcome | Should -BeExactly 'output_write_failed'
            Get-DocSyncExitCode -Outcome $r.Outcome | Should -Be 2
            Get-FileSha256 $script:Output | Should -BeExactly $before
        }
        finally { (Get-Item -LiteralPath $script:Output).IsReadOnly = $false }
    }
}
