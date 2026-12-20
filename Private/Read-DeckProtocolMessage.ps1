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
    .EXAMPLE
        $message = Read-DeckProtocolMessage -Stream $stream -SessionId $sessionId -ExpectedMessageType 'navigationSnapshot'
        Reads an absolute navigation snapshot for the current session.
    .EXAMPLE
        $response = Read-DeckProtocolMessage -Stream $stream -SessionId $sessionId -ExpectedMessageType 'connectionAccepted', 'connectionRejected'
        Reads either handshake response and rejects other message types.
    .EXAMPLE
        $presentation = Read-DeckProtocolMessage -Stream $stream -SessionId $sessionId -ExpectedMessageType 'presentation'
        Reads a sanitized presentation with the presentation frame size limit.
    .OUTPUTS
        System.Management.Automation.PSCustomObject
        The validated protocol envelope.
    .NOTES
        Message names, the protocol version, and frame limits come from Get-DeckProtocolDefinition.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [System.IO.Stream]$Stream,

        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string]$SessionId,

        [Parameter()]
        [string[]]$ExpectedMessageType
    )

    $definition = Get-DeckProtocolDefinition
    foreach ($messageType in $ExpectedMessageType) {
        if ($messageType -notin $definition.MessageTypes) {
            $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                [System.IO.InvalidDataException]::new("Unknown protocol message type $messageType."),
                'DeckProtocolUnknownMessageType',
                [System.Management.Automation.ErrorCategory]::InvalidData,
                $messageType
            )
            $PSCmdlet.ThrowTerminatingError($errorRecord)
        }
    }

    $maximumLength = 0
    if ($ExpectedMessageType.Count -eq 0) {
        $maximumLength = ($definition.FrameLimits.Values | Measure-Object -Maximum).Maximum
    } else {
        foreach ($messageType in $ExpectedMessageType) {
            $messageLimit = $definition.FrameLimits[$messageType]
            if ($messageLimit -gt $maximumLength) {
                $maximumLength = $messageLimit
            }
        }
    }

    $header = [byte[]]::new(4)
    $Stream.ReadExactly($header, 0, 4)
    $length = [System.BitConverter]::ToInt32($header, 0)
    if ($length -le 0 -or $length -gt $maximumLength) {
        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
            [System.IO.InvalidDataException]::new("Invalid protocol payload length $length. The limit is $maximumLength bytes."),
            'DeckProtocolInvalidFrameLength',
            [System.Management.Automation.ErrorCategory]::InvalidData,
            $length
        )
        $PSCmdlet.ThrowTerminatingError($errorRecord)
    }

    $bytes = [byte[]]::new($length)
    $Stream.ReadExactly($bytes, 0, $length)
    try {
        $json = [System.Text.UTF8Encoding]::new($false, $true).GetString($bytes)
        $envelope = ConvertFrom-Json -InputObject $json -Depth 32 -ErrorAction Stop
    } catch {
        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
            $_.Exception,
            'DeckProtocolMalformedJson',
            [System.Management.Automation.ErrorCategory]::InvalidData,
            $Stream
        )
        $PSCmdlet.ThrowTerminatingError($errorRecord)
    }

    $requiredProperties = @('protocolVersion', 'messageType', 'sessionId', 'revision', 'payload')
    foreach ($propertyName in $requiredProperties) {
        if ($envelope.PSObject.Properties.Name -notcontains $propertyName) {
            $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                [System.IO.InvalidDataException]::new("The protocol envelope is missing $propertyName."),
                'DeckProtocolInvalidEnvelope',
                [System.Management.Automation.ErrorCategory]::InvalidData,
                $propertyName
            )
            $PSCmdlet.ThrowTerminatingError($errorRecord)
        }
    }
    if ($envelope.protocolVersion -ne $definition.ProtocolVersion) {
        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
            [System.IO.InvalidDataException]::new("Unsupported protocol version $($envelope.protocolVersion)."),
            'DeckProtocolIncompatibleVersion',
            [System.Management.Automation.ErrorCategory]::InvalidData,
            $envelope.protocolVersion
        )
        $PSCmdlet.ThrowTerminatingError($errorRecord)
    }
    if ($envelope.messageType -notin $definition.MessageTypes) {
        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
            [System.IO.InvalidDataException]::new("Unknown protocol message type $($envelope.messageType)."),
            'DeckProtocolUnknownMessageType',
            [System.Management.Automation.ErrorCategory]::InvalidData,
            $envelope.messageType
        )
        $PSCmdlet.ThrowTerminatingError($errorRecord)
    }
    if ([string]::IsNullOrWhiteSpace([string]$envelope.sessionId)) {
        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
            [System.IO.InvalidDataException]::new('The protocol session identifier is empty.'),
            'DeckProtocolInvalidSession',
            [System.Management.Automation.ErrorCategory]::InvalidData,
            $envelope.sessionId
        )
        $PSCmdlet.ThrowTerminatingError($errorRecord)
    }
    $revision = 0L
    if (-not [long]::TryParse([string]$envelope.revision, [ref]$revision) -or $revision -lt 0) {
        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
            [System.IO.InvalidDataException]::new('The protocol revision is invalid.'),
            'DeckProtocolInvalidRevision',
            [System.Management.Automation.ErrorCategory]::InvalidData,
            $envelope.revision
        )
        $PSCmdlet.ThrowTerminatingError($errorRecord)
    }
    if ($SessionId -and $envelope.sessionId -cne $SessionId) {
        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
            [System.IO.InvalidDataException]::new('The protocol session identifier does not match.'),
            'DeckProtocolWrongSession',
            [System.Management.Automation.ErrorCategory]::InvalidData,
            $envelope.sessionId
        )
        $PSCmdlet.ThrowTerminatingError($errorRecord)
    }
    if ($ExpectedMessageType.Count -gt 0 -and $envelope.messageType -notin $ExpectedMessageType) {
        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
            [System.IO.InvalidDataException]::new("Unexpected protocol message type $($envelope.messageType)."),
            'DeckProtocolUnexpectedMessage',
            [System.Management.Automation.ErrorCategory]::InvalidData,
            $envelope.messageType
        )
        $PSCmdlet.ThrowTerminatingError($errorRecord)
    }
    $messageLimit = $definition.FrameLimits[$envelope.messageType]
    if ($length -gt $messageLimit) {
        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
            [System.IO.InvalidDataException]::new("The $($envelope.messageType) frame exceeds its $messageLimit-byte limit."),
            'DeckProtocolFrameTooLarge',
            [System.Management.Automation.ErrorCategory]::InvalidData,
            $envelope.messageType
        )
        $PSCmdlet.ThrowTerminatingError($errorRecord)
    }

    return $envelope
}
