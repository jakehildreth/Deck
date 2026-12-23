function ConvertTo-DeckSemanticSlide {
    <#
    .SYNOPSIS
        Converts parsed slide content into a format-neutral semantic model.

    .DESCRIPTION
        Recognizes title and section slides and represents their headings, inline
        formatting, links, and final progressive-bullet state without terminal or
        PDF concerns. Returns null for slide types that have not yet migrated.

    .PARAMETER Slide
        The parsed slide containing Markdown content.

    .PARAMETER VisibleBullets
        The absolute number of progressive bullets revealed for terminal rendering.

    .EXAMPLE
        ConvertTo-DeckSemanticSlide -Slide ([PSCustomObject]@{ Content = '# Deck' })

        Returns a title slide containing one level-one heading block.

    .EXAMPLE
        ConvertTo-DeckSemanticSlide -Slide ([PSCustomObject]@{ Content = '# [Deck](https://example.com)' })

        Returns a title heading with a link inline.

    .EXAMPLE
        ConvertTo-DeckSemanticSlide -Slide ([PSCustomObject]@{ Content = '## Section' })

        Returns a section slide containing one level-two heading block.

    .OUTPUTS
        PSCustomObject or null.

    .NOTES
        Inline Source values retain authored Markdown so adapters can preserve
        established literal fallbacks. Title and section slides have no progressive
        bullets, so their semantic reveal state is always final.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [PSCustomObject]$Slide,

        [Parameter()]
        [ValidateRange(0, [int]::MaxValue)]
        [int]$VisibleBullets = 0
    )

    $slideType = if ($Slide.Content -match '^\s*#\s+.+$' -and $Slide.Content -notmatch '\n[^#]') {
        'Title'
    } elseif ($Slide.Content -match '^\s*##\s+.+$' -and $Slide.Content -notmatch '\n[^#]') {
        'Section'
    } else {
        return $null
    }
    $headingLevel = if ($slideType -eq 'Title') { 1 } else { 2 }

    if ($Slide.Content -notmatch "^#{$headingLevel}\s+(.+)$") {
        throw "$slideType slide does not contain a valid $('#' * $headingLevel) heading"
    }

    $headingText = $Matches[1].Trim()
    $inlinePattern = '`[^`]+`|<span\s+style=[''"]color:\s*\w+[''"]>.*?</span>|<(?<tag>\w+)>.*?</\k<tag>>|\*\*[^*]+\*\*|__[^_]+__|~~[^~]+~~|(?<!\*)\*(?!\*)[^*]+(?<!\*)\*(?!\*)|(?<!_)_(?!_)[^_]+(?<!_)_(?!_)|(?<!!)\[[^\]]+\]\(https?://[^)]+\)'
    $inlines = [System.Collections.Generic.List[object]]::new()
    $position = 0

    foreach ($match in [regex]::Matches($headingText, $inlinePattern)) {
        if ($match.Index -gt $position) {
            $text = $headingText.Substring($position, $match.Index - $position)
            [void]$inlines.Add([PSCustomObject]@{
                Type = 'Text'
                Text = $text
                Source = $text
                Color = $null
                Url = $null
            })
        }

        $source = $match.Value
        $type = 'Text'
        $text = $source
        $color = $null
        $url = $null

        if ($source -match '^`([^`]+)`$') {
            $type = 'Code'
            $text = $Matches[1]
        } elseif ($source -match '^<span\s+style=[''"]color:\s*(\w+)[''"]>(.*?)</span>$') {
            $type = 'Color'
            $color = $Matches[1]
            $text = $Matches[2]
        } elseif ($source -match '^<(\w+)>(.*?)</\1>$') {
            $type = 'Color'
            $color = $Matches[1]
            $text = $Matches[2]
        } elseif ($source -match '^\[([^\]]+)\]\((https?://[^)]+)\)$') {
            $type = 'Link'
            $text = $Matches[1]
            $url = $Matches[2]
        } elseif ($source -match '^\*\*[^*]+\*\*$|^__[^_]+__$') {
            $type = 'Bold'
            $text = $source.Substring(2, $source.Length - 4)
        } elseif ($source -match '^~~[^~]+~~$') {
            $type = 'Strikethrough'
            $text = $source.Substring(2, $source.Length - 4)
        } else {
            $type = 'Italic'
            $text = $source.Substring(1, $source.Length - 2)
        }

        [void]$inlines.Add([PSCustomObject]@{
            Type = $type
            Text = $text
            Source = $source
            Color = $color
            Url = $url
        })
        $position = $match.Index + $match.Length
    }

    if ($position -lt $headingText.Length) {
        $text = $headingText.Substring($position)
        [void]$inlines.Add([PSCustomObject]@{
            Type = 'Text'
            Text = $text
            Source = $text
            Color = $null
            Url = $null
        })
    }

    [PSCustomObject]@{
        Type = $slideType
        Blocks = [object[]]@([PSCustomObject]@{
            Type = 'Heading'
            Level = $headingLevel
            Inlines = [object[]]$inlines.ToArray()
        })
        RevealState = [PSCustomObject]@{
            VisibleProgressiveBullets = 0
            TotalProgressiveBullets = 0
            IsFinal = $true
        }
    }
}
