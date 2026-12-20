function New-DeckPresenterListener {
    <#
    .SYNOPSIS
        Creates a presenter-owned named-pipe listener.
    .DESCRIPTION
        Creates a local byte-mode NamedPipeServerStream for an existing session endpoint.
    .PARAMETER Session
        The presenter session that owns the endpoint.
    .EXAMPLE
        $listener = New-DeckPresenterListener -Session $session
        Creates a listener for an existing presenter session.
    .EXAMPLE
        $session.Listener.Dispose()
        $session.Listener = New-DeckPresenterListener -Session $session
        Replaces a closed listener while retaining the session and endpoint for reconnect.
    .EXAMPLE
        $session.Listener = New-DeckPresenterListener -Session $session
        Receive-DeckAudience -Session $session -Presentation $presentation -Snapshot $snapshot -Revision 2
        Creates a listener and accepts an audience on it.
    .OUTPUTS
        System.IO.Pipes.NamedPipeServerStream
        A disconnected listener for one audience connection.
    .NOTES
        CurrentUserOnly enforces the operating-system same-user boundary.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object]$Session
    )

    if ($Session.IsClosed) {
        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
            [System.InvalidOperationException]::new('The presenter session is closed.'),
            'DeckPresenterSessionClosed',
            [System.Management.Automation.ErrorCategory]::InvalidOperation,
            $Session
        )
        $PSCmdlet.ThrowTerminatingError($errorRecord)
    }

    $options = [System.IO.Pipes.PipeOptions]::CurrentUserOnly -bor [System.IO.Pipes.PipeOptions]::Asynchronous -bor [System.IO.Pipes.PipeOptions]::FirstPipeInstance
    return [System.IO.Pipes.NamedPipeServerStream]::new(
        [string]$Session.Endpoint,
        [System.IO.Pipes.PipeDirection]::InOut,
        1,
        [System.IO.Pipes.PipeTransmissionMode]::Byte,
        $options
    )
}
