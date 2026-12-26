function Read-DeckPairingCode {
    <#
    .SYNOPSIS
        Reads the four-digit presenter code from the console.
    .OUTPUTS
        System.String. The entered code without validation.
    #>
    [CmdletBinding()]
    [System.Diagnostics.CodeAnalysis.SuppressMessageAttribute(
        'PSAvoidUsingWriteHost', '',
        Justification = 'Writes an interactive pairing-code prompt directly to the terminal.')]
    [OutputType([string])]
    param()

    Write-Host 'Enter the four-digit presenter code: ' -NoNewline
    [Console]::ReadLine()
}
