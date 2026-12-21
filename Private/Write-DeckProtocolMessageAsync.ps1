function Write-DeckProtocolMessageAsync {
    <#
    .SYNOPSIS
        Starts a nonblocking Deck protocol frame write.
    .DESCRIPTION
        Serializes a complete frame and returns the stream write task without waiting for the peer.
    .PARAMETER Stream
        Writable pipe or stream.
    .PARAMETER MessageType
        Protocol message name.
    .PARAMETER SessionId
        Opaque presentation session identifier.
    .PARAMETER Revision
        Navigation revision.
    .PARAMETER Payload
        Message payload.
    .EXAMPLE
        $task = Write-DeckProtocolMessageAsync -Stream $stream -MessageType 'navigationSnapshot' -SessionId $id -Revision 2 -Payload $snapshot
        Starts a snapshot write.
    .EXAMPLE
        $task = Write-DeckProtocolMessageAsync -Stream $stream -MessageType 'renderComplete' -SessionId $id -Revision 2 -Payload @{}
        Starts an acknowledgement write.
    .EXAMPLE
        $task = Write-DeckProtocolMessageAsync -Stream $stream -MessageType 'renderError' -SessionId $id -Revision 2 -Payload @{ reason = 'Failed' }
        Starts a render-error write.
    .OUTPUTS
        System.Threading.Tasks.Task.
    .NOTES
        Callers observe task completion and faults through their connection loop.
    #>
    [CmdletBinding()]
    [OutputType([System.Threading.Tasks.Task])]
    param(
        [Parameter(Mandatory)][System.IO.Stream]$Stream,
        [Parameter(Mandatory)][string]$MessageType,
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$SessionId,
        [Parameter(Mandatory)][ValidateRange(0, [long]::MaxValue)][long]$Revision,
        [Parameter(Mandatory)][AllowNull()][object]$Payload
    )

    [byte[]]$frame = ConvertTo-DeckProtocolFrame -MessageType $MessageType -SessionId $SessionId -Revision $Revision -Payload $Payload
    return $Stream.WriteAsync($frame, 0, $frame.Length)
}
