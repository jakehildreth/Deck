function Connect-DeckAudience {
    <#
    .SYNOPSIS
        Connects an audience peer and sends its identity hello.
    .DESCRIPTION
        Opens a local byte-mode NamedPipeClientStream and identifies the audience before receiving presentation
        content.
    .PARAMETER SessionId
        The opaque presenter session identifier.
    .PARAMETER Endpoint
        The opaque presenter endpoint.
    .PARAMETER TimeoutMilliseconds
        The connection attempt timeout. The default is 10000 milliseconds.
    .EXAMPLE
        $connection = Connect-DeckAudience -SessionId $sessionId -Endpoint $endpoint
        Connects an audience and sends its identity hello.
    .EXAMPLE
        $connection = Connect-DeckAudience -SessionId $sessionId -Endpoint $endpoint -TimeoutMilliseconds 2000
        Connects an audience with a two-second attempt timeout.
    .EXAMPLE
        $connection = Connect-DeckAudience -SessionId $sessionId -Endpoint $endpoint
        $connection.Stream.Dispose()
        Connects and then closes only the local audience connection.
    .OUTPUTS
        System.Management.Automation.PSCustomObject
        The connected audience stream and opaque connection data.
    .NOTES
        No presentation content is read or rendered by this function.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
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
        $writeParameters = @{
            Stream = $client
            MessageType = 'audienceHello'
            SessionId = $SessionId
            Revision = 0
            Payload = $identity
        }
        Write-DeckProtocolMessage @writeParameters
        [pscustomobject]@{
            Stream = $client
            SessionId = $SessionId
            Endpoint = $Endpoint
        }
    } catch {
        $primaryError = $_
        try {
            $client.Dispose()
        } catch {
            $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                [System.InvalidOperationException]::new(
                    "Failed to dispose the Deck audience connection: $($_.Exception.Message)", $_.Exception),
                'DeckAudienceConnectionDisposeFailed',
                [System.Management.Automation.ErrorCategory]::InvalidOperation,
                $client
            )
            $PSCmdlet.WriteError($errorRecord)
        }
        $PSCmdlet.ThrowTerminatingError($primaryError)
    }
}
