function Resolve-DeckHeadingFont {
    <#
    .SYNOPSIS
        Resolves the configured FIGlet font path for a heading.
    .PARAMETER HeadingLevel
        Markdown heading level from 1 through 3.
    .PARAMETER Settings
        Deck settings containing h1, h2, and h3 font values.
    .PARAMETER Section
        Resolves a heading-only section slide, whose default font is small.
    .OUTPUTS
        The font path, or null when Spectre's built-in font should be used.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [ValidateRange(1, 3)]
        [int]$HeadingLevel,

        [Parameter(Mandatory)]
        [hashtable]$Settings,

        [Parameter()]
        [switch]$Section
    )

    $settingName = "h$HeadingLevel"
    $fontName = $Settings[$settingName]
    if ([string]::IsNullOrWhiteSpace($fontName) -or $fontName -eq 'default') {
        if ($HeadingLevel -eq 3) {
            $fontName = 'mini'
        } elseif ($Section.IsPresent) {
            $fontName = 'small'
        } else {
            return $null
        }
    }

    if (Test-Path $fontName) {
        $fontName
    } else {
        $fontPath = Join-Path -Path ($PSScriptRoot -replace '[/\\]Private$') -ChildPath "Fonts/$fontName.flf"
        if (Test-Path $fontPath) {
            $fontPath
        } else {
            return $null
        }
    }
}
