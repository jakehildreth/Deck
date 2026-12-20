function New-DeckPresenterListener {
    <#
    .SYNOPSIS
        Creates a presenter-owned named-pipe listener.
    .DESCRIPTION
        Creates a local byte-mode NamedPipeServerStream for an existing session endpoint.
    .PARAMETER Session
        The presenter session that owns the endpoint.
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
        throw [System.InvalidOperationException]::new('The presenter session is closed.')
    }

    $options = [System.IO.Pipes.PipeOptions]::CurrentUserOnly -bor [System.IO.Pipes.PipeOptions]::Asynchronous
    return [System.IO.Pipes.NamedPipeServerStream]::new(
        [string]$Session.Endpoint,
        [System.IO.Pipes.PipeDirection]::InOut,
        1,
        [System.IO.Pipes.PipeTransmissionMode]::Byte,
        $options
    )
}
