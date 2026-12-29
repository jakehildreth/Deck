function Update-DeckPresenterWrite {
    <#
    .SYNOPSIS
        Advances the presenter's latest-only snapshot write queue.
    .DESCRIPTION
        Observes a pending asynchronous write without blocking and starts only the newest queued absolute snapshot.
    .PARAMETER Connection
        Connection state with PendingWrite and QueuedWrite properties.
    .PARAMETER Session
        Active presenter session and listener stream.
    .EXAMPLE
        Update-DeckPresenterWrite -Connection $connection -Session $session
        Advances pending and queued snapshot IO.
    .EXAMPLE
        $connection.QueuedWrite = @{ Revision = 4; Snapshot = $snapshot }
        Update-DeckPresenterWrite -Connection $connection -Session $session
        Queues and starts revision four when possible.
    .EXAMPLE
        $connection.QueuedWrite = @{ Revision = 5; Snapshot = $newSnapshot }
        Replaces an unsent stale snapshot with revision five.
    .OUTPUTS
        None.
    .NOTES
        A newer queued snapshot supersedes an older unsent snapshot; no acknowledgement wait occurs.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    [System.Diagnostics.CodeAnalysis.SuppressMessageAttribute(
        'PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Advances caller-owned in-memory write state; the caller owns the session action.')]
    param(
        [Parameter(Mandatory)][psobject]$Connection,
        [Parameter(Mandatory)][psobject]$Session
    )

    if ($null -ne $Connection.PendingWrite -and $Connection.PendingWrite.Task.IsCompleted) {
        $null = $Connection.PendingWrite.Task.GetAwaiter().GetResult()
        $Connection.PendingWrite = $null
    }
    if ($null -eq $Connection.PendingWrite -and $null -ne $Connection.QueuedWrite) {
        $queued = $Connection.QueuedWrite
        $writeParameters = @{
            Stream = $Session.Listener
            MessageType = 'navigationSnapshot'
            SessionId = $Session.SessionId
            Revision = $queued.Revision
            Payload = $queued.Snapshot
        }
        $task = Write-DeckProtocolMessageAsync @writeParameters
        $Connection.PendingWrite = [pscustomobject]@{
            Revision = $queued.Revision
            Task = $task
        }
        $Connection.QueuedWrite = $null
    }
}
