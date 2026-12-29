function Start-DeckProtocolRead {
    <#
    .SYNOPSIS
        Starts a nonblocking protocol frame read.
    .DESCRIPTION
        Begins reading the four-byte length prefix and returns explicit pending read state.
    .PARAMETER Stream
        Readable pipe or stream.
    .PARAMETER SessionId
        Expected opaque session identifier.
    .PARAMETER ExpectedMessageType
        Accepted protocol message names.
    .EXAMPLE
        $read = Start-DeckProtocolRead -Stream $stream -SessionId $id -ExpectedMessageType 'renderComplete'
        Starts an acknowledgement read.
    .EXAMPLE
        $read = Start-DeckProtocolRead -Stream $stream -SessionId $id -ExpectedMessageType 'navigationSnapshot'
        Starts a snapshot read.
    .EXAMPLE
        $read = Start-DeckProtocolRead -Stream $stream
        Starts a read without a session constraint.
    .OUTPUTS
        System.Management.Automation.PSCustomObject.
    .NOTES
        Complete-DeckProtocolRead advances the state only when asynchronous IO completes.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    [System.Diagnostics.CodeAnalysis.SuppressMessageAttribute(
        'PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Constructs pending read state without changing external state.')]
    param(
        [Parameter(Mandatory)][System.IO.Stream]$Stream,
        [Parameter()][string]$SessionId,
        [Parameter()][string[]]$ExpectedMessageType
    )

    $definition = Get-DeckProtocolDefinition
    $maximumLength = 0
    if ($ExpectedMessageType.Count -eq 0) {
        $maximumLength = ($definition.FrameLimits.Values |
            Measure-Object -Maximum).Maximum
    } else {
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
            $maximumLength = [Math]::Max($maximumLength, $definition.FrameLimits[$messageType])
        }
    }
    $header = [byte[]]::new(4)
    [pscustomobject]@{
        Stream = $Stream
        SessionId = $SessionId
        ExpectedMessageType = $ExpectedMessageType
        MaximumLength = $maximumLength
        Header = $header
        Payload = $null
        Stage = 'Header'
        Task = $Stream.ReadExactlyAsync($header, 0, 4).AsTask()
    }
}
