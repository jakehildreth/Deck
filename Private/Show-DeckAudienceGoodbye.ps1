function Show-DeckAudienceGoodbye {
    <#
    .SYNOPSIS
        Shows the audience goodbye screen after a presenter disconnects.
    .DESCRIPTION
        Clears the audience terminal, centers the ordinary-mode goodbye message, and pauses briefly before
        clearing the screen.
    .EXAMPLE
        Show-DeckAudienceGoodbye
        Displays the centered goodbye message.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param()

    Write-Host "$([char]27)[H" -NoNewline
    $dimensions = Get-TerminalDimension
    $windowWidth = $dimensions.Width
    $windowHeight = $dimensions.Height
    $goodbyeText = 'Goodbye! '
    $heart = '<3'
    $fullMessageLength = $goodbyeText.Length + $heart.Length
    $verticalPadding = [math]::Floor($windowHeight / 2)
    $horizontalPadding = [math]::Max(0, [math]::Floor(($windowWidth - $fullMessageLength) / 2))

    for ($i = 0; $i -lt $windowHeight; $i++) {
        if ($i -eq $verticalPadding) {
            Write-Host (' ' * $horizontalPadding) -NoNewline
            Write-Host $goodbyeText -NoNewline
            Write-Host $heart -ForegroundColor Magenta -NoNewline
            Write-Host (' ' * [math]::Max(0, $windowWidth - $horizontalPadding - $fullMessageLength))
        } else {
            Write-Host (' ' * $windowWidth)
        }
    }

    Start-Sleep -Milliseconds 800
    Clear-Host
}
