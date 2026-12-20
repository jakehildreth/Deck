function Show-PresenterScreen {
    <#
    .SYNOPSIS
        Renders the presenter slide and speaker notes in the Open divider layout.

    .DESCRIPTION
        Displays a fixed two-line rounded header above equal-width slide-content and
        speaker-notes panes. The presenter layout has no audience chrome or pagination.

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
        Audience synchronization status: Synced, Rendering, or Disconnected.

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
        Show-PresenterScreen -Slide $slide -Settings $settings -VisibleBullets 2 -CurrentSlide 3 -TotalSlides 8 -AudienceStatus Synced

        Renders slide three with two revealed bullets and a synchronized audience.

    .EXAMPLE
        Show-PresenterScreen -Slide $slide -Settings $settings -NotesOffset 12 -Width 100 -Height 30

        Renders scrolled speaker notes for a 100x30 terminal.

    .OUTPUTS
        PSCustomObject. Notes and content viewport metrics for presenter navigation.

    .NOTES
        The minimum viable terminal is 77x17, providing a 36x12 content viewport per pane.
    #>
    [CmdletBinding()]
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
        [ValidateSet('Synced', 'Rendering', 'Disconnected')]
        [string]$AudienceStatus = 'Disconnected',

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
        $Width = $Host.UI.RawUI.WindowSize.Width
        $Height = $Host.UI.RawUI.WindowSize.Height
    }

    if ($Width -lt 77 -or $Height -lt 17) {
        $warning = [Spectre.Console.Text]::new(
            "Presenter view unavailable | Current: ${Width}x${Height} | Required: 77x17",
            [Spectre.Console.Style]::Parse('yellow')
        )
        $renderedWarning = Out-SpectreHost $warning
        Write-Host $renderedWarning
        return [PSCustomObject]@{
            ContentWidth         = 0
            ContentHeight        = 0
            EffectiveNotesOffset = $NotesOffset
            MaximumNotesOffset   = 0
            NotesPageSize        = 0
            IsBelowMinimum       = $true
        }
    }

    $newText = {
        param([AllowEmptyString()][string]$Text, [string]$Style)
        if ($Style) {
            return [Spectre.Console.Text]::new($Text, [Spectre.Console.Style]::Parse($Style))
        }
        [Spectre.Console.Text]::new($Text)
    }

    $newRows = {
        param([object[]]$Lines)
        $renderables = foreach ($line in $Lines) {
            & $newText -Text $line.Text -Style $line.Style
        }
        [Spectre.Console.Rows]::new([object[]]$renderables)
    }

    $truncate = {
        param([AllowEmptyString()][string]$Text, [int]$Width)
        if ($Width -le 0) { return '' }
        if ($Text.Length -le $Width) { return $Text }

        $keep = [Math]::Max(0, $Width - 1)
        for ($iteration = 0; $iteration -lt 4; $iteration++) {
            $suffix = " ... +$($Text.Length - $keep) chars"
            $newKeep = [Math]::Max(0, $Width - $suffix.Length)
            if ($newKeep -eq $keep) { break }
            $keep = $newKeep
        }

        $suffix = " ... +$($Text.Length - $keep) chars"
        if ($suffix.Length -ge $Width) {
            return $suffix.Substring(0, $Width)
        }
        $Text.Substring(0, $keep) + $suffix
    }

    $leftWidth = [Math]::Floor(($Width - 1) / 2)
    $bodyHeight = $Height - 4
    $contentWidth = $leftWidth - 2
    $contentHeight = $bodyHeight - 1

    $title = 'Untitled slide'
    $bodyContent = $Slide.Content
    if ($Slide.Content -match '^(#{1,3})[ \t]+(.+?)(?:\r?\n|$)') {
        $title = $Matches[2].Trim()
        $bodyContent = $Slide.Content -replace '^#{1,3}[ \t]+.+?(\r?\n|$)', ''
    }

    $headerWidth = $Width - 4
    $headerRows = [Spectre.Console.Rows]::new([object[]]@(
        (& $newText -Text (& $truncate -Text $title -Width $headerWidth) -Style 'bold'),
        (& $newText -Text (& $truncate -Text "Slide $CurrentSlide/$TotalSlides | Audience $($AudienceStatus.ToLowerInvariant())" -Width $headerWidth) -Style 'dim')
    ))
    $header = [Spectre.Console.Panel]::new($headerRows)
    $header.Border = [Spectre.Console.BoxBorder]::Rounded
    $header.Expand = $true
    $header.Padding = [Spectre.Console.Padding]::new(1, 0, 1, 0)

    if ($Slide.IsBlank -or $bodyContent -match '^\s*<!--\s*intentionally\s+blank\s*-->\s*$') {
        $bodyContent = ''
    }

    $formatTable = {
        param($Table, [int]$Width)
        $columnCount = $Table.Columns.Count
        $separatorWidth = 3 * ($columnCount - 1)
        $availableWidth = [Math]::Max($columnCount, $Width - $separatorWidth)
        $baseWidth = [Math]::Max(1, [Math]::Floor($availableWidth / $columnCount))
        $widths = @($baseWidth) * $columnCount
        for ($index = 0; $index -lt ($availableWidth - ($baseWidth * $columnCount)); $index++) {
            $widths[$index]++
        }

        $formatRow = {
            param([string[]]$Cells)
            $formattedCells = for ($column = 0; $column -lt $columnCount; $column++) {
                $cell = if ($column -lt $Cells.Count) { $Cells[$column] } else { '' }
                $keep = [Math]::Max(0, $widths[$column] - 1)
                if ($cell.Length -gt $widths[$column]) {
                    for ($iteration = 0; $iteration -lt 4; $iteration++) {
                        $suffix = "...+$($cell.Length - $keep)"
                        $newKeep = [Math]::Max(0, $widths[$column] - $suffix.Length)
                        if ($newKeep -eq $keep) { break }
                        $keep = $newKeep
                    }
                    $suffix = "...+$($cell.Length - $keep)"
                    $cell = if ($suffix.Length -ge $widths[$column]) {
                        $suffix.Substring(0, $widths[$column])
                    } else {
                        $cell.Substring(0, $keep) + $suffix
                    }
                }
                $cell.PadRight($widths[$column])
            }
            $formattedCells -join ' | '
        }

        $tableLines = [System.Collections.Generic.List[object]]::new()
        $tableLines.Add([PSCustomObject]@{ Text = & $formatRow $Table.Columns; Style = 'bold' })
        $separator = for ($column = 0; $column -lt $columnCount; $column++) { '-' * $widths[$column] }
        $tableLines.Add([PSCustomObject]@{ Text = $separator -join '-+-'; Style = 'dim' })
        foreach ($row in $Table.Rows) {
            $tableLines.Add([PSCustomObject]@{ Text = & $formatRow $row; Style = $null })
        }
        $tableLines
    }

    $fade = Resolve-FadeStyle -Settings $Settings
    $parsedLines = [System.Collections.Generic.List[object]]::new()
    $bulletIndex = 0
    $contentColumns = $bodyContent -split '(?m)^[ \t]*\|\|\|[ \t]*\r?$'
    foreach ($contentColumn in $contentColumns) {
        $lines = $contentColumn.Trim() -split '\r?\n'
        for ($lineIndex = 0; $lineIndex -lt $lines.Count; $lineIndex++) {
            $line = $lines[$lineIndex]
            if ([string]::IsNullOrWhiteSpace($line)) { continue }

            if ($line -match '^\s*```([\w-]+)?[ \t]*$') {
                $language = if ($Matches[1]) { $Matches[1] } else { 'code' }
                $parsedLines.Add([PSCustomObject]@{ Text = "[$language]"; Style = 'dim' })
                while (++$lineIndex -lt $lines.Count -and $lines[$lineIndex] -notmatch '^\s*```[ \t]*$') {
                    $parsedLines.Add([PSCustomObject]@{ Text = "  $($lines[$lineIndex])"; Style = 'aqua' })
                }
                continue
            }

            if ($line -match '^\s*\|.+\|\s*$' -and $lineIndex + 1 -lt $lines.Count -and $lines[$lineIndex + 1] -match '^\s*\|[\s:|\-]+\|\s*$') {
                $tableColumns = @($line.Trim().Trim('|') -split '\|' | ForEach-Object { $_.Trim() })
                $tableRows = [System.Collections.Generic.List[object]]::new()
                $lineIndex += 2
                while ($lineIndex -lt $lines.Count -and $lines[$lineIndex] -match '^\s*\|.+\|\s*$') {
                    $tableRows.Add(@($lines[$lineIndex].Trim().Trim('|') -split '\|' | ForEach-Object { $_.Trim() }))
                    $lineIndex++
                }
                $lineIndex--
                foreach ($tableLine in (& $formatTable -Table ([PSCustomObject]@{ Columns = $tableColumns; Rows = $tableRows }) -Width $contentWidth)) {
                    $parsedLines.Add($tableLine)
                }
                continue
            }

            $imageMatches = [regex]::Matches($line, '!\[([^\]]*)\]\(([^)]+)\)')
            if ($imageMatches.Count -gt 0) {
                $lastImageIndex = 0
                foreach ($imageMatch in $imageMatches) {
                    $textBefore = $line.Substring($lastImageIndex, $imageMatch.Index - $lastImageIndex).Trim()
                    if ($textBefore) {
                        $parsedLines.Add([PSCustomObject]@{ Text = $textBefore; Style = $null })
                    }
                    $parsedLines.Add([PSCustomObject]@{ Text = "Image: $($imageMatch.Groups[1].Value) -- $($imageMatch.Groups[2].Value)"; Style = 'yellow' })
                    $lastImageIndex = $imageMatch.Index + $imageMatch.Length
                }
                $textAfter = $line.Substring($lastImageIndex).Trim()
                if ($textAfter) {
                    $parsedLines.Add([PSCustomObject]@{ Text = $textAfter; Style = $null })
                }
                continue
            }

            if ($line -match '^\s*\*\s+(.+)$') {
                $bulletText = $Matches[1]
                if ($bulletIndex -lt $VisibleBullets) {
                    $bulletStyle = if ($fade.Enabled -and $bulletIndex -ne ($VisibleBullets - 1)) {
                        if ($fade.Color) { $fade.Color } else { 'dim' }
                    } else {
                        $null
                    }
                    $parsedLines.Add([PSCustomObject]@{ Text = "* $bulletText"; Style = $bulletStyle })
                } else {
                    $parsedLines.Add([PSCustomObject]@{ Text = "o Upcoming: $bulletText"; Style = 'dim' })
                }
                $bulletIndex++
                continue
            }

            $parsedLines.Add([PSCustomObject]@{ Text = $line; Style = $null })
        }
    }

    $contentLines = if ($parsedLines.Count -eq 0) {
        @([PSCustomObject]@{ Text = ' No non-title content'; Style = 'dim' })
    } else {
        @($parsedLines | ForEach-Object {
            [PSCustomObject]@{ Text = ' ' + (& $truncate -Text $_.Text -Width $contentWidth); Style = $_.Style }
        })
    }
    if ($contentLines.Count -gt $contentHeight) {
        $visibleLines = @($contentLines | Select-Object -First ([Math]::Max(0, $contentHeight - 1)))
        $hiddenLineCount = $contentLines.Count - $visibleLines.Count
        $contentLines = $visibleLines + [PSCustomObject]@{
            Text  = ' ' + (& $truncate -Text "... +$hiddenLineCount hidden lines" -Width $contentWidth)
            Style = 'yellow'
        }
    }
    $contentLines = @([PSCustomObject]@{ Text = ' SLIDE CONTENT'; Style = 'bold' }) + $contentLines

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
    $noteLines = @($wrappedNotes | Select-Object -Skip $effectiveNotesOffset -First $contentHeight | ForEach-Object {
        [PSCustomObject]@{
            Text  = ' ' + (& $truncate -Text $_ -Width $contentWidth)
            Style = if ($hasNotes) { $null } else { 'dim' }
        }
    })
    $noteLines = @([PSCustomObject]@{ Text = ' SPEAKER NOTES'; Style = 'bold' }) + $noteLines

    $left = New-SpectreLayout -Name left -Ratio 1 -Data (& $newRows -Lines $contentLines)
    $dividerText = ((1..$bodyHeight | ForEach-Object { '│' }) -join "`n")
    $divider = New-SpectreLayout -Name divider -Data (& $newText -Text $dividerText -Style 'dim')
    $divider.Size = 1
    $right = New-SpectreLayout -Name right -Ratio 1 -Data (& $newRows -Lines $noteLines)
    $body = New-SpectreLayout -Name body -Columns @($left, $divider, $right)
    $headerLayout = New-SpectreLayout -Name header -Data $header
    $headerLayout.Size = 4
    $root = New-SpectreLayout -Name root -Rows @($headerLayout, $body)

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

    if ($SlideChanged.IsPresent) { return 0 }
    if ($BelowMinimum.IsPresent) { return $Offset }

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
