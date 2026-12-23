function Show-MultiColumnSlide {
    <#
    .SYNOPSIS
        Renders a slide with multiple columns of content.

    .DESCRIPTION
        Displays a slide split into 2, 3, 4, or more columns arranged side-by-side.
        Content is divided using the ||| delimiter (three pipe characters). Each column
        can contain text, code blocks, and markdown formatting.
        
        The rendering process:
        1. Reads the shared semantic heading and logical column layout
        2. Adapts ordered text, code, table, image, and inline blocks to Spectre
        3. Applies semantic progressive-bullet reveal and fade state
        4. Renders columns with equal width distribution
        
        Columns are automatically sized to evenly divide the terminal width. For example,
        2 columns get 50% each, 3 columns get 33% each, etc.
        
        The optional ### heading appears above all columns as centered figlet text.
        Heading color can be overridden using HTML color tags.

    .PARAMETER Slide
        The slide object containing content with ||| delimiters separating columns.

    .PARAMETER SemanticSlide
        The shared semantic multi-column model to render. Slide may also be supplied
        to retain source metadata and navigation measurements.

    .PARAMETER Settings
        The presentation settings hashtable containing:
        - foreground: Default text color
        - background: Slide background color
        - border: Border color
        - borderStyle: Border style
        - h3: Font for optional ### heading
        - h3Color: Optional color override for heading

    .PARAMETER IsFirstSlide
        Shows the first-slide help hint.

    .PARAMETER CurrentSlide
        The current slide number for pagination display.

    .PARAMETER TotalSlides
        The total number of slides in the presentation for pagination.

    .EXAMPLE
        Show-MultiColumnSlide -Slide $slideObject -Settings $settings

        Renders a multi-column slide with content split by ||| delimiters.

    .EXAMPLE
        $slide = [PSCustomObject]@{
            Number = 4
            Content = @'
### Feature Comparison

**Basic**
- Feature A
- Feature B

|||

**Pro**
- Feature A
- Feature B
- Feature C

|||

**Enterprise**
- All features
- Priority support
- Custom integration
'@
        }
        Show-MultiColumnSlide -Slide $slide -Settings $settings

        Demonstrates 3-column slide with heading and bullet lists in each column.

    .EXAMPLE
        $slide = [PSCustomObject]@{
            Number = 7
            Content = @'
Before:

```powershell
Get-Process
```

|||

After:

```powershell
Get-Process | Where-Object CPU -gt 100
```
'@
        }
        Show-MultiColumnSlide -Slide $slide -Settings $settings

        Demonstrates 2-column slide comparing code examples side-by-side.

    .OUTPUTS
        None. Renders directly to the terminal console using PwshSpectreConsole.

    .NOTES
        Column Layout:
        - 2 columns: 50% width each
        - 3 columns: 33% width each
        - 4+ columns: Evenly divided (may be tight on narrow terminals)
        
        Column Delimiter:
        - Use exactly three pipe characters: |||
        - Must be on its own line
        - Whitespace around delimiter is trimmed
        
        Column Content:
        - Markdown formatting supported (bold, italic, code, strikethrough)
        - Code blocks with syntax highlighting
        - Bullet lists (both - and * styles)
        - Progressive bullets (*) reveal one at a time with VisibleBullets
        - Plain text paragraphs

        Heading Support:
        - Optional #, ##, or ### heading renders above columns
        - Heading font and color follow the h1/h2/h3 and h1Color/h2Color/h3Color settings
        - Heading centered across full slide width
        - Color override via <color>text</color> or <span style="color:name">text</span>
        
        Best Practices:
        - Keep column content balanced for visual appeal
        - Avoid excessive text in narrow columns
        - Test on target terminal width
        - Use 2-3 columns for best readability
    #>
    [CmdletBinding()]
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
        Write-Verbose "Rendering multi-column slide #$($Slide.Number)"
    }

    process {
        try {
            if ($PSCmdlet.ParameterSetName -eq 'Content') {
                $SemanticSlide = ConvertTo-DeckSemanticSlide -Slide $Slide -VisibleBullets $VisibleBullets -Settings $Settings
            }
            if (-not $SemanticSlide -or $SemanticSlide.Type -notin @('MultiColumn', 'Content')) {
                throw 'Multi-column slide could not be represented by the semantic model'
            }

            $dimensions = Get-TerminalDimensions
            $windowWidth = $dimensions.Width
            $windowHeight = $dimensions.Height

            $heading = $SemanticSlide.Blocks | Where-Object Type -eq 'Heading' | Select-Object -First 1
            $hasHeader = $null -ne $heading
            $headerText = $null
            $headingColor = $null
            $headingLevel = 3
            if ($hasHeader) {
                $headingLevel = $heading.Level
                $getHeadingColor = {
                    param([object[]]$Inlines)
                    foreach ($inline in $Inlines) {
                        if ($inline.Type -eq 'Color') {
                            return $inline.Color
                        }
                        $nestedColor = & $getHeadingColor $inline.Inlines
                        if ($nestedColor) {
                            return $nestedColor
                        }
                    }
                    $null
                }
                $getHeadingLiteral = {
                    param([object[]]$Inlines)
                    $parts = foreach ($inline in $Inlines) {
                        if ($inline.Type -eq 'Color') {
                            & $getHeadingLiteral $inline.Inlines
                        } elseif ($inline.Type -eq 'Code' -or $inline.Type -eq 'Text') {
                            $inline.Source
                        } elseif ($inline.Type -eq 'Link') {
                            '[' + (& $getHeadingLiteral $inline.Inlines) + '](' + $inline.Url + ')'
                        } else {
                            $delimiterLength = if ($inline.Type -eq 'Italic') { 1 } else { 2 }
                            $inline.Source.Substring(0, $delimiterLength) +
                                (& $getHeadingLiteral $inline.Inlines) +
                                $inline.Source.Substring($inline.Source.Length - $delimiterLength)
                        }
                    }
                    $parts -join ''
                }
                $headerText = & $getHeadingLiteral $heading.Inlines
                $headingColor = & $getHeadingColor $heading.Inlines
                Write-Verbose "  Header (H$headingLevel): $headerText"
            }

            $bodyContent = $SemanticSlide.BodySource
            $columns = if ($SemanticSlide.Type -eq 'MultiColumn') {
                @($SemanticSlide.Columns)
            } else {
                @([PSCustomObject]@{
                    Type = 'Column'
                    Source = $bodyContent
                    Blocks = [object[]]@($SemanticSlide.Blocks | Where-Object Type -ne 'Heading')
                })
            }
            Write-Verbose "  Detected $($columns.Count) columns"

            # Get border color and style
            $borderInfo = Get-BorderStyleFromSettings -Settings $Settings

            # Build the renderable content
            $renderables = [System.Collections.Generic.List[object]]::new()
            
            # Add header figlet if present
            if ($hasHeader) {
                # Convert color name to Spectre.Console.Color
                $headingLevelKey = "h$headingLevel"
                $colorSettingKey = "${headingLevelKey}Color"
                $colorName = if ($headingColor) {
                    $headingColor
                } elseif ($Settings[$colorSettingKey]) {
                    $Settings[$colorSettingKey]
                } else {
                    $Settings.foreground
                }
                $figletColor = Get-SpectreColorFromSettings -ColorName $colorName -SettingName 'Header'

                # Create figlet for header with optional font from settings
                $figletParams = @{
                    Text = $headerText
                    Color = $figletColor
                    Justification = 'Center'
                }
                # Use the font for the detected heading level; fall back to 'mini' for h3
                $fontSetting = $Settings[$headingLevelKey]
                $defaultFont = if ($headingLevelKey -eq 'h3') { 'mini' } else { 'default' }
                $fontName = if (-not $fontSetting -or $fontSetting -eq 'default') { $defaultFont } else { $fontSetting }
                $fontPath = if (Test-Path $fontName) {
                    $fontName
                } else {
                    Join-Path ($PSScriptRoot -replace '[/\\]Private$') "Fonts/$fontName.flf"
                }
                if (Test-Path $fontPath) {
                    $figletParams['FontPath'] = $fontPath
                    Write-Verbose "  Using $headingLevelKey font: $fontName"
                }
                $figlet = New-FigletText @figletParams
                $renderables.Add($figlet)
            }

            # Compute max line width per column from unfiltered content for stable layout.
            if ($Slide -and $Slide.PSObject.Properties['MaxColumnWidths']) {
                $maxColumnWidths = $Slide.MaxColumnWidths
            } else {
                $maxColumnWidths = @()
                foreach ($column in $columns) {
                    if ($column.Source) {
                        $colMax = ($column.Source -split "`r?`n" | ForEach-Object {
                            $stripped = $_ -replace '<([a-zA-Z][a-zA-Z0-9]*)>(.*?)</\1>', '$2'
                            $stripped = $stripped -replace '<span\s+style=[''"]color:\s*([a-zA-Z][a-zA-Z0-9]*)[''"]>(.*?)</span>', '$2'
                            $stripped.Length
                        } | Measure-Object -Maximum).Maximum
                        $maxColumnWidths += $colMax
                    } else {
                        $maxColumnWidths += 0
                    }
                }
                if ($Slide) {
                    Add-Member -InputObject $Slide -NotePropertyName 'MaxColumnWidths' -NotePropertyValue $maxColumnWidths -Force
                }
            }

            $hasFadeSensitiveBlocks = @($columns | ForEach-Object { $_.Blocks } | Where-Object { $_.Type -in @('Text', 'Image') }).Count -gt 0
            $fade = if ($hasFadeSensitiveBlocks) { Resolve-FadeStyle -Settings $Settings } else { $null }
            $convertBlock = {
                param(
                    [PSCustomObject]$Block,
                    [int]$ColumnIndex,
                    [bool]$Measure
                )

                if ($Block.Type -eq 'Code') {
                    New-CodeBlockPanel -SemanticBlock $Block
                } elseif ($Block.Type -eq 'Table') {
                    Write-Verbose '  Table detected in multi-column slide'
                    New-TableRenderable -SemanticTable $Block
                } elseif ($Block.Type -eq 'Image') {
                    $escapedSource = [Spectre.Console.Markup]::Escape($Block.Source)
                    [Spectre.Console.Markup]::new($escapedSource)
                } else {
                    $convertedLines = [System.Collections.Generic.List[string]]::new()
                    foreach ($line in $Block.Lines) {
                        if (-not $Measure -and -not $line.IsVisible) {
                            $convertedLines.Add(' ' * $maxColumnWidths[$ColumnIndex])
                        } elseif (-not $Measure -and $line.Bullet -eq 'Progressive') {
                            if ($line.IsFaded) {
                                $convertedLines.Add((Format-ProgressiveBulletLine -SemanticLine $line -Fade -FadeColor $fade.Color))
                            } else {
                                $convertedLines.Add((Format-ProgressiveBulletLine -SemanticLine $line))
                            }
                        } else {
                            $prefix = if ($line.Bullet) { $line.Indentation + '• ' } else { '' }
                            $convertedLines.Add($prefix + (ConvertTo-SpectreMarkup -Inlines $line.Inlines))
                        }
                    }
                    [Spectre.Console.Markup]::new(($convertedLines -join "`n"))
                }
            }

            $columnRenderables = [System.Collections.Generic.List[object]]::new()
            $columnIndex = -1
            foreach ($column in $columns) {
                $columnIndex++
                if ($column.Blocks.Count -gt 0) {
                    $columnParts = [System.Collections.Generic.List[object]]::new()
                    foreach ($block in $column.Blocks) {
                        $columnParts.Add((& $convertBlock $block $columnIndex $false))
                    }

                    if ($columnParts.Count -gt 1) {
                        $columnRenderable = [Spectre.Console.Rows]::new([object[]]$columnParts.ToArray())
                    } else {
                        $columnRenderable = $columnParts[0]
                    }
                    $columnRenderables.Add($columnRenderable)
                } else {
                    $columnRenderables.Add([Spectre.Console.Text]::new(''))
                }
            }

            if ($Slide -and -not $Slide.PSObject.Properties['TotalProgressiveBullets']) {
                Add-Member -InputObject $Slide -NotePropertyName 'TotalProgressiveBullets' -NotePropertyValue $SemanticSlide.RevealState.TotalProgressiveBullets -Force
            }

            # Create columns layout using Grid for equal-width columns
            # Grid provides explicit control over column widths
            $columnCount = $columnRenderables.Count

            Write-Verbose "  Creating $columnCount equal-width columns using Grid"

            # Create a Grid with equal-width columns
            $grid = [Spectre.Console.Grid]::new()

            # Add columns to the grid (one GridColumn per content column)
            for ($i = 0; $i -lt $columnCount; $i++) {
                $gridColumn = [Spectre.Console.GridColumn]::new()
                $gridColumn.NoWrap = $false
                $gridColumn.Padding = [Spectre.Console.Padding]::new(2, 0, 2, 0)  # Horizontal padding
                $grid.AddColumn($gridColumn) | Out-Null
            }

            # Add content as a single row with all columns
            $grid.AddRow($columnRenderables.ToArray()) | Out-Null

            # Measure height from unfiltered content so progressive bullet reveals
            # don't shift the layout. Compute once, cache on the slide object.
            if ($Slide -and $Slide.PSObject.Properties['FullContentHeight']) {
                $actualContentHeight = $Slide.FullContentHeight
            } else {
                # Measure the same semantic blocks with every progressive bullet visible.
                $measureColumns = [System.Collections.Generic.List[object]]::new()
                $columnIndex = -1
                foreach ($column in $columns) {
                    $columnIndex++
                    if ($column.Blocks.Count -gt 0) {
                        $measureParts = [System.Collections.Generic.List[object]]::new()
                        foreach ($block in $column.Blocks) {
                            $measureParts.Add((& $convertBlock $block $columnIndex $true))
                        }
                        if ($measureParts.Count -gt 1) {
                            $measureColumns.Add([Spectre.Console.Rows]::new([object[]]$measureParts.ToArray()))
                        } else {
                            $measureColumns.Add($measureParts[0])
                        }
                    } else {
                        $measureColumns.Add([Spectre.Console.Text]::new(''))
                    }
                }
                $measureGrid = [Spectre.Console.Grid]::new()
                for ($i = 0; $i -lt $columnCount; $i++) {
                    $mgc = [Spectre.Console.GridColumn]::new()
                    $mgc.NoWrap = $false
                    $mgc.Padding = [Spectre.Console.Padding]::new(2, 0, 2, 0)
                    $measureGrid.AddColumn($mgc) | Out-Null
                }
                $measureGrid.AddRow($measureColumns.ToArray()) | Out-Null
                $measureRenderables = [System.Collections.Generic.List[object]]::new($renderables)
                $measureRenderables.Add($measureGrid)
                $measureRows = [Spectre.Console.Rows]::new([object[]]$measureRenderables.ToArray())
                $fullSize = Get-SpectreRenderableSize -Renderable $measureRows -ContainerWidth ($windowWidth - 8)
                $actualContentHeight = $fullSize.Height
                if ($Slide) {
                    Add-Member -InputObject $Slide -NotePropertyName 'FullContentHeight' -NotePropertyValue $actualContentHeight -Force
                }
            }

            # Now center the grid for display
            $centeredGrid = Format-SpectreAligned -Data $grid -HorizontalAlignment Center
            $renderables.Add($centeredGrid)

            # Combine renderables into a Rows layout for rendering
            $rows = [Spectre.Console.Rows]::new([object[]]$renderables.ToArray())

            # Calculate padding using the cached full-content height
            $hasCodeBlocks = $columnRenderables | ForEach-Object { $_ } | Where-Object { $_ -is [Spectre.Console.Panel] }
            $heightBuffer = if ($hasCodeBlocks) { 2 } else { 0 }

            $borderHeight = 2
            $remainingSpace = $windowHeight - $actualContentHeight - $borderHeight - $heightBuffer
            $topPadding = [math]::Max(0, [math]::Ceiling($remainingSpace / 2.0))
            $bottomPadding = [math]::Max(0, $remainingSpace - $topPadding)

            Write-Verbose "  Content height: $actualContentHeight, top padding: $topPadding, bottom padding: $bottomPadding"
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
            if ($IsFirstSlide) {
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
                $paginationText = Get-PaginationText @paginationParams
                $panel.Header = [Spectre.Console.PanelHeader]::new($paginationText)
                $panel.Header.Justification = [Spectre.Console.Justify]::Right
            }
            
            # Render panel
            Out-SpectreHost $panel
        } catch {
            $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                $_.Exception,
                'MultiColumnSlideRenderFailed',
                [System.Management.Automation.ErrorCategory]::InvalidOperation,
                $Slide
            )
            $PSCmdlet.ThrowTerminatingError($errorRecord)
        }
    }

    end {
        Write-Verbose "Multi-column slide rendered"
    }
}
