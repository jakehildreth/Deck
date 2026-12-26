function Complete-DeckPresenterHandshake {
    <#
    .SYNOPSIS
        Advances a presenter audience handshake without blocking.
    .DESCRIPTION
        Polls hello validation and asynchronous connection, presentation, and snapshot writes. Rejected peers
        receive no presentation frame.
    .PARAMETER Handshake
        Pending state returned by Start-DeckPresenterHandshake.
    .EXAMPLE
        $result = Complete-DeckPresenterHandshake -Handshake $handshake
        Polls a normal handshake and returns null while IO is pending.
    .EXAMPLE
        $result = Complete-DeckPresenterHandshake -Handshake $handshake
        if ($result.Status -eq 'Ready') { 'Audience ready' }
        Handles a completed presentation and snapshot exchange.
    .EXAMPLE
        $result = Complete-DeckPresenterHandshake -Handshake $handshake
        if ($result.Status -eq 'Rejected') { $result.Reason }
        Handles a rejected audience without sending deck content.
    .OUTPUTS
        System.Management.Automation.PSCustomObject or null.
    .NOTES
        Protocol and IO failures terminate the pending handshake so the caller can close only that listener and
        listen again.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [object]$Handshake
    )

    if ($Handshake.Stage -in @('Done', 'Rejected', 'Failed')) {
        return $null
    }

    try {
        if ($null -ne $Handshake.PendingWrite) {
            if (-not $Handshake.PendingWrite.IsCompleted) {
                return $null
            }
            $null = $Handshake.PendingWrite.GetAwaiter().GetResult()
            $Handshake.PendingWrite = $null
        }

        switch ($Handshake.Stage) {
            'Hello' {
                $message = Complete-DeckProtocolRead -Read $Handshake.Read
                if ($null -eq $message) {
                    return $null
                }
                Write-Verbose 'Presenter handshake received audienceHello'
                $reason = $null
                if ($message.sessionId -cne $Handshake.Session.SessionId) {
                    $reason = 'The session identifier was rejected.'
                } else {
                    $presenterIdentity = Get-DeckPeerIdentity
                    $identityParameters = @{
                        Presenter = $presenterIdentity
                        Audience = $message.payload
                        Platform = $presenterIdentity.Platform
                    }
                    if (-not (Test-DeckPeerIdentity @identityParameters)) {
                        $reason = 'The audience user or elevation was rejected.'
                    } elseif ($Handshake.AlreadyConnected) {
                        $reason = 'An audience is already connected.'
                    }
                }
                if ($null -ne $reason) {
                    Write-Verbose "Presenter handshake stage: Reject ($reason)"
                    $Handshake.RejectionReason = $reason
                    $writeParameters = @{
                        Stream = $Handshake.Listener
                        MessageType = 'connectionRejected'
                        SessionId = $message.sessionId
                        Revision = 0
                        Payload = @{ reason = $reason }
                    }
                    $Handshake.PendingWrite = Write-DeckProtocolMessageAsync @writeParameters
                    $Handshake.Stage = 'Reject'
                } else {
                    Write-Verbose 'Presenter handshake stage: Accepted (writing connectionAccepted)'
                    $writeParameters = @{
                        Stream = $Handshake.Listener
                        MessageType = 'connectionAccepted'
                        SessionId = $Handshake.Session.SessionId
                        Revision = $Handshake.Revision
                        Payload = @{}
                    }
                    $Handshake.PendingWrite = Write-DeckProtocolMessageAsync @writeParameters
                    $Handshake.Stage = 'Accepted'
                }
                return $null
            }
            'Accepted' {
                Write-Verbose 'Presenter handshake stage: Presentation (writing sanitized presentation)'
                $writeParameters = @{
                    Stream = $Handshake.Listener
                    MessageType = 'presentation'
                    SessionId = $Handshake.Session.SessionId
                    Revision = $Handshake.Revision
                    Payload = $Handshake.Presentation
                }
                $Handshake.PendingWrite = Write-DeckProtocolMessageAsync @writeParameters
                $Handshake.Stage = 'Presentation'
                return $null
            }
            'Presentation' {
                Write-Verbose 'Presenter handshake stage: Snapshot (writing navigationSnapshot)'
                $writeParameters = @{
                    Stream = $Handshake.Listener
                    MessageType = 'navigationSnapshot'
                    SessionId = $Handshake.Session.SessionId
                    Revision = $Handshake.Revision
                    Payload = $Handshake.Snapshot
                }
                $Handshake.PendingWrite = Write-DeckProtocolMessageAsync @writeParameters
                $Handshake.SentRevision = $Handshake.Revision
                $Handshake.Stage = 'Snapshot'
                return $null
            }
            'Snapshot' {
                if ($Handshake.SentRevision -ne $Handshake.Revision) {
                    $writeParameters = @{
                        Stream = $Handshake.Listener
                        MessageType = 'navigationSnapshot'
                        SessionId = $Handshake.Session.SessionId
                        Revision = $Handshake.Revision
                        Payload = $Handshake.Snapshot
                    }
                    $Handshake.PendingWrite = Write-DeckProtocolMessageAsync @writeParameters
                    $Handshake.SentRevision = $Handshake.Revision
                    return $null
                }
                $Handshake.Stage = 'Done'
                Write-Verbose 'Presenter handshake complete'
                [pscustomobject]@{ Status = 'Ready'; Reason = $null; Revision = $Handshake.SentRevision }
            }
            'Reject' {
                if ($Handshake.Listener -is [System.IO.Pipes.NamedPipeServerStream] -and
                    $Handshake.Listener.IsConnected) {
                    $Handshake.Listener.Disconnect()
                }
                $Handshake.Stage = 'Rejected'
                [pscustomobject]@{
                    Status = 'Rejected'
                    Reason = $Handshake.RejectionReason
                    Revision = $Handshake.Revision
                }
            }
        }
    } catch {
        $Handshake.Stage = 'Failed'
        $PSCmdlet.ThrowTerminatingError($_)
    }
}
