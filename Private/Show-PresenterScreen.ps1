function Show-PresenterScreen {
    <#
    .SYNOPSIS
        Renders the presenter slide and speaker notes in the Open divider layout.

    .DESCRIPTION
        Displays equal-width slide-content and speaker-notes panes above a fixed
        single-line rounded status panel. The presenter layout has no audience chrome or pagination.

    .PARAMETER Slide
        The parsed slide. Content contains Markdown and Notes contains speaker notes.

    .PARAMETER Settings
        Presentation settings, including progressive-bullet fade settings.

    .PARAMETER VisibleBullets
        Number of progressive bullets revealed by the presenter.

    .PARAMETER CurrentSlide
        One-based current slide number.

    .PARAMETER TotalSlides
        Total number of slides in the presentation.

    .PARAMETER AudienceStatus
        Audience synchronization status: Synced, Rendering, Unsynchronized, or Disconnected.

    .PARAMETER PairingCode
        Four-digit local connection code displayed for the presenter session.

    .PARAMETER DeckName
        Current deck filename shown in the bottom information panel.

    .PARAMETER NotesOffset
        Zero-based rendered-line offset for speaker notes.

    .PARAMETER Width
        Terminal width. Zero reads the current host dimension.

    .PARAMETER Height
        Terminal height. Zero reads the current host dimension.

    .EXAMPLE
        Show-PresenterScreen -Slide $slide -Settings $settings

        Renders the first slide with no revealed progressive bullets.

    .EXAMPLE
        $parameters = @{
            Slide = $slide
            Settings = $settings
            VisibleBullets = 2
            CurrentSlide = 3
            TotalSlides = 8
            AudienceStatus = 'Synced'
        }
        Show-PresenterScreen @parameters

        Renders slide three with two revealed bullets and a synchronized audience.

    .EXAMPLE
        Show-PresenterScreen -Slide $slide -Settings $settings -NotesOffset 12 -Width 100 -Height 30

        Renders scrolled speaker notes for a 100x30 terminal.

    .OUTPUTS
        PSCustomObject. Notes and content viewport metrics for presenter navigation.

    .NOTES
        The minimum viable terminal is 77x17, providing a 36x12 content viewport per pane.
        Code uses Test-TextMate/Format-TextMate when supported and escaped Spectre markup otherwise.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [PSCustomObject]$Slide,

        [Parameter(Mandatory)]
        [hashtable]$Settings,

        [Parameter()]
        [ValidateRange(0, [int]::MaxValue)]
        [int]$VisibleBullets = 0,

        [Parameter()]
        [ValidateRange(1, [int]::MaxValue)]
        [int]$CurrentSlide = 1,

        [Parameter()]
        [ValidateRange(1, [int]::MaxValue)]
        [int]$TotalSlides = 1,

        [Parameter()]
        [ValidateSet('Synced', 'Rendering', 'Unsynchronized', 'Disconnected')]
        [string]$AudienceStatus = 'Disconnected',

        [Parameter()]
        [ValidatePattern('^[0-9]{4}$')]
        [string]$PairingCode,

        [Parameter()]
        [string]$DeckName,

        [Parameter()]
        [ValidateRange(0, [int]::MaxValue)]
        [int]$NotesOffset = 0,

        [Parameter()]
        [ValidateRange(0, [int]::MaxValue)]
        [int]$Width = 0,

        [Parameter()]
        [ValidateRange(0, [int]::MaxValue)]
        [int]$Height = 0
    )

    if ($Width -eq 0 -or $Height -eq 0) {
        $dimensions = Get-TerminalDimension
        if ($Width -eq 0) { $Width = $dimensions.Width }
        # Get-TerminalDimension reserves one cursor line; presenter minimum uses overall rows.
        if ($Height -eq 0) { $Height = $dimensions.Height + 1 }
    }

    if ($Width -lt 77 -or $Height -lt 17) {
        $warning = [Spectre.Console.Text]::new(
            ("Presenter view unavailable | Current: ${Width}x${Height} | Required: 77x17 | " +
                'Resize to restore the presenter display'),
            [Spectre.Console.Style]::Parse('yellow')
        )
        $renderedWarning = Out-SpectreHost $warning
        Write-Host $renderedWarning
        [PSCustomObject]@{
            ContentWidth         = 0
            ContentHeight        = 0
            EffectiveNotesOffset = $NotesOffset
            MaximumNotesOffset   = 0
            NotesPageSize        = 0
            IsBelowMinimum       = $true
        }
    } else {
        $newText = {
            param([AllowEmptyString()][string]$Text, [string]$Style)
            if ($Style) {
                [Spectre.Console.Text]::new($Text, [Spectre.Console.Style]::Parse($Style))
            } else {
                [Spectre.Console.Text]::new($Text)
            }
        }

        $newRows = {
            param([object[]]$Lines)
            $renderables = foreach ($line in $Lines) {
                if ($line.PSObject.Properties['Renderable']) {
                    $line.Renderable
                } else {
                    & $newText -Text $line.Text -Style $line.Style
                }
            }
            [Spectre.Console.Rows]::new([object[]]$renderables)
        }

        $leftWidth = [Math]::Floor(($Width - 1) / 2)
        $bodyHeight = $Height - 4
        $contentWidth = $leftWidth - 2
        $contentHeight = $bodyHeight - 1

        $title = 'Untitled slide'
        $bodyContent = $Slide.Content
        $isImageFirst = $Slide.Content -match '^\s*!\[[^\]]*\]\([^)]+\)'
        $titleCandidate = if ($isImageFirst) {
            $Slide.Content -replace '^\s*!\[[^\]]*\]\([^)]+\)\s*', ''
        } else {
            $Slide.Content
        }
        if ($titleCandidate -match '^(#{1,3})[ \t]+(.+?)(?:\r?\n|$)') {
            $title = $Matches[2].Trim()
            # Compact titles keep the visible text produced by the canonical renderer.
            $title = [Spectre.Console.Markup]::Remove((ConvertTo-SpectreMarkup -Text $title))
            $bodyContent = if ($isImageFirst) {
                $Slide.Content -replace '^(\s*!\[[^\]]*\]\([^)]+\)\s*)#{1,3}[ \t]+.+?(\r?\n|$)', '$1'
            } else {
                $Slide.Content -replace '^#{1,3}[ \t]+.+?(\r?\n|$)', ''
            }
        }

        $headerWidth = $Width - 4
        $statusSuffix = " | Slide $CurrentSlide/$TotalSlides | Audience $($AudienceStatus.ToLowerInvariant())"
        if ($PairingCode) {
            $statusSuffix += " | Session Code $PairingCode"
        }
        $deckNameText = if ($DeckName) { $DeckName } else { 'Deck' }
        $deckNameWidth = [Math]::Max(1, $headerWidth - $statusSuffix.Length)
        $displayDeckName = ConvertTo-TruncatedText -Text $deckNameText -Width $deckNameWidth
        $statusLine = "$displayDeckName$statusSuffix"
        $infoText = & $newText -Text (ConvertTo-TruncatedText -Text $statusLine -Width $headerWidth) -Style 'dim'
        $centeredInfoText = Format-SpectreAligned -Data $infoText -HorizontalAlignment Center
        $infoPanel = [Spectre.Console.Panel]::new($centeredInfoText)
        $infoPanel.Border = [Spectre.Console.BoxBorder]::Rounded
        $infoPanel.Expand = $true
        $infoPanel.Padding = [Spectre.Console.Padding]::new(1, 0, 1, 0)

        if ($Slide.IsBlank -or $bodyContent -match '^\s*<!--\s*intentionally\s+blank\s*-->\s*$') {
            $bodyContent = ''
        }

        $newContentItem = {
            param($Renderable)
            $panel = [Spectre.Console.Panel]::new($Renderable)
            $panel.Border = [Spectre.Console.BoxBorder]::None
            $panel.Expand = $false
            $panel.Width = $contentWidth + 2
            $panel.Padding = [Spectre.Console.Padding]::new(1, 0, 1, 0)
            $size = Get-SpectreRenderableSize -Renderable $panel -ContainerWidth ($contentWidth + 2)
            [PSCustomObject]@{
                Renderable = $panel
                Height     = $size.Height
            }
        }

        $newMarkupItem = {
            param(
                [string]$Markup,
                [string]$Style,
                [switch]$AlreadyStyled
            )
            if ($Style -and -not $AlreadyStyled.IsPresent) {
                $Markup = "[$Style]$Markup[/]"
            }
            $plain = [Spectre.Console.Markup]::Remove($Markup)
            $truncated = ConvertTo-TruncatedText -Text $plain -Width $contentWidth
            if ($truncated -ceq $plain) {
                $renderable = [Spectre.Console.Markup]::new($Markup)
            } elseif ($Style) {
                $renderable = [Spectre.Console.Text]::new($truncated, [Spectre.Console.Style]::Parse($Style))
            } else {
                $renderable = [Spectre.Console.Text]::new($truncated)
            }
            & $newContentItem -Renderable $renderable
        }

        $protectInlineCode = {
            param([string]$Line)
            $spans = [ordered]@{}
            $protected = [regex]::Replace($Line, '`([^`]+)`', {
                param($match)
                $placeholder = [string][char]31 + "INLINECODE$($match.Index)" + [char]31
                $spans[$placeholder] = $match.Groups[1].Value
                $placeholder
            })
            [PSCustomObject]@{ Text = $protected; Spans = $spans }
        }

        $restoreInlineCode = {
            param([string]$Text, $Spans)
            foreach ($placeholder in $Spans.Keys) {
                $Text = $Text.Replace($placeholder, '`' + $Spans[$placeholder] + '`')
            }
            $Text
        }

        $fade = Resolve-FadeStyle -Settings $Settings
        $parsedLines = [System.Collections.Generic.List[object]]::new()
        $bulletIndex = 0
        $contentColumns = Split-DeckColumnContent -Content $bodyContent
        foreach ($contentColumn in $contentColumns) {
            $segments = ConvertTo-CodeBlockSegment -Content $contentColumn.Trim()
            foreach ($segment in $segments) {
                if ($segment.Type -eq 'Code') {
                    $language = if ($segment.Language) { $segment.Language } else { 'code' }
                    $languageLabel = & $newText -Text "[$language]" -Style 'dim'
                    $parsedLines.Add((& $newContentItem -Renderable $languageLabel))

                    $useHighlighting = $false
                    if ($segment.Language) {
                        try {
                            $useHighlighting = Test-TextMate -Language $segment.Language
                        } catch {
                            Write-Verbose "Test-TextMate failed for language '$($segment.Language)': $_"
                        }
                    }
                    foreach ($codeLine in ($segment.Content -split '\r?\n')) {
                        $codeText = ConvertTo-TruncatedText -Text "  $codeLine" -Width $contentWidth
                        if ($useHighlighting) {
                            $formatParams = @{ Language = $segment.Language }
                            if ($segment.Language -eq 'markdown') { $formatParams['Alternate'] = $true }
                            $codeRenderable = $codeText |
                                Format-TextMate @formatParams
                            # TextMate 0.4+ returns a document; older versions return the renderable directly.
                            if ($codeRenderable.PSObject.Methods['ToSpectre']) {
                                $codeRenderable = $codeRenderable.ToSpectre()
                            }
                        } else {
                            # Documented fallback shared with New-CodeBlockPanel: escaped plain markup.
                            $escapedCode = [Spectre.Console.Markup]::Escape($codeText)
                            $codeRenderable = [Spectre.Console.Markup]::new($escapedCode)
                        }
                        $parsedLines.Add((& $newContentItem -Renderable $codeRenderable))
                    }
                    continue
                }

                if ($segment.Type -eq 'Table') {
                    $tableRenderable = New-TableRenderable -RawTable $segment.RawTable -MaxWidth $contentWidth
                    $parsedLines.Add((& $newContentItem -Renderable $tableRenderable))
                    continue
                }

                foreach ($line in ($segment.Content -split '\r?\n')) {
                    if ([string]::IsNullOrWhiteSpace($line)) { continue }
                    $protected = & $protectInlineCode -Line $line
                    $restoredLine = & $restoreInlineCode -Text $protected.Text -Spans $protected.Spans
                    $isBullet = $restoredLine -match '^\s*\*\s+(.+)$'
                    $bulletText = if ($isBullet) { $Matches[1] } else { $null }
                    $isRevealedBullet = $isBullet -and $bulletIndex -lt $VisibleBullets
                    $bulletStyle = $null
                    if ($isBullet) {
                        if (-not $isRevealedBullet) {
                            $upcomingMarkup = ConvertTo-SpectreMarkup -Text "o Upcoming: $bulletText"
                            $parsedLines.Add((& $newMarkupItem -Markup $upcomingMarkup -Style 'dim'))
                            $bulletIndex++
                            continue
                        }
                        $shouldFade = $fade.Enabled -and $bulletIndex -ne ($VisibleBullets - 1)
                        if ($shouldFade) {
                            $bulletStyle = if ($fade.Color) { $fade.Color } else { 'dim' }
                        }
                        $bulletIndex++
                    }

                    $imageSource = if ($isBullet) {
                        $protected.Text -replace '^\s*\*\s+', ''
                    } else {
                        $protected.Text
                    }
                    $imageMatches = [regex]::Matches($imageSource, '!\[([^\]]*)\]\(([^)]+)\)')
                    if ($imageMatches.Count -gt 0) {
                        $linePrefix = if ($isRevealedBullet) { '* ' } else { '' }
                        $lastImageIndex = 0
                        foreach ($imageMatch in $imageMatches) {
                            $textBefore = $imageSource.Substring(
                                $lastImageIndex, $imageMatch.Index - $lastImageIndex).Trim()
                            if ($textBefore) {
                                $restored = & $restoreInlineCode -Text $textBefore -Spans $protected.Spans
                                $segmentText = $linePrefix + $restored
                                $markup = if ($bulletStyle) {
                                    Format-ProgressiveBulletLine -Line $segmentText -Fade -FadeColor $fade.Color
                                } else {
                                    Format-ProgressiveBulletLine -Line $segmentText
                                }
                                if ($linePrefix) { $markup = [regex]::Replace($markup, '• ', '* ', 1) }
                                $parsedLines.Add((
                                    & $newMarkupItem -Markup $markup -Style $bulletStyle -AlreadyStyled
                                ))
                                $linePrefix = ''
                            }
                            $imageText = $linePrefix +
                                "Image: $($imageMatch.Groups[1].Value) -- $($imageMatch.Groups[2].Value)"
                            $imageText = ConvertTo-TruncatedText -Text $imageText -Width $contentWidth
                            $imageStyle = if ($bulletStyle) { $bulletStyle } else { 'yellow' }
                            $parsedImageStyle = [Spectre.Console.Style]::Parse($imageStyle)
                            $imageRenderable = [Spectre.Console.Text]::new($imageText, $parsedImageStyle)
                            $parsedLines.Add((& $newContentItem -Renderable $imageRenderable))
                            $linePrefix = ''
                            $lastImageIndex = $imageMatch.Index + $imageMatch.Length
                        }
                        $textAfter = $imageSource.Substring($lastImageIndex).Trim()
                        if ($textAfter) {
                            $restored = & $restoreInlineCode -Text $textAfter -Spans $protected.Spans
                            $segmentText = $linePrefix + $restored
                            $markup = if ($bulletStyle) {
                                Format-ProgressiveBulletLine -Line $segmentText -Fade -FadeColor $fade.Color
                            } else {
                                Format-ProgressiveBulletLine -Line $segmentText
                            }
                            if ($linePrefix) { $markup = [regex]::Replace($markup, '• ', '* ', 1) }
                            $parsedLines.Add((& $newMarkupItem -Markup $markup -Style $bulletStyle -AlreadyStyled))
                        }
                        continue
                    }

                    if ($isRevealedBullet) {
                        $bulletMarkup = if ($bulletStyle) {
                            Format-ProgressiveBulletLine -Line $restoredLine -Fade -FadeColor $fade.Color
                        } else {
                            Format-ProgressiveBulletLine -Line $restoredLine
                        }
                        $bulletMarkup = [regex]::Replace($bulletMarkup, '• ', '* ', 1)
                        $parsedLines.Add((
                            & $newMarkupItem -Markup $bulletMarkup -Style $bulletStyle -AlreadyStyled
                        ))
                        continue
                    }

                    $markup = ConvertTo-SpectreMarkup -Text $restoredLine
                    $parsedLines.Add((& $newMarkupItem -Markup $markup))
                }
            }
        }

        $clipRenderable = {
            param($Renderable, [int]$LineCount)
            $writer = [System.IO.StringWriter]::new()
            $consoleSettings = [Spectre.Console.AnsiConsoleSettings]::new()
            $consoleSettings.Ansi = [Spectre.Console.AnsiSupport]::No
            $consoleSettings.Out = [Spectre.Console.AnsiConsoleOutput]::new($writer)
            $console = [Spectre.Console.AnsiConsole]::Create($consoleSettings)
            $console.Profile.Width = $contentWidth + 2
            $segments = [Spectre.Console.RenderableExtensions]::GetSegments($Renderable, $console)
            $renderedLines = [Spectre.Console.Rendering.Segment]::SplitLines($segments)
            foreach ($renderedLine in ($renderedLines |
                Select-Object -First $LineCount)) {
                $markup = foreach ($segment in $renderedLine) {
                    if ($segment.IsLineBreak) { continue }
                    $text = [Spectre.Console.Markup]::Escape($segment.Text)
                    $style = $segment.Style.ToMarkup()
                    if ($style) { "[$style]$text[/]" } else { $text }
                }
                [PSCustomObject]@{
                    Renderable = [Spectre.Console.Markup]::new(($markup -join ''))
                    Height     = 1
                }
            }
        }

        $contentLines = if ($parsedLines.Count -eq 0) {
            @([PSCustomObject]@{ Text = ' No non-title content'; Style = 'dim' })
        } else {
            $totalContentHeight = ($parsedLines |
                Measure-Object -Property Height -Sum).Sum
            if ($totalContentHeight -gt $contentHeight) {
                $visibleLines = [System.Collections.Generic.List[object]]::new()
                $visibleHeight = 0
                foreach ($line in $parsedLines) {
                    $remainingHeight = $contentHeight - 1 - $visibleHeight
                    if ($line.Height -le $remainingHeight) {
                        $visibleLines.Add($line)
                        $visibleHeight += $line.Height
                        continue
                    }
                    if ($remainingHeight -gt 0) {
                        $clipParameters = @{
                            Renderable = $line.Renderable
                            LineCount = $remainingHeight
                        }
                        $clippedLines = @(& $clipRenderable @clipParameters)
                        foreach ($clippedLine in $clippedLines) {
                            $visibleLines.Add($clippedLine)
                        }
                        $visibleHeight += $clippedLines.Count
                    }
                    break
                }
                $hiddenLineCount = $totalContentHeight - $visibleHeight
                $truncationParameters = @{
                    Text = "... +$hiddenLineCount hidden lines"
                    Width = $contentWidth
                }
                $hiddenText = ConvertTo-TruncatedText @truncationParameters
                $visibleLines.Add([PSCustomObject]@{
                    Text  = ' ' + $hiddenText
                    Style = 'yellow'
                })
                $visibleLines.ToArray()
            } else {
                $parsedLines.ToArray()
            }
        }
        $contentTitle = ' ' + (ConvertTo-TruncatedText -Text $title -Width ($contentWidth - 1))
        $contentLines = @([PSCustomObject]@{ Text = $contentTitle; Style = 'bold' }) + $contentLines

        $wrapNotes = {
            param([string[]]$Paragraphs, [int]$Width)
            $wrapped = [System.Collections.Generic.List[string]]::new()
            foreach ($paragraph in $Paragraphs) {
                if ([string]::IsNullOrWhiteSpace($paragraph)) {
                    $wrapped.Add('')
                    continue
                }

                $remaining = $paragraph.Trim()
                while ($remaining.Length -gt $Width) {
                    $breakAt = $remaining.LastIndexOf(' ', [Math]::Min($Width, $remaining.Length - 1))
                    if ($breakAt -le 0) { $breakAt = $Width }
                    $wrapped.Add($remaining.Substring(0, $breakAt).TrimEnd())
                    $remaining = $remaining.Substring($breakAt).TrimStart()
                }
                $wrapped.Add($remaining)
            }
            $wrapped
        }

        $hasNotes = $Slide.PSObject.Properties['Notes'] -and -not [string]::IsNullOrWhiteSpace($Slide.Notes)
        $notes = if ($hasNotes) { $Slide.Notes } else { 'No speaker notes' }
        $wrappedNotes = @(& $wrapNotes -Paragraphs ($notes -split '\r?\n') -Width $contentWidth)
        $maximumNotesOffset = [Math]::Max(0, $wrappedNotes.Count - $contentHeight)
        $effectiveNotesOffset = [Math]::Min($NotesOffset, $maximumNotesOffset)
        $noteLines = @($wrappedNotes |
            Select-Object -Skip $effectiveNotesOffset -First $contentHeight |
            ForEach-Object {
                [PSCustomObject]@{
                    Text  = ' ' + (ConvertTo-TruncatedText -Text $_ -Width $contentWidth)
                    Style = if ($hasNotes) { $null } else { 'dim' }
                }
            })
        $noteLines = @([PSCustomObject]@{ Text = ' NOTES'; Style = 'bold' }) + $noteLines

        $left = New-SpectreLayout -Name left -Ratio 1 -Data (& $newRows -Lines $contentLines)
        $dividerText = ((1..$bodyHeight |
            ForEach-Object { '│' }) -join "`n")
        $divider = New-SpectreLayout -Name divider -Data (& $newText -Text $dividerText -Style 'dim')
        $divider.Size = 1
        $right = New-SpectreLayout -Name right -Ratio 1 -Data (& $newRows -Lines $noteLines)
        $body = New-SpectreLayout -Name body -Columns @($left, $divider, $right)
        $body.Size = $bodyHeight
        $infoLayout = New-SpectreLayout -Name info -Data $infoPanel
        $infoLayout.Size = 3
        $root = New-SpectreLayout -Name root -Rows @($body, $infoLayout)

        $renderedOutput = Out-SpectreHost $root
        Write-Host $renderedOutput

        [PSCustomObject]@{
            ContentWidth        = $contentWidth
            ContentHeight       = $contentHeight
            EffectiveNotesOffset = $effectiveNotesOffset
            MaximumNotesOffset  = $maximumNotesOffset
            NotesPageSize       = [Math]::Max(1, $contentHeight)
            IsBelowMinimum      = $false
        }
    }
}


function Update-PresenterNotesOffset {
    <#
    .SYNOPSIS
        Applies a presenter navigation action to the speaker-notes offset.

    .DESCRIPTION
        Moves through wrapped speaker notes by rendered line, page, or endpoint.
        Non-scrolling actions preserve the current offset, clamped to the viable viewport.

    .PARAMETER Action
        Navigation action returned by Get-SlideNavigation or the presenter state reducer.

    .PARAMETER Offset
        Current zero-based rendered-line offset.

    .PARAMETER MaximumOffset
        Largest offset supported by the wrapped notes and current viewport.

    .PARAMETER PageSize
        Number of rendered notes lines in one page.

    .PARAMETER SlideChanged
        Resets notes to the top, including while the terminal is below minimum size.

    .PARAMETER BelowMinimum
        Preserves the last viable offset and ignores notes-scrolling actions.

    .EXAMPLE
        Update-PresenterNotesOffset -Action NotesDown -Offset 3 -MaximumOffset 10 -PageSize 5

        Returns 4.

    .EXAMPLE
        Update-PresenterNotesOffset -Action NotesPageUp -Offset 3 -MaximumOffset 10 -PageSize 5

        Returns 0 after clamping to the first line.

    .EXAMPLE
        Update-PresenterNotesOffset -Action Next -Offset 3 -MaximumOffset 10 -PageSize 5

        Returns 3 because bullet-only navigation preserves the notes position.

    .OUTPUTS
        System.Int32. The new rendered-line notes offset.

    .NOTES
        Bullet-only navigation, help, and End of Deck preserve the offset. Viable resizes clamp it.
    #>
    [CmdletBinding()]
    [System.Diagnostics.CodeAnalysis.SuppressMessageAttribute(
        'PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Returns a reduced notes offset without changing external state.')]
    [OutputType([int])]
    param(
        [Parameter()]
        [string]$Action = 'None',

        [Parameter()]
        [ValidateRange(0, [int]::MaxValue)]
        [int]$Offset = 0,

        [Parameter()]
        [ValidateRange(0, [int]::MaxValue)]
        [int]$MaximumOffset = 0,

        [Parameter()]
        [ValidateRange(0, [int]::MaxValue)]
        [int]$PageSize = 0,

        [Parameter()]
        [switch]$SlideChanged,

        [Parameter()]
        [switch]$BelowMinimum
    )

    if ($SlideChanged.IsPresent) {
        0
    } elseif ($BelowMinimum.IsPresent) {
        $Offset
    } else {
        $current = [Math]::Min($Offset, $MaximumOffset)
        switch ($Action) {
            'NotesDown' { $current = [Math]::Min($MaximumOffset, $current + 1) }
            'NotesUp' { $current = [Math]::Max(0, $current - 1) }
            'NotesPageDown' { $current = [Math]::Min($MaximumOffset, $current + $PageSize) }
            'NotesPageUp' { $current = [Math]::Max(0, $current - $PageSize) }
            'NotesTop' { $current = 0 }
            'NotesBottom' { $current = $MaximumOffset }
        }
        $current
    }
}
