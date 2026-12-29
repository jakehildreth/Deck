function ConvertTo-SpectreLiteral {
    <#
    .SYNOPSIS
        Escapes literal text while retaining intentional Spectre markup.

    .DESCRIPTION
        Preserves valid Spectre tags and existing escapes, then escapes every
        remaining bracket so literal text cannot be interpreted as markup.

    .PARAMETER Text
        The literal text containing zero or more intentional Spectre tags.

    .EXAMPLE
        ConvertTo-SpectreLiteral -Text 'Array $x[0]'

        Returns text whose index brackets are escaped.

    .EXAMPLE
        ConvertTo-SpectreLiteral -Text '[red]Red[/]'

        Returns the valid Spectre color markup unchanged.

    .EXAMPLE
        ConvertTo-SpectreLiteral -Text '![[alt]](image.png)'

        Preserves the escaped image brackets.

    .OUTPUTS
        System.String.

    .NOTES
        This is a terminal-adapter operation and performs no Markdown parsing.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Text
    )

    $script:markupTokens = [ordered]@{}
    $script:markupTokenIndex = 0
    $script:markupDepth = 0
    $result = [regex]::Replace($Text, '\x1b\[[0-9;?]*[ -/]*[@-~]|\[\[[^\[\]\r\n]*\]\]|(?<!\[)\[[^\[\]\r\n]*\](?!\])', {
        param($match)
        $token = $match.Value
        $isValid = $token.StartsWith('[[') -or $token.StartsWith(([string][char]27 + '['), [System.StringComparison]::Ordinal)
        if ($token -eq '[/]') {
            $isValid = $script:markupDepth -gt 0
            if ($isValid) {
                $script:markupDepth--
            }
        } elseif (-not $isValid) {
            try {
                $null = [Spectre.Console.Markup]::new("${token}text[/]")
                $isValid = $Text.IndexOf('[/]', $match.Index + $match.Length) -ge 0
                if ($isValid) {
                    $script:markupDepth++
                }
            } catch {
                $isValid = $false
            }
        }
        if (-not $isValid) {
            return $token
        }
        $placeholder = [string][char]31 + "MARKUP${markupTokenIndex}" + [char]31
        $markupTokens[$placeholder] = $token
        $script:markupTokenIndex++
        return $placeholder
    })
    $result = [Spectre.Console.Markup]::Escape($result)
    foreach ($placeholder in $markupTokens.Keys) {
        $result = $result.Replace($placeholder, $markupTokens[$placeholder])
    }
    $result
}

function Get-DeckSemanticInlineColor {
    <#
    .SYNOPSIS
        Finds the first explicit color in semantic inline content.
    .DESCRIPTION
        Recursively inspects formatting nodes while ignoring color-like literal
        text and inline code, matching terminal heading-color precedence.
    .PARAMETER Inlines
        The semantic inline nodes to inspect.
    .EXAMPLE
        Get-DeckSemanticInlineColor -Inlines $heading.Inlines
        Returns the first authored heading color, if present.
    .EXAMPLE
        Get-DeckSemanticInlineColor -Inlines $tableCell.Inlines
        Finds a nested color without reparsing Markdown.
    .EXAMPLE
        Get-DeckSemanticInlineColor -Inlines $code.Inlines
        Returns no color for literal inline-code content.
    .OUTPUTS
        System.String or null.
    .NOTES
        Inline-code Source text is never interpreted as a color node.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [object[]]$Inlines
    )

    foreach ($inline in $Inlines) {
        if ($inline.Type -eq 'Color') { return $inline.Color }
        $nestedColor = Get-DeckSemanticInlineColor -Inlines @($inline.Inlines)
        if ($nestedColor) { return $nestedColor }
    }
    $null
}

function ConvertTo-DeckSemanticLiteral {
    <#
    .SYNOPSIS
        Reconstructs authored Markdown from semantic inline nodes.
    .DESCRIPTION
        Preserves literal code and text, recursively removes color wrappers, and
        restores link and formatting delimiters for terminal figlet headings.
    .PARAMETER Inlines
        The semantic inline nodes to reconstruct.
    .EXAMPLE
        ConvertTo-DeckSemanticLiteral -Inlines $heading.Inlines
        Returns authored heading Markdown without color wrappers.
    .EXAMPLE
        ConvertTo-DeckSemanticLiteral -Inlines $boldHeading.Inlines
        Retains bold delimiters around nested heading content.
    .EXAMPLE
        ConvertTo-DeckSemanticLiteral -Inlines $linkedHeading.Inlines
        Retains the authored HTTP link destination.
    .OUTPUTS
        System.String.
    .NOTES
        This is literal reconstruction, not a second Markdown parser.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [object[]]$Inlines
    )

    $parts = foreach ($inline in $Inlines) {
        switch ($inline.Type) {
            'Color' { ConvertTo-DeckSemanticLiteral -Inlines $inline.Inlines }
            { $_ -in @('Code', 'Text') } { $inline.Source }
            'Link' { '[' + (ConvertTo-DeckSemanticLiteral -Inlines $inline.Inlines) + '](' + $inline.Url + ')' }
            default {
                $delimiterLength = if ($inline.Type -eq 'Italic') { 1 } else { 2 }
                $inline.Source.Substring(0, $delimiterLength) +
                    (ConvertTo-DeckSemanticLiteral -Inlines $inline.Inlines) +
                    $inline.Source.Substring($inline.Source.Length - $delimiterLength)
            }
        }
    }
    $parts -join ''
}

function ConvertTo-DeckSemanticTextLine {
    <#
    .SYNOPSIS
        Adapts semantic text lines to terminal markup.
    .DESCRIPTION
        Applies final visibility, progressive fade, bullet prefixes, and inline
        conversion once for content, image, and multi-column terminal renderers.
    .PARAMETER Lines
        The semantic text lines to adapt.
    .PARAMETER FadeColor
        The resolved fade color for older visible progressive bullets.
    .PARAMETER Measure
        Includes every line without reveal placeholders for layout measurement.
    .PARAMETER HiddenWidth
        The width of whitespace used for hidden lines in measured columns.
    .EXAMPLE
        ConvertTo-DeckSemanticTextLine -Lines $block.Lines
        Returns visible lines with terminal bullet and inline markup.
    .EXAMPLE
        ConvertTo-DeckSemanticTextLine -Lines $block.Lines -FadeColor grey19
        Applies fade semantics to older progressive bullets.
    .EXAMPLE
        ConvertTo-DeckSemanticTextLine -Lines $block.Lines -Measure
        Returns all lines for column measurement.
    .OUTPUTS
        System.String[].
    .NOTES
        Hidden ordinary lines are empty; hidden measured columns retain width.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [object[]]$Lines,

        [Parameter()]
        [string]$FadeColor,

        [Parameter()]
        [switch]$Measure,

        [Parameter()]
        [ValidateRange(0, [int]::MaxValue)]
        [int]$HiddenWidth = 0
    )

    foreach ($line in $Lines) {
        if ($Measure.IsPresent) {
            $prefix = if ($line.Bullet) { $line.Indentation + '• ' } else { '' }
            $prefix + (ConvertTo-SpectreMarkup -Inlines $line.Inlines)
        } elseif (-not $line.IsVisible) {
            ' ' * $HiddenWidth
        } elseif ($line.Bullet -eq 'Progressive') {
            if ($line.IsFaded) {
                Format-ProgressiveBulletLine -SemanticLine $line -Fade -FadeColor $FadeColor
            } else {
                Format-ProgressiveBulletLine -SemanticLine $line
            }
        } else {
            $prefix = if ($line.Bullet) { $line.Indentation + '• ' } else { '' }
            $prefix + (ConvertTo-SpectreMarkup -Inlines $line.Inlines)
        }
    }
}

function ConvertTo-SpectreSemanticInline {
    <#
    .SYNOPSIS
        Constructs Spectre markup from format-neutral inline semantics.

    .DESCRIPTION
        Recursively adapts semantic text, code, emphasis, strikethrough, color,
        and link nodes. It never parses Markdown from inline Source values.

    .PARAMETER Inlines
        The semantic inline nodes to adapt.

    .EXAMPLE
        ConvertTo-SpectreSemanticInline -Inlines $heading.Inlines

        Returns Spectre markup for a semantic heading.

    .EXAMPLE
        ConvertTo-SpectreSemanticInline -Inlines $tableCell.Inlines

        Returns Spectre markup for a semantic table cell.

    .EXAMPLE
        ConvertTo-SpectreSemanticInline -Inlines $bulletLine.Inlines

        Returns Spectre markup for a semantic bullet body.

    .OUTPUTS
        System.String.

    .NOTES
        Inline code text is escaped directly and is never reinterpreted.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [object[]]$Inlines
    )

    $parts = foreach ($inline in $Inlines) {
        if ($inline.Type -eq 'Text') {
            $literal = $inline.Source -replace '!\[([^\]]*)\]\(([^)]+)\)', '![[${1}]]($2)'
            ConvertTo-SpectreLiteral -Text $literal
        } elseif ($inline.Type -eq 'Code') {
            '[grey on grey15]' + [Spectre.Console.Markup]::Escape($inline.Text) + '[/]'
        } else {
            $content = if (@($inline.Inlines).Count -gt 0) {
                ConvertTo-SpectreSemanticInline -Inlines $inline.Inlines
            } else {
                ConvertTo-SpectreLiteral -Text $inline.Text
            }
            $tag = switch ($inline.Type) {
                'Bold' { 'bold' }
                'Italic' { 'italic' }
                'Strikethrough' { 'strikethrough' }
                'Color' { $inline.Color }
                'Link' { "link=$($inline.Url)" }
                default { $null }
            }
            if ($tag) {
                "[$tag]$content[/]"
            } else {
                $content
            }
        }
    }
    $parts -join ''
}

function ConvertTo-SpectreMarkup {
    <#
    .SYNOPSIS
        Converts markdown formatting to Spectre Console markup.

    .DESCRIPTION
        Transforms common markdown inline formatting into Spectre Console markup tags
        for rich terminal rendering. This enables markdown text to display with colors,
        bold, italic, and other formatting in the terminal.

        The conversion process handles:
        1. Protection of inline code blocks (backticks) from markup conversion
        2. HTML color tags (<color>text</color> and <span style="color:name">text</span>)
        3. Bold formatting (**text** or __text__)
        4. Italic formatting (*text* or _text_)
        5. Strikethrough formatting (~~text~~)
        6. Clickable links ([text](https://url) → OSC 8)
        7. Inline code styling with grey on grey15 background

        Conversion order matters to prevent conflicts between overlapping patterns.
        Code blocks are protected first using placeholders, then restored after all
        other conversions to prevent markdown inside code examples from being parsed.

        Image markdown syntax ![alt](url) is escaped to prevent Spectre.Console from
        attempting to parse it.

    .PARAMETER Text
        The text containing markdown formatting to convert. Can be empty string.
        Accepts pipeline input.

    .PARAMETER Inlines
        Format-neutral semantic inlines to adapt without reparsing Markdown.

    .EXAMPLE
        ConvertTo-SpectreMarkup -Text "This is **bold** and *italic* text"

        Returns: "This is [bold]bold[/] and [italic]italic[/] text"

    .EXAMPLE
        ConvertTo-SpectreMarkup -Text "Use `Get-Process` to list processes"

        Returns: "Use [grey on grey15]Get-Process[/] to list processes"
        Inline code is styled with grey text on dark grey background.

    .EXAMPLE
        ConvertTo-SpectreMarkup -Text "This is <red>red text</red> and <cyan>cyan text</cyan>"

        Returns: "This is [red]red text[/] and [cyan]cyan text[/]"

    .EXAMPLE
        ConvertTo-SpectreMarkup -Text "This is <span style='color:magenta'>magenta</span>"

        Returns: "This is [magenta]magenta[/]"

    .EXAMPLE
        "Hello **world**" | ConvertTo-SpectreMarkup

        Demonstrates pipeline input. Returns: "Hello [bold]world[/]"

    .EXAMPLE
        $lines = @(
            "**Bold** text",
            "*Italic* text",
            "~~Strikethrough~~ text"
        )
        $lines | ForEach-Object { ConvertTo-SpectreMarkup -Text $_ }

        Converts multiple lines with different formatting types.

    .OUTPUTS
        System.String

        Returns the input text with markdown formatting converted to Spectre Console
        markup tags ([bold], [italic], [color], etc.).

    .NOTES
        Conversion Order (important to prevent conflicts):
        1. Replace leading bullet markers (- and * → •)
        2. Extract and protect inline code blocks with placeholders
        3. Escape image syntax outside inline code (![...](...) → ![[...]](...))
        4. Convert HTML color tags to Spectre markup
        5. Convert bold (**text** and __text__)
        6. Convert italic (*text* and _text_)
        7. Convert strikethrough (~~text~~)
        8. Restore protected code blocks

        Markdown Patterns Supported:
        - Bullets: - text or * text → • text (leading whitespace preserved)
        - Bold: **text** or __text__ → [bold]text[/]
        - Italic: *text* or _text_ → [italic]text[/]
        - Code: `text` → [grey on grey15]text[/] (with proper escaping)
        - Strikethrough: ~~text~~ → [strikethrough]text[/]
        - HTML color: <color>text</color> → [color]text[/]
        - Span color: <span style="color:name">text</span> → [name]text[/]

        Code Block Protection:
        - Inline code content is escaped using [Spectre.Console.Markup]::Escape()
        - Prevents special characters in code from being interpreted as markup
        - Temporarily replaced with placeholders during other conversions
        - Restored after all pattern matching complete

        Image Syntax Escaping:
        - ![alt](url) → ![[alt]](url)
        - Prevents Spectre.Console from parsing image references
        - Preserves image syntax for display as text

        Color Names:
        - Must match Spectre.Console.Color names (case-insensitive)
        - Examples: Red, Green, Blue, Cyan1, Magenta1, Yellow, White, Black
        - Invalid colors may cause rendering issues

        Not Supported:
        - Nested formatting (e.g., ***bold italic***)
        - Per-character coloring
        - Block-level markdown (headers, lists, etc.) - handled by slide renderers

        Links:
        - [text](https://url) → [link=url]text[/] (OSC 8 clickable where supported)

        Strikethrough:
        - Emits a once-per-session warning when the terminal is not known to
          support strikethrough (Test-StrikethroughSupport). Override detection
          with DECK_STRIKETHROUGH=true|false.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true, ParameterSetName = 'Text', ValueFromPipeline = $true)]
        [AllowEmptyString()]
        [string]$Text,

        [Parameter(Mandatory = $true, ParameterSetName = 'Semantic')]
        [AllowEmptyCollection()]
        [object[]]$Inlines
    )

    process {
        if ($PSCmdlet.ParameterSetName -eq 'Semantic') {
            return ConvertTo-SpectreSemanticInline -Inlines $Inlines
        }

        $result = $Text

        # Replace leading bullet markers (- and *) with unicode bullet character
        # Must run before code block protection so marker detection isn't affected
        $result = $result -replace '^(\s*)[-*]\s+', '$1• '

        # Convert code blocks FIRST (backticks) to protect code from other formatting
        # Use placeholders to prevent color tag regex from matching code content
        # $script: scope: the [regex]::Replace callback runs in a child scope and
        # must be able to add entries. See the $codeIndex++ note below.
        $script:codeBlocks = [ordered]@{}
        $script:codeIndex = 0
        $result = [regex]::Replace($result, '`([^`]+)`', {
            param($match)
            $codeContent = $match.Groups[1].Value
            # Use Spectre's built-in escaping
            $escapedContent = [Spectre.Console.Markup]::Escape($codeContent)
            $codeMarkup = "[grey on grey15]$escapedContent[/]"
            # Store in placeholder. Char 31 (unit separator) is used instead of
            # underscores so the bold/italic regexes (__x__ / _x_) cannot match
            # across the placeholder and corrupt it before restoration.
            $placeholder = [string][char]31 + "INLINECODE${codeIndex}" + [char]31
            $codeBlocks[$placeholder] = $codeMarkup
            # $script: scope is required: the regex callback runs in a child
            # scope, so a plain $codeIndex++ would never increment here and
            # every block would collide on placeholder 0.
            $script:codeIndex++
            $placeholder
        })

        # Escape image syntax only after inline-code spans are protected. This keeps
        # image examples inside code from being escaped a second time on restoration.
        $result = $result -replace '!\[([^\]]*)\]\(([^)]+)\)', '![[${1}]]($2)'

        # Convert HTML color tags to Spectre markup
        # <span style="color:colorname">text</span> -> [colorname]text[/]
        $result = $result -replace
            '<span\s+style=[''"]color:\s*([a-zA-Z][a-zA-Z0-9]*)[''"]>(.*?)</span>', '[$1]$2[/]'

        # Convert simple color tags: <colorname>text</colorname> -> [colorname]text[/]
        $result = $result -replace '<([a-zA-Z][a-zA-Z0-9]*)>(.*?)</\1>', '[$1]$2[/]'

        # Bold: **text** or __text__ -> [bold]text[/]
        $result = $result -replace '\*\*([^\*]+)\*\*', '[bold]$1[/]'
        $result = $result -replace '__([^_]+)__', '[bold]$1[/]'

        # Italic: *text* or _text_ -> [italic]text[/]
        # Must come after bold to avoid conflicts
        $result = $result -replace '(?<!\*)\*(?!\*)([^\*]+)(?<!\*)\*(?!\*)', '[italic]$1[/]'
        $result = $result -replace '(?<!_)_(?!_)([^_]+)(?<!_)_(?!_)', '[italic]$1[/]'

        # Strikethrough: ~~text~~ -> [strikethrough]text[/]
        if ($result -match '~~[^~]+~~') {
            # Test-StrikethroughSupport is dot-sourced by the module loader; guard so
            # the function still works when this file is dot-sourced alone (tests).
            $strikeSupported = $true
            if (Get-Command Test-StrikethroughSupport -ErrorAction SilentlyContinue) {
                $strikeSupported = Test-StrikethroughSupport
            }
            if (-not $strikeSupported -and -not $script:StrikethroughWarned) {
                Write-Warning ('Strikethrough (~~text~~) is used but the current terminal may not support it. ' +
                    'Set DECK_STRIKETHROUGH=true to suppress this warning.')
                $script:StrikethroughWarned = $true
            }
        }
        $result = $result -replace '~~([^~]+)~~', '[strikethrough]$1[/]'

        # Links: [text](url) -> [link=url]text[/]
        # Spectre renders OSC 8 hyperlinks where supported (Windows Terminal, iTerm2,
        # Ghostty, WezTerm) and degrades to plain text otherwise. Runs before the
        # placeholder restore so link text is not confused with formatting markers,
        # and after the image escape (line above used ![[...]] so images are untouched).
        $result = $result -replace '\[([^\]]+)\]\((https?://[^)]+)\)', '[link=$2]$1[/]'

        # Restore code block placeholders
        foreach ($placeholder in $codeBlocks.Keys) {
            $result = $result.Replace($placeholder, $codeBlocks[$placeholder])
        }

        # Preserve valid Spectre tags and existing escapes, then escape every
        # remaining bracket so literal text cannot be parsed as markup.
        $script:markupTokens = [ordered]@{}
        $script:markupTokenIndex = 0
        $script:markupDepth = 0
        $markupPattern = '\x1b\[[0-9;?]*[ -/]*[@-~]|\[\[[^\[\]\r\n]*\]\]|(?<!\[)\[[^\[\]\r\n]*\](?!\])'
        $result = [regex]::Replace($result, $markupPattern, {
            param($match)
            $token = $match.Value
            $isValid = $token.StartsWith('[[') -or
                $token.StartsWith(([string][char]27 + '['), [System.StringComparison]::Ordinal)
            if ($token -eq '[/]') {
                $isValid = $script:markupDepth -gt 0
                if ($isValid) {
                    $script:markupDepth--
                }
            } elseif (-not $isValid) {
                try {
                    $null = [Spectre.Console.Markup]::new("${token}text[/]")
                    $isValid = $result.IndexOf('[/]', $match.Index + $match.Length) -ge 0
                    if ($isValid) {
                        $script:markupDepth++
                    }
                } catch {
                    $isValid = $false
                }
            }
            if (-not $isValid) {
                $token
            } else {
                $placeholder = [string][char]31 + "MARKUP${markupTokenIndex}" + [char]31
                $markupTokens[$placeholder] = $token
                $script:markupTokenIndex++
                $placeholder
            }
        })
        $result = [Spectre.Console.Markup]::Escape($result)
        foreach ($placeholder in $markupTokens.Keys) {
            $result = $result.Replace($placeholder, $markupTokens[$placeholder])
        }

        $result
    }
}
