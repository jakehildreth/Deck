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

    .PARAMETER IncludeSpeakerNotes
        Emits portrait pages with a slide region and a speaker-notes region.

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
        [int]$TerminalHeight = 30,

        [Parameter()]
        [switch]$IncludeSpeakerNotes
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

    $emitNotes = {
        param([string]$Notes)

        $html = [System.Text.StringBuilder]::new()
        $position = 0
        foreach ($match in [regex]::Matches($Notes, '(?<!!)\[[^\]]+\]\(https?://[^)]+\)')) {
            [void]$html.Append([System.Net.WebUtility]::HtmlEncode($Notes.Substring($position, $match.Index - $position)))
            if ($match.Value -match '^\[([^\]]+)\]\((https?://[^)]+)\)$') {
                $label = [System.Net.WebUtility]::HtmlEncode($Matches[1])
                $url = [System.Net.WebUtility]::HtmlEncode($Matches[2])
                [void]$html.Append("<a href=`"$url`">$label</a>")
            }
            $position = $match.Index + $match.Length
        }
        [void]$html.Append([System.Net.WebUtility]::HtmlEncode($Notes.Substring($position)))
        $html.ToString()
    }

    $document = [System.Text.StringBuilder]::new()
    [void]$document.AppendLine('<!doctype html>')
    [void]$document.AppendLine('<html lang="en"><head><meta charset="utf-8">')
    [void]$document.AppendLine('<meta name="viewport" content="width=device-width, initial-scale=1">')
    [void]$document.AppendLine('<title>Deck presentation</title><style>')
    $pageOrientation = if ($IncludeSpeakerNotes.IsPresent) { 'portrait' } else { 'landscape' }
    [void]$document.AppendLine("@page { size: Letter $pageOrientation; margin: 0.5in; }")
    [void]$document.AppendLine('html, body { margin: 0; padding: 0; }')
    [void]$document.AppendLine('body { font-family: "Cascadia Mono", "SFMono-Regular", Consolas, monospace; font-size: 14pt; line-height: 1.35; }')
    [void]$document.AppendLine(".slide { box-sizing: border-box; width: 10in; height: 7.5in; padding: 0.25in; overflow: hidden; break-after: page; background: $background; color: $foreground; }")
    [void]$document.AppendLine('.slide:last-child { break-after: auto; }')
    [void]$document.AppendLine('.page { box-sizing: border-box; display: grid; grid-template-rows: 45fr 55fr; gap: 0.125in; width: 7.5in; height: 10in; break-after: page; }')
    [void]$document.AppendLine('.page:last-child { break-after: auto; } .slide-region { min-height: 0; } .slide-region > .slide { width: 100%; height: 100%; break-after: auto; }')
    [void]$document.AppendLine('.notes { box-sizing: border-box; min-height: 0; overflow: hidden; color: #111111; font-size: var(--notes-font-size, 11pt); line-height: 1.2; white-space: pre-wrap; } .notes a { color: inherit; }')
    [void]$document.AppendLine('.slide.title, .slide.section { display: flex; flex-direction: column; justify-content: center; align-items: center; text-align: center; }')
    [void]$document.AppendLine('h1 { font-size: 32pt; } h2 { font-size: 28pt; } h3 { font-size: 22pt; }')
    [void]$document.AppendLine('.line { min-height: 1.35em; white-space: pre-wrap; } .bullet { padding-left: 1em; }')
    [void]$document.AppendLine('pre { white-space: pre-wrap; } code { font-family: inherit; } a { color: inherit; }')
    [void]$document.AppendLine('table { border-collapse: collapse; } th, td { border: 1px solid currentColor; padding: 0.2em 0.5em; text-align: left; }')
    [void]$document.AppendLine('.columns { display: grid; grid-auto-flow: column; grid-auto-columns: 1fr; gap: 1em; }')
    [void]$document.AppendLine('.image-layout { display: grid; grid-template-columns: 3fr 2fr; gap: 1em; align-items: center; }')
    [void]$document.AppendLine('img { display: block; max-width: 100%; max-height: 5in; object-fit: contain; }')
    [void]$document.AppendLine('.image-placeholder { box-sizing: border-box; width: 100%; padding: 1em; border: 1px dashed currentColor; text-align: center; }')
    [void]$document.AppendLine('</style></head><body>')

    $testImageSignature = {
        param(
            [byte[]]$Bytes,
            [string]$Extension
        )

        if ($Extension -eq 'svg') {
            return [System.Text.Encoding]::UTF8.GetString($Bytes) -match '<svg[\s>]'
        }
        switch ($Extension) {
            'png' {
                $Bytes.Length -ge 8 -and $Bytes[0] -eq 0x89 -and $Bytes[1] -eq 0x50 -and
                    $Bytes[2] -eq 0x4e -and $Bytes[3] -eq 0x47 -and $Bytes[4] -eq 0x0d -and
                    $Bytes[5] -eq 0x0a -and $Bytes[6] -eq 0x1a -and $Bytes[7] -eq 0x0a
            }
            { $_ -in @('jpg', 'jpeg') } {
                $Bytes.Length -ge 3 -and $Bytes[0] -eq 0xff -and $Bytes[1] -eq 0xd8 -and $Bytes[2] -eq 0xff
            }
            'gif' {
                $Bytes.Length -ge 6 -and [System.Text.Encoding]::ASCII.GetString($Bytes, 0, 6) -in @('GIF87a', 'GIF89a')
            }
            'webp' {
                $Bytes.Length -ge 12 -and [System.Text.Encoding]::ASCII.GetString($Bytes, 0, 4) -eq 'RIFF' -and
                    [System.Text.Encoding]::ASCII.GetString($Bytes, 8, 4) -eq 'WEBP'
            }
            'bmp' {
                $Bytes.Length -ge 2 -and $Bytes[0] -eq 0x42 -and $Bytes[1] -eq 0x4d
            }
            'ico' {
                $Bytes.Length -ge 4 -and $Bytes[0] -eq 0 -and $Bytes[1] -eq 0 -and $Bytes[2] -eq 1 -and $Bytes[3] -eq 0
            }
            default { $false }
        }
    }

    $emitBlock = {
        param([object]$Block)

        $html = [System.Text.StringBuilder]::new()
        switch ($Block.Type) {
            'Heading' {
                $level = [Math]::Min(3, [Math]::Max(1, [int]$Block.Level))
                $content = & $emitInlines $Block.Inlines
                [void]$html.AppendLine("<h$level>$content</h$level>")
            }
            'Text' {
                foreach ($line in $Block.Lines) {
                    if (-not $line.IsVisible) { continue }
                    $content = & $emitInlines $line.Inlines
                    $prefix = if ($line.Bullet) { '• ' } else { '' }
                    $class = if ($line.Bullet) { 'line bullet' } else { 'line' }
                    $indentation = [System.Net.WebUtility]::HtmlEncode([string]$line.Indentation)
                    [void]$html.AppendLine("<div class=`"$class`">$indentation$prefix$content</div>")
                }
            }
            'Code' {
                if ($Block.IsHighlighted -and $Block.Lines.Count -gt 0) {
                    [void]$html.AppendLine('<pre><code>')
                    foreach ($line in $Block.Lines) {
                        foreach ($token in $line.Tokens) {
                            $tokenText = [System.Net.WebUtility]::HtmlEncode([string]$token.Text)
                            $styles = [System.Collections.Generic.List[string]]::new()
                            if ($token.Foreground) {
                                [void]$styles.Add("color:$(& $cssColor $token.Foreground $foreground)")
                            }
                            if ($token.Background) {
                                [void]$styles.Add("background-color:$(& $cssColor $token.Background 'transparent')")
                            }
                            if ($token.Decoration) {
                                $decoration = ([string]$token.Decoration).Replace('strikethrough', 'line-through')
                                [void]$styles.Add("text-decoration:$decoration")
                            }
                            if ($styles.Count -gt 0) {
                                $tokenText = "<span style=`"$($styles -join ';')`">$tokenText</span>"
                            }
                            if ($token.Url) {
                                $tokenUrl = [System.Net.WebUtility]::HtmlEncode([string]$token.Url)
                                $tokenText = "<a href=`"$tokenUrl`">$tokenText</a>"
                            }
                            [void]$html.Append($tokenText)
                        }
                        [void]$html.AppendLine()
                    }
                    [void]$html.AppendLine('</code></pre>')
                } else {
                    $content = [System.Net.WebUtility]::HtmlEncode([string]$Block.Content)
                    [void]$html.AppendLine("<pre><code>$content</code></pre>")
                }
            }
            'Table' {
                [void]$html.AppendLine('<table><thead><tr>')
                foreach ($column in $Block.Columns) {
                    $alignment = ([string]$column.Alignment).ToLowerInvariant()
                    $prefix = if ($column.Bullet) { '• ' } else { '' }
                    $indentation = [System.Net.WebUtility]::HtmlEncode([string]$column.Indentation)
                    [void]$html.AppendLine("<th style=`"text-align:$alignment`">$indentation$prefix$(& $emitInlines $column.Inlines)</th>")
                }
                [void]$html.AppendLine('</tr></thead><tbody>')
                foreach ($row in $Block.Rows) {
                    [void]$html.AppendLine('<tr>')
                    for ($cellIndex = 0; $cellIndex -lt $row.Count; $cellIndex++) {
                        $cell = $row[$cellIndex]
                        $alignment = ([string]$Block.Columns[$cellIndex].Alignment).ToLowerInvariant()
                        $prefix = if ($cell.Bullet) { '• ' } else { '' }
                        $indentation = [System.Net.WebUtility]::HtmlEncode([string]$cell.Indentation)
                        [void]$html.AppendLine("<td style=`"text-align:$alignment`">$indentation$prefix$(& $emitInlines $cell.Inlines)</td>")
                    }
                    [void]$html.AppendLine('</tr>')
                }
                [void]$html.AppendLine('</tbody></table>')
            }
            'Image' {
                $assetPath = [string]$Block.Path
                $imagePath = $assetPath
                $imageFailure = $null
                $mediaType = $null
                if ($imagePath -notmatch '^https?://') {
                    if (-not [System.IO.Path]::IsPathRooted($imagePath)) {
                        $sourceDirectory = [System.IO.Path]::GetDirectoryName([string]$Block.SourceFile)
                        $imagePath = Join-Path $sourceDirectory $imagePath
                    }
                    $extension = [System.IO.Path]::GetExtension($imagePath).TrimStart('.').ToLowerInvariant()
                    $mediaType = switch ($extension) {
                        'png' { 'image/png' }
                        'jpg' { 'image/jpeg' }
                        'jpeg' { 'image/jpeg' }
                        'gif' { 'image/gif' }
                        'svg' { 'image/svg+xml' }
                        'webp' { 'image/webp' }
                        'bmp' { 'image/bmp' }
                        'ico' { 'image/x-icon' }
                        default { $null }
                    }
                    if (-not $mediaType) {
                        $imageFailure = 'has an unsupported image format'
                    } else {
                        try {
                            $bytes = [System.IO.File]::ReadAllBytes($imagePath)
                            if (& $testImageSignature $bytes $extension) {
                                $imagePath = "data:$mediaType;base64,$([Convert]::ToBase64String($bytes))"
                            } else {
                                $imageFailure = 'has unsupported or invalid image data'
                            }
                        } catch {
                            $imageFailure = "could not be read: $($_.Exception.Message)"
                        }
                    }
                }
                $alt = [System.Net.WebUtility]::HtmlEncode([string]$Block.AltText)
                if ($imageFailure) {
                    Write-Warning "Slide $($Block.SlideNumber) image '$assetPath' $imageFailure; using its alt-text placeholder."
                    $placeholder = if ($Block.IsDecorative) { 'Image unavailable' } else { $alt }
                    [void]$html.AppendLine("<div class=`"image-placeholder`">$placeholder</div>")
                } else {
                    $source = [System.Net.WebUtility]::HtmlEncode($imagePath)
                    $decorative = if ($Block.IsDecorative) { ' aria-hidden="true"' } else { '' }
                    [void]$html.AppendLine("<img src=`"$source`" alt=`"$alt`"$decorative>")
                }
            }
        }
        $html.ToString()
    }

    $emitBlocks = {
        param([object[]]$Blocks)

        $html = [System.Text.StringBuilder]::new()
        foreach ($block in $Blocks) {
            [void]$html.Append((& $emitBlock $block))
        }
        $html.ToString()
    }

    foreach ($slide in $SemanticSlides) {
        $type = [string]$slide.Type
        if ($IncludeSpeakerNotes.IsPresent) {
            [void]$document.AppendLine('<section class="page"><div class="slide-region">')
        }
        [void]$document.AppendLine("<section class=`"slide $($type.ToLowerInvariant())`" data-terminal-width=`"$TerminalWidth`" data-terminal-height=`"$TerminalHeight`">")
        if ($type -eq 'MultiColumn') {
            [void]$document.Append((& $emitBlocks $slide.Blocks))
            [void]$document.AppendLine('<div class="columns">')
            foreach ($column in $slide.Columns) {
                [void]$document.AppendLine('<div class="column">')
                [void]$document.Append((& $emitBlocks $column.Blocks))
                [void]$document.AppendLine('</div>')
            }
            [void]$document.AppendLine('</div>')
        } elseif ($type -eq 'Image') {
            [void]$document.AppendLine('<div class="image-layout"><div class="image-copy">')
            [void]$document.Append((& $emitBlocks @($slide.Blocks | Where-Object Type -ne 'Image')))
            [void]$document.AppendLine('</div><div class="image-asset">')
            [void]$document.Append((& $emitBlocks @($slide.Blocks | Where-Object Type -eq 'Image')))
            [void]$document.AppendLine('</div></div>')
        } else {
            [void]$document.Append((& $emitBlocks $slide.Blocks))
        }
        [void]$document.AppendLine('</section>')
        if ($IncludeSpeakerNotes.IsPresent) {
            $notes = & $emitNotes ([string]$slide.Notes)
            [void]$document.AppendLine("</div><div class=`"notes`">$notes</div></section>")
        }
    }

    if ($IncludeSpeakerNotes.IsPresent) {
        [void]$document.AppendLine('<script>(() => { const regions = Array.from(document.querySelectorAll(".notes")); const fits = size => { document.documentElement.style.setProperty("--notes-font-size", `${size}pt`); return regions.every(region => region.scrollHeight <= region.clientHeight + 1 && region.scrollWidth <= region.clientWidth + 1); }; let low = 0; let high = 110; while (low < high) { const middle = Math.ceil((low + high) / 2); if (fits(middle / 10)) { low = middle; } else { high = middle - 1; } } const size = (low / 10).toFixed(1); fits(Number(size)); document.documentElement.dataset.notesFontSize = size; })();</script>')
    }
    [void]$document.AppendLine('</body></html>')
    $document.ToString()
}
