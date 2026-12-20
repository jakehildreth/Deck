function Receive-DeckPresentation {
    <#
    .SYNOPSIS
        Receives presentation state and acknowledges a completed audience render.
    .DESCRIPTION
        Validates the presenter handshake, presentation, and absolute snapshot, invokes the audience renderer, then sends renderComplete.
    .PARAMETER Connection
        The connected audience.
    .PARAMETER Render
        A script block that receives the sanitized presentation and absolute snapshot.
    .OUTPUTS
        System.Management.Automation.PSCustomObject
        The received presentation, snapshot, and revision.
    .NOTES
        No acknowledgement is sent when validation or rendering fails.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object]$Connection,

        [Parameter(Mandatory = $true)]
        [scriptblock]$Render
    )

    try {
        $response = Read-DeckProtocolMessage -Stream $Connection.Stream -SessionId $Connection.SessionId -ExpectedMessageType 'connectionAccepted', 'connectionRejected'
        if ($response.messageType -eq 'connectionRejected') {
            throw [System.UnauthorizedAccessException]::new([string]$response.payload.reason)
        }
        $presentationMessage = Read-DeckProtocolMessage -Stream $Connection.Stream -SessionId $Connection.SessionId -ExpectedMessageType 'presentation'
        $snapshotMessage = Read-DeckProtocolMessage -Stream $Connection.Stream -SessionId $Connection.SessionId -ExpectedMessageType 'navigationSnapshot'
        $snapshotProperties = $snapshotMessage.payload.PSObject.Properties.Name
        if ($snapshotProperties -notcontains 'slideIndex' -or $snapshotProperties -notcontains 'visibleBulletCounts') {
            throw [System.IO.InvalidDataException]::new('The navigation snapshot is not absolute.')
        }
    } catch {
        $Connection.Stream.Dispose()
        throw
    }

    & $Render $presentationMessage.payload $snapshotMessage.payload | Out-Null
    Write-DeckProtocolMessage -Stream $Connection.Stream -MessageType 'renderComplete' -SessionId $Connection.SessionId -Revision $snapshotMessage.revision -Payload @{}

    return [pscustomobject]@{
        Presentation = $presentationMessage.payload
        Snapshot = $snapshotMessage.payload
        Revision = $snapshotMessage.revision
    }
}
