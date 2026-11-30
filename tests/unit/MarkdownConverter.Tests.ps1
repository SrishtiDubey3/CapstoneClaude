# Q6 - C6 Markdown converter (pure; no HTTP mock needed): AC-D9, AC-D10, AC-D3; DR-6, DR-9, CR-1 regression
BeforeAll {
    . (Join-Path $PSScriptRoot '..\TestHelpers.ps1')
    Install-NetworkGuard
    function New-Doc { param([string]$Blocks) return (ConvertFrom-JsonText ('{"type":"doc","version":1,"content":' + $Blocks + '}')) }
    function Convert-Blocks { param([string]$Blocks, [int]$Offset = 0) return (ConvertFrom-Adf -Document (New-Doc $Blocks) -HeadingOffset $Offset) }
    $script:LF = "`n"
}

Describe 'ConvertFrom-Adf mapping table (AC-D9)' {
    It 'renders <Label>' -TestCases @(
        @{ Label = 'paragraphs separated by one blank line'; Blocks = '[{"type":"paragraph","content":[{"type":"text","text":"a"}]},{"type":"paragraph","content":[{"type":"text","text":"b"}]}]'; Offset = 0; Expected = "a`n`nb" }
        @{ Label = 'a heading with no offset'; Blocks = '[{"type":"heading","attrs":{"level":2},"content":[{"type":"text","text":"T"}]}]'; Offset = 0; Expected = '## T' }
        @{ Label = 'a heading demoted by 3'; Blocks = '[{"type":"heading","attrs":{"level":1},"content":[{"type":"text","text":"T"}]}]'; Offset = 3; Expected = '#### T' }
        @{ Label = 'a heading capped at 6'; Blocks = '[{"type":"heading","attrs":{"level":5},"content":[{"type":"text","text":"T"}]}]'; Offset = 3; Expected = '###### T' }
        @{ Label = 'a bullet list'; Blocks = '[{"type":"bulletList","content":[{"type":"listItem","content":[{"type":"paragraph","content":[{"type":"text","text":"a"}]}]},{"type":"listItem","content":[{"type":"paragraph","content":[{"type":"text","text":"b"}]}]}]}]'; Offset = 0; Expected = "- a`n- b" }
        @{ Label = 'an ordered list starting at attrs.order'; Blocks = '[{"type":"orderedList","attrs":{"order":3},"content":[{"type":"listItem","content":[{"type":"paragraph","content":[{"type":"text","text":"a"}]}]},{"type":"listItem","content":[{"type":"paragraph","content":[{"type":"text","text":"b"}]}]}]}]'; Offset = 0; Expected = "3. a`n4. b" }
        @{ Label = 'a nested list indented to the marker width'; Blocks = '[{"type":"bulletList","content":[{"type":"listItem","content":[{"type":"paragraph","content":[{"type":"text","text":"a"}]},{"type":"bulletList","content":[{"type":"listItem","content":[{"type":"paragraph","content":[{"type":"text","text":"b"}]}]}]}]}]}]'; Offset = 0; Expected = "- a`n  - b" }
        @{ Label = 'a fenced code block with language'; Blocks = '[{"type":"codeBlock","attrs":{"language":"ps"},"content":[{"type":"text","text":"x = 1"}]}]'; Offset = 0; Expected = "``````ps`nx = 1`n``````" }
        @{ Label = 'a lengthened fence when the code contains a fence'; Blocks = '[{"type":"codeBlock","content":[{"type":"text","text":"```\ninner"}]}]'; Offset = 0; Expected = (('`' * 4) + "`n" + ('`' * 3) + "`ninner`n" + ('`' * 4)) }
        @{ Label = 'strong, em, code and strike marks'; Blocks = '[{"type":"paragraph","content":[{"type":"text","text":"s","marks":[{"type":"strong"}]},{"type":"text","text":" "},{"type":"text","text":"e","marks":[{"type":"em"}]},{"type":"text","text":" "},{"type":"text","text":"c","marks":[{"type":"code"}]},{"type":"text","text":" "},{"type":"text","text":"x","marks":[{"type":"strike"}]}]}]'; Offset = 0; Expected = '**s** *e* `c` ~~x~~' }
        @{ Label = 'a link with space and parenthesis encoded'; Blocks = '[{"type":"paragraph","content":[{"type":"text","text":"t","marks":[{"type":"link","attrs":{"href":"https://example.com/a b)"}}]}]}]'; Offset = 0; Expected = '[t](https://example.com/a%20b%29)' }
        @{ Label = 'a hard break'; Blocks = '[{"type":"paragraph","content":[{"type":"text","text":"a"},{"type":"hardBreak"},{"type":"text","text":"b"}]}]'; Offset = 0; Expected = "a\`nb" }
        @{ Label = 'a rule'; Blocks = '[{"type":"rule"}]'; Offset = 0; Expected = '---' }
        @{ Label = 'an inline card'; Blocks = '[{"type":"paragraph","content":[{"type":"inlineCard","attrs":{"url":"https://example.com/i"}}]}]'; Offset = 0; Expected = '<https://example.com/i>' }
        @{ Label = 'a block card'; Blocks = '[{"type":"blockCard","attrs":{"url":"https://example.com/b"}}]'; Offset = 0; Expected = '<https://example.com/b>' }
        @{ Label = 'an emoji using attrs.text'; Blocks = '[{"type":"paragraph","content":[{"type":"emoji","attrs":{"shortName":":ok:","text":"OK"}}]}]'; Offset = 0; Expected = 'OK' }
        @{ Label = 'an emoji falling back to shortName'; Blocks = '[{"type":"paragraph","content":[{"type":"emoji","attrs":{"shortName":":ok:"}}]}]'; Offset = 0; Expected = ':ok:' }
        @{ Label = 'a table with an escaped pipe and padding'; Blocks = '[{"type":"table","content":[{"type":"tableRow","content":[{"type":"tableHeader","content":[{"type":"paragraph","content":[{"type":"text","text":"H1"}]}]},{"type":"tableHeader","content":[{"type":"paragraph","content":[{"type":"text","text":"H2"}]}]}]},{"type":"tableRow","content":[{"type":"tableCell","content":[{"type":"paragraph","content":[{"type":"text","text":"a|b"}]}]}]}]}]'; Offset = 0; Expected = "| H1 | H2 |`n| --- | --- |`n| a\|b |  |" }
        @{ Label = 'panel, expand and layout children'; Blocks = '[{"type":"panel","content":[{"type":"paragraph","content":[{"type":"text","text":"p"}]}]},{"type":"expand","content":[{"type":"paragraph","content":[{"type":"text","text":"e"}]}]},{"type":"layoutSection","content":[{"type":"layoutColumn","content":[{"type":"paragraph","content":[{"type":"text","text":"l"}]}]}]}]'; Offset = 0; Expected = "p`n`ne`n`nl" }
        @{ Label = 'a blockquote'; Blocks = '[{"type":"blockquote","content":[{"type":"paragraph","content":[{"type":"text","text":"q"}]}]}]'; Offset = 0; Expected = '> q' }
    ) {
        $result = Convert-Blocks -Blocks $Blocks -Offset $Offset
        $result.Markdown | Should -BeExactly $Expected
        $result.Omitted | Should -BeFalse
    }

    It 'drops <Type> and sets Omitted (Q-019, DC-10)' -TestCases @(
        @{ Type = 'extension' }, @{ Type = 'bodiedExtension' }, @{ Type = 'inlineExtension' }, @{ Type = 'status' },
        @{ Type = 'date' }, @{ Type = 'placeholder' }, @{ Type = 'media' }, @{ Type = 'mediaSingle' },
        @{ Type = 'mediaGroup' }, @{ Type = 'mediaInline' }, @{ Type = 'mention' }, @{ Type = 'syntheticUnknownNode' }
    ) {
        $block = Convert-Blocks -Blocks ('[{"type":"paragraph","content":[{"type":"text","text":"kept"}]},{"type":"' + $Type + '","attrs":{"id":"x"}}]')
        $block.Markdown | Should -BeExactly 'kept'
        $block.Omitted | Should -BeTrue
        $inline = Convert-Blocks -Blocks ('[{"type":"paragraph","content":[{"type":"text","text":"kept "},{"type":"' + $Type + '","attrs":{"id":"x"}}]}]')
        $inline.Markdown.TrimEnd() | Should -BeExactly 'kept'
        $inline.Omitted | Should -BeTrue
    }

    It 'keeps the text of an unknown mark without setting Omitted (U7)' {
        $result = Convert-Blocks -Blocks '[{"type":"paragraph","content":[{"type":"text","text":"u","marks":[{"type":"underline"},{"type":"textColor","attrs":{"color":"#ff0000"}}]}]}]'
        $result.Markdown | Should -BeExactly 'u'
        $result.Omitted | Should -BeFalse
    }
}

Describe 'ConvertTo-NormalizedMarkdown (NFR-004, AC-D3)' {
    It 'converts CRLF/CR, removes U+FEFF, strips trailing whitespace, collapses blank runs and trims the ends' {
        $text = "`r`n`r`na  `r`n`r`n`r`nb" + [char]0xFEFF + "c`rd`t`n`n"
        ConvertTo-NormalizedMarkdown -Text $text | Should -BeExactly "a`n`nbc`nd"
    }

    It 'leaves the inside of fenced code blocks unchanged apart from line endings' {
        $text = "``````" + "`r`nx  `r`n`r`n`r`n``````" + "`r`nafter  "
        ConvertTo-NormalizedMarkdown -Text $text | Should -BeExactly ("``````" + "`nx  `n`n`n``````" + "`nafter")
    }
}

Describe 'Step-MarkdownHeading' {
    It 'demotes ATX headings outside fences, caps at 6 and ignores non-headings' {
        $text = "# A`n``````" + "`n# in fence`n``````" + "`n##### B`n#NoSpace"
        Step-MarkdownHeading -Text $text -Offset 3 | Should -BeExactly ("#### A`n``````" + "`n# in fence`n``````" + "`n###### B`n#NoSpace")
    }
}

Describe 'Protect-DocSyncMarker (DR-6, CR-1)' {
    It 'neutralizes <Label>' -TestCases @(
        @{ Label = 'a real marker'; Text = '<!-- docsync:section jira:end -->'; Expected = '<!-- docsync\:section jira:end -->' }
        @{ Label = 'an upper-case look-alike'; Text = '<!-- DOCSYNC:section jira:end -->'; Expected = '<!-- DOCSYNC\:section jira:end -->' }
        @{ Label = 'extra spaces and mixed case'; Text = '<!--  DocSync:x'; Expected = '<!--  DocSync\:x' }
        @{ Label = 'no space'; Text = '<!--docsync:document v1 -->'; Expected = '<!--docsync\:document v1 -->' }
    ) {
        $protected = Protect-DocSyncMarker -Text $Text
        $protected | Should -BeExactly $Expected
        $protected | Should -Not -Match '(?i)^<!--\s*docsync:'
    }

    It 'CR-1 regression: removes U+FEFF before neutralizing, so normalization cannot create a marker' {
        $forged = '<!-- ' + [char]0xFEFF + 'docsync:section jira:begin -->'
        $protected = Protect-DocSyncMarker -Text $forged
        $protected | Should -BeExactly '<!-- docsync\:section jira:begin -->'
        (ConvertTo-NormalizedMarkdown -Text $protected) | Should -Not -Match '(?i)^<!--\s*docsync:'
    }
}

Describe 'Get-AdfLabelledSection (AC-D10, DC-2, DR-9)' {
    It 'finds a heading label and ends at the next heading of the same or higher level' {
        $doc = New-Doc '[{"type":"heading","attrs":{"level":2},"content":[{"type":"text","text":"Acceptance Criteria"}]},{"type":"paragraph","content":[{"type":"text","text":"x"}]},{"type":"heading","attrs":{"level":3},"content":[{"type":"text","text":"Sub"}]},{"type":"paragraph","content":[{"type":"text","text":"y"}]},{"type":"heading","attrs":{"level":2},"content":[{"type":"text","text":"Other"}]},{"type":"paragraph","content":[{"type":"text","text":"z"}]}]'
        $section = Get-AdfLabelledSection -Document $doc -Label 'acceptance criteria'
        (ConvertFrom-Adf -Document $section -HeadingOffset 0).Markdown | Should -BeExactly "x`n`n### Sub`n`ny"
    }

    It 'finds a bold label <Label>' -TestCases @(
        @{ Label = 'with the colon inside the bold'; Para = '{"type":"paragraph","content":[{"type":"text","text":"Acceptance criteria:","marks":[{"type":"strong"}]}]}' }
        @{ Label = 'with the colon outside the bold (DR-9)'; Para = '{"type":"paragraph","content":[{"type":"text","text":"Acceptance criteria","marks":[{"type":"strong"}]},{"type":"text","text":":"}]}' }
        @{ Label = 'in upper case with extra whitespace'; Para = '{"type":"paragraph","content":[{"type":"text","text":"  ACCEPTANCE   CRITERIA ","marks":[{"type":"strong"}]},{"type":"text","text":" "}]}' }
    ) {
        $doc = New-Doc ('[' + $Para + ',{"type":"paragraph","content":[{"type":"text","text":"c1"}]},{"type":"paragraph","content":[{"type":"text","text":"Out of scope:","marks":[{"type":"strong"}]}]},{"type":"paragraph","content":[{"type":"text","text":"later"}]}]')
        $section = Get-AdfLabelledSection -Document $doc -Label 'acceptance criteria'
        (ConvertFrom-Adf -Document $section -HeadingOffset 0).Markdown | Should -BeExactly 'c1'
    }

    It 'ends a bold-label section at any heading and takes the first match' {
        $doc = New-Doc '[{"type":"paragraph","content":[{"type":"text","text":"Acceptance criteria:","marks":[{"type":"strong"}]}]},{"type":"paragraph","content":[{"type":"text","text":"first"}]},{"type":"heading","attrs":{"level":6},"content":[{"type":"text","text":"H"}]},{"type":"paragraph","content":[{"type":"text","text":"Acceptance criteria:","marks":[{"type":"strong"}]}]},{"type":"paragraph","content":[{"type":"text","text":"second"}]}]'
        (ConvertFrom-Adf -Document (Get-AdfLabelledSection -Document $doc -Label 'acceptance criteria')).Markdown | Should -BeExactly 'first'
    }

    It 'returns $null for <Label>' -TestCases @(
        @{ Label = 'no label'; Blocks = '[{"type":"paragraph","content":[{"type":"text","text":"nothing here"}]}]' }
        @{ Label = 'a label that is not all bold'; Blocks = '[{"type":"paragraph","content":[{"type":"text","text":"Acceptance criteria:"}]},{"type":"paragraph","content":[{"type":"text","text":"c1"}]}]' }
        @{ Label = 'an empty section'; Blocks = '[{"type":"paragraph","content":[{"type":"text","text":"x"}]},{"type":"heading","attrs":{"level":2},"content":[{"type":"text","text":"Acceptance criteria"}]}]' }
    ) {
        Get-AdfLabelledSection -Document (New-Doc $Blocks) -Label 'acceptance criteria' | Should -BeNullOrEmpty
    }
}
