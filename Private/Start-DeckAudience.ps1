function Start-DeckAudience {
    <#
    .SYNOPSIS
        Connects a read-only audience to a Deck presenter.
    .DESCRIPTION
        Receives a sanitized presentation and absolute snapshots, renders completed states, sends
        acknowledgements, and accepts only local exit input. Connection and initial handshake waits are
        cancellable.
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
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
    [System.Diagnostics.CodeAnalysis.SuppressMessageAttribute(
        'PSAvoidUsingWriteHost', '',
        Justification = 'Writes terminal control sequences for the interactive audience UI.')]
    [OutputType([void])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$SessionId,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Endpoint
    )

    Test-DeckAudienceCapability
    if (-not $PSCmdlet.ShouldProcess($Endpoint, 'Connect Deck audience and render presentations')) {
        return
    }

    $pendingConnection = $null
    $connection = $null
    $read = $null
    $previousTreatControlCAsInput = [System.Console]::TreatControlCAsInput
    try {
        [System.Console]::TreatControlCAsInput = $true
        $connectionDeadline = [DateTimeOffset]::UtcNow.AddSeconds(10)
        $lastConnectionError = $null
        Write-Verbose 'Audience connection attempt started'
        while ($null -eq $connection) {
            if ((Get-DeckAudienceAction) -eq 'Exit') {
                return
            }
            try {
                if ($null -eq $pendingConnection) {
                    $pendingConnection = Start-DeckAudienceConnection -SessionId $SessionId -Endpoint $Endpoint
                }
                $connection = Complete-DeckAudienceConnection -PendingConnection $pendingConnection
            } catch {
                if ($_.FullyQualifiedErrorId -notmatch '^DeckAudienceConnectionFailed') {
                    $PSCmdlet.ThrowTerminatingError($_)
                }
                $lastConnectionError = $_
                if ($null -ne $pendingConnection) {
                    try {
                        $pendingConnection.Client.Dispose()
                    } catch {
                        Write-Verbose "Failed audience attempt disposal failed: $_"
                    }
                    $pendingConnection = $null
                }
                if ([DateTimeOffset]::UtcNow -ge $connectionDeadline) {
                    $PSCmdlet.ThrowTerminatingError($lastConnectionError)
                }
                Start-Sleep -Milliseconds 50
            }
            if ($null -eq $connection) {
                Start-Sleep -Milliseconds 10
            }
        }
        $pendingConnection = $null
        Write-Verbose 'Audience connection established'
        Write-Verbose "Audience hello write status: $($connection.HelloWriteTask.Status)"
        Write-Host "`e[?25l" -NoNewline

        $stage = 'Accepted'
        $presentation = $null
        $snapshot = $null
        $revision = 0L
        $readParameters = @{
            Stream = $connection.Stream
            SessionId = $SessionId
            ExpectedMessageType = 'connectionAccepted', 'connectionRejected'
        }
        $read = Start-DeckProtocolRead @readParameters
        Write-Verbose 'Audience initial handshake pending'
        while ($stage -ne 'Ready') {
            if ((Get-DeckAudienceAction) -eq 'Exit') {
                return
            }
            try {
                if ($null -ne $connection.HelloWriteTask -and $connection.HelloWriteTask.IsCompleted) {
                    $connection.HelloWriteTask.GetAwaiter().GetResult()
                    $connection.HelloWriteTask = $null
                    Write-Verbose 'Audience hello write completed'
                }
                $message = Complete-DeckProtocolRead -Read $read
            } catch {
                if ($_.FullyQualifiedErrorId -match '^DeckProtocol' -or
                    $_.Exception -is [System.IO.InvalidDataException]) {
                    $PSCmdlet.ThrowTerminatingError($_)
                }
                Show-DeckAudienceGoodbye
                return
            }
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
                    Write-Verbose 'Audience handshake received connectionAccepted'
                    $stage = 'Presentation'
                    $readParameters.ExpectedMessageType = 'presentation'
                    $read = Start-DeckProtocolRead @readParameters
                }
                'Presentation' {
                    $presentation = $message.payload
                    if ($null -eq $presentation -or $null -eq $presentation.slides -or
                        $presentation.slides.Count -eq 0) {
                        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                            [System.IO.InvalidDataException]::new('The sanitized presentation is invalid.'),
                            'DeckProtocolInvalidPresentation',
                            [System.Management.Automation.ErrorCategory]::InvalidData,
                            $presentation
                        )
                        $PSCmdlet.ThrowTerminatingError($errorRecord)
                    }
                    Write-Verbose "Audience handshake received presentation ($($presentation.slides.Count) slides)"
                    $stage = 'Snapshot'
                    $readParameters.ExpectedMessageType = 'navigationSnapshot'
                    $read = Start-DeckProtocolRead @readParameters
                }
                'Snapshot' {
                    $snapshot = $message.payload
                    $revision = $message.revision
                    if ($null -eq $snapshot -or $null -eq $snapshot.slideIndex -or
                        $null -eq $snapshot.visibleBulletCounts -or
                        $snapshot.slideIndex -lt 0 -or $snapshot.slideIndex -ge $presentation.slides.Count -or
                        $snapshot.visibleBulletCounts.Count -ne $presentation.slides.Count) {
                        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                            [System.IO.InvalidDataException]::new('The initial navigation snapshot is invalid.'),
                            'DeckProtocolInvalidSnapshot',
                            [System.Management.Automation.ErrorCategory]::InvalidData,
                            $snapshot
                        )
                        $PSCmdlet.ThrowTerminatingError($errorRecord)
                    }
                    Write-Verbose "Audience handshake received navigationSnapshot (revision $revision)"
                    $stage = 'Ready'
                    Write-Verbose 'Audience handshake complete'
                }
            }
        }

        $initialDimensions = Get-TerminalDimension
        $lastWidth = $initialDimensions.Width
        $lastHeight = $initialDimensions.Height
        $initialRenderError = $null
        try {
            Write-Verbose ("Audience initial snapshot: slide $($snapshot.slideIndex), " +
                "bullets $($snapshot.visibleBulletCounts[$snapshot.slideIndex])")
            Show-DeckAudienceSnapshot -Presentation $presentation -Snapshot $snapshot
        } catch {
            $initialRenderError = $_
        }

        $initialReportError = $null
        try {
            $writeParameters = @{
                Stream = $connection.Stream
                SessionId = $SessionId
                Revision = $revision
            }
            if ($null -ne $initialRenderError) {
                $writeParameters.MessageType = 'renderError'
                $writeParameters.Payload = @{ reason = $initialRenderError.Exception.Message }
            } else {
                $writeParameters.MessageType = 'renderComplete'
                $writeParameters.Payload = @{}
            }
            $task = Write-DeckProtocolMessageAsync @writeParameters
            $null = $task.GetAwaiter().GetResult()
        } catch {
            $initialReportError = $_
        }
        if ($null -ne $initialRenderError) {
            Write-Warning "Audience render error: $($initialRenderError.Exception.Message)"
            if ($initialRenderError.Exception -is [System.IO.IOException]) {
                $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                    $initialRenderError.Exception,
                    'DeckAudienceRenderFailed',
                    [System.Management.Automation.ErrorCategory]::InvalidOperation,
                    $snapshot
                )
                $PSCmdlet.ThrowTerminatingError($errorRecord)
            }
        }
        if ($null -ne $initialReportError) {
            if ($initialReportError.FullyQualifiedErrorId -match '^DeckProtocol') {
                $PSCmdlet.ThrowTerminatingError($initialReportError)
            }
            Show-DeckAudienceGoodbye
            return
        }

        while ($true) {
            if ((Get-DeckAudienceAction) -eq 'Exit') {
                return
            }
            $readParameters.ExpectedMessageType = 'navigationSnapshot'
            $read = Start-DeckProtocolRead @readParameters
            $message = $null
            while ($null -eq $message) {
                if ((Get-DeckAudienceAction) -eq 'Exit') {
                    return
                }
                try {
                    $message = Complete-DeckProtocolRead -Read $read
                } catch {
                    if ($_.FullyQualifiedErrorId -match '^DeckProtocol' -or
                        $_.Exception -is [System.IO.InvalidDataException]) {
                        $PSCmdlet.ThrowTerminatingError($_)
                    }
                    Show-DeckAudienceGoodbye
                    return
                }
                if ($null -eq $message) {
                    $currentDimensions = Get-TerminalDimension
                    if ($currentDimensions.Width -ne $lastWidth -or $currentDimensions.Height -ne $lastHeight) {
                        $lastWidth = $currentDimensions.Width
                        $lastHeight = $currentDimensions.Height
                        $resizeRenderError = $null
                        try {
                            Write-Verbose (
                                "Audience resize rerender: revision $revision, slide $($snapshot.slideIndex)")
                            Show-DeckAudienceSnapshot -Presentation $presentation -Snapshot $snapshot
                        } catch {
                            $resizeRenderError = $_
                        }

                        $resizeReportError = $null
                        try {
                            $writeParameters.Revision = $revision
                            if ($null -ne $resizeRenderError) {
                                $writeParameters.MessageType = 'renderError'
                                $writeParameters.Payload = @{ reason = $resizeRenderError.Exception.Message }
                            } else {
                                $writeParameters.MessageType = 'renderComplete'
                                $writeParameters.Payload = @{}
                            }
                            $task = Write-DeckProtocolMessageAsync @writeParameters
                            $null = $task.GetAwaiter().GetResult()
                        } catch {
                            $resizeReportError = $_
                        }
                        if ($null -ne $resizeRenderError) {
                            Write-Warning "Audience render error: $($resizeRenderError.Exception.Message)"
                            if ($resizeRenderError.Exception -is [System.IO.IOException]) {
                                $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                                    $resizeRenderError.Exception,
                                    'DeckAudienceRenderFailed',
                                    [System.Management.Automation.ErrorCategory]::InvalidOperation,
                                    $snapshot
                                )
                                $PSCmdlet.ThrowTerminatingError($errorRecord)
                            }
                        }
                        if ($null -ne $resizeReportError) {
                            if ($resizeReportError.FullyQualifiedErrorId -match '^DeckProtocol') {
                                $PSCmdlet.ThrowTerminatingError($resizeReportError)
                            }
                            Show-DeckAudienceGoodbye
                            return
                        }
                    }
                    Start-Sleep -Milliseconds 10
                }
            }

            $snapshot = $message.payload
            if ($null -eq $snapshot -or $null -eq $snapshot.slideIndex -or
                $null -eq $snapshot.visibleBulletCounts -or
                $snapshot.slideIndex -lt 0 -or $snapshot.slideIndex -ge $presentation.slides.Count -or
                $snapshot.visibleBulletCounts.Count -ne $presentation.slides.Count) {
                $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                    [System.IO.InvalidDataException]::new('The navigation snapshot is invalid.'),
                    'DeckProtocolInvalidSnapshot',
                    [System.Management.Automation.ErrorCategory]::InvalidData,
                    $snapshot
                )
                $PSCmdlet.ThrowTerminatingError($errorRecord)
            }

            $revision = [long]$message.revision
            try {
                Write-Verbose ("Audience snapshot revision $($message.revision): slide $($snapshot.slideIndex), " +
                    "bullets $($snapshot.visibleBulletCounts[$snapshot.slideIndex])")
                Show-DeckAudienceSnapshot -Presentation $presentation -Snapshot $snapshot
            } catch {
                $renderError = $_
                $reportError = $null
                try {
                    $writeParameters.MessageType = 'renderError'
                    $writeParameters.Revision = $message.revision
                    $writeParameters.Payload = @{ reason = $renderError.Exception.Message }
                    $task = Write-DeckProtocolMessageAsync @writeParameters
                    $null = $task.GetAwaiter().GetResult()
                } catch {
                    $reportError = $_
                }
                Write-Warning "Audience render error: $($renderError.Exception.Message)"
                if ($renderError.Exception -is [System.IO.IOException]) {
                    $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                        $renderError.Exception,
                        'DeckAudienceRenderFailed',
                        [System.Management.Automation.ErrorCategory]::InvalidOperation,
                        $snapshot
                    )
                    $PSCmdlet.ThrowTerminatingError($errorRecord)
                }
                if ($null -ne $reportError) {
                    if ($reportError.FullyQualifiedErrorId -match '^DeckProtocol') {
                        $PSCmdlet.ThrowTerminatingError($reportError)
                    }
                    Show-DeckAudienceGoodbye
                    return
                }
                continue
            }

            try {
                $writeParameters.MessageType = 'renderComplete'
                $writeParameters.Revision = $message.revision
                $writeParameters.Payload = @{}
                $task = Write-DeckProtocolMessageAsync @writeParameters
                $null = $task.GetAwaiter().GetResult()
            } catch {
                if ($_.FullyQualifiedErrorId -match '^DeckProtocol') {
                    $PSCmdlet.ThrowTerminatingError($_)
                }
                Show-DeckAudienceGoodbye
                return
            }
        }
    } finally {
        Write-Verbose 'Audience cleanup started'
        if ($null -ne $pendingConnection) {
            try {
                $pendingConnection.Client.Dispose()
            } catch {
                $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                    [System.InvalidOperationException]::new(
                        "Failed to dispose the pending Deck audience connection: $($_.Exception.Message)",
                        $_.Exception),
                    'DeckPendingAudienceConnectionDisposeFailed',
                    [System.Management.Automation.ErrorCategory]::InvalidOperation,
                    $pendingConnection.Client
                )
                $PSCmdlet.WriteError($errorRecord)
            }
        }
        if ($null -ne $connection) {
            try {
                $connection.Stream.Dispose()
            } catch {
                $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                    [System.InvalidOperationException]::new(
                        "Failed to dispose the Deck audience connection: $($_.Exception.Message)", $_.Exception),
                    'DeckAudienceConnectionDisposeFailed',
                    [System.Management.Automation.ErrorCategory]::InvalidOperation,
                    $connection.Stream
                )
                $PSCmdlet.WriteError($errorRecord)
            }
        }
        [System.Console]::TreatControlCAsInput = $previousTreatControlCAsInput
        Write-Host "`e[?25h" -NoNewline
    }
}
