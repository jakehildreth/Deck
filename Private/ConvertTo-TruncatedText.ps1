function ConvertTo-TruncatedText {
    <#
    .SYNOPSIS
        Truncates text to a fixed width with an accurate hidden-character count.

    .DESCRIPTION
        Keeps as much source text as fits, then appends an ellipsis and hidden-character
        count. If the count itself is wider than the viewport, returns the complete suffix
        so a table cell can wrap it instead of losing count digits.

    .PARAMETER Text
        Source text to truncate.

    .PARAMETER Width
        Available character width. Values below one return an empty string.

    .PARAMETER Compact
        Uses the table-cell suffix form `...+N` instead of ` ... +N chars`.

    .EXAMPLE
        ConvertTo-TruncatedText -Text 'A long presenter line' -Width 12

        Returns a 12-character line with an ellipsis and hidden-character count.

    .EXAMPLE
        ConvertTo-TruncatedText -Text 'abcdefghij' -Width 2 -Compact

        Returns `...+10`, preserving the complete count for a wrapped table cell.

    .EXAMPLE
        ConvertTo-TruncatedText -Text 'short' -Width 20

        Returns `short` unchanged.

    .OUTPUTS
        System.String. The source text, truncated text and count, or complete overflow suffix.

    .NOTES
        The suffix length and retained source length converge before the final count is computed.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        [AllowEmptyString()]
        [string]$Text,

        [Parameter(Mandatory)]
        [int]$Width,

        [Parameter()]
        [switch]$Compact
    )

    process {
        if ($Width -le 0) { return '' }
        if ($Text.Length -le $Width) { return $Text }

        $keep = [Math]::Max(0, $Width - 1)
        while ($true) {
            $hidden = $Text.Length - $keep
            $suffix = if ($Compact.IsPresent) { "...+$hidden" } else { " ... +$hidden chars" }
            $newKeep = [Math]::Max(0, $Width - $suffix.Length)
            if ($newKeep -eq $keep) { break }
            $keep = $newKeep
        }

        $hidden = $Text.Length - $keep
        $suffix = if ($Compact.IsPresent) { "...+$hidden" } else { " ... +$hidden chars" }
        if ($suffix.Length -ge $Width) {
            return $suffix
        }
        $Text.Substring(0, $keep) + $suffix
    }
}
