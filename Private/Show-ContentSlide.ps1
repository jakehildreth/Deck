function Show-ContentSlide {
    <#
    .SYNOPSIS
        Renders a content slide with optional header and body text.

    .DESCRIPTION
        Displays a content slide with an optional heading (H1, H2, or H3) rendered
        as figlet text, followed by body content with full markdown formatting,
        code blocks, tables, images, and progressive bullet support.

        Heading levels are detected from the markdown source:
        - # heading uses the h1 font and h1Color settings
        - ## heading uses the h2 font and h2Color settings
        - ### heading uses the h3 font and h3Color settings (default: mini font)

        Body content is parsed into segments (text, code blocks, tables, images)
        and rendered in order. Progressive bullets (*) are filtered based on the
        VisibleBullets parameter, revealing one at a time during navigation.

    .PARAMETER Slide
        The slide object containing the content to render. Must include Content property
        with the markdown text and Number property for identification.

    .PARAMETER SemanticSlide
        The shared semantic content model to render. Slide may also be supplied to
        retain source metadata and navigation measurements.

    .PARAMETER Settings
        The presentation settings hashtable containing:
        - foreground: Default text color
        - background: Slide background color
        - border: Border color
        - borderStyle: Border style (rounded, square, double, heavy, none)
        - h1, h2, h3: Font names for #, ##, ### headings
        - h1Color, h2Color, h3Color: Optional color overrides per heading level

    .PARAMETER IsFirstSlide
        Shows the first-slide help hint.

    .PARAMETER VisibleBullets
        The number of progressive bullets (*) to reveal. Use this to implement step-by-step
        bullet reveal during presentation navigation. Default is [int]::MaxValue (all bullets shown).

        Only affects lines starting with '* ' (asterisk bullets). Regular bullets starting
        with '- ' (dash bullets) are always shown.

    .PARAMETER CurrentSlide
        The current slide number for pagination display. Default is 1.

    .PARAMETER TotalSlides
        The total number of slides in the presentation for pagination. Default is 1.

    .EXAMPLE
        Show-ContentSlide -Slide $slideObject -Settings $settings

        Renders a content slide with all bullets visible using presentation settings.

    .EXAMPLE
        Show-ContentSlide -Slide $slideObject -Settings $settings -VisibleBullets 2

        Renders a content slide showing only the first 2 progressive bullets.
        Additional bullets are hidden until navigation reveals them.

    .EXAMPLE
        $slide = [PSCustomObject]@{
            Number = 3
            Content = @'
### Features

* First feature (progressive)
* Second feature (progressive)
- Always visible bullet

```powershell
Get-Process | Select-Object Name
```
'@
        }
        Show-ContentSlide -Slide $slide -Settings $settings -VisibleBullets 1

        Demonstrates progressive bullet reveal with code block. Only first * bullet
        is visible, while - bullet and code block always appear.

    .OUTPUTS
        None. Renders directly to the terminal console using PwshSpectreConsole.

    .NOTES
        Bullet Reveal Mechanism:
        - Progressive bullets (*): Revealed one at a time based on VisibleBullets
        - Regular bullets (-): Always displayed immediately
        - Code blocks and images: Never filtered, always visible

        Heading Color Support:
        - Inline color tags: <red>Heading</red> or <span style="color:red">Heading</span>
        - Frontmatter override: h3Color setting in YAML
        - Fallback: Uses foreground color from settings

        Content Parsing:
        - Content blocks, inline formatting, links, and reveal state come from the shared semantic model
        - Spectre markup and renderables are constructed only by this terminal adapter
        - Code blocks carry semantic tokens or plain-text fallback
        - Images rendered inline when supported by terminal

        Font Aliases:
        - h3, headerFont, h3Font all map to the same font setting
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param(
        [Parameter(Mandatory = $true, ParameterSetName = 'Content')]
        [Parameter(ParameterSetName = 'Semantic')]
        [PSCustomObject]$Slide,

        [Parameter(Mandatory = $true, ParameterSetName = 'Semantic')]
        [PSCustomObject]$SemanticSlide,

        [Parameter(Mandatory = $true)]
        [hashtable]$Settings,

        [Parameter()]
        [switch]$IsFirstSlide,

        [Parameter(Mandatory = $false)]
        [int]$VisibleBullets = [int]::MaxValue,

        [Parameter(Mandatory = $false)]
        [int]$CurrentSlide = 1,

        [Parameter(Mandatory = $false)]
        [int]$TotalSlides = 1
    )

    begin {
        Write-Verbose "Rendering content slide #$($Slide.Number)"
    }

    process {
        try {
            if ($PSCmdlet.ParameterSetName -eq 'Content') {
                $SemanticSlide = ConvertTo-DeckSemanticSlide -Slide $Slide -VisibleBullets $VisibleBullets -Settings $Settings
            }
            if (-not $SemanticSlide -or $SemanticSlide.Type -ne 'Content') {
                throw 'Content slide could not be represented by the semantic model'
            }

            # Get terminal dimensions
            $dimensions = Get-TerminalDimension
            $windowWidth = $dimensions.Width
            $windowHeight = $dimensions.Height

            $heading = $SemanticSlide.Blocks | Where-Object Type -eq 'Heading' | Select-Object -First 1
            $hasHeader = $null -ne $heading
            $headerText = $null
            $headingColor = $null
            $headingLevel = 3
            if ($hasHeader) {
                $headingLevel = $heading.Level
                $headerText = ConvertTo-DeckSemanticLiteral -Inlines $heading.Inlines
                $headingColor = Get-DeckSemanticInlineColor -Inlines $heading.Inlines
                Write-Verbose "  Header (H$headingLevel): $headerText"
            }

            $bodyContent = $SemanticSlide.BodySource
            $bodyBlocks = @($SemanticSlide.Blocks | Where-Object Type -ne 'Heading')
            $fade = Resolve-FadeStyle -Settings $Settings

            if ($Slide -and $bodyContent) {
                if (-not $Slide.PSObject.Properties['TotalProgressiveBullets']) {
                    $memberParameters = @{
                        InputObject = $Slide
                        NotePropertyName = 'TotalProgressiveBullets'
                        NotePropertyValue = $SemanticSlide.RevealState.TotalProgressiveBullets
                        Force = $true
                    }
                    Add-Member @memberParameters
                }

                # Store the full content height for consistent vertical alignment
                if (-not $Slide.PSObject.Properties['FullContentHeight']) {
                    $fullText = [Spectre.Console.Text]::new($bodyContent)
                    $fullSize = Get-SpectreRenderableSize -Renderable $fullText -ContainerWidth $windowWidth
                    $memberParameters = @{
                        InputObject = $Slide
                        NotePropertyName = 'FullContentHeight'
                        NotePropertyValue = $fullSize.Height
                        Force = $true
                    }
                    Add-Member @memberParameters
                }

                # Store the max line length of all content for consistent horizontal alignment
                if (-not $Slide.PSObject.Properties['MaxLineLength']) {
                    $lines = $bodyContent -split "`r?`n"
                    # Strip HTML color tags before measuring length (rendered length, not raw)
                    $maxLength = ($lines |
                        ForEach-Object {
                        # Remove <colorname>text</colorname> tags
                        $stripped = $_ -replace '<([a-zA-Z][a-zA-Z0-9]*)>(.*?)</\1>', '$2'
                        # Remove <span style="color:colorname">text</span> tags
                        $stripped = $stripped -replace
                            '<span\s+style=[''"]color:\s*([a-zA-Z][a-zA-Z0-9]*)[''"]>(.*?)</span>', '$2'
                        $stripped.Length
                    } |
                        Measure-Object -Maximum).Maximum
                    $memberParameters = @{
                        InputObject = $Slide
                        NotePropertyName = 'MaxLineLength'
                        NotePropertyValue = $maxLength
                        Force = $true
                    }
                    Add-Member @memberParameters
                }
            }

            # Get border and colors
            $borderInfo = Get-BorderStyleFromSetting -Settings $Settings
            $headingLevelKey = if ($hasHeader) { "h$headingLevel" } else { 'h3' }
            $colorSettingKey = "${headingLevelKey}Color"
            $colorName = if ($hasHeader -and $headingColor) {
                $headingColor
            } elseif ($Settings[$colorSettingKey]) {
                $Settings[$colorSettingKey]
            } else {
                $Settings.foreground
            }
            $figletColor = Get-SpectreColorFromSetting -ColorName $colorName -SettingName 'Figlet'

            # Build the renderable content
            $renderables = [System.Collections.Generic.List[object]]::new()

            # Add header figlet if present
            if ($hasHeader) {
                # Create header figlet with optional font from settings
                $figletParams = @{
                    Text = $headerText
                    Color = $figletColor
                    Justification = 'Center'
                }
                $fontPath = Resolve-DeckHeadingFont -HeadingLevel $headingLevel -Settings $Settings
                if ($fontPath) {
                    $figletParams['FontPath'] = $fontPath
                    Write-Verbose "  Using $headingLevelKey font: $fontPath"
                }
                $figlet = New-FigletText @figletParams
                $renderables.Add($figlet)
            }

            # Add body content with code block and image support
            if ($bodyContent) {
                foreach ($segment in $bodyBlocks) {
                    if ($segment.Type -eq 'Code') {
                        # Render code block in a panel with syntax highlighting
                        Write-Verbose "  Code block: $($segment.Language)"

                        $centeredCodePanel = New-CodeBlockPanel -SemanticBlock $segment -Centered
                        $renderables.Add($centeredCodePanel)
                    } elseif ($segment.Type -eq 'Image') {
                        # Render image
                        Write-Verbose "  Image: $($segment.Path)"

                        try {
                            # Resolve relative paths
                            $imagePath = $segment.Path
                            if (-not [System.IO.Path]::IsPathRooted($imagePath)) {
                                $markdownDir = Split-Path -Parent $Slide.SourceFile
                                $imagePath = Join-Path -Path $markdownDir -ChildPath $imagePath
                            }

                            # Auto-size to 80% of available width (account for panel padding)
                            $availableWidth = $windowWidth - 8
                            $maxWidth = [math]::Floor($availableWidth * 0.8)
                            $image = Get-SpectreImage -ImagePath $imagePath -MaxWidth $maxWidth

                            # Center the image
                            $centeredImage = Format-SpectreAligned -Data $image -HorizontalAlignment Center
                            $renderables.Add($centeredImage)

                        } catch {
                            # Show alt text in a styled box on failure
                            Write-Warning "Failed to load image: $($segment.Path) - $($_.Exception.Message)"

                            $altText = if ($segment.AltText) { $segment.AltText } else { "Image not available" }
                            $escapedAltText = [Spectre.Console.Markup]::Escape($altText)
                            $errorMarkup = [Spectre.Console.Markup]::new("[yellow]$escapedAltText[/]")

                            $errorPanel = [Spectre.Console.Panel]::new($errorMarkup)
                            $errorPanel.Border = [Spectre.Console.BoxBorder]::Rounded
                            $errorPanel.Header = [Spectre.Console.PanelHeader]::new("Image Failed")
                            $errorPanel.Padding = [Spectre.Console.Padding]::new(2, 1, 2, 1)

                            $centeredError = Format-SpectreAligned -Data $errorPanel -HorizontalAlignment Center
                            $renderables.Add($centeredError)
                        }
                    } elseif ($segment.Type -eq 'Table') {
                        # Render markdown table via Format-SpectreTable
                        Write-Verbose '  Table detected'
                        $tableRenderable = New-TableRenderable -SemanticTable $segment -Centered
                        $renderables.Add($tableRenderable)
                    } else {
                        # Render text content with centering
                        $lines = @($segment.Lines)

                        # Use stored max line length for consistent alignment during bullet reveal
                        if ($Slide -and $Slide.PSObject.Properties['MaxLineLength']) {
                            $maxLineLength = $Slide.MaxLineLength
                        } else {
                            $maxLineLength = ($lines.Source | Measure-Object -Property Length -Maximum).Maximum
                        }

                        # Calculate padding to center the block within the panel
                        $availableWidth = $windowWidth - 8  # Account for panel padding (4 left + 4 right)
                        $leftPadding = [math]::Max(0, [math]::Floor(($availableWidth - $maxLineLength) / 2))

                        $convertedLines = @(ConvertTo-DeckSemanticTextLine -Lines $lines -FadeColor $fade.Color)
                        # Rebuild content with padding
                        $paddedLines = $convertedLines |
                            ForEach-Object {
                            (" " * $leftPadding) + $_
                        }
                        $paddedContent = $paddedLines -join "`n"

                        # Create markup text instead of plain text to support formatting
                        $text = [Spectre.Console.Markup]::new($paddedContent)
                        $renderables.Add($text)
                    }
                }
            }

            # Combine renderables into a Rows layout
            $rows = [Spectre.Console.Rows]::new([object[]]$renderables.ToArray())

            # Measure the actual height of the rendered content
            # (blank placeholder lines maintain consistent height for progressive bullets)
            # Account for horizontal padding (4 left + 4 right = 8 total)
            $availableWidth = $windowWidth - 8
            $contentSize = Get-SpectreRenderableSize -Renderable $rows -ContainerWidth $availableWidth
            $actualContentHeight = $contentSize.Height

            # Calculate padding - be more conservative with bottom padding for images
            # Sixel images may need extra space that isn't accounted for in the size calculation
            $borderHeight = 2
            $remainingSpace = $windowHeight - $actualContentHeight - $borderHeight

            # If slide contains images, reduce bottom padding slightly to prevent cutoff
            $hasImages = $bodyBlocks | Where-Object { $_.Type -eq 'Image' }
            if ($hasImages) {
                # Add buffer for image rendering
                $remainingSpace = $remainingSpace - 1
            }

            $topPadding = [math]::Max(0, [math]::Ceiling($remainingSpace / 2.0))
            $bottomPadding = [math]::Max(1, $remainingSpace - $topPadding)

            Write-Verbose ("  Content height: $actualContentHeight, top padding: $topPadding, " +
                "bottom padding: $bottomPadding")

            # Create panel with internal padding
            $panel = [Spectre.Console.Panel]::new($rows)
            $panel.Expand = $true
            $panel.Padding = [Spectre.Console.Padding]::new(4, $topPadding, 4, $bottomPadding)

            # Add border style and color
            if ($borderInfo.Style) {
                $panel.Border = [Spectre.Console.BoxBorder]::$($borderInfo.Style)
            }
            if ($borderInfo.Color) {
                $panel.BorderStyle = [Spectre.Console.Style]::new($borderInfo.Color)
            }

            # Add help text header for first slide, otherwise pagination
            if ($IsFirstSlide.IsPresent) {
                $panel.Header = [Spectre.Console.PanelHeader]::new("[grey39]press ? for help[/]")
            } elseif ($Settings.pagination -eq $true) {
                $paginationParams = @{
                    CurrentSlide = $CurrentSlide
                    TotalSlides = $TotalSlides
                    Style = $Settings.paginationStyle
                }
                if ($borderInfo.Color) {
                    $paginationParams['Color'] = $borderInfo.Color
                }
                $paginationText = Format-PaginationText @paginationParams
                $panel.Header = [Spectre.Console.PanelHeader]::new($paginationText)
                $panel.Header.Justification = [Spectre.Console.Justify]::Right
            }

            # Render panel
            Out-SpectreHost $panel
        } catch {
            $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                $_.Exception,
                'ContentSlideRenderFailed',
                [System.Management.Automation.ErrorCategory]::InvalidOperation,
                $Slide
            )
            $PSCmdlet.ThrowTerminatingError($errorRecord)
        }
    }

    end {
        Write-Verbose "Content slide rendered"
    }
}
