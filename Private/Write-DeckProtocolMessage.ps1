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
    .PARAMETER ProtocolVersion
        The protocol version. The default is 1.
    .OUTPUTS
        None.
    .NOTES
        Presentation frames are limited to 16 MiB. All other frames are limited to 64 KiB.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [System.IO.Stream]$Stream,

        [Parameter(Mandatory = $true)]
        [ValidateSet('audienceHello', 'connectionAccepted', 'connectionRejected', 'presentation', 'navigationSnapshot', 'renderComplete', 'renderError')]
        [string]$MessageType,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$SessionId,

        [Parameter(Mandatory = $true)]
        [ValidateRange(0, [long]::MaxValue)]
        [long]$Revision,

        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [object]$Payload,

        [Parameter()]
        [int]$ProtocolVersion = 1
    )

    $envelope = [ordered]@{
        protocolVersion = $ProtocolVersion
        messageType = $MessageType
        sessionId = $SessionId
        revision = $Revision
        payload = $Payload
    }
    $json = ConvertTo-Json -InputObject $envelope -Depth 32 -Compress
    $bytes = [System.Text.UTF8Encoding]::new($false).GetBytes($json)
    $maximumLength = if ($MessageType -eq 'presentation') { 16MB } else { 64KB }
    if ($bytes.Length -gt $maximumLength) {
        throw [System.IO.InvalidDataException]::new("The $MessageType frame exceeds its $maximumLength-byte limit.")
    }

    $header = [System.BitConverter]::GetBytes($bytes.Length)
    $Stream.Write($header, 0, $header.Length)
    $Stream.Write($bytes, 0, $bytes.Length)
    $Stream.Flush()
}
