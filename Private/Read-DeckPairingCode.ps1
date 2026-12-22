function Read-DeckPairingCode {
    <#
    .SYNOPSIS
        Reads the four-digit presenter code from the console.
    .OUTPUTS
        System.String. The entered code without validation.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    Write-Host 'Enter the four-digit presenter code: ' -NoNewline
    return [Console]::ReadLine()
}
