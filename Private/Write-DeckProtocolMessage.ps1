function Write-DeckProtocolMessage {
    <#
    .SYNOPSIS
        Writes one Deck protocol frame.
    .DESCRIPTION
        Serializes a versioned envelope as UTF-8 JSON and prefixes it with a four-byte little-endian payload
        length.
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
        $parameters = @{
            Stream = $stream
            MessageType = 'navigationSnapshot'
            SessionId = $sessionId
            Revision = 4
            Payload = $snapshot
        }
        Write-DeckProtocolMessage @parameters
        Writes an absolute navigation snapshot.
    .EXAMPLE
        $parameters.MessageType = 'presentation'
        $parameters.Revision = 0
        $parameters.Payload = $presentation
        Write-DeckProtocolMessage @parameters
        Writes a sanitized presentation frame.
    .EXAMPLE
        $parameters.MessageType = 'renderComplete'
        $parameters.Revision = 4
        $parameters.Payload = @{}
        Write-DeckProtocolMessage @parameters
        Acknowledges a completed audience render.
    .OUTPUTS
        None.
    .NOTES
        Message names, the protocol version, and frame limits come from Get-DeckProtocolDefinition.
    #>
    [CmdletBinding()]
    [OutputType([void])]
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

    try {
        $frameParameters = @{
            MessageType = $MessageType
            SessionId = $SessionId
            Revision = $Revision
            Payload = $Payload
        }
        $frame = ConvertTo-DeckProtocolFrame @frameParameters
    } catch {
        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
            $_.Exception,
            $_.FullyQualifiedErrorId.Split(',')[0],
            $_.CategoryInfo.Category,
            $_.TargetObject
        )
        $PSCmdlet.ThrowTerminatingError($errorRecord)
    }

    $Stream.Write($frame, 0, $frame.Length)
    $Stream.Flush()
}
