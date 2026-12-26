function Start-DeckAudienceConnection {
    <#
    .SYNOPSIS
        Starts a cancellable audience connection attempt.
    .DESCRIPTION
        Opens a byte-mode named-pipe client and runs its reliable synchronous Connect method on a .NET task
        with an outer ten-second deadline. The caller can process local cancellation while the connection is
        pending.
    .PARAMETER SessionId
        Opaque presenter session identifier.
    .PARAMETER Endpoint
        Opaque presenter named-pipe endpoint.
    .EXAMPLE
        Start-DeckAudienceConnection -SessionId $id -Endpoint $endpoint
        Starts a connection that can be polled with Complete-DeckAudienceConnection.
    .EXAMPLE
        $pending = Start-DeckAudienceConnection -SessionId 'abc123' -Endpoint '/tmp/deck/p.sock'
        Starts a Unix audience connection without blocking input polling between retries.
    .EXAMPLE
        $pending = Start-DeckAudienceConnection -SessionId 'abc123' -Endpoint 'deck-pipe'
        Starts a Windows audience connection without blocking input polling between retries.
    .OUTPUTS
        System.Management.Automation.PSCustomObject
        Pending connection state.
    .NOTES
        The caller owns disposal of the returned client.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    [System.Diagnostics.CodeAnalysis.SuppressMessageAttribute(
        'PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Constructs pending operation state; ' +
            'the caller owns the state-changing connection action.')]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$SessionId,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Endpoint
    )

    try {
        $client = [System.IO.Pipes.NamedPipeClientStream]::new(
            '.', $Endpoint, [System.IO.Pipes.PipeDirection]::InOut,
            [System.IO.Pipes.PipeOptions]::Asynchronous
        )
        $connectMethod = $client.GetType().GetMethods() |
            Where-Object { $_.Name -eq 'Connect' -and $_.GetParameters().Count -eq 0 } |
            Select-Object -First 1
        $connectAction = [System.Action][System.Delegate]::CreateDelegate([System.Action], $client, $connectMethod)
        $connectTask = [System.Threading.Tasks.Task]::Run($connectAction)
    } catch {
        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
            $_.Exception, 'DeckAudienceConnectionFailed',
            [System.Management.Automation.ErrorCategory]::ConnectionError, $Endpoint
        )
        $PSCmdlet.ThrowTerminatingError($errorRecord)
    }

    [pscustomobject]@{
        Client = $client
        Stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
        ConnectTask = $connectTask
        WriteTask = $null
        Stage = 'Connect'
        SessionId = $SessionId
        Endpoint = $Endpoint
    }
}
