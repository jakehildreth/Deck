function ConvertFrom-DeckProtocolMessage {
    <#
    .SYNOPSIS
        Validates and converts one protocol JSON payload.
    .DESCRIPTION
        Decodes UTF-8 JSON and validates the envelope, session, revision, message type, and message-specific
        frame limit.
    .PARAMETER Bytes
        UTF-8 JSON payload without the length prefix.
    .PARAMETER SessionId
        Expected opaque session identifier.
    .PARAMETER ExpectedMessageType
        Accepted protocol message names.
    .EXAMPLE
        ConvertFrom-DeckProtocolMessage -Bytes $bytes -SessionId $id -ExpectedMessageType 'renderComplete'
        Validates an acknowledgement payload.
    .EXAMPLE
        ConvertFrom-DeckProtocolMessage -Bytes $bytes -SessionId $id -ExpectedMessageType 'navigationSnapshot'
        Validates a navigation payload.
    .EXAMPLE
        ConvertFrom-DeckProtocolMessage -Bytes $bytes
        Validates an envelope without comparing its session.
    .OUTPUTS
        System.Management.Automation.PSCustomObject.
    .NOTES
        The length prefix is validated by the synchronous or asynchronous frame reader.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][byte[]]$Bytes,
        [Parameter()][string]$SessionId,
        [Parameter()][string[]]$ExpectedMessageType
    )

    $definition = Get-DeckProtocolDefinition
    try {
        $json = [System.Text.UTF8Encoding]::new($false, $true).GetString($Bytes)
        $envelope = ConvertFrom-Json -InputObject $json -Depth 32 -ErrorAction Stop
    } catch {
        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
            $_.Exception,
            'DeckProtocolMalformedJson',
            [System.Management.Automation.ErrorCategory]::InvalidData,
            $Bytes
        )
        $PSCmdlet.ThrowTerminatingError($errorRecord)
    }
    foreach ($propertyName in 'protocolVersion', 'messageType', 'sessionId', 'revision', 'payload') {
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
    if ($Bytes.Length -gt $definition.FrameLimits[$envelope.messageType]) {
        $messageLimit = $definition.FrameLimits[$envelope.messageType]
        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
            [System.IO.InvalidDataException]::new(
                "The $($envelope.messageType) frame exceeds its $messageLimit-byte limit."),
            'DeckProtocolFrameTooLarge',
            [System.Management.Automation.ErrorCategory]::InvalidData,
            $envelope.messageType
        )
        $PSCmdlet.ThrowTerminatingError($errorRecord)
    }
    $envelope
}
