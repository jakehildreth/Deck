function Assert-DeckPdfMargin {
    <#
    .SYNOPSIS
        Validates physical margins against the selected PDF page layout.
    .DESCRIPTION
        Rejects margins that leave no printable width or height before source
        reading, browser launch, or output creation begins.
    .PARAMETER PageSize
        The physical paper size, Letter or A4.
    .PARAMETER Margin
        The margin applied to every page edge, in in, mm, or pt.
    .PARAMETER IncludeSpeakerNotes
        Validates the portrait notes layout instead of landscape slides.
    .EXAMPLE
        Assert-DeckPdfMargin -PageSize Letter -Margin 0.5in
        Validates default landscape Letter margins.
    .EXAMPLE
        Assert-DeckPdfMargin -PageSize A4 -Margin 20mm -IncludeSpeakerNotes
        Validates portrait A4 notes margins.
    .EXAMPLE
        Assert-DeckPdfMargin -PageSize Letter -Margin 36pt
        Validates point-based landscape Letter margins.
    .OUTPUTS
        None.
    .NOTES
        Invalid printable geometry is an invocation-wide terminating error.
    #>
    [CmdletBinding()]
    param(
        [Parameter()]
        [ValidateSet('Letter', 'A4')]
        [string]$PageSize = 'Letter',

        [Parameter(Mandatory = $true)]
        [string]$Margin,

        [Parameter()]
        [switch]$IncludeSpeakerNotes
    )

    $marginMatch = [regex]::Match($Margin, '^\s*(?<value>(?:\d+(?:\.\d+)?|\.\d+))\s*(?<unit>in|mm|pt)\s*$')
    $marginValue = [double]::Parse($marginMatch.Groups['value'].Value, [System.Globalization.CultureInfo]::InvariantCulture)
    $marginInches = switch ($marginMatch.Groups['unit'].Value) {
        'mm' { $marginValue / 25.4 }
        'pt' { $marginValue / 72 }
        default { $marginValue }
    }
    $paperWidth = if ($PageSize -eq 'A4') { 210 / 25.4 } else { 8.5 }
    $paperHeight = if ($PageSize -eq 'A4') { 297 / 25.4 } else { 11 }
    $pageWidth = if ($IncludeSpeakerNotes.IsPresent) { $paperWidth } else { $paperHeight }
    $pageHeight = if ($IncludeSpeakerNotes.IsPresent) { $paperHeight } else { $paperWidth }
    if ($pageWidth -le 2 * $marginInches -or $pageHeight -le 2 * $marginInches) {
        $exception = [System.ArgumentException]::new('Margin leaves no printable page area.', 'Margin')
        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
            $exception,
            'DeckInvalidMargin',
            [System.Management.Automation.ErrorCategory]::InvalidArgument,
            $Margin
        )
        $PSCmdlet.ThrowTerminatingError($errorRecord)
    }
}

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

    .PARAMETER PageSize
        The physical paper size, Letter or A4.

    .PARAMETER TerminalWidth
        The virtual slide width in terminal columns.

    .PARAMETER TerminalHeight
        The virtual slide height in terminal rows.

    .PARAMETER Margin
        The physical margin applied to every page edge, in in, mm, or pt.

    .PARAMETER PrintFriendly
        Emits white slides with readable print colors.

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
        [ValidateSet('Letter', 'A4')]
        [string]$PageSize = 'Letter',

        [Parameter()]
        [ValidateRange(1, [int]::MaxValue)]
        [int]$TerminalWidth = 100,

        [Parameter()]
        [ValidateRange(1, [int]::MaxValue)]
        [int]$TerminalHeight = 30,

        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [ValidateScript({ $_ -match '^\s*(?:\d+(?:\.\d+)?|\.\d+)\s*(?:in|mm|pt)\s*$' })]
        [string]$Margin = '0.5in',

        [Parameter()]
        [switch]$PrintFriendly,

        [Parameter()]
        [switch]$IncludeSpeakerNotes
    )

    Import-Module PwshSpectreConsole -ErrorAction Stop

    $cssColor = {
        param([object]$Value, [string]$Fallback)

        $candidate = [string]$Value
        if ($candidate -match '^#[0-9a-fA-F]{3,8}$') {
            return $candidate.ToLowerInvariant()
        }
        if (-not [string]::IsNullOrWhiteSpace($candidate)) {
            $spectreColor = Get-SpectreColorFromSetting -ColorName $candidate -SettingName 'PDF'
            if ($spectreColor) {
                return '#{0:x2}{1:x2}{2:x2}' -f $spectreColor.R, $spectreColor.G, $spectreColor.B
            }
            if ($candidate -match '^[a-zA-Z]+$') {
                return $candidate.ToLowerInvariant()
            }
        }
        $Fallback
    }
    $background = & $cssColor $Settings.background 'black'
    $foreground = & $cssColor $Settings.foreground 'white'
    if ($PrintFriendly.IsPresent) {
        $background = 'white'
        $foreground = '#111111'
    }

    $borderColor = & $cssColor $Settings.border 'magenta'
    if ($PrintFriendly.IsPresent -and $borderColor -in @('white', '#ffffff', '#fff')) {
        $borderColor = $foreground
    }
    $borderStyleName = if ($Settings.borderStyle) { ([string]$Settings.borderStyle).ToLowerInvariant() } else { 'rounded' }
    $borderWidthCss = switch ($borderStyleName) {
        'heavy' { '4px' }
        'double' { '3px' }
        default { '2px' }
    }
    $borderStrokeCss = switch ($borderStyleName) {
        'none' { 'none' }
        'double' { 'double' }
        default { 'solid' }
    }
    $borderCss = "$borderWidthCss $borderStrokeCss $borderColor"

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
                    "<span data-accent=`"true`" style=`"color:$color`">$children</span>"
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
    $marginMatch = [regex]::Match($Margin, '^\s*(?<value>(?:\d+(?:\.\d+)?|\.\d+))\s*(?<unit>in|mm|pt)\s*$')
    $marginValue = [double]::Parse($marginMatch.Groups['value'].Value, [System.Globalization.CultureInfo]::InvariantCulture)
    $marginUnit = $marginMatch.Groups['unit'].Value
    $marginInches = switch ($marginUnit) {
        'mm' { $marginValue / 25.4 }
        'pt' { $marginValue / 72 }
        default { $marginValue }
    }
    $paperWidth = if ($PageSize -eq 'A4') { 210 / 25.4 } else { 8.5 }
    $paperHeight = if ($PageSize -eq 'A4') { 297 / 25.4 } else { 11 }
    $pageWidth = if ($pageOrientation -eq 'landscape') { $paperHeight } else { $paperWidth }
    $pageHeight = if ($pageOrientation -eq 'landscape') { $paperWidth } else { $paperHeight }
    Assert-DeckPdfMargin -PageSize $PageSize -Margin $Margin -IncludeSpeakerNotes:$IncludeSpeakerNotes
    $invariant = [System.Globalization.CultureInfo]::InvariantCulture
    $pageWidthCss = $pageWidth.ToString('0.########', $invariant)
    $pageHeightCss = $pageHeight.ToString('0.########', $invariant)
    $marginCss = $marginInches.ToString('0.########', $invariant)
    $normalizedMargin = "$($marginValue.ToString('0.########', $invariant))$marginUnit"
    $layoutClass = if ($IncludeSpeakerNotes.IsPresent) { 'notes-layout' } else { 'slide-layout' }
    $printClass = if ($PrintFriendly.IsPresent) { ' print-friendly' } else { '' }
    $figletWidth = [Math]::Max(1, $TerminalWidth - 8)
    [void]$document.AppendLine(":root { --page-width: ${pageWidthCss}in; --page-height: ${pageHeightCss}in; --page-margin: ${marginCss}in; }")
    [void]$document.AppendLine("@page { size: $PageSize $pageOrientation; margin: $normalizedMargin; }")
    [void]$document.AppendLine('html, body { margin: 0; padding: 0; background: white; }')
    [void]$document.AppendLine('body { font-family: "JetBrains Mono", "Cascadia Mono", "SFMono-Regular", Consolas, monospace; font-size: 14pt; line-height: 1.2; }')
    [void]$document.AppendLine('.slide-region { box-sizing: border-box; display: flex; align-items: center; justify-content: center; width: calc(var(--page-width) - 2 * var(--page-margin)); height: calc(var(--page-height) - 2 * var(--page-margin)); min-width: 0; min-height: 0; overflow: hidden; }')
    [void]$document.AppendLine('.slide-layout > .slide-region { break-after: page; } .slide-layout > .slide-region:last-child { break-after: auto; }')
    [void]$document.AppendLine(".slide-frame { position: relative; flex: none; background: $background; color: $foreground; }")
    # The border is an untransformed inset overlay so print rasterizers keep all four edges visible.
    [void]$document.AppendLine(".slide-border { position: absolute; top: 0; left: 0; width: 100%; height: 100%; box-sizing: border-box; pointer-events: none; z-index: 2; border: $borderCss; border-radius: 6px; }")
    [void]$document.AppendLine(".image-panel-border { position: absolute; box-sizing: border-box; pointer-events: none; z-index: 1; border: $borderCss; border-radius: 6px; }")
    [void]$document.AppendLine('.slide { box-sizing: border-box; position: absolute; top: 0; left: 0; display: flex; align-items: center; justify-content: center; padding: calc(var(--slide-advance, 0px) * 4); overflow: visible; transform-origin: top left; color: inherit; }')
    [void]$document.AppendLine('.slide-content { box-sizing: border-box; display: flex; flex-direction: column; align-items: flex-start; width: max-content; max-width: 100%; text-align: left; }')
    [void]$document.AppendLine('.slide-help, .slide-pagination { position: absolute; top: 0; z-index: 1; white-space: nowrap; }')
    [void]$document.AppendLine('.slide-help, .slide-pagination { left: 0; }')
    [void]$document.AppendLine('.page { box-sizing: border-box; display: grid; grid-template-rows: minmax(0, 45fr) minmax(0, 55fr); gap: 0.125in; width: calc(var(--page-width) - 2 * var(--page-margin)); height: calc(var(--page-height) - 2 * var(--page-margin)); break-after: page; }')
    [void]$document.AppendLine('.page:last-child { break-after: auto; } .page > .slide-region { width: 100%; height: 100%; }')
    [void]$document.AppendLine('.notes { box-sizing: border-box; min-height: 0; overflow: hidden; color: #111111; font-size: var(--notes-font-size, 11pt); line-height: 1.2; white-space: pre-wrap; } .notes a { color: inherit; }')
    [void]$document.AppendLine('.print-friendly .faded, .print-friendly .faded * { color: #666666 !important; }')
    [void]$document.AppendLine('h1 { font-size: 32pt; color: var(--h1-color); } h2 { font-size: 28pt; color: var(--h2-color); } h3 { font-size: 22pt; color: var(--h3-color); }')
    [void]$document.AppendLine('pre.figlet { margin: 0; font-size: 12pt; line-height: 1.2; white-space: pre; text-align: left; }')
    [void]$document.AppendLine('.line { min-height: 0.9em; white-space: pre-wrap; } .bullet { padding-left: 1em; }')
    [void]$document.AppendLine("pre { white-space: pre-wrap; } .code-panel { position: relative; padding: 0.5em 1em; border: 1px solid currentColor; border-radius: 6px; } .code-panel.has-language { margin-top: 0.9em; } .code-panel pre { margin: 0; } .code-language { position: absolute; top: -0.45em; left: 0.75em; padding: 0 0.35em; background: $background; } code { font-family: inherit; } a { color: inherit; }")
    [void]$document.AppendLine('table { border-collapse: separate; border-spacing: 0; border: 1px solid currentColor; border-radius: 6px; overflow: hidden; } th, td { border-right: 1px solid currentColor; border-bottom: 1px solid currentColor; padding: 0.2em 0.5em; text-align: left; } th:last-child, td:last-child { border-right: 0; } tbody tr:last-child td { border-bottom: 0; }')
    [void]$document.AppendLine('.columns { display: grid; grid-auto-flow: column; grid-auto-columns: 1fr; gap: 1em; }')
    [void]$document.AppendLine('.slide.image .slide-content { width: 100%; height: 100%; }')
    [void]$document.AppendLine('.image-layout { display: grid; grid-template-columns: 3fr 2fr; gap: 1em; align-items: stretch; height: 100%; }')
    [void]$document.AppendLine('.image-copy { box-sizing: border-box; display: flex; align-items: center; min-width: 0; height: 100%; padding: 1em; } .image-copy-content { display: flex; flex-direction: column; justify-content: center; width: 100%; height: 100%; }')
    [void]$document.AppendLine('.image-asset { box-sizing: border-box; display: flex; align-items: center; justify-content: center; min-width: 0; height: 100%; padding: 1em; }')
    [void]$document.AppendLine('img { display: block; max-width: 100%; max-height: 100%; width: auto; height: auto; object-fit: contain; } .image-asset img { width: 100%; height: 100%; }')
    [void]$document.AppendLine('.image-placeholder { box-sizing: border-box; width: 100%; padding: 1em; border: 1px dashed currentColor; text-align: center; }')
    [void]$document.AppendLine("</style></head><body class=`"$layoutClass$printClass`">")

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
                $fontPath = Resolve-DeckFigletFontPath -Setting $slideSettings["h$level"] -Level $level
                $figletGroups = if ($fontPath) {
                    @(New-DeckFigletRows -Text (ConvertTo-DeckSemanticLiteral -Inlines $Block.Inlines) -FontPath $fontPath -MaxWidth $figletWidth -AsGroups)
                } else {
                    @()
                }
                if ($figletGroups.Count -gt 0) {
                    $inlineColor = Get-DeckSemanticInlineColor -Inlines $Block.Inlines
                    $colorName = if ($inlineColor) {
                        $inlineColor
                    } elseif ($slideSettings["h${level}Color"]) {
                        $slideSettings["h${level}Color"]
                    } else {
                        $slideForeground
                    }
                    $headingColor = & $cssColor $colorName $slideForeground
                    $label = [System.Net.WebUtility]::HtmlEncode((($Block.Inlines | ForEach-Object { $_.Text }) -join ''))
                    foreach ($figletGroup in $figletGroups) {
                        $rows = [System.Net.WebUtility]::HtmlEncode($figletGroup)
                        [void]$html.AppendLine("<pre class=`"figlet`" data-accent=`"true`" aria-label=`"$label`" style=`"color:$headingColor;align-self:center`">$rows</pre>")
                    }
                } else {
                    [void]$html.AppendLine("<h$level data-accent=`"true`">$content</h$level>")
                }
            }
            'Text' {
                foreach ($line in $Block.Lines) {
                    if (-not $line.IsVisible) { continue }
                    $content = & $emitInlines $line.Inlines
                    $prefix = if ($line.Bullet) { '• ' } else { '' }
                    $class = if ($line.Bullet) { 'line bullet' } else { 'line' }
                    if ($line.IsFaded) { $class += ' faded' }
                    $indentation = [System.Net.WebUtility]::HtmlEncode([string]$line.Indentation)
                    [void]$html.AppendLine("<div class=`"$class`">$indentation$prefix$content</div>")
                }
            }
            'Code' {
                $language = [System.Net.WebUtility]::HtmlEncode([string]$Block.Language)
                $languageLabel = if ($language) { "<span class=`"code-language`">$language</span>" } else { '' }
                $panelClass = if ($language) { 'code-panel has-language' } else { 'code-panel' }
                [void]$html.AppendLine("<div class=`"$panelClass`">$languageLabel<pre><code>")
                if ($Block.IsHighlighted -and $Block.Lines.Count -gt 0) {
                    foreach ($line in $Block.Lines) {
                        foreach ($token in $line.Tokens) {
                            $tokenText = [System.Net.WebUtility]::HtmlEncode([string]$token.Text)
                            $styles = [System.Collections.Generic.List[string]]::new()
                            if ($token.Foreground) {
                                [void]$styles.Add("color:$(& $cssColor $token.Foreground $foreground)")
                            }
                            if ($token.Background -and -not $PrintFriendly.IsPresent) {
                                [void]$styles.Add("background-color:$(& $cssColor $token.Background 'transparent')")
                            }
                            if ($token.Decoration) {
                                $decoration = ([string]$token.Decoration).Replace('strikethrough', 'line-through')
                                [void]$styles.Add("text-decoration:$decoration")
                            }
                            if ($styles.Count -gt 0) {
                                $accent = if ($token.Foreground) { ' data-accent="true"' } else { '' }
                                $tokenText = "<span$accent style=`"$($styles -join ';')`">$tokenText</span>"
                            }
                            if ($token.Url) {
                                $tokenUrl = [System.Net.WebUtility]::HtmlEncode([string]$token.Url)
                                $tokenText = "<a href=`"$tokenUrl`">$tokenText</a>"
                            }
                            [void]$html.Append($tokenText)
                        }
                        [void]$html.AppendLine()
                    }
                } else {
                    $content = [System.Net.WebUtility]::HtmlEncode([string]$Block.Content)
                    [void]$html.Append($content)
                }
                [void]$html.AppendLine('</code></pre></div>')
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
                $sourceFile = [string]$Block.SourceFile
                if ($imagePath -notmatch '^https?://' -and $sourceFile -match '^https?://') {
                    $imagePath = [System.Uri]::new([System.Uri]$sourceFile, $imagePath).AbsoluteUri
                }
                $isRemoteImage = $imagePath -match '^https?://'
                if (-not $isRemoteImage -and -not [System.IO.Path]::IsPathRooted($imagePath)) {
                    $sourceDirectory = [System.IO.Path]::GetDirectoryName($sourceFile)
                    $imagePath = Join-Path $sourceDirectory $imagePath
                }
                $extensionPath = if ($isRemoteImage) { ([System.Uri]$imagePath).AbsolutePath } else { $imagePath }
                $extension = [System.IO.Path]::GetExtension($extensionPath).TrimStart('.').ToLowerInvariant()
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
                        if ($isRemoteImage) {
                            $webClient = [System.Net.WebClient]::new()
                            try {
                                $bytes = $webClient.DownloadData($imagePath)
                            } finally {
                                $webClient.Dispose()
                            }
                        } else {
                            $bytes = [System.IO.File]::ReadAllBytes($imagePath)
                        }
                        if (& $testImageSignature $bytes $extension) {
                            $imagePath = "data:$mediaType;base64,$([Convert]::ToBase64String($bytes))"
                        } else {
                            $imageFailure = 'has unsupported or invalid image data'
                        }
                    } catch {
                        $imageFailure = "could not be read: $($_.Exception.Message)"
                    }
                }
                $alt = [System.Net.WebUtility]::HtmlEncode([string]$Block.AltText)
                if ($imageFailure) {
                    Write-Warning "Slide $($Block.SlideNumber) image '$assetPath' $imageFailure; using its alt-text placeholder."
                    $placeholder = if ($Block.IsDecorative) { 'Image unavailable' } else { $alt }
                    [void]$html.AppendLine("<div class=`"image-placeholder`">$placeholder</div>")
                } else {
                    $source = [System.Net.WebUtility]::HtmlEncode($imagePath)
                    $assetIdentity = [System.Net.WebUtility]::HtmlEncode($assetPath)
                    $decorative = if ($Block.IsDecorative) { ' aria-hidden="true"' } else { '' }
                    [void]$html.AppendLine("<img src=`"$source`" alt=`"$alt`" data-slide-number=`"$($Block.SlideNumber)`" data-asset-path=`"$assetIdentity`"$decorative>")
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

    $slideIndex = 0
    foreach ($slide in $SemanticSlides) {
        $type = [string]$slide.Type
        $slideSettings = if ($slide.PSObject.Properties['Settings'] -and $slide.Settings) { $slide.Settings } else { $Settings }
        $slideForeground = if ($PrintFriendly.IsPresent) { '#111111' } else { & $cssColor $slideSettings.foreground $foreground }
        $headingStyles = foreach ($level in 1..3) {
            $configuredColor = $slideSettings["h${level}Color"]
            $headingColor = if ($configuredColor) { & $cssColor $configuredColor $slideForeground } else { $slideForeground }
            "--h$level-color`: $headingColor"
        }
        if ($IncludeSpeakerNotes.IsPresent) {
            [void]$document.AppendLine('<section class="page"><div class="slide-region"><div class="slide-frame">')
        } else {
            [void]$document.AppendLine('<div class="slide-region"><div class="slide-frame">')
        }
        [void]$document.AppendLine("<section class=`"slide $($type.ToLowerInvariant())`" data-terminal-width=`"$TerminalWidth`" data-terminal-height=`"$TerminalHeight`" style=`"$($headingStyles -join '; ')`">")
        [void]$document.AppendLine('<div class="slide-content">')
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
            [void]$document.AppendLine('<div class="image-layout"><div class="image-copy"><div class="image-copy-content">')
            [void]$document.Append((& $emitBlocks @($slide.Blocks | Where-Object Type -ne 'Image')))
            [void]$document.AppendLine('</div></div><div class="image-asset">')
            [void]$document.Append((& $emitBlocks @($slide.Blocks | Where-Object Type -eq 'Image')))
            [void]$document.AppendLine('</div></div>')
        } else {
            [void]$document.Append((& $emitBlocks $slide.Blocks))
        }
        [void]$document.AppendLine('</div>')
        [void]$document.AppendLine('</section>')
        if ($type -eq 'Image') {
            [void]$document.AppendLine('<div class="image-panel-border image-copy-border" aria-hidden="true"></div>')
            [void]$document.AppendLine('<div class="image-panel-border image-asset-border" aria-hidden="true"></div>')
        }
        if ($slideIndex -eq 0) {
            $helpColor = if ($PrintFriendly.IsPresent) { '#666666' } else { '#5f5f5f' }
            [void]$document.AppendLine("<div class=`"slide-help`" style=`"color:$helpColor`">press ? for help</div>")
        } elseif ($slideSettings.pagination -eq $true) {
            $pagination = Format-PaginationText -CurrentSlide ($slideIndex + 1) -TotalSlides $SemanticSlides.Count -Style ([string]$slideSettings.paginationStyle)
            $pagination = [System.Net.WebUtility]::HtmlEncode($pagination)
            [void]$document.AppendLine("<div class=`"slide-pagination`" style=`"color:$borderColor`">$pagination</div>")
        }
        [void]$document.AppendLine('<div class="slide-border" aria-hidden="true"></div>')
        if ($IncludeSpeakerNotes.IsPresent) {
            $notes = & $emitNotes ([string]$slide.Notes)
            [void]$document.AppendLine("</div></div><div class=`"notes`">$notes</div></section>")
        } else {
            [void]$document.AppendLine('</div></div>')
        }
        $slideIndex++
    }

    if ($PrintFriendly.IsPresent) {
        $printFriendlyScript = @'
<script>(() => {
    const luminance = rgb => {
        const channels = rgb.map(channel => {
            const value = channel / 255;
            return value <= 0.04045 ? value / 12.92 : Math.pow((value + 0.055) / 1.055, 2.4);
        });
        return 0.2126 * channels[0] + 0.7152 * channels[1] + 0.0722 * channels[2];
    };
    const contrast = rgb => 1.05 / (luminance(rgb) + 0.05);
    const rgbToHsl = rgb => {
        const values = rgb.map(channel => channel / 255);
        const maximum = Math.max(...values);
        const minimum = Math.min(...values);
        const lightness = (maximum + minimum) / 2;
        const delta = maximum - minimum;
        if (delta === 0) return [0, 0, lightness];
        const saturation = delta / (1 - Math.abs(2 * lightness - 1));
        let hue;
        if (maximum === values[0]) hue = 60 * (((values[1] - values[2]) / delta) % 6);
        else if (maximum === values[1]) hue = 60 * ((values[2] - values[0]) / delta + 2);
        else hue = 60 * ((values[0] - values[1]) / delta + 4);
        return [hue < 0 ? hue + 360 : hue, saturation, lightness];
    };
    const hslToRgb = hsl => {
        const [hue, saturation, lightness] = hsl;
        const chroma = (1 - Math.abs(2 * lightness - 1)) * saturation;
        const section = hue / 60;
        const intermediate = chroma * (1 - Math.abs(section % 2 - 1));
        const values = section < 1 ? [chroma, intermediate, 0]
            : section < 2 ? [intermediate, chroma, 0]
            : section < 3 ? [0, chroma, intermediate]
            : section < 4 ? [0, intermediate, chroma]
            : section < 5 ? [intermediate, 0, chroma]
            : [chroma, 0, intermediate];
        const match = lightness - chroma / 2;
        return values.map(value => Math.round((value + match) * 255));
    };
    for (const element of document.querySelectorAll('[data-accent]')) {
        const components = getComputedStyle(element).color.match(/[\d.]+/g).map(Number);
        const alpha = components.length > 3 ? components[3] : 1;
        const channels = components.slice(0, 3).map(channel => Math.round(channel * alpha + 255 * (1 - alpha)));
        if (contrast(channels) >= 4.5) continue;
        const [hue, saturation, lightness] = rgbToHsl(channels);
        let low = 0;
        let high = lightness;
        for (let iteration = 0; iteration < 20; iteration++) {
            const middle = (low + high) / 2;
            if (contrast(hslToRgb([hue, saturation, middle])) >= 4.6) low = middle;
            else high = middle;
        }
        element.style.color = `rgb(${hslToRgb([hue, saturation, low]).join(',')})`;
    }
})();</script>
'@
        [void]$document.AppendLine($printFriendlyScript)
    }

    $layoutScript = @'
<script>window.deckLayout = (async () => {
    const imageFailures = [];
    await Promise.all(Array.from(document.images).map(image => {
        const validate = () => {
            if (image.naturalWidth > 0) return;
            const failure = { slideNumber: image.dataset.slideNumber, assetPath: image.dataset.assetPath };
            imageFailures.push(failure);
            const placeholder = document.createElement('div');
            placeholder.className = 'image-placeholder';
            placeholder.textContent = image.alt || 'Image unavailable';
            if (image.getAttribute('aria-hidden') === 'true') placeholder.setAttribute('aria-hidden', 'true');
            image.replaceWith(placeholder);
        };
        if (image.complete) {
            validate();
            return Promise.resolve();
        }
        return new Promise(resolve => {
            image.addEventListener('load', () => { validate(); resolve(); }, { once: true });
            image.addEventListener('error', () => { validate(); resolve(); }, { once: true });
        });
    }));
    document.documentElement.dataset.imageFailures = JSON.stringify(imageFailures);
    const slides = Array.from(document.querySelectorAll('.slide'));
    const context = document.createElement('canvas').getContext('2d');
    for (const slide of slides) {
        const style = getComputedStyle(slide);
        context.font = `${style.fontStyle} ${style.fontWeight} ${style.fontSize} ${style.fontFamily}`;
        const advance = context.measureText('M').width;
        const lineHeight = parseFloat(style.lineHeight);
        const width = Number(slide.dataset.terminalWidth) * advance;
        const height = Number(slide.dataset.terminalHeight) * lineHeight;
        slide.style.width = `${width}px`;
        slide.style.height = `${height}px`;
        slide.dataset.canvasWidth = String(width);
        slide.dataset.canvasHeight = String(height);
    }
    // One uniform four-column inset mirrors the terminal panel padding on every slide type.
    const paddingReference = slides.length > 0 ? slides[0] : document.body;
    const referenceStyle = getComputedStyle(paddingReference);
    context.font = `${referenceStyle.fontStyle} ${referenceStyle.fontWeight} ${referenceStyle.fontSize} ${referenceStyle.fontFamily}`;
    const slideAdvance = context.measureText('M').width;
    document.documentElement.style.setProperty('--slide-advance', `${slideAdvance}px`);
    const overflow = slides.flatMap((slide, index) => {
        const style = getComputedStyle(slide);
        const content = slide.querySelector('.slide-content');
        const availableWidth = Number(slide.dataset.canvasWidth) - parseFloat(style.paddingLeft) - parseFloat(style.paddingRight);
        const availableHeight = Number(slide.dataset.canvasHeight) - parseFloat(style.paddingTop) - parseFloat(style.paddingBottom);
        return content.scrollWidth > availableWidth + 1 || content.scrollHeight > availableHeight + 1
            ? [`Slide ${index + 1} overflows its ${slide.dataset.terminalWidth} by ${slide.dataset.terminalHeight} virtual canvas.`]
            : [];
    });
    if (overflow.length > 0) {
        document.documentElement.dataset.slideOverflow = overflow.join(' ');
        return;
    }
    for (const region of document.querySelectorAll('.slide-region')) {
        const frame = region.querySelector('.slide-frame');
        const slide = region.querySelector('.slide');
        const width = Number(slide.dataset.canvasWidth);
        const height = Number(slide.dataset.canvasHeight);
        const scale = Math.min(region.clientWidth / width, region.clientHeight / height);
        frame.style.width = `${width * scale}px`;
        frame.style.height = `${height * scale}px`;
        if (slide.classList.contains('image')) {
            const slideRect = slide.getBoundingClientRect();
            for (const [panelSelector, borderSelector] of [['.image-copy', '.image-copy-border'], ['.image-asset', '.image-asset-border']]) {
                const panelRect = slide.querySelector(panelSelector).getBoundingClientRect();
                const border = frame.querySelector(borderSelector);
                border.style.left = `${(panelRect.left - slideRect.left) * scale}px`;
                border.style.top = `${(panelRect.top - slideRect.top) * scale}px`;
                border.style.width = `${panelRect.width * scale}px`;
                border.style.height = `${panelRect.height * scale}px`;
            }
        }
        slide.style.transform = `scale(${scale})`;
        const style = getComputedStyle(slide);
        for (const chrome of frame.querySelectorAll('.slide-help, .slide-pagination')) {
            chrome.style.fontSize = `${parseFloat(style.fontSize) * scale}px`;
            chrome.style.lineHeight = `${parseFloat(style.lineHeight) * scale}px`;
            chrome.style.left = `${slideAdvance * scale}px`;
            if (chrome.classList.contains('slide-pagination')) {
                chrome.style.left = `${width * scale - slideAdvance * scale - chrome.offsetWidth}px`;
            }
        }
    }
    document.documentElement.dataset.layoutReady = 'true';
})();</script>
'@
    [void]$document.AppendLine($layoutScript)

    if ($IncludeSpeakerNotes.IsPresent) {
        [void]$document.AppendLine('<script>(() => { const regions = Array.from(document.querySelectorAll(".notes")); const fits = size => { document.documentElement.style.setProperty("--notes-font-size", `${size}pt`); return regions.every(region => region.scrollHeight <= region.clientHeight + 1 && region.scrollWidth <= region.clientWidth + 1); }; let low = 0; let high = 110; while (low < high) { const middle = Math.ceil((low + high) / 2); if (fits(middle / 10)) { low = middle; } else { high = middle - 1; } } const size = (low / 10).toFixed(1); fits(Number(size)); document.documentElement.dataset.notesFontSize = size; })();</script>')
    }
    [void]$document.AppendLine('</body></html>')
    $document.ToString()
}
