function Resolve-DeckFigletFontPath {
    <#
    .SYNOPSIS
        Resolves the .flf font file for a heading level.
    .DESCRIPTION
        Applies Deck's terminal font defaults per heading level: level one uses the
        bundled Standard font, level two uses small, and level three uses mini.
        An explicit font name or existing path always wins so author settings are
        honored exactly as the terminal renderers honor them.
    .PARAMETER Setting
        The h1, h2, or h3 font setting value, which may be empty, 'default', a font
        name, or a path to a .flf file.
    .PARAMETER Level
        The heading level used to choose the default font.
    .EXAMPLE
        Resolve-DeckFigletFontPath -Setting 'default' -Level 2
        Returns the bundled small.flf path.
    .EXAMPLE
        Resolve-DeckFigletFontPath -Setting 'blocco' -Level 1
        Returns the bundled blocco.flf path.
    .OUTPUTS
        System.String, or $null when no font file can be found.
    .NOTES
        The document adapter consumes the returned path without loading Spectre.
    #>
    [CmdletBinding()]
    param(
        [Parameter()]
        [AllowEmptyString()]
        [string]$Setting,

        [Parameter(Mandatory = $true)]
        [ValidateRange(1, 3)]
        [int]$Level
    )

    $defaultFont = switch ($Level) {
        1 { 'Standard' }
        2 { 'small' }
        3 { 'mini' }
    }
    $fontName = if (-not $Setting -or $Setting -eq 'default') { $defaultFont } else { $Setting }
    if (Test-Path -LiteralPath $fontName -PathType Leaf) {
        return (Resolve-Path -LiteralPath $fontName).Path
    }
    $fontPath = Join-Path ($PSScriptRoot -replace '[/\\]Private$') "Fonts/$fontName.flf"
    if (Test-Path -LiteralPath $fontPath -PathType Leaf) {
        return $fontPath
    }
    $null
}

function Import-DeckFlfFont {
    <#
    .SYNOPSIS
        Parses a FIGlet .flf font file into glyph rows.
    .DESCRIPTION
        Reads the standard FIGlet font format: the header line, comment lines, and
        fixed-height glyph cells terminated by an end-of-line marker. Each glyph is
        stored as its raw rows so callers can concatenate and render them without a
        terminal or Spectre dependency.
    .PARAMETER Path
        The .flf font file to read.
    .EXAMPLE
        $font = Import-DeckFlfFont -Path ./Fonts/Standard.flf
        $font.Height
    .OUTPUTS
        PSCustomObject with Hardblank, Height, and Glyphs (ordered dictionary keyed by
        code point).
    .NOTES
        Parsing mirrors the FIGlet specification used by Spectre.Console so rendered
        rows match the terminal presentation.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    $lines = [System.IO.File]::ReadAllText($Path) -split "\r?\n"
    if ($lines.Count -eq 0) {
        throw "FIGlet font '$Path' is empty."
    }
    $header = $lines[0].Split([char[]]@(' ', "`t"), [System.StringSplitOptions]::RemoveEmptyEntries)
    if ($header.Count -lt 6 -or $header[0].Length -lt 6) {
        throw "FIGlet font '$Path' has an invalid header."
    }

    $hardblank = $header[0][5]
    $height = [int]$header[1]
    $commentLines = [int]$header[5]
    $body = $lines[($commentLines + 1)..($lines.Count - 1)]
    $endOfLine = [string]$body[0].Trim()[-1]

    $glyphs = @{}
    $index = 32
    $buffer = [System.Collections.Generic.List[string]]::new()
    $indexOverridden = $false
    $hasOverriddenIndex = $false
    foreach ($line in $body) {
        if (-not $line.EndsWith($endOfLine, [System.StringComparison]::Ordinal)) {
            $words = $line.Split([char[]]@(' ', "`t"), [System.StringSplitOptions]::RemoveEmptyEntries)
            if ($words.Count -gt 0 -and $words[0] -match '^(?:0x[0-9a-fA-F]+|\d+)$') {
                $index = [int]$words[0]
                $indexOverridden = $true
                $hasOverriddenIndex = $true
                $buffer.Clear()
                continue
            }
        }

        if ($hasOverriddenIndex -and -not $indexOverridden) {
            continue
        }

        $buffer.Add($line.TrimEnd($endOfLine.ToCharArray()))
        if ($buffer.Count -eq $height) {
            $glyphs[$index] = [string[]]$buffer.ToArray()
            $buffer.Clear()
            if (-not $hasOverriddenIndex) {
                $index++
            }
            $indexOverridden = $false
        }
    }

    [PSCustomObject]@{
        Hardblank = $hardblank
        Height = $height
        Glyphs = $glyphs
    }
}

function New-DeckFigletRows {
    <#
    .SYNOPSIS
        Renders text as FIGlet ASCII-art rows without a terminal dependency.
    .DESCRIPTION
        Lays out the requested text with the given .flf font and returns one string
        per rendered row. Words are concatenated at full size and wrapped at
        MaxWidth, mirroring Deck's terminal figlet presentation. Hardblanks are
        rendered as spaces and trailing whitespace is trimmed so callers can emit
        the rows directly.
    .PARAMETER Text
        The text to render as ASCII art.
    .PARAMETER FontPath
        The .flf font file to use.
    .PARAMETER MaxWidth
        The maximum rendered width in columns before wrapping.
    .PARAMETER AsGroups
        Returns one newline-joined string per wrapped figlet group instead of
        flattening every group into one row sequence.
    .EXAMPLE
        New-DeckFigletRows -Text 'Deck' -FontPath ./Fonts/Standard.flf
        Returns the six Standard-font rows for 'Deck'.
    .OUTPUTS
        System.String[].
    .NOTES
        The layout matches Spectre.Console's default full-size figlet mode so the
        document adapter reproduces terminal headings exactly.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Text,

        [Parameter(Mandatory = $true)]
        [string]$FontPath,

        [Parameter()]
        [ValidateRange(1, [int]::MaxValue)]
        [int]$MaxWidth = 100,

        [Parameter()]
        [switch]$AsGroups
    )

    $font = Import-DeckFlfFont -Path $FontPath
    $glyphs = $font.Glyphs
    $hardblank = $font.Hardblank

    $glyphWidth = {
        param([char]$Character)
        $code = [int]$Character
        if (-not $glyphs.ContainsKey($code)) { return 0 }
        ($glyphs[$code] | Measure-Object -Property Length -Maximum).Maximum
    }

    $rows = [System.Collections.Generic.List[object]]::new()
    $line = [System.Collections.Generic.List[string[]]]::new()
    $totalWidth = 0
    foreach ($word in [regex]::Matches($Text, '\s+|\S+')) {
        $characters = foreach ($character in $word.Value.ToCharArray()) {
            $code = [int]$character
            if ($glyphs.ContainsKey($code)) { [char]$character }
        }
        $characters = @($characters)
        $width = 0
        foreach ($character in $characters) { $width += & $glyphWidth $character }

        if ($width + $totalWidth -lt $MaxWidth) {
            foreach ($character in $characters) { [void]$line.Add($glyphs[[int]$character]) }
            $totalWidth += $width
        } elseif ($width -lt $MaxWidth) {
            [void]$rows.Add($line.ToArray())
            $line.Clear()
            $totalWidth = 0
            foreach ($character in $characters) { [void]$line.Add($glyphs[[int]$character]) }
            $totalWidth += $width
        } else {
            foreach ($character in $characters) {
                $characterWidth = & $glyphWidth $character
                if ($totalWidth + $characterWidth -gt $MaxWidth) {
                    [void]$rows.Add($line.ToArray())
                    $line.Clear()
                    $totalWidth = 0
                }
                [void]$line.Add($glyphs[[int]$character])
                $totalWidth += $characterWidth
            }
        }
    }
    if ($line.Count -gt 0) {
        [void]$rows.Add($line.ToArray())
    }

    foreach ($row in $rows) {
        [string[]]$renderedRows = for ($lineIndex = 0; $lineIndex -lt $font.Height; $lineIndex++) {
            $rendered = -join ($row | ForEach-Object { $_[$lineIndex] })
            $rendered.Replace($hardblank, ' ').TrimEnd(' ')
        }
        if ($AsGroups.IsPresent) {
            [string]::Join("`n", $renderedRows)
        } else {
            $renderedRows
        }
    }
}
