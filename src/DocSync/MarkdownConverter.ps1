# C6 Markdown converter: pure functions (no I/O). ADF to Markdown, labelled-section
# extraction, normalization, README heading demotion and marker neutralization.
# ADF node and mark names are Unverified (assumption) U7.
$ErrorActionPreference = 'Stop'

$script:AdfOmittedTypes = @(
    'extension', 'bodiedExtension', 'inlineExtension', 'status', 'date', 'placeholder',
    'media', 'mediaSingle', 'mediaGroup', 'mediaInline', 'mention'
)
$script:AdfContainerTypes = @('doc', 'panel', 'expand', 'nestedExpand', 'layoutSection', 'layoutColumn')
$script:AdfInlineTypes = @('text', 'hardBreak', 'inlineCard', 'emoji')

# Returns the child nodes as an array (never $null), skipping null entries.
function Get-AdfContent {
    [CmdletBinding()]
    param([AllowNull()][object]$Node)
    if ($null -eq $Node -or $null -eq $Node.content) { return ,@() }
    return ,@($Node.content | Where-Object { $null -ne $_ })
}

function Get-AdfMark {
    [CmdletBinding()]
    param([AllowNull()][object]$Node)
    if ($null -eq $Node -or $null -eq $Node.marks) { return ,@() }
    return ,@($Node.marks | Where-Object { $null -ne $_ })
}

function Get-AdfNonEmptyString {
    [CmdletBinding()]
    param([AllowNull()][object]$Value)
    if ($Value -is [string] -and -not [string]::IsNullOrWhiteSpace($Value)) { return $Value }
    return $null
}

function Format-AdfCodeSpan {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$Text)
    $longest = 0
    foreach ($run in [regex]::Matches($Text, '`+')) { if ($run.Length -gt $longest) { $longest = $run.Length } }
    if ($longest -eq 0) { return '`' + $Text + '`' }
    $delimiter = '`' * ($longest + 1)
    return $delimiter + ' ' + $Text + ' ' + $delimiter
}

function Format-AdfText {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][object]$Node)
    $text = [string]$Node.text
    if ($text.Length -eq 0) { return '' }
    $markTypes = New-Object System.Collections.Generic.List[string]
    $href = $null
    foreach ($mark in (Get-AdfMark -Node $Node)) {
        $markType = [string]$mark.type
        $markTypes.Add($markType)
        if ($markType -ceq 'link' -and $null -ne $mark.attrs) { $href = Get-AdfNonEmptyString -Value $mark.attrs.href }
    }
    if (-not [string]::IsNullOrWhiteSpace($text)) {
        if ($markTypes.Contains('code')) { $text = Format-AdfCodeSpan -Text $text }
        if ($markTypes.Contains('strike')) { $text = '~~' + $text + '~~' }
        if ($markTypes.Contains('em')) { $text = '*' + $text + '*' }
        if ($markTypes.Contains('strong')) { $text = '**' + $text + '**' }
    }
    if ($markTypes.Contains('link') -and $null -ne $href) {
        $text = '[' + $text + '](' + $href.Replace(' ', '%20').Replace(')', '%29') + ')'
    }
    return $text
}

function ConvertTo-AdfInline {
    [CmdletBinding()]
    param([AllowEmptyCollection()][object[]]$Nodes, [Parameter(Mandatory = $true)][hashtable]$State)
    $builder = New-Object System.Text.StringBuilder
    foreach ($node in $Nodes) {
        if ($null -eq $node) { continue }
        $type = [string]$node.type
        if ($type -ceq 'text') {
            [void]$builder.Append((Format-AdfText -Node $node))
        }
        elseif ($type -ceq 'hardBreak') {
            [void]$builder.Append("\`n")
        }
        elseif ($type -ceq 'inlineCard') {
            $url = Get-AdfNonEmptyString -Value $node.attrs.url
            if ($null -ne $url) { [void]$builder.Append('<' + $url + '>') } else { $State.Omitted = $true }
        }
        elseif ($type -ceq 'emoji') {
            $emoji = Get-AdfNonEmptyString -Value $node.attrs.text
            if ($null -eq $emoji) { $emoji = Get-AdfNonEmptyString -Value $node.attrs.shortName }
            if ($null -ne $emoji) { [void]$builder.Append($emoji) } else { $State.Omitted = $true }
        }
        else {
            # mention, status, date, placeholder, inlineExtension, mediaInline, unknown
            $State.Omitted = $true
        }
    }
    return $builder.ToString()
}

function ConvertTo-AdfListItem {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][object]$Item, [Parameter(Mandatory = $true)][hashtable]$State, [int]$Offset)
    $builder = New-Object System.Text.StringBuilder
    foreach ($child in (Get-AdfContent -Node $Item)) {
        $childBlocks = New-Object System.Collections.Generic.List[string]
        Add-AdfBlock -Nodes @($child) -Blocks $childBlocks -State $State -Offset $Offset
        $isList = ([string]$child.type -ceq 'bulletList') -or ([string]$child.type -ceq 'orderedList')
        foreach ($block in $childBlocks) {
            if ($builder.Length -gt 0) {
                if ($isList) { [void]$builder.Append("`n") } else { [void]$builder.Append("`n`n") }
            }
            [void]$builder.Append($block)
        }
    }
    return $builder.ToString()
}

function ConvertTo-AdfList {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][object]$Node, [Parameter(Mandatory = $true)][hashtable]$State, [int]$Offset)
    $isOrdered = ([string]$Node.type -ceq 'orderedList')
    $number = 1
    if ($isOrdered -and $null -ne $Node.attrs) {
        $order = $Node.attrs.order
        if ((($order -is [int]) -or ($order -is [long])) -and $order -ge 0) { $number = [int]$order }
    }
    $lines = New-Object System.Collections.Generic.List[string]
    foreach ($item in (Get-AdfContent -Node $Node)) {
        if ([string]$item.type -cne 'listItem') { $State.Omitted = $true; continue }
        if ($isOrdered) { $marker = [string]$number + '. ' } else { $marker = '- ' }
        $number++
        $itemText = ConvertTo-AdfListItem -Item $item -State $State -Offset $Offset
        if ($itemText.Length -eq 0) { $lines.Add($marker.TrimEnd()); continue }
        $indent = ' ' * $marker.Length
        $itemLines = $itemText -split "`n"
        for ($i = 0; $i -lt $itemLines.Count; $i++) {
            if ($i -eq 0) { $lines.Add($marker + $itemLines[$i]) }
            elseif ($itemLines[$i].Length -eq 0) { $lines.Add('') }
            else { $lines.Add($indent + $itemLines[$i]) }
        }
    }
    return ($lines -join "`n")
}

function ConvertTo-AdfTable {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][object]$Node, [Parameter(Mandatory = $true)][hashtable]$State, [int]$Offset)
    $rows = New-Object System.Collections.Generic.List[object]
    $width = 0
    foreach ($row in (Get-AdfContent -Node $Node)) {
        if ([string]$row.type -cne 'tableRow') { $State.Omitted = $true; continue }
        $cells = New-Object System.Collections.Generic.List[string]
        foreach ($cell in (Get-AdfContent -Node $row)) {
            $cellType = [string]$cell.type
            if ($cellType -cne 'tableHeader' -and $cellType -cne 'tableCell') { $State.Omitted = $true; continue }
            $cellBlocks = New-Object System.Collections.Generic.List[string]
            Add-AdfBlock -Nodes (Get-AdfContent -Node $cell) -Blocks $cellBlocks -State $State -Offset $Offset
            $flat = ($cellBlocks -join ' ').Replace("\`n", ' ').Replace("`n", ' ')
            $flat = ($flat -replace '\s+', ' ').Trim().Replace('|', '\|')
            $cells.Add($flat)
        }
        if ($cells.Count -gt $width) { $width = $cells.Count }
        $rows.Add($cells.ToArray())
    }
    if ($rows.Count -eq 0 -or $width -eq 0) { return '' }
    $lines = New-Object System.Collections.Generic.List[string]
    for ($r = 0; $r -lt $rows.Count; $r++) {
        $padded = New-Object System.Collections.Generic.List[string]
        $padded.AddRange([string[]]$rows[$r])
        while ($padded.Count -lt $width) { $padded.Add('') }
        $lines.Add('| ' + ($padded -join ' | ') + ' |')
        if ($r -eq 0) { $lines.Add('| ' + ((@('---') * $width) -join ' | ') + ' |') }
    }
    return ($lines -join "`n")
}

function Add-AdfBlock {
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()][object[]]$Nodes,
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][System.Collections.Generic.List[string]]$Blocks,
        [Parameter(Mandatory = $true)][hashtable]$State,
        [int]$Offset
    )
    foreach ($node in $Nodes) {
        if ($null -eq $node) { continue }
        $type = [string]$node.type
        if ($script:AdfOmittedTypes -ccontains $type) {
            $State.Omitted = $true
        }
        elseif ($script:AdfContainerTypes -ccontains $type) {
            Add-AdfBlock -Nodes (Get-AdfContent -Node $node) -Blocks $Blocks -State $State -Offset $Offset
        }
        elseif ($type -ceq 'paragraph') {
            $text = ConvertTo-AdfInline -Nodes (Get-AdfContent -Node $node) -State $State
            if (-not [string]::IsNullOrWhiteSpace($text)) { $Blocks.Add($text) }
        }
        elseif ($type -ceq 'heading') {
            $level = 1
            if ($null -ne $node.attrs -and (($node.attrs.level -is [int]) -or ($node.attrs.level -is [long]))) {
                $level = [Math]::Max(1, [Math]::Min(6, [int]$node.attrs.level))
            }
            $depth = [Math]::Max(1, [Math]::Min(6, $level + $Offset))
            $text = (ConvertTo-AdfInline -Nodes (Get-AdfContent -Node $node) -State $State).Replace("\`n", ' ').Trim()
            if ($text.Length -gt 0) { $Blocks.Add(('#' * $depth) + ' ' + $text) }
        }
        elseif ($type -ceq 'bulletList' -or $type -ceq 'orderedList') {
            $list = ConvertTo-AdfList -Node $node -State $State -Offset $Offset
            if ($list.Length -gt 0) { $Blocks.Add($list) }
        }
        elseif ($type -ceq 'codeBlock') {
            $codeBuilder = New-Object System.Text.StringBuilder
            foreach ($child in (Get-AdfContent -Node $node)) {
                if ([string]$child.type -ceq 'text') { [void]$codeBuilder.Append([string]$child.text) }
            }
            $code = ($codeBuilder.ToString() -replace "`r`n|`r", "`n").TrimEnd("`n")
            $language = ''
            if ($null -ne $node.attrs -and $node.attrs.language -is [string]) { $language = $node.attrs.language.Trim() }
            $longest = 0
            foreach ($run in [regex]::Matches($code, '`{3,}')) { if ($run.Length -gt $longest) { $longest = $run.Length } }
            $fence = '`' * [Math]::Max(3, $longest + 1)
            if ($code.Length -eq 0) { $Blocks.Add($fence + $language + "`n" + $fence) }
            else { $Blocks.Add($fence + $language + "`n" + $code + "`n" + $fence) }
        }
        elseif ($type -ceq 'blockquote') {
            $inner = New-Object System.Collections.Generic.List[string]
            Add-AdfBlock -Nodes (Get-AdfContent -Node $node) -Blocks $inner -State $State -Offset $Offset
            if ($inner.Count -gt 0) {
                $quoted = foreach ($line in (($inner -join "`n`n") -split "`n")) {
                    if ($line.Length -eq 0) { '>' } else { '> ' + $line }
                }
                $Blocks.Add(($quoted -join "`n"))
            }
        }
        elseif ($type -ceq 'rule') {
            $Blocks.Add('---')
        }
        elseif ($type -ceq 'table') {
            $table = ConvertTo-AdfTable -Node $node -State $State -Offset $Offset
            if ($table.Length -gt 0) { $Blocks.Add($table) }
        }
        elseif ($type -ceq 'blockCard') {
            $url = $null
            if ($null -ne $node.attrs) { $url = Get-AdfNonEmptyString -Value $node.attrs.url }
            if ($null -ne $url) { $Blocks.Add('<' + $url + '>') } else { $State.Omitted = $true }
        }
        elseif ($script:AdfInlineTypes -ccontains $type) {
            $text = ConvertTo-AdfInline -Nodes @($node) -State $State
            if (-not [string]::IsNullOrWhiteSpace($text)) { $Blocks.Add($text) }
        }
        else {
            # Any other node type is dropped (DC-10).
            $State.Omitted = $true
        }
    }
}

function ConvertFrom-Adf {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][AllowNull()][object]$Document,
        [int]$HeadingOffset = 0
    )
    $state = @{ Omitted = $false }
    $blocks = New-Object System.Collections.Generic.List[string]
    if ($null -ne $Document) {
        Add-AdfBlock -Nodes @($Document) -Blocks $blocks -State $state -Offset $HeadingOffset
    }
    return @{ Markdown = ($blocks -join "`n`n"); Omitted = [bool]$state.Omitted }
}

# Plain text of a block: all descendant text nodes, hardBreak as a space.
function Get-AdfPlainText {
    [CmdletBinding()]
    param([AllowNull()][object]$Node)
    if ($null -eq $Node) { return '' }
    $type = [string]$Node.type
    if ($type -ceq 'text') { return [string]$Node.text }
    if ($type -ceq 'hardBreak') { return ' ' }
    $builder = New-Object System.Text.StringBuilder
    foreach ($child in (Get-AdfContent -Node $Node)) { [void]$builder.Append((Get-AdfPlainText -Node $child)) }
    return $builder.ToString()
}

function Get-AdfNormalizedLabel {
    [CmdletBinding()]
    param([AllowNull()][AllowEmptyString()][string]$Text)
    $label = ($Text.Trim() -replace '\s+', ' ')
    if ($label.EndsWith(':')) { $label = $label.Substring(0, $label.Length - 1) }
    return $label.Trim()
}

# DC-2 / DR-9: every text node is strong, ignoring whitespace-only and colon-only text nodes.
function Test-AdfAllStrong {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][object]$Node)
    $found = $false
    foreach ($child in (Get-AdfContent -Node $Node)) {
        if ([string]$child.type -cne 'text') { continue }
        if ([string]$child.text -match '^[\s:]*$') { continue }
        $isStrong = $false
        foreach ($mark in (Get-AdfMark -Node $child)) { if ([string]$mark.type -ceq 'strong') { $isStrong = $true } }
        if (-not $isStrong) { return $false }
        $found = $true
    }
    return $found
}

function Get-AdfHeadingLevel {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][object]$Node)
    if ($null -ne $Node.attrs -and (($Node.attrs.level -is [int]) -or ($Node.attrs.level -is [long]))) {
        return [int]$Node.attrs.level
    }
    return 1
}

# AC-D10 label rule (DC-2, DR-9): top-level blocks only, first match wins.
function Get-AdfLabelledSection {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][AllowNull()][object]$Document,
        [string]$Label = 'acceptance criteria'
    )
    if ($null -eq $Document) { return $null }
    $wanted = Get-AdfNormalizedLabel -Text $Label
    $blocks = Get-AdfContent -Node $Document
    $start = -1
    $kind = $null
    $labelLevel = 0
    for ($i = 0; $i -lt $blocks.Count; $i++) {
        $block = $blocks[$i]
        $type = [string]$block.type
        if ($type -ceq 'heading' -and (Get-AdfNormalizedLabel -Text (Get-AdfPlainText -Node $block)) -eq $wanted) {
            $start = $i; $kind = 'heading'; $labelLevel = Get-AdfHeadingLevel -Node $block
            break
        }
        if ($type -ceq 'paragraph' -and (Test-AdfAllStrong -Node $block) -and
            (Get-AdfNormalizedLabel -Text (Get-AdfPlainText -Node $block)) -eq $wanted) {
            $start = $i; $kind = 'bold'
            break
        }
    }
    if ($start -lt 0) { return $null }

    $section = New-Object System.Collections.Generic.List[object]
    for ($j = $start + 1; $j -lt $blocks.Count; $j++) {
        $block = $blocks[$j]
        $type = [string]$block.type
        if ($kind -ceq 'heading') {
            if ($type -ceq 'heading' -and (Get-AdfHeadingLevel -Node $block) -le $labelLevel) { break }
        }
        else {
            if ($type -ceq 'heading') { break }
            if ($type -ceq 'paragraph' -and (Test-AdfAllStrong -Node $block) -and
                (Get-AdfPlainText -Node $block).Trim().EndsWith(':')) { break }
        }
        $section.Add($block)
    }
    if ($section.Count -eq 0) { return $null }
    return [pscustomobject]@{ type = 'doc'; content = $section.ToArray() }
}

function Get-MarkdownFenceOpen {
    [CmdletBinding()]
    param([AllowEmptyString()][string]$Line)
    $match = [regex]::Match($Line, '^ {0,3}(`{3,}|~{3,})')
    if ($match.Success) { return $match.Groups[1].Value }
    return $null
}

function Test-MarkdownFenceClose {
    [CmdletBinding()]
    param([AllowEmptyString()][string]$Line, [Parameter(Mandatory = $true)][string]$Fence)
    $pattern = '^ {0,3}' + [regex]::Escape($Fence.Substring(0, 1)) + '{' + $Fence.Length + ',}\s*$'
    return [regex]::IsMatch($Line, $pattern)
}

# Outside fences: CRLF/CR -> LF, U+FEFF removed, trailing whitespace stripped, blank-line
# runs collapsed. Inside fences only line endings change. Leading/trailing blank lines trimmed.
function ConvertTo-NormalizedMarkdown {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][AllowNull()][AllowEmptyString()][string]$Text)
    if ([string]::IsNullOrEmpty($Text)) { return '' }
    $bom = [string][char]0xFEFF
    $lines = ($Text -replace "`r`n|`r", "`n") -split "`n"
    $output = New-Object System.Collections.Generic.List[string]
    $fence = $null
    $previousBlank = $false
    foreach ($line in $lines) {
        if ($null -ne $fence) {
            $output.Add($line)
            $previousBlank = $false
            if (Test-MarkdownFenceClose -Line $line -Fence $fence) { $fence = $null }
            continue
        }
        $clean = $line.Replace($bom, '').TrimEnd()
        if ($clean.Length -eq 0) {
            if ($output.Count -eq 0 -or $previousBlank) { continue }
            $output.Add('')
            $previousBlank = $true
            continue
        }
        $output.Add($clean)
        $previousBlank = $false
        $fence = Get-MarkdownFenceOpen -Line $clean
    }
    while ($output.Count -gt 0 -and [string]::IsNullOrWhiteSpace($output[$output.Count - 1])) {
        $output.RemoveAt($output.Count - 1)
    }
    return ($output -join "`n")
}

# Demotes ATX headings outside code fences by Offset levels, capped at 6.
function Step-MarkdownHeading {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][AllowNull()][AllowEmptyString()][string]$Text,
        [Parameter(Mandatory = $true)][int]$Offset
    )
    if ([string]::IsNullOrEmpty($Text)) { return '' }
    $lines = ($Text -replace "`r`n|`r", "`n") -split "`n"
    $output = New-Object System.Collections.Generic.List[string]
    $fence = $null
    foreach ($line in $lines) {
        if ($null -ne $fence) {
            if (Test-MarkdownFenceClose -Line $line -Fence $fence) { $fence = $null }
            $output.Add($line)
            continue
        }
        $fence = Get-MarkdownFenceOpen -Line $line
        $match = [regex]::Match($line, '^( {0,3})(#{1,6})(?=[ \t]|$)')
        if ($null -eq $fence -and $match.Success) {
            $depth = [Math]::Max(1, [Math]::Min(6, $match.Groups[2].Value.Length + $Offset))
            $line = $match.Groups[1].Value + ('#' * $depth) + $line.Substring($match.Length)
        }
        $output.Add($line)
    }
    return ($output -join "`n")
}

# DR-6: case-insensitive, whitespace-tolerant neutralization of marker look-alikes.
# CR-1: U+FEFF is removed first, because normalization would otherwise delete it later
# and turn an unprotected look-alike into a real marker.
function Protect-DocSyncMarker {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][AllowNull()][AllowEmptyString()][string]$Text)
    return (($Text -replace [string][char]0xFEFF, '') -replace '(?i)(<!--\s*docsync):', '$1\:')
}
