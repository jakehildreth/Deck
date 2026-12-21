function Get-DeckAudienceCommand {
    <#
    .SYNOPSIS
        Formats the exact audience connection command.
    .DESCRIPTION
        Quotes opaque session and endpoint values as PowerShell single-quoted literals.
    .PARAMETER SessionId
        The opaque presenter session identifier.
    .PARAMETER Endpoint
        The opaque presenter endpoint.
    .EXAMPLE
        Get-DeckAudienceCommand -SessionId 'abc123' -Endpoint '/tmp/deck/p.sock'
        Returns the audience command for a Unix presenter.
    .EXAMPLE
        Get-DeckAudienceCommand -SessionId 'abc123' -Endpoint 'deck-pipe'
        Returns the audience command for a Windows presenter.
    .EXAMPLE
        Get-DeckAudienceCommand -SessionId "a'b" -Endpoint "c'd"
        Escapes embedded single quotes in opaque connection data.
    .OUTPUTS
        System.String.
    .NOTES
        The command contains no discovery, defaults, or derived connection values.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$SessionId,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Endpoint
    )

    $quotedSession = "'" + $SessionId.Replace("'", "''") + "'"
    $quotedEndpoint = "'" + $Endpoint.Replace("'", "''") + "'"
    return "Show-Deck -AudienceMode -SessionId $quotedSession -Endpoint $quotedEndpoint"
}
