function Receive-DeckAudience {
    <#
    .SYNOPSIS
        Validates an audience and sends the current presentation state.
    .DESCRIPTION
        Accepts one audience hello, rejects wrong sessions or identities, then sends a sanitized presentation and absolute snapshot.
    .PARAMETER Session
        The presenter session and listener.
    .PARAMETER Presentation
        The sanitized presentation. It must not contain speaker notes.
    .PARAMETER Snapshot
        The absolute navigation state, including slideIndex and visibleBulletCounts.
    .PARAMETER Revision
        The current navigation revision.
    .OUTPUTS
        None.
    .NOTES
        A rejected or malformed peer is disconnected before any presentation frame is written.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object]$Session,

        [Parameter(Mandatory = $true)]
        [object]$Presentation,

        [Parameter(Mandatory = $true)]
        [object]$Snapshot,

        [Parameter(Mandatory = $true)]
        [ValidateRange(0, [long]::MaxValue)]
        [long]$Revision
    )

    $listener = $Session.Listener
    try {
        $listener.WaitForConnection()
        $hello = Read-DeckProtocolMessage -Stream $listener -ExpectedMessageType 'audienceHello'
        if ($hello.sessionId -cne $Session.SessionId) {
            Write-DeckProtocolMessage -Stream $listener -MessageType 'connectionRejected' -SessionId $hello.sessionId -Revision 0 -Payload @{ reason = 'The session identifier was rejected.' }
            throw [System.IO.InvalidDataException]::new('The audience session identifier does not match.')
        }

        $presenterIdentity = Get-DeckPeerIdentity
        $identityAccepted = Test-DeckPeerIdentity -Presenter $presenterIdentity -Audience $hello.payload -Platform $presenterIdentity.Platform
        if (-not $identityAccepted) {
            Write-DeckProtocolMessage -Stream $listener -MessageType 'connectionRejected' -SessionId $hello.sessionId -Revision 0 -Payload @{ reason = 'The audience user or elevation was rejected.' }
            throw [System.UnauthorizedAccessException]::new('The audience user or elevation does not match the presenter.')
        }

        Write-DeckProtocolMessage -Stream $listener -MessageType 'connectionAccepted' -SessionId $Session.SessionId -Revision $Revision -Payload @{}
        Write-DeckProtocolMessage -Stream $listener -MessageType 'presentation' -SessionId $Session.SessionId -Revision $Revision -Payload $Presentation
        Write-DeckProtocolMessage -Stream $listener -MessageType 'navigationSnapshot' -SessionId $Session.SessionId -Revision $Revision -Payload $Snapshot
    } catch {
        try {
            if ($listener.IsConnected) {
                $listener.Disconnect()
            }
        } catch {
            Write-Verbose -Message "Audience disconnect after protocol failure failed: $_"
        }
        $listener.Dispose()
        throw
    }
}
