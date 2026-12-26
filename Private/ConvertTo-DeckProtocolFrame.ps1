function ConvertTo-DeckProtocolFrame {
    <#
    .SYNOPSIS
        Serializes one Deck protocol envelope into a framed byte array.
    .DESCRIPTION
        Applies protocol message and size validation, UTF-8 JSON encoding, and the four-byte little-endian
        length prefix.
    .PARAMETER MessageType
        Protocol message name.
    .PARAMETER SessionId
        Opaque presentation session identifier.
    .PARAMETER Revision
        Monotonically increasing navigation revision.
    .PARAMETER Payload
        Message payload.
    .EXAMPLE
        ConvertTo-DeckProtocolFrame -MessageType 'renderComplete' -SessionId $id -Revision 2 -Payload @{}
        Serializes an acknowledgement.
    .EXAMPLE
        ConvertTo-DeckProtocolFrame -MessageType 'navigationSnapshot' -SessionId $id -Revision 3 -Payload $snapshot
        Serializes an absolute snapshot.
    .EXAMPLE
        ConvertTo-DeckProtocolFrame -MessageType 'presentation' -SessionId $id -Revision 0 -Payload $deck
        Serializes a sanitized presentation.
    .OUTPUTS
        System.Byte[].
    .NOTES
        Protocol names and frame limits come from Get-DeckProtocolDefinition.
    #>
    [CmdletBinding()]
    [OutputType([byte[]])]
    param(
        [Parameter(Mandatory)][string]$MessageType,
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$SessionId,
        [Parameter(Mandatory)][ValidateRange(0, [long]::MaxValue)][long]$Revision,
        [Parameter(Mandatory)][AllowNull()][object]$Payload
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
            'DeckProtocolFrameTooLarge', [System.Management.Automation.ErrorCategory]::InvalidData, $MessageType
        )
        $PSCmdlet.ThrowTerminatingError($errorRecord)
    }
    $frame = [byte[]]::new($bytes.Length + 4)
    [System.BitConverter]::GetBytes($bytes.Length).CopyTo($frame, 0)
    $bytes.CopyTo($frame, 4)
    ,$frame
}
