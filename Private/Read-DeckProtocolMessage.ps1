function Read-DeckProtocolMessage {
    <#
    .SYNOPSIS
        Reads and validates one Deck protocol frame.
    .DESCRIPTION
        Reads a little-endian length-prefixed UTF-8 JSON envelope and validates its protocol fields before returning it.
    .PARAMETER Stream
        The readable pipe or stream.
    .PARAMETER SessionId
        The expected session identifier. When omitted, the envelope session is returned without comparison.
    .PARAMETER ExpectedMessageType
        One or more accepted message types.
    .OUTPUTS
        System.Management.Automation.PSCustomObject
        The validated protocol envelope.
    .NOTES
        Presentation frames are limited to 16 MiB. All other frames are limited to 64 KiB.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [System.IO.Stream]$Stream,

        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string]$SessionId,

        [Parameter()]
        [ValidateSet('audienceHello', 'connectionAccepted', 'connectionRejected', 'presentation', 'navigationSnapshot', 'renderComplete', 'renderError')]
        [string[]]$ExpectedMessageType
    )

    $maximumLength = if ($ExpectedMessageType.Count -eq 1 -and $ExpectedMessageType[0] -eq 'presentation') {
        16MB
    } elseif ($ExpectedMessageType.Count -gt 0) {
        64KB
    } else {
        16MB
    }

    $header = [byte[]]::new(4)
    $Stream.ReadExactly($header, 0, 4)
    $length = [System.BitConverter]::ToInt32($header, 0)
    if ($length -le 0 -or $length -gt $maximumLength) {
        throw [System.IO.InvalidDataException]::new("Invalid protocol payload length $length. The limit is $maximumLength bytes.")
    }

    $bytes = [byte[]]::new($length)
    $Stream.ReadExactly($bytes, 0, $length)
    $json = [System.Text.UTF8Encoding]::new($false, $true).GetString($bytes)
    $envelope = ConvertFrom-Json -InputObject $json -Depth 32 -ErrorAction Stop

    $requiredProperties = @('protocolVersion', 'messageType', 'sessionId', 'revision', 'payload')
    foreach ($propertyName in $requiredProperties) {
        if ($envelope.PSObject.Properties.Name -notcontains $propertyName) {
            throw [System.IO.InvalidDataException]::new("The protocol envelope is missing $propertyName.")
        }
    }
    if ($envelope.protocolVersion -ne 1) {
        throw [System.IO.InvalidDataException]::new("Unsupported protocol version $($envelope.protocolVersion).")
    }
    if ($envelope.messageType -notin @('audienceHello', 'connectionAccepted', 'connectionRejected', 'presentation', 'navigationSnapshot', 'renderComplete', 'renderError')) {
        throw [System.IO.InvalidDataException]::new("Unknown protocol message type $($envelope.messageType).")
    }
    if ([string]::IsNullOrWhiteSpace([string]$envelope.sessionId)) {
        throw [System.IO.InvalidDataException]::new('The protocol session identifier is empty.')
    }
    $revision = 0L
    if (-not [long]::TryParse([string]$envelope.revision, [ref]$revision) -or $revision -lt 0) {
        throw [System.IO.InvalidDataException]::new('The protocol revision is invalid.')
    }
    if ($SessionId -and $envelope.sessionId -cne $SessionId) {
        throw [System.IO.InvalidDataException]::new('The protocol session identifier does not match.')
    }
    if ($ExpectedMessageType.Count -gt 0 -and $envelope.messageType -notin $ExpectedMessageType) {
        throw [System.IO.InvalidDataException]::new("Unexpected protocol message type $($envelope.messageType).")
    }
    if ($envelope.messageType -ne 'presentation' -and $length -gt 64KB) {
        throw [System.IO.InvalidDataException]::new('The control frame exceeds its 65536-byte limit.')
    }

    return $envelope
}
