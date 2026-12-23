function ConvertTo-TableCell {
    <#
    .SYNOPSIS
        Converts a markdown table cell string into Spectre Console markup.

    .DESCRIPTION
        Transforms a single table cell's inline markdown (bold, italic, code,
        strikethrough, HTML color tags, links) into Spectre Console markup via
        ConvertTo-SpectreMarkup. Markdown links [text](url) become clickable
        [link=url]text[/] hyperlinks in terminals that support OSC 8; elsewhere
        Spectre.Console degrades them to plain text.

        Leading list markers are NOT protected: a leading '- ' or '* ' (marker
        followed by whitespace) is treated as a bullet and converts to the bullet
        character, matching body-text behavior. Data like '-5%' (no space after the
        dash) is untouched because the bullet regex requires trailing whitespace.

    .PARAMETER Text
        The raw cell text. May be empty or whitespace.

    .EXAMPLE
        ConvertTo-TableCell -Text '[@jeffhicks](https://techhub.social/@JeffHicks)'

        Returns: '[link=https://techhub.social/@JeffHicks]@jeffhicks[/]'

    .EXAMPLE
        ConvertTo-TableCell -Text '<green>online</green>'

        Returns: '[green]online[/]'

    .EXAMPLE
        ConvertTo-TableCell -Text '- 5%'

        Returns: '• 5%' (leading '- ' is a bullet; use '-5%' for literal data)

    .OUTPUTS
        System.String. The cell content as Spectre Console markup.

    .NOTES
        Bullet conversion is inherited from ConvertTo-SpectreMarkup. Because a cell
        is a single line, the leading-marker regex applies at the start of the cell.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Text
    )

    process {
        # Links, bullets, and inline formatting are all handled by ConvertTo-SpectreMarkup.
        ConvertTo-SpectreMarkup -Text $Text
    }
}

function ConvertTo-DeckSemanticTable {
    <#
    .SYNOPSIS
        Parses a Markdown table into shared semantic cells and alignment.
    .DESCRIPTION
        Converts header, separator, and data rows once for both terminal table
        construction and format-neutral slide semantics.
    .PARAMETER RawTable
        The Markdown table including header and separator rows.
    .EXAMPLE
        ConvertTo-DeckSemanticTable -RawTable "| Name | Value |`n| --- | ---: |`n| A | 1 |"
        Returns a left-aligned Name column and right-aligned Value column.
    .EXAMPLE
        ConvertTo-DeckSemanticTable -RawTable "| **Name** |`n| --- |`n| `code` |"
        Retains inline formatting in header and data cells.
    .EXAMPLE
        ConvertTo-DeckSemanticTable -RawTable "| Item |`n| --- |`n| - one |"
        Represents a leading list marker as a static bullet.
    .OUTPUTS
        PSCustomObject.
    .NOTES
        Missing data cells are represented as empty semantic text cells.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$RawTable
    )

    $convertCell = {
        param([string]$Text)
        $bullet = $null
        $indentation = ''
        $cellText = $Text
        if ($Text -match '^(\s*)[-*]\s+(.*)$') {
            $bullet = 'Static'
            $indentation = $Matches[1]
            $cellText = $Matches[2]
        }
        [PSCustomObject]@{
            Bullet = $bullet
            Indentation = $indentation
            Inlines = [object[]]@(ConvertTo-DeckSemanticInline -Text $cellText)
        }
    }

    $tableLines = @($RawTable -split "`r?`n" | Where-Object { $_.Trim() -ne '' })
    $headerCells = @($tableLines[0].Trim().Trim('|') -split '\|' | ForEach-Object { $_.Trim() })
    $separatorCells = @($tableLines[1].Trim().Trim('|') -split '\|' | ForEach-Object { $_.Trim() })
    $columns = [System.Collections.Generic.List[object]]::new()
    for ($columnIndex = 0; $columnIndex -lt $headerCells.Count; $columnIndex++) {
        $alignment = 'Left'
        if ($columnIndex -lt $separatorCells.Count) {
            $separator = $separatorCells[$columnIndex]
            $leftColon = $separator.StartsWith(':')
            $rightColon = $separator.EndsWith(':')
            if ($leftColon -and $rightColon) {
                $alignment = 'Center'
            } elseif ($rightColon) {
                $alignment = 'Right'
            }
        }
        $cell = & $convertCell $headerCells[$columnIndex]
        [void]$columns.Add([PSCustomObject]@{
            Alignment = $alignment
            Bullet = $cell.Bullet
            Indentation = $cell.Indentation
            Inlines = $cell.Inlines
        })
    }

    $rows = [System.Collections.Generic.List[object]]::new()
    foreach ($dataLine in @($tableLines | Select-Object -Skip 2)) {
        $rawCells = @($dataLine.Trim().Trim('|') -split '\|' | ForEach-Object { $_.Trim() })
        $cells = [System.Collections.Generic.List[object]]::new()
        for ($columnIndex = 0; $columnIndex -lt $headerCells.Count; $columnIndex++) {
            $cellText = if ($columnIndex -lt $rawCells.Count) { $rawCells[$columnIndex] } else { '' }
            [void]$cells.Add((& $convertCell $cellText))
        }
        [void]$rows.Add([object[]]$cells.ToArray())
    }

    [PSCustomObject]@{
        Type = 'Table'
        RawTable = $RawTable
        Columns = [object[]]$columns.ToArray()
        Rows = [object[]]$rows.ToArray()
    }
}
