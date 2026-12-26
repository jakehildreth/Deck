function Show-MultiColumnSlide {
    <#
    .SYNOPSIS
        Renders a slide with multiple columns of content.

    .DESCRIPTION
        Displays a slide split into 2, 3, 4, or more columns arranged side-by-side.
        Content is divided using the ||| delimiter (three pipe characters). Each column
        can contain text, code blocks, and markdown formatting.

        The rendering process:
        1. Detects optional ### heading and renders as centered figlet text
        2. Splits body content at each ||| delimiter
        3. Parses code blocks in each column independently
        4. Converts markdown formatting to Spectre markup
        5. Renders columns with equal width distribution

        Columns are automatically sized to evenly divide the terminal width. For example,
        2 columns get 50% each, 3 columns get 33% each, etc.

        The optional ### heading appears above all columns as centered figlet text.
        Heading color can be overridden using HTML color tags.

    .PARAMETER Slide
        The slide object containing content with ||| delimiters separating columns.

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

    .PARAMETER VisibleBullets
        The maximum number of progressive bullet items to display. By default, all bullets are visible.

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
    [OutputType([void])]
    param(
        [Parameter(Mandatory = $true)]
        [PSCustomObject]$Slide,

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
            # Get terminal dimensions
            $dimensions = Get-TerminalDimension
            $windowWidth = $dimensions.Width
            $windowHeight = $dimensions.Height

            # Determine if slide has a header and extract content
            $hasHeader = $false
            $headerText = $null
            $bodyContent = $null

            if ($Slide.Content -match '^(#{1,3})\s+(.+?)(?:\r?\n|$)') {
                $hasHeader = $true
                $headingLevel = $Matches[1].Length
                $headerText = $Matches[2].Trim()
                Write-Verbose "  Header (H$headingLevel): $headerText"

                # Check for color tags in heading text and extract color
                $headingColor = $null
                if ($headerText -match '<(\w+)>.*?</\1>') {
                    $headingColor = $Matches[1]
                    Write-Verbose "  Extracted color from tag: $headingColor"
                } elseif ($headerText -match "<span\s+style=['""]color:(\w+)['""]>.*?</span>") {
                    $headingColor = $Matches[1]
                    Write-Verbose "  Extracted color from span: $headingColor"
                }

                # Strip HTML tags from header text
                $headerText = $headerText -replace "<span\s+style=['""]color:\w+['""]>(.*?)</span>", '$1'
                $headerText = $headerText -replace '<(\w+)>(.*?)</\1>', '$2'

                # Extract content after header
                $bodyContent = $Slide.Content -replace '^#{1,3}\s+.+?(\r?\n|$)', ''
                $bodyContent = $bodyContent.Trim()
            } else {
                # No header, use all content
                $bodyContent = $Slide.Content.Trim()
            }

            # Split only at delimiters outside fenced and inline code.
            $columns = Split-DeckColumnContent -Content $bodyContent |
                ForEach-Object { $_.Trim() }

            Write-Verbose "  Detected $($columns.Count) columns"

            # Get border color and style
            $borderInfo = Get-BorderStyleFromSetting -Settings $Settings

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
                $figletColor = Get-SpectreColorFromSetting -ColorName $colorName -SettingName 'Header'

                # Create figlet for header with optional font from settings
                $figletParams = @{
                    Text = $headerText
                    Color = $figletColor
                    Justification = 'Center'
                }
                # Use the font for the detected heading level; fall back to 'mini' for h3
                $fontSetting = $Settings[$headingLevelKey]
                $defaultFont = if ($headingLevelKey -eq 'h3') { 'mini' } else { 'default' }
                $fontName = if (-not $fontSetting -or $fontSetting -eq 'default') {
                    $defaultFont
                } else {
                    $fontSetting
                }
                $fontPath = if (Test-Path $fontName) {
                    $fontName
                } else {
                    Join-Path -Path ($PSScriptRoot -replace '[/\\]Private$') -ChildPath "Fonts/$fontName.flf"
                }
                if (Test-Path $fontPath) {
                    $figletParams['FontPath'] = $fontPath
                    Write-Verbose "  Using $headingLevelKey font: $fontName"
                }
                $figlet = New-FigletText @figletParams
                $renderables.Add($figlet)
            }

            # Progressive bullet state: single counter across all columns (reading order)
            $progressiveBulletCount = 0
            $visibleBulletCount = 0

            # Compute max line width per column from unfiltered content for stable layout.
            # Cached on the slide so subsequent reveals don't recompute.
            if (-not $Slide.PSObject.Properties['MaxColumnWidths']) {
                $maxWidths = @()
                foreach ($columnContent in $columns) {
                    if ($columnContent) {
                        $colMax = ($columnContent -split "`r?`n" |
                            ForEach-Object {
                            $stripped = $_ -replace '<([a-zA-Z][a-zA-Z0-9]*)>(.*?)</\1>', '$2'
                            $stripped = $stripped -replace
                                '<span\s+style=[''"]color:\s*([a-zA-Z][a-zA-Z0-9]*)[''"]>(.*?)</span>', '$2'
                            $stripped.Length
                        } |
                            Measure-Object -Maximum).Maximum
                        $maxWidths += $colMax
                    } else {
                        $maxWidths += 0
                    }
                }
                $memberParameters = @{
                    InputObject = $Slide
                    NotePropertyName = 'MaxColumnWidths'
                    NotePropertyValue = $maxWidths
                    Force = $true
                }
                Add-Member @memberParameters
            }

            # Create column renderables
            $columnRenderables = [System.Collections.Generic.List[object]]::new()

            $columnIndex = -1
            foreach ($columnContent in $columns) {
                $columnIndex++
                if ($columnContent) {
                    # Parse code blocks in this column
                    $columnSegments = ConvertTo-CodeBlockSegment -Content $columnContent

                    # Build renderables for this column
                    $columnParts = [System.Collections.Generic.List[object]]::new()

                    foreach ($segment in $columnSegments) {
                        if ($segment.Type -eq 'Code') {
                            # Render code block in a panel with syntax highlighting
                            $codeBlockParams = @{
                                Content = $segment.Content
                            }
                            if ($segment.Language) {
                                $codeBlockParams['Language'] = $segment.Language
                            }
                            $codePanel = New-CodeBlockPanel @codeBlockParams

                            $columnParts.Add($codePanel)
                        } elseif ($segment.Type -eq 'Table') {
                            # Render markdown table via Format-SpectreTable
                            Write-Verbose '  Table detected in multi-column slide'
                            $tableRenderable = New-TableRenderable -RawTable $segment.RawTable
                            $columnParts.Add($tableRenderable)
                        } else {
                            # Render text, filtering progressive bullets against the global counter
                            # Resolve the fade tone once (validates fadeColor, falls back to dim)
                            $fade = Resolve-FadeStyle -Settings $Settings
                            $textLines = $segment.Content -split "`r?`n" |
                                ForEach-Object {
                                if ($_ -match '^\s*\*\s+') {
                                    $progressiveBulletCount++
                                    if ($visibleBulletCount -lt $VisibleBullets) {
                                        $revealIndex = $visibleBulletCount
                                        $visibleBulletCount++
                                        $isNewest = ($revealIndex -eq ($VisibleBullets - 1))
                                        # Helper converts the line and applies the fade tone
                                        if ($fade.Enabled -and -not $isNewest) {
                                            Format-ProgressiveBulletLine -Line $_ -Fade -FadeColor $fade.Color
                                        } else {
                                            Format-ProgressiveBulletLine -Line $_
                                        }
                                    } else {
                                        # Pad to column's max width to prevent horizontal layout shift
                                        ' ' * $Slide.MaxColumnWidths[$columnIndex]
                                    }
                                } else {
                                    ConvertTo-SpectreMarkup -Text $_
                                }
                            }
                            $textMarkup = [Spectre.Console.Markup]::new(($textLines -join "`n"))
                            $columnParts.Add($textMarkup)
                        }
                    }

                    # Combine column parts into Rows if multiple, otherwise use single part
                    if ($columnParts.Count -gt 1) {
                        $columnRenderable = [Spectre.Console.Rows]::new([object[]]$columnParts.ToArray())
                    } else {
                        $columnRenderable = $columnParts[0]
                    }

                    $columnRenderables.Add($columnRenderable)
                } else {
                    # Empty column
                    $columnRenderables.Add([Spectre.Console.Text]::new(""))
                }
            }

            # Store total progressive bullet count on the slide object for navigation
            if (-not $Slide.PSObject.Properties['TotalProgressiveBullets']) {
                $memberParameters = @{
                    InputObject = $Slide
                    NotePropertyName = 'TotalProgressiveBullets'
                    NotePropertyValue = $progressiveBulletCount
                    Force = $true
                }
                Add-Member @memberParameters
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
                $grid.AddColumn($gridColumn) |
                    Out-Null
            }

            # Add content as a single row with all columns
            $grid.AddRow($columnRenderables.ToArray()) |
                Out-Null

            # Measure height from unfiltered content so progressive bullet reveals
            # don't shift the layout. Compute once, cache on the slide object.
            if (-not $Slide.PSObject.Properties['FullContentHeight']) {
                # Build a temporary grid with ALL bullets visible for measurement
                $measureColumns = [System.Collections.Generic.List[object]]::new()
                foreach ($columnContent in $columns) {
                    if ($columnContent) {
                        $measureSegments = ConvertTo-CodeBlockSegment -Content $columnContent
                        $measureParts = [System.Collections.Generic.List[object]]::new()
                        foreach ($segment in $measureSegments) {
                            if ($segment.Type -eq 'Code') {
                                $measureParams = @{ Content = $segment.Content }
                                if ($segment.Language) { $measureParams['Language'] = $segment.Language }
                                $measureParts.Add((New-CodeBlockPanel @measureParams))
                            } elseif ($segment.Type -eq 'Table') {
                                $measureParts.Add((New-TableRenderable -RawTable $segment.RawTable))
                            } else {
                                $measureLines = $segment.Content -split "`r?`n" |
                                    ForEach-Object { ConvertTo-SpectreMarkup -Text $_ }
                                $measureParts.Add([Spectre.Console.Markup]::new(($measureLines -join "`n")))
                            }
                        }
                        if ($measureParts.Count -gt 1) {
                            $measureColumns.Add([Spectre.Console.Rows]::new([object[]]$measureParts.ToArray()))
                        } else {
                            $measureColumns.Add($measureParts[0])
                        }
                    } else {
                        $measureColumns.Add([Spectre.Console.Text]::new(""))
                    }
                }
                $measureGrid = [Spectre.Console.Grid]::new()
                for ($i = 0; $i -lt $columnCount; $i++) {
                    $mgc = [Spectre.Console.GridColumn]::new()
                    $mgc.NoWrap = $false
                    $mgc.Padding = [Spectre.Console.Padding]::new(2, 0, 2, 0)
                    $measureGrid.AddColumn($mgc) |
                        Out-Null
                }
                $measureGrid.AddRow($measureColumns.ToArray()) |
                    Out-Null
                $measureRenderables = [System.Collections.Generic.List[object]]::new($renderables)
                $measureRenderables.Add($measureGrid)
                $measureRows = [Spectre.Console.Rows]::new([object[]]$measureRenderables.ToArray())
                $fullSize = Get-SpectreRenderableSize -Renderable $measureRows -ContainerWidth ($windowWidth - 8)
                $memberParameters = @{
                    InputObject = $Slide
                    NotePropertyName = 'FullContentHeight'
                    NotePropertyValue = $fullSize.Height
                    Force = $true
                }
                Add-Member @memberParameters
            }
            $actualContentHeight = $Slide.FullContentHeight

            # Now center the grid for display
            $centeredGrid = Format-SpectreAligned -Data $grid -HorizontalAlignment Center
            $renderables.Add($centeredGrid)

            # Combine renderables into a Rows layout for rendering
            $rows = [Spectre.Console.Rows]::new([object[]]$renderables.ToArray())

            # Calculate padding using the cached full-content height
            $hasCodeBlocks = $columnRenderables |
                ForEach-Object { $_ } |
                Where-Object { $_ -is [Spectre.Console.Panel] }
            $heightBuffer = if ($hasCodeBlocks) { 2 } else { 0 }

            $borderHeight = 2
            $remainingSpace = $windowHeight - $actualContentHeight - $borderHeight - $heightBuffer
            $topPadding = [math]::Max(0, [math]::Ceiling($remainingSpace / 2.0))
            $bottomPadding = [math]::Max(0, $remainingSpace - $topPadding)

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
