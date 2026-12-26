function Receive-DeckAudience {
    <#
    .SYNOPSIS
        Validates an audience and sends the current presentation state.
    .DESCRIPTION
        Accepts one audience hello, rejects wrong sessions or identities, then sends a sanitized presentation
        and absolute snapshot.
    .PARAMETER Session
        The presenter session and listener.
    .PARAMETER Presentation
        The sanitized presentation. It must not contain speaker notes.
    .PARAMETER Snapshot
        The absolute navigation state, including slideIndex and visibleBulletCounts.
    .PARAMETER Revision
        The current navigation revision.
    .EXAMPLE
        $receiveParameters = @{
            Session = $session
            Presentation = $presentation
            Snapshot = $snapshot
            Revision = 3
        }
        Receive-DeckAudience @receiveParameters
        Validates an audience and sends the current sanitized state.
    .EXAMPLE
        $session.Listener = New-DeckPresenterListener -Session $session
        $receiveParameters = @{
            Session = $session
            Presentation = $presentation
            Snapshot = $snapshot
            Revision = 3
        }
        Receive-DeckAudience @receiveParameters
        Sends the same presentation and current snapshot to a reconnected audience.
    .EXAMPLE
        try {
            $receiveParameters = @{
                Session = $session
                Presentation = $presentation
                Snapshot = $snapshot
                Revision = 3
            }
            Receive-DeckAudience @receiveParameters
        } catch {
            Write-Warning 'The audience handshake was rejected.'
        }
        Handles a rejected audience without sending presentation content.
    .OUTPUTS
        None.
    .NOTES
        A rejected or malformed peer is disconnected before any presentation frame is written.
    #>
    [CmdletBinding()]
    [OutputType([void])]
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
    $operationError = $null
    try {
        if (-not $listener.IsConnected) {
            $listener.WaitForConnection()
        }
        $hello = Read-DeckProtocolMessage -Stream $listener -ExpectedMessageType 'audienceHello'
        if ($hello.sessionId -cne $Session.SessionId) {
            $rejectParameters = @{
                Stream = $listener
                MessageType = 'connectionRejected'
                SessionId = $hello.sessionId
                Revision = 0
                Payload = @{ reason = 'The session identifier was rejected.' }
            }
            Write-DeckProtocolMessage @rejectParameters
            $operationError = [System.Management.Automation.ErrorRecord]::new(
                [System.IO.InvalidDataException]::new('The audience session identifier does not match.'),
                'DeckProtocolSessionRejected',
                [System.Management.Automation.ErrorCategory]::PermissionDenied,
                $hello.sessionId
            )
        } else {
            $presenterIdentity = Get-DeckPeerIdentity
            $identityParameters = @{
                Presenter = $presenterIdentity
                Audience = $hello.payload
                Platform = $presenterIdentity.Platform
            }
            $identityAccepted = Test-DeckPeerIdentity @identityParameters
            if (-not $identityAccepted) {
                $rejectParameters = @{
                    Stream = $listener
                    MessageType = 'connectionRejected'
                    SessionId = $hello.sessionId
                    Revision = 0
                    Payload = @{ reason = 'The audience user or elevation was rejected.' }
                }
                Write-DeckProtocolMessage @rejectParameters
                $operationError = [System.Management.Automation.ErrorRecord]::new(
                    [System.UnauthorizedAccessException]::new(
                        'The audience user or elevation does not match the presenter.'),
                    'DeckPeerIdentityRejected',
                    [System.Management.Automation.ErrorCategory]::PermissionDenied,
                    $hello.payload
                )
            }
        }

        if ($null -eq $operationError) {
            $writeParameters = @{
                Stream = $listener
                SessionId = $Session.SessionId
                Revision = $Revision
            }
            Write-DeckProtocolMessage @writeParameters -MessageType 'connectionAccepted' -Payload @{}
            Write-DeckProtocolMessage @writeParameters -MessageType 'presentation' -Payload $Presentation
            Write-DeckProtocolMessage @writeParameters -MessageType 'navigationSnapshot' -Payload $Snapshot
        }
    } catch {
        $operationError = $_
    }

    if ($null -ne $operationError) {
        try {
            if ($listener.IsConnected) {
                $listener.Disconnect()
            }
        } catch {
            Write-Verbose -Message "Audience disconnect after protocol failure failed: $_"
        }
        try {
            $listener.Dispose()
        } catch {
            $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                [System.InvalidOperationException]::new(
                    "Failed to dispose the rejected Deck audience listener: $($_.Exception.Message)",
                    $_.Exception),
                'DeckRejectedAudienceListenerDisposeFailed',
                [System.Management.Automation.ErrorCategory]::InvalidOperation,
                $listener
            )
            $PSCmdlet.WriteError($errorRecord)
        }
        $PSCmdlet.ThrowTerminatingError($operationError)
    }
}
