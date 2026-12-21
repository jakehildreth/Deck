function Start-DeckAudience {
    <#
    .SYNOPSIS
        Connects a read-only audience to a Deck presenter.
    .DESCRIPTION
        Receives a sanitized presentation and absolute snapshots, renders completed states, sends acknowledgements, and accepts only local exit input. Connection and initial handshake waits are cancellable.
    .PARAMETER SessionId
        Opaque presenter session identifier.
    .PARAMETER Endpoint
        Opaque presenter named-pipe endpoint.
    .EXAMPLE
        Start-DeckAudience -SessionId $id -Endpoint $endpoint
        Connects to a presenter and renders its current slide.
    .EXAMPLE
        Start-DeckAudience -SessionId 'abc123' -Endpoint '/tmp/deck/p.sock'
        Connects to a Unix presenter endpoint.
    .EXAMPLE
        Start-DeckAudience -SessionId 'abc123' -Endpoint 'deck-pipe'
        Connects to a Windows presenter endpoint.
    .OUTPUTS
        None.
    .NOTES
        The audience never reads or parses the Markdown source and never deletes presenter endpoints or sources.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$SessionId,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Endpoint
    )

    $pendingConnection = $null
    $connection = $null
    $read = $null
    $previousTreatControlCAsInput = [System.Console]::TreatControlCAsInput
    try {
        [System.Console]::TreatControlCAsInput = $true
        $pendingConnection = Start-DeckAudienceConnection -SessionId $SessionId -Endpoint $Endpoint
        Write-Verbose 'Audience connection attempt started'
        while ($null -eq $connection) {
            if ((Get-DeckAudienceAction) -eq 'Exit') {
                return
            }
            $connection = Complete-DeckAudienceConnection -PendingConnection $pendingConnection
            if ($null -eq $connection) {
                Start-Sleep -Milliseconds 10
            }
        }
        $pendingConnection = $null
        Write-Verbose 'Audience connection established'
        Write-Host "`e[?25l" -NoNewline

        $stage = 'Accepted'
        $presentation = $null
        $snapshot = $null
        $revision = 0L
        $read = Start-DeckProtocolRead -Stream $connection.Stream -SessionId $SessionId -ExpectedMessageType 'connectionAccepted', 'connectionRejected'
        Write-Verbose 'Audience initial handshake pending'
        while ($stage -ne 'Ready') {
            if ((Get-DeckAudienceAction) -eq 'Exit') {
                return
            }
            $message = Complete-DeckProtocolRead -Read $read
            if ($null -eq $message) {
                Start-Sleep -Milliseconds 10
                continue
            }

            switch ($stage) {
                'Accepted' {
                    if ($message.messageType -eq 'connectionRejected') {
                        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                            [System.IO.InvalidDataException]::new([string]$message.payload.reason),
                            'DeckAudienceConnectionRejected',
                            [System.Management.Automation.ErrorCategory]::PermissionDenied,
                            $SessionId
                        )
                        $PSCmdlet.ThrowTerminatingError($errorRecord)
                    }
                    $stage = 'Presentation'
                    $read = Start-DeckProtocolRead -Stream $connection.Stream -SessionId $SessionId -ExpectedMessageType 'presentation'
                }
                'Presentation' {
                    $presentation = $message.payload
                    $stage = 'Snapshot'
                    $read = Start-DeckProtocolRead -Stream $connection.Stream -SessionId $SessionId -ExpectedMessageType 'navigationSnapshot'
                }
                'Snapshot' {
                    $snapshot = $message.payload
                    $revision = $message.revision
                    if ($snapshot.slideIndex -lt 0 -or $snapshot.slideIndex -ge $presentation.slides.Count -or $snapshot.visibleBulletCounts.Count -ne $presentation.slides.Count) {
                        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                            [System.IO.InvalidDataException]::new('The initial navigation snapshot is invalid.'),
                            'DeckProtocolInvalidSnapshot',
                            [System.Management.Automation.ErrorCategory]::InvalidData,
                            $snapshot
                        )
                        $PSCmdlet.ThrowTerminatingError($errorRecord)
                    }
                    $stage = 'Ready'
                }
            }
        }

        $initialRenderError = $null
        try {
            Write-Verbose "Audience initial snapshot: slide $($snapshot.slideIndex), bullets $($snapshot.visibleBulletCounts[$snapshot.slideIndex])"
            Show-DeckAudienceSnapshot -Presentation $presentation -Snapshot $snapshot
        } catch {
            $initialRenderError = $_
        }

        try {
            if ($null -ne $initialRenderError) {
                $task = Write-DeckProtocolMessageAsync -Stream $connection.Stream -MessageType 'renderError' -SessionId $SessionId -Revision $revision -Payload @{ reason = $initialRenderError.Exception.Message }
            } else {
                $task = Write-DeckProtocolMessageAsync -Stream $connection.Stream -MessageType 'renderComplete' -SessionId $SessionId -Revision $revision -Payload @{}
            }
            $null = $task.GetAwaiter().GetResult()
        } catch {
            Write-Host 'The presenter disconnected. Audience view closed.'
            return
        }
        if ($null -ne $initialRenderError) {
            Write-Host "Audience render error: $($initialRenderError.Exception.Message)"
            if ($initialRenderError.Exception -is [System.IO.IOException]) {
                return
            }
        }

        while ($true) {
            if ((Get-DeckAudienceAction) -eq 'Exit') {
                return
            }
            $read = Start-DeckProtocolRead -Stream $connection.Stream -SessionId $SessionId -ExpectedMessageType 'navigationSnapshot'
            $message = $null
            while ($null -eq $message) {
                if ((Get-DeckAudienceAction) -eq 'Exit') {
                    return
                }
                try {
                    $message = Complete-DeckProtocolRead -Read $read
                } catch {
                    Write-Host 'The presenter disconnected. Audience view closed.'
                    return
                }
                if ($null -eq $message) {
                    Start-Sleep -Milliseconds 10
                }
            }

            try {
                Write-Verbose "Audience snapshot revision $($message.revision): slide $($message.payload.slideIndex), bullets $($message.payload.visibleBulletCounts[$message.payload.slideIndex])"
                Show-DeckAudienceSnapshot -Presentation $presentation -Snapshot $message.payload
            } catch {
                $renderError = $_
                try {
                    $task = Write-DeckProtocolMessageAsync -Stream $connection.Stream -MessageType 'renderError' -SessionId $SessionId -Revision $message.revision -Payload @{ reason = $renderError.Exception.Message }
                    $null = $task.GetAwaiter().GetResult()
                } catch {
                    Write-Host 'The presenter disconnected. Audience view closed.'
                    return
                }
                Write-Host "Audience render error: $($renderError.Exception.Message)"
                if ($renderError.Exception -is [System.IO.IOException]) {
                    return
                }
                continue
            }

            try {
                $task = Write-DeckProtocolMessageAsync -Stream $connection.Stream -MessageType 'renderComplete' -SessionId $SessionId -Revision $message.revision -Payload @{}
                $null = $task.GetAwaiter().GetResult()
            } catch {
                Write-Host 'The presenter disconnected. Audience view closed.'
                return
            }
        }
    } finally {
        Write-Verbose 'Audience cleanup started'
        if ($null -ne $pendingConnection) {
            $pendingConnection.Client.Dispose()
        }
        if ($null -ne $connection) {
            $connection.Stream.Dispose()
        }
        [System.Console]::TreatControlCAsInput = $previousTreatControlCAsInput
        Write-Host "`e[?25h" -NoNewline
    }
}
