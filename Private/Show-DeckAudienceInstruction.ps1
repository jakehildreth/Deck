function Show-DeckAudienceInstruction {
    <#
    .SYNOPSIS
        Displays audience connection instructions.
    .DESCRIPTION
        Shows the short command and four-digit local connection code for a second terminal, including
        cancellation and reconnection guidance.
    .PARAMETER PairingCode
        The four-digit local connection code.
    .EXAMPLE
        Show-DeckAudienceInstruction -PairingCode '0042'
        Displays the audience instructions.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param(
        [Parameter(Mandatory)]
        [ValidatePattern('^[0-9]{4}$')]
        [string]$PairingCode
    )

    Write-Host ''
    Write-Host ('A second terminal is required for the audience. Open a new terminal and run this exact ' +
        'command there:')
    Write-Host 'Show-Deck -AudienceMode' -ForegroundColor Cyan
    Write-Host 'When prompted, enter the following code:'
    Write-Host $PairingCode -ForegroundColor Cyan
    Write-Host ''
    Write-Host 'Use the same OS user. On Windows, presenter and audience elevation must match.'
    Write-Host 'Waiting for the first audience. Press Escape, q, or Ctrl+C to cancel.'
    Write-Host 'If the audience disconnects, run Show-Deck -AudienceMode and enter the same code to reconnect.'
}
