function ConvertTo-DeckSemanticHtml {
    <#
    .SYNOPSIS
        Converts semantic Deck slides to a standalone HTML document.

    .DESCRIPTION
        Emits headings, text, inline formatting, links, code, and tables directly
        from the format-neutral semantic model. The document contains print CSS
        but has no dependency on Playwright or another PDF engine.

    .PARAMETER SemanticSlides
        The semantic slides to emit in source order.

    .PARAMETER Settings
        Effective Deck settings used for slide colors.

    .PARAMETER TerminalWidth
        The virtual slide width in terminal columns.

    .PARAMETER TerminalHeight
        The virtual slide height in terminal rows.

    .EXAMPLE
        ConvertTo-DeckSemanticHtml -SemanticSlides $slides -Settings $settings

        Returns landscape Letter HTML using the 100 by 30 virtual geometry.

    .EXAMPLE
        ConvertTo-DeckSemanticHtml -SemanticSlides $slides -Settings $settings -TerminalWidth 120 -TerminalHeight 36

        Returns HTML annotated with a 120 by 36 virtual geometry.

    .EXAMPLE
        $html = ConvertTo-DeckSemanticHtml -SemanticSlides $slides -Settings @{ background = 'black'; foreground = 'white' }

        Creates a standalone document with Deck's slide colors.

    .OUTPUTS
        System.String.

    .NOTES
        Text and attribute values are HTML encoded. This adapter does not launch
        a browser, select a PDF engine, or write output files.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [object[]]$SemanticSlides,

        [Parameter(Mandatory = $true)]
        [hashtable]$Settings,

        [Parameter()]
        [ValidateRange(1, [int]::MaxValue)]
        [int]$TerminalWidth = 100,

        [Parameter()]
        [ValidateRange(1, [int]::MaxValue)]
        [int]$TerminalHeight = 30
    )

    $cssColor = {
        param([object]$Value, [string]$Fallback)

        $candidate = [string]$Value
        if ($candidate -match '^#[0-9a-fA-F]{3,8}$' -or $candidate -match '^[a-zA-Z]+$') {
            return $candidate.ToLowerInvariant()
        }
        $Fallback
    }
    $background = & $cssColor $Settings.background 'black'
    $foreground = & $cssColor $Settings.foreground 'white'

    $emitInlines = {
        param([object[]]$Inlines)

        $html = [System.Text.StringBuilder]::new()
        foreach ($inline in $Inlines) {
            $children = if ($inline.Inlines.Count -gt 0) {
                & $emitInlines $inline.Inlines
            } else {
                [System.Net.WebUtility]::HtmlEncode([string]$inline.Text)
            }
            $markup = switch ($inline.Type) {
                'Code' { "<code>$children</code>" }
                'Bold' { "<strong>$children</strong>" }
                'Italic' { "<em>$children</em>" }
                'Strikethrough' { "<s>$children</s>" }
                'Color' {
                    $color = & $cssColor $inline.Color $foreground
                    "<span style=`"color:$color`">$children</span>"
                }
                'Link' {
                    $url = [System.Net.WebUtility]::HtmlEncode([string]$inline.Url)
                    "<a href=`"$url`">$children</a>"
                }
                default { $children }
            }
            [void]$html.Append($markup)
        }
        $html.ToString()
    }

    $document = [System.Text.StringBuilder]::new()
    [void]$document.AppendLine('<!doctype html>')
    [void]$document.AppendLine('<html lang="en"><head><meta charset="utf-8">')
    [void]$document.AppendLine('<meta name="viewport" content="width=device-width, initial-scale=1">')
    [void]$document.AppendLine('<title>Deck presentation</title><style>')
    [void]$document.AppendLine('@page { size: Letter landscape; margin: 0.5in; }')
    [void]$document.AppendLine('html, body { margin: 0; padding: 0; }')
    [void]$document.AppendLine('body { font-family: "Cascadia Mono", "SFMono-Regular", Consolas, monospace; font-size: 14pt; line-height: 1.35; }')
    [void]$document.AppendLine(".slide { box-sizing: border-box; width: 10in; height: 7.5in; padding: 0.25in; overflow: hidden; break-after: page; background: $background; color: $foreground; }")
    [void]$document.AppendLine('.slide:last-child { break-after: auto; }')
    [void]$document.AppendLine('.slide.title, .slide.section { display: flex; flex-direction: column; justify-content: center; align-items: center; text-align: center; }')
    [void]$document.AppendLine('h1 { font-size: 32pt; } h2 { font-size: 28pt; } h3 { font-size: 22pt; }')
    [void]$document.AppendLine('.line { min-height: 1.35em; white-space: pre-wrap; } .bullet { padding-left: 1em; }')
    [void]$document.AppendLine('pre { white-space: pre-wrap; } code { font-family: inherit; } a { color: inherit; }')
    [void]$document.AppendLine('table { border-collapse: collapse; } th, td { border: 1px solid currentColor; padding: 0.2em 0.5em; text-align: left; }')
    [void]$document.AppendLine('</style></head><body>')

    foreach ($slide in $SemanticSlides) {
        $type = [string]$slide.Type
        [void]$document.AppendLine("<section class=`"slide $($type.ToLowerInvariant())`" data-terminal-width=`"$TerminalWidth`" data-terminal-height=`"$TerminalHeight`">")
        foreach ($block in $slide.Blocks) {
            switch ($block.Type) {
                'Heading' {
                    $level = [Math]::Min(3, [Math]::Max(1, [int]$block.Level))
                    $content = & $emitInlines $block.Inlines
                    [void]$document.AppendLine("<h$level>$content</h$level>")
                }
                'Text' {
                    foreach ($line in $block.Lines) {
                        if (-not $line.IsVisible) { continue }
                        $content = & $emitInlines $line.Inlines
                        $prefix = if ($line.Bullet) { '• ' } else { '' }
                        $class = if ($line.Bullet) { 'line bullet' } else { 'line' }
                        $indentation = [System.Net.WebUtility]::HtmlEncode([string]$line.Indentation)
                        [void]$document.AppendLine("<div class=`"$class`">$indentation$prefix$content</div>")
                    }
                }
                'Code' {
                    $content = [System.Net.WebUtility]::HtmlEncode([string]$block.Content)
                    [void]$document.AppendLine("<pre><code>$content</code></pre>")
                }
                'Table' {
                    [void]$document.AppendLine('<table><thead><tr>')
                    foreach ($column in $block.Columns) {
                        [void]$document.AppendLine("<th>$(& $emitInlines $column.Inlines)</th>")
                    }
                    [void]$document.AppendLine('</tr></thead><tbody>')
                    foreach ($row in $block.Rows) {
                        [void]$document.AppendLine('<tr>')
                        foreach ($cell in $row) {
                            [void]$document.AppendLine("<td>$(& $emitInlines $cell.Inlines)</td>")
                        }
                        [void]$document.AppendLine('</tr>')
                    }
                    [void]$document.AppendLine('</tbody></table>')
                }
            }
        }
        [void]$document.AppendLine('</section>')
    }

    [void]$document.AppendLine('</body></html>')
    $document.ToString()
}
