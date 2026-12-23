function New-TableRenderable {
    <#
    .SYNOPSIS
        Creates a Spectre.Console Table renderable from a markdown table string.

    .DESCRIPTION
        Parses a markdown table (header row, separator row, and data rows) into
        PSCustomObjects and pipes them to Format-SpectreTable.

        Uses Rounded border style to match the aesthetic of New-CodeBlockPanel.

    .PARAMETER RawTable
        The raw markdown table string including header, separator, and data rows.
        Expected format:
            | Col1 | Col2 | Col3 |
            |------|:----:|-----:|
            | a    | b    | c    |

    .PARAMETER Centered
        When specified, wraps the table in Format-SpectreAligned with Center
        horizontal alignment.

    .PARAMETER MaxWidth
        Optional fixed table width for the presenter. Uses Markdown separators,
        truncates cells with complete hidden counts, and preserves every column.

    .PARAMETER SemanticTable
        A semantic table with aligned columns and inline cell semantics.

    .EXAMPLE
        $md = @'
        | Name | Value |
        |------|-------|
        | Foo  | 42    |
        '@
        New-TableRenderable -RawTable $md

        Returns a Spectre.Console.Table with two columns.

    .EXAMPLE
        $md = @'
        | Left | Center | Right |
        |:-----|:------:|------:|
        | a    | b      | c     |
        '@
        New-TableRenderable -RawTable $md -Centered

        Returns a centered table.

    .EXAMPLE
        $md = @'
        | Item |
        |------|
        | only |
        '@
        New-TableRenderable -RawTable $md

        Returns a single-column, single-row table.

    .OUTPUTS
        Spectre.Console.IRenderable. A Table (or centered Table) renderable for
        composition into slide layouts.

    .NOTES
        Follows the same helper pattern as New-CodeBlockPanel -- a shared private
        function called from ContentSlide, ImageSlide, and MultiColumnSlide renderers.
        Uses Format-SpectreTable from PwshSpectreConsole for table construction.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, ParameterSetName = 'Text')]
        [ValidateNotNullOrEmpty()]
        [string]$RawTable,

        [Parameter(Mandatory, ParameterSetName = 'Semantic')]
        [PSCustomObject]$SemanticTable,

        [Parameter()]
        [switch]$Centered,

        [Parameter()]
        [ValidateRange(1, [int]::MaxValue)]
        [int]$MaxWidth = 0
    )

    process {
        $convertSemanticCell = {
            param([PSCustomObject]$Cell)
            $prefix = if ($Cell.Bullet -eq 'Static') { $Cell.Indentation + '• ' } else { '' }
            $prefix + (ConvertTo-SpectreMarkup -Inlines $Cell.Inlines)
        }

        if ($PSCmdlet.ParameterSetName -eq 'Semantic') {
            $rawHeaderCells = @($SemanticTable.Columns)
            $headerCells = @($SemanticTable.Columns | ForEach-Object { & $convertSemanticCell $_ })
            $alignments = @($SemanticTable.Columns.Alignment)
            $dataCellRows = [System.Collections.Generic.List[object]]::new()
            foreach ($semanticRow in $SemanticTable.Rows) {
                [void]$dataCellRows.Add([object[]]@($semanticRow | ForEach-Object { & $convertSemanticCell $_ }))
            }
        } else {
            $lines = $RawTable -split "`r?`n" | Where-Object { $_.Trim() -ne '' }
            if ($lines.Count -lt 2) {
                Write-Warning 'Table requires at least a header and separator row'
                return [Spectre.Console.Text]::new($RawTable)
            }

            $rawHeaderCells = @($lines[0].Trim().Trim('|') -split '\|' | ForEach-Object { $_.Trim() })
            $headerCells = @($rawHeaderCells | ForEach-Object { ConvertTo-TableCell -Text $_ })
            $separatorCells = @($lines[1].Trim().Trim('|') -split '\|' | ForEach-Object { $_.Trim() })
            $alignments = @(for ($i = 0; $i -lt $headerCells.Count; $i++) {
                $alignment = 'Left'
                if ($i -lt $separatorCells.Count) {
                    $cell = $separatorCells[$i]
                    $leftColon = $cell.StartsWith(':')
                    $rightColon = $cell.EndsWith(':')
                    if ($leftColon -and $rightColon) {
                        $alignment = 'Center'
                    } elseif ($rightColon) {
                        $alignment = 'Right'
                    }
                }
                $alignment
            })
            $dataCellRows = [System.Collections.Generic.List[object]]::new()
            foreach ($dataLine in ($lines | Select-Object -Skip 2)) {
                $rawCells = @($dataLine.Trim().Trim('|') -split '\|' | ForEach-Object { $_.Trim() })
                [void]$dataCellRows.Add([object[]]@($rawCells | ForEach-Object { ConvertTo-TableCell -Text $_ }))
            }
        }

        $columnWidths = @()
        if ($MaxWidth -gt 0) {
            $columnCount = $rawHeaderCells.Count
            $minimumWidth = (2 * $columnCount) + 1
            if ($MaxWidth -lt $minimumWidth) {
                $exception = [System.ArgumentException]::new("A $columnCount-column table requires at least ${minimumWidth} characters to preserve every column and separator.")
                $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                    $exception,
                    'TableWidthTooSmall',
                    [System.Management.Automation.ErrorCategory]::InvalidArgument,
                    $MaxWidth
                )
                $PSCmdlet.ThrowTerminatingError($errorRecord)
            }
            $availableWidth = $MaxWidth - ($columnCount + 1)
            $baseWidth = [Math]::Floor($availableWidth / $columnCount)
            $columnWidths = @($baseWidth) * $columnCount
            for ($index = 0; $index -lt ($availableWidth - ($baseWidth * $columnCount)); $index++) {
                $columnWidths[$index]++
            }
        }

        # Property keys retain full header text so truncated duplicate labels cannot collapse columns.
        $truncateCell = {
            param([string]$Markup, [int]$Width)
            $visibleText = [Spectre.Console.Markup]::Remove($Markup)
            $truncated = ConvertTo-TruncatedText -Text $visibleText -Width $Width -Compact
            if ($truncated -ceq $visibleText) { return $Markup }

            $escaped = [Spectre.Console.Markup]::Escape($truncated)
            if ($Markup -match '^\[([^\]]+)\].*\[/\]$') {
                return "[$($Matches[1])]$escaped[/]"
            }
            $escaped
        }

        $properties = for ($i = 0; $i -lt $headerCells.Count; $i++) {
            $columnName = if ($MaxWidth -gt 0) {
                "Column$i"
            } elseif ($headerCells[$i]) {
                $headerCells[$i]
            } else {
                ' '
            }
            @{
                Name = $columnName
                Expression = $columnName
                Alignment = $alignments[$i]
            }
        }

        $dataObjects = foreach ($cells in $dataCellRows) {
            if ($columnWidths.Count -gt 0) {
                for ($index = 0; $index -lt $cells.Count -and $index -lt $columnWidths.Count; $index++) {
                    $cells[$index] = & $truncateCell -Markup $cells[$index] -Width $columnWidths[$index]
                }
            }
            $row = [ordered]@{}
            for ($i = 0; $i -lt $headerCells.Count; $i++) {
                $columnName = if ($MaxWidth -gt 0) {
                    "Column$i"
                } elseif ($headerCells[$i]) {
                    $headerCells[$i]
                } else {
                    ' '
                }
                $cellValue = if ($i -lt $cells.Count -and $cells[$i]) { $cells[$i] } else { ' ' }
                $row[$columnName] = $cellValue
            }
            [PSCustomObject]$row
        }

        # --- pipe to Format-SpectreTable ---
        # AllowMarkup is required: cells now contain Spectre markup from ConvertTo-TableCell
        $border = if ($MaxWidth -gt 0) { 'Markdown' } else { 'Rounded' }
        $tableParams = @{
            Data        = $dataObjects
            Border      = $border
            Property    = $properties
            AllowMarkup = $true
        }
        $tableRenderable = Format-SpectreTable @tableParams

        if ($MaxWidth -gt 0) {
            $tableRenderable.Width = $MaxWidth
            $tableRenderable.Expand = $false
            for ($index = 0; $index -lt $columnWidths.Count; $index++) {
                $headerText = & $truncateCell -Markup $headerCells[$index] -Width $columnWidths[$index]
                $tableRenderable.Columns[$index].Header = [Spectre.Console.Markup]::new($headerText)
                $tableRenderable.Columns[$index].Width = $columnWidths[$index]
                $tableRenderable.Columns[$index].Padding = [Spectre.Console.Padding]::new(0, 0, 0, 0)
                $tableRenderable.Columns[$index].NoWrap = $false
            }
        }

        if ($Centered) {
            return Format-SpectreAligned -Data $tableRenderable -HorizontalAlignment Center
        }

        $tableRenderable
    }
}
