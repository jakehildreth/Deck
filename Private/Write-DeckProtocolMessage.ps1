function Write-DeckProtocolMessage {
    <#
    .SYNOPSIS
        Writes one Deck protocol frame.
    .DESCRIPTION
        Serializes a versioned envelope as UTF-8 JSON and prefixes it with a four-byte little-endian payload length.
    .PARAMETER Stream
        The writable pipe or stream.
    .PARAMETER MessageType
        The protocol message type.
    .PARAMETER SessionId
        The opaque presentation session identifier.
    .PARAMETER Revision
        The monotonically increasing navigation revision.
    .PARAMETER Payload
        The message payload.
    .EXAMPLE
        Write-DeckProtocolMessage -Stream $stream -MessageType 'navigationSnapshot' -SessionId $sessionId -Revision 4 -Payload $snapshot
        Writes an absolute navigation snapshot.
    .EXAMPLE
        Write-DeckProtocolMessage -Stream $stream -MessageType 'presentation' -SessionId $sessionId -Revision 0 -Payload $presentation
        Writes a sanitized presentation frame.
    .EXAMPLE
        Write-DeckProtocolMessage -Stream $stream -MessageType 'renderComplete' -SessionId $sessionId -Revision 4 -Payload @{}
        Acknowledges a completed audience render.
    .OUTPUTS
        None.
    .NOTES
        Message names, the protocol version, and frame limits come from Get-DeckProtocolDefinition.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [System.IO.Stream]$Stream,

        [Parameter(Mandatory = $true)]
        [string]$MessageType,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$SessionId,

        [Parameter(Mandatory = $true)]
        [ValidateRange(0, [long]::MaxValue)]
        [long]$Revision,

        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [object]$Payload
    )

    $definition = Get-DeckProtocolDefinition
    if ($MessageType -notin $definition.MessageTypes) {
        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
            [System.IO.InvalidDataException]::new("Unknown protocol message type $MessageType."),
            'DeckProtocolUnknownMessageType',
            [System.Management.Automation.ErrorCategory]::InvalidData,
            $MessageType
        )
        $PSCmdlet.ThrowTerminatingError($errorRecord)
    }

    $envelope = [ordered]@{
        protocolVersion = $definition.ProtocolVersion
        messageType = $MessageType
        sessionId = $SessionId
        revision = $Revision
        payload = $Payload
    }
    $json = ConvertTo-Json -InputObject $envelope -Depth 32 -Compress
    $bytes = [System.Text.UTF8Encoding]::new($false).GetBytes($json)
    $maximumLength = $definition.FrameLimits[$MessageType]
    if ($bytes.Length -gt $maximumLength) {
        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
            [System.IO.InvalidDataException]::new("The $MessageType frame exceeds its $maximumLength-byte limit."),
            'DeckProtocolFrameTooLarge',
            [System.Management.Automation.ErrorCategory]::InvalidData,
            $MessageType
        )
        $PSCmdlet.ThrowTerminatingError($errorRecord)
    }

    $header = [System.BitConverter]::GetBytes($bytes.Length)
    $Stream.Write($header, 0, $header.Length)
    $Stream.Write($bytes, 0, $bytes.Length)
    $Stream.Flush()
}
