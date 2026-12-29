function Read-DeckProtocolMessage {
    <#
    .SYNOPSIS
        Reads and validates one Deck protocol frame.
    .DESCRIPTION
        Reads a little-endian length-prefixed UTF-8 JSON envelope and validates its protocol fields before
        returning it.
    .PARAMETER Stream
        The readable pipe or stream.
    .PARAMETER SessionId
        The expected session identifier. When omitted, the envelope session is returned without comparison.
    .PARAMETER ExpectedMessageType
        One or more accepted message types.
    .EXAMPLE
        $parameters = @{
            Stream = $stream
            SessionId = $sessionId
            ExpectedMessageType = 'navigationSnapshot'
        }
        $message = Read-DeckProtocolMessage @parameters
        Reads an absolute navigation snapshot for the current session.
    .EXAMPLE
        $parameters = @{
            Stream = $stream
            SessionId = $sessionId
            ExpectedMessageType = 'connectionAccepted', 'connectionRejected'
        }
        $response = Read-DeckProtocolMessage @parameters
        Reads either handshake response and rejects other message types.
    .EXAMPLE
        $parameters = @{
            Stream = $stream
            SessionId = $sessionId
            ExpectedMessageType = 'presentation'
        }
        $presentation = Read-DeckProtocolMessage @parameters
        Reads a sanitized presentation with the presentation frame size limit.
    .OUTPUTS
        System.Management.Automation.PSCustomObject
        The validated protocol envelope.
    .NOTES
        Message names, the protocol version, and frame limits come from Get-DeckProtocolDefinition.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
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
        $maximumLength = ($definition.FrameLimits.Values |
            Measure-Object -Maximum).Maximum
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
            [System.IO.InvalidDataException]::new(
                "Invalid protocol payload length $length. The limit is $maximumLength bytes."),
            'DeckProtocolInvalidFrameLength',
            [System.Management.Automation.ErrorCategory]::InvalidData,
            $length
        )
        $PSCmdlet.ThrowTerminatingError($errorRecord)
    }

    $bytes = [byte[]]::new($length)
    $Stream.ReadExactly($bytes, 0, $length)
    try {
        $messageParameters = @{
            Bytes = $bytes
            SessionId = $SessionId
            ExpectedMessageType = $ExpectedMessageType
        }
        ConvertFrom-DeckProtocolMessage @messageParameters
    } catch {
        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
            $_.Exception,
            $_.FullyQualifiedErrorId.Split(',')[0],
            $_.CategoryInfo.Category,
            $_.TargetObject
        )
        $PSCmdlet.ThrowTerminatingError($errorRecord)
    }
}
