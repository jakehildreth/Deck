function Complete-DeckAudienceConnection {
    <#
    .SYNOPSIS
        Advances a pending audience connection without blocking.
    .DESCRIPTION
        Polls the asynchronous connection and audience-hello write, returning null until the connection is ready for handshake reads.
    .PARAMETER PendingConnection
        State returned by Start-DeckAudienceConnection.
    .EXAMPLE
        $connection = Complete-DeckAudienceConnection -PendingConnection $pending
        Returns null while the connection or hello write is pending.
    .EXAMPLE
        Complete-DeckAudienceConnection -PendingConnection $pending
        Advances a Unix audience connection.
    .EXAMPLE
        Complete-DeckAudienceConnection -PendingConnection $pending
        Advances a Windows audience connection.
    .OUTPUTS
        System.Management.Automation.PSCustomObject
        Connected audience state, or null while pending.
    .NOTES
        Connection and protocol failures terminate with DeckAudienceConnectionFailed.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [psobject]$PendingConnection
    )

    if ($PendingConnection.Stage -eq 'Connect') {
        if (-not $PendingConnection.ConnectTask.IsCompleted) {
            if ($PendingConnection.Stopwatch.Elapsed.TotalSeconds -ge 10) {
                $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                    [System.TimeoutException]::new('The presenter did not accept a connection within 10 seconds.'),
                    'DeckAudienceConnectionFailed', [System.Management.Automation.ErrorCategory]::ConnectionError, $PendingConnection.Endpoint
                )
                $PSCmdlet.ThrowTerminatingError($errorRecord)
            }
            return $null
        }
        try {
            $null = $PendingConnection.ConnectTask.GetAwaiter().GetResult()
        } catch {
            $exception = if ($null -ne $_.Exception.InnerException) { $_.Exception.InnerException } else { $_.Exception }
            $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                $exception, 'DeckAudienceConnectionFailed',
                [System.Management.Automation.ErrorCategory]::ConnectionError, $PendingConnection.Endpoint
            )
            $PSCmdlet.ThrowTerminatingError($errorRecord)
        }
        $PendingConnection.WriteTask = Write-DeckProtocolMessageAsync -Stream $PendingConnection.Client -MessageType 'audienceHello' -SessionId $PendingConnection.SessionId -Revision 0 -Payload (Get-DeckPeerIdentity)
        $PendingConnection.Stage = 'Hello'
    }

    if (-not $PendingConnection.WriteTask.IsCompleted) {
        return $null
    }
    try {
        $null = $PendingConnection.WriteTask.GetAwaiter().GetResult()
    } catch {
        $exception = if ($null -ne $_.Exception.InnerException) { $_.Exception.InnerException } else { $_.Exception }
        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
            $exception, 'DeckAudienceConnectionFailed',
            [System.Management.Automation.ErrorCategory]::ConnectionError, $PendingConnection.Endpoint
        )
        $PSCmdlet.ThrowTerminatingError($errorRecord)
    }

    return [pscustomobject]@{
        Stream = $PendingConnection.Client
        SessionId = $PendingConnection.SessionId
        Endpoint = $PendingConnection.Endpoint
    }
}
