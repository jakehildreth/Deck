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
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$RawTable,

        [Parameter()]
        [switch]$Centered,

        [Parameter()]
        [ValidateRange(1, [int]::MaxValue)]
        [int]$MaxWidth = 0
    )

    process {
        # Split into non-empty lines
        $lines = $RawTable -split "`r?`n" | Where-Object { $_.Trim() -ne '' }

        if ($lines.Count -lt 2) {
            Write-Warning 'Table requires at least a header and separator row'
            return [Spectre.Console.Text]::new($RawTable)
        }

        # --- parse header row ---
        $rawHeaderCells = @($lines[0].Trim().Trim('|') -split '\|' | ForEach-Object { $_.Trim() })
        $columnWidths = @()
        if ($MaxWidth -gt 0) {
            $columnCount = $rawHeaderCells.Count
            $minimumWidth = (2 * $columnCount) + 1
            if ($MaxWidth -lt $minimumWidth) {
                throw [System.ArgumentException]::new("A $columnCount-column table requires at least ${minimumWidth} characters to preserve every column and separator.")
            }
            $availableWidth = $MaxWidth - ($columnCount + 1)
            $baseWidth = [Math]::Floor($availableWidth / $columnCount)
            $columnWidths = @($baseWidth) * $columnCount
            for ($index = 0; $index -lt ($availableWidth - ($baseWidth * $columnCount)); $index++) {
                $columnWidths[$index]++
            }
        }
        # Property keys retain full header text so truncated duplicate labels cannot collapse columns.
        $headerCells = @($lines[0].Trim().Trim('|') -split '\|' | ForEach-Object { ConvertTo-TableCell -Text $_.Trim() })

        # --- parse separator row for alignment ---
        $separatorCells = @($lines[1].Trim().Trim('|') -split '\|' | ForEach-Object { $_.Trim() })

        # Build -Property array with alignment from separator row
        $properties = for ($i = 0; $i -lt $headerCells.Count; $i++) {
            $columnName = if ($headerCells[$i]) { $headerCells[$i] } else { ' ' }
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
            @{
                Name      = $columnName
                Expression = $columnName
                Alignment = $alignment
            }
        }

        # --- build PSCustomObjects from data rows ---
        $dataLines = $lines | Select-Object -Skip 2
        $dataObjects = foreach ($dataLine in $dataLines) {
            $rawCells = @($dataLine.Trim().Trim('|') -split '\|' | ForEach-Object { $_.Trim() })
            $cells = @($dataLine.Trim().Trim('|') -split '\|' | ForEach-Object { ConvertTo-TableCell -Text $_.Trim() })
            if ($columnWidths.Count -gt 0) {
                for ($index = 0; $index -lt $rawCells.Count; $index++) {
                    $cellText = $rawCells[$index]
                    if ($index -lt $columnWidths.Count) {
                        $cellText = ConvertTo-TruncatedText -Text $cellText -Width $columnWidths[$index] -Compact
                    }
                    $cells[$index] = ConvertTo-TableCell -Text $cellText
                }
            }
            $row = [ordered]@{}
            for ($i = 0; $i -lt $headerCells.Count; $i++) {
                $columnName = if ($headerCells[$i]) { $headerCells[$i] } else { ' ' }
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
                $headerText = ConvertTo-TruncatedText -Text $rawHeaderCells[$index] -Width $columnWidths[$index] -Compact
                $tableRenderable.Columns[$index].Header = [Spectre.Console.Markup]::new((ConvertTo-TableCell -Text $headerText))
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
