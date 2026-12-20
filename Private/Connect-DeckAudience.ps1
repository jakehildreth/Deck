function Connect-DeckAudience {
    <#
    .SYNOPSIS
        Connects an audience peer and sends its identity hello.
    .DESCRIPTION
        Opens a local byte-mode NamedPipeClientStream and identifies the audience before receiving presentation content.
    .PARAMETER SessionId
        The opaque presenter session identifier.
    .PARAMETER Endpoint
        The opaque presenter endpoint.
    .PARAMETER TimeoutMilliseconds
        The connection attempt timeout. The default is 10000 milliseconds.
    .OUTPUTS
        System.Management.Automation.PSCustomObject
        The connected audience stream and opaque connection data.
    .NOTES
        No presentation content is read or rendered by this function.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$SessionId,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Endpoint,

        [Parameter()]
        [ValidateRange(1, [int]::MaxValue)]
        [int]$TimeoutMilliseconds = 10000
    )

    $options = [System.IO.Pipes.PipeOptions]::CurrentUserOnly -bor [System.IO.Pipes.PipeOptions]::Asynchronous
    $client = [System.IO.Pipes.NamedPipeClientStream]::new(
        '.',
        $Endpoint,
        [System.IO.Pipes.PipeDirection]::InOut,
        $options
    )
    try {
        $client.Connect($TimeoutMilliseconds)
        $identity = Get-DeckPeerIdentity
        Write-DeckProtocolMessage -Stream $client -MessageType 'audienceHello' -SessionId $SessionId -Revision 0 -Payload $identity
        return [pscustomobject]@{
            Stream = $client
            SessionId = $SessionId
            Endpoint = $Endpoint
        }
    } catch {
        $client.Dispose()
        throw
    }
}
