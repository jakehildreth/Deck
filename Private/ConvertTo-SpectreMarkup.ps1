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

function ConvertTo-SpectreSemanticInlines {
    <#
    .SYNOPSIS
        Constructs Spectre markup from format-neutral inline semantics.

    .DESCRIPTION
        Recursively adapts semantic text, code, emphasis, strikethrough, color,
        and link nodes. It never parses Markdown from inline Source values.

    .PARAMETER Inlines
        The semantic inline nodes to adapt.

    .EXAMPLE
        ConvertTo-SpectreSemanticInlines -Inlines $heading.Inlines

        Returns Spectre markup for a semantic heading.

    .EXAMPLE
        ConvertTo-SpectreSemanticInlines -Inlines $tableCell.Inlines

        Returns Spectre markup for a semantic table cell.

    .EXAMPLE
        ConvertTo-SpectreSemanticInlines -Inlines $bulletLine.Inlines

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
                ConvertTo-SpectreSemanticInlines -Inlines $inline.Inlines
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
            return ConvertTo-SpectreSemanticInlines -Inlines $Inlines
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
            return $placeholder
        })

        # Escape image syntax only after inline-code spans are protected. This keeps
        # image examples inside code from being escaped a second time on restoration.
        $result = $result -replace '!\[([^\]]*)\]\(([^)]+)\)', '![[${1}]]($2)'

        # Convert HTML color tags to Spectre markup
        # <span style="color:colorname">text</span> -> [colorname]text[/]
        $result = $result -replace '<span\s+style=[''"]color:\s*([a-zA-Z][a-zA-Z0-9]*)[''"]>(.*?)</span>', '[$1]$2[/]'
        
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
                Write-Warning 'Strikethrough (~~text~~) is used but the current terminal may not support it. Set DECK_STRIKETHROUGH=true to suppress this warning.'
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

        return ConvertTo-SpectreLiteral -Text $result
    }
}
