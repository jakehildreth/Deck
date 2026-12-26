function New-DeckPresenterListener {
    <#
    .SYNOPSIS
        Creates a presenter-owned named-pipe listener.
    .DESCRIPTION
        Creates a local byte-mode NamedPipeServerStream for an existing session endpoint.
    .PARAMETER Session
        The presenter session that owns the endpoint.
    .PARAMETER AdditionalInstance
        Creates a same-process additional listener used to reject a second simultaneous audience.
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
        A disconnected listener for one audience connection or rejection handshake.
    .NOTES
        CurrentUserOnly enforces the operating-system same-user boundary. The primary listener uses
        FirstPipeInstance; an additional same-process listener shares the active endpoint without unlinking it.
    #>
    [CmdletBinding()]
    [OutputType([System.IO.Pipes.NamedPipeServerStream])]
    [System.Diagnostics.CodeAnalysis.SuppressMessageAttribute(
        'PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Constructs an operation resource; the caller owns the state-changing session action.')]
    param(
        [Parameter(Mandatory = $true)]
        [object]$Session,

        [Parameter()]
        [switch]$AdditionalInstance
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

    $options = [System.IO.Pipes.PipeOptions]::CurrentUserOnly -bor [System.IO.Pipes.PipeOptions]::Asynchronous
    if (-not $AdditionalInstance.IsPresent) {
        $options = $options -bor [System.IO.Pipes.PipeOptions]::FirstPipeInstance
    }
    [System.IO.Pipes.NamedPipeServerStream]::new(
        [string]$Session.Endpoint,
        [System.IO.Pipes.PipeDirection]::InOut,
        2,
        [System.IO.Pipes.PipeTransmissionMode]::Byte,
        $options
    )
}
