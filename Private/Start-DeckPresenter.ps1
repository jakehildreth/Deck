function Start-DeckPresenter {
    <#
    .SYNOPSIS
        Runs a presenter session for a parsed Deck presentation.
    .DESCRIPTION
        Validates the terminal, creates an independent endpoint, prints the audience connection code, and
        synchronizes absolute navigation with one read-only audience.
    .PARAMETER Presentation
        Parsed presentation returned by ConvertFrom-DeckMarkdown.
    .PARAMETER StartSlide
        One-based initial slide. Zero selects the first slide.
    .PARAMETER Clock
        Controllable UTC clock used for navigation and render-timeout deadlines.
    .EXAMPLE
        Start-DeckPresenter -Presentation $presentation
        Starts at the first slide with no revealed bullets.
    .EXAMPLE
        Start-DeckPresenter -Presentation $presentation -StartSlide 3
        Starts at the third slide.
    .EXAMPLE
        Start-DeckPresenter -Presentation $presentation -StartSlide 0
        Uses the existing zero-reset behavior.
    .OUTPUTS
        None.
    .NOTES
        The caller owns source acquisition, strict validation, and temporary-source cleanup. Audience
        acknowledgement never blocks navigation or auto-advance.
    #>
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
    [System.Diagnostics.CodeAnalysis.SuppressMessageAttribute(
        'PSAvoidUsingWriteHost', '',
        Justification = 'Writes terminal control sequences for the interactive presenter UI.')]
    [OutputType([void])]
    param(
        [Parameter(Mandatory)]
        [psobject]$Presentation,

        [ValidateRange(0, [int]::MaxValue)]
        [int]$StartSlide = 1,

        [scriptblock]$Clock = { [DateTimeOffset]::UtcNow }
    )
    $sanitized = ConvertTo-DeckSanitizedPresentation -Presentation $Presentation
    $bulletCounts = [int[]]@(
        foreach ($slide in $Presentation.Slides) {
            $count = 0
            foreach ($segment in (ConvertTo-CodeBlockSegment -Content $slide.Content)) {
                if ($segment.Type -notin @('Code', 'Image', 'Table')) {
                    $count += [regex]::Matches($segment.Content, '(?m)^\s*\*\s+').Count
                }
            }
            $count
        }
    )
    $delays = [double[]]@($Presentation.Slides |
        ForEach-Object {
        if ($_.Overrides -and $_.Overrides.ContainsKey('autoAdvance')) {
            [double]$_.Overrides.autoAdvance
        } else {
            [double]$Presentation.Settings.autoAdvance
        }
    })
    $navigationParameters = @{
        ProgressiveBulletCounts = $bulletCounts
        AutoAdvanceMilliseconds = $delays
        StartSlide = $StartSlide
        Now = & $Clock
    }
    $state = New-PresenterNavigationState @navigationParameters
    $state.AutoAdvanceDueAt = $null
    $session = $null
    $previousTreatControlCAsInput = [System.Console]::TreatControlCAsInput
    try {
        [System.Console]::TreatControlCAsInput = $true
        if (-not $PSCmdlet.ShouldProcess(
            $Presentation.SourcePath, 'Create Deck presenter session and wait for an audience')) {
            return
        }
        $session = New-DeckPresenterSession
        Show-DeckAudienceInstruction -PairingCode $session.PairingCode
        Write-Host "`e[?25l" -NoNewline

        $snapshot = [pscustomobject]@{
            slideIndex = $state.SlideIndex
            visibleBulletCounts = [int[]]$state.VisibleBullets.Clone()
        }
        while ($true) {
            $wait = $session.Listener.WaitForConnectionAsync()
            while (-not $wait.IsCompleted) {
                if ((Get-DeckPresenterAction) -eq 'Exit') {
                    return
                }
                Start-Sleep -Milliseconds 10
            }
            $null = $wait.GetAwaiter().GetResult()
            try {
                $handshakeParameters = @{
                    Session = $session
                    Presentation = $sanitized
                    Snapshot = $snapshot
                    Revision = $state.Revision
                }
                $handshake = Start-DeckPresenterHandshake @handshakeParameters
                while ($true) {
                    $handshakeResult = Complete-DeckPresenterHandshake -Handshake $handshake
                    if ($null -ne $handshakeResult) {
                        if ($handshakeResult.Status -eq 'Ready') {
                            break
                        }
                        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                            [System.IO.IOException]::new($handshakeResult.Reason),
                            'DeckPresenterHandshakeRejected',
                            [System.Management.Automation.ErrorCategory]::InvalidOperation,
                            $session
                        )
                        Invoke-DeckPresenterHandshakeError -ErrorRecord $errorRecord
                    }
                    if ((Get-DeckPresenterAction) -eq 'Exit') {
                        return
                    }
                    Start-Sleep -Milliseconds 10
                }
                break
            } catch {
                $handshakeError = $_
                $isExpectedHandshakeError = $handshakeError.FullyQualifiedErrorId -match
                    '^(DeckProtocol|DeckPeerIdentityRejected)' -or
                    $handshakeError.Exception -is [System.IO.IOException] -or
                    $handshakeError.Exception.InnerException -is [System.IO.IOException]
                if (-not $isExpectedHandshakeError) {
                    $PSCmdlet.ThrowTerminatingError($handshakeError)
                }
                Write-Warning 'Audience handshake rejected. The presenter remains available.'
                Write-Warning "Run Show-Deck -AudienceMode and enter code $($session.PairingCode) to connect."
                try {
                    $session.Listener.Dispose()
                } catch {
                    Write-Verbose "Rejected audience listener disposal failed: $_"
                }
                $session.Listener = New-DeckPresenterListener -Session $session
            }
        }

        $active = $true
        $audienceStatus = 'Rendering'
        $renderDeadline = (& $Clock).AddSeconds(10)
        $connection = [pscustomobject]@{ PendingWrite = $null; QueuedWrite = $null }
        $ackParameters = @{
            Stream = $session.Listener
            SessionId = $session.SessionId
            ExpectedMessageType = 'renderComplete', 'renderError'
        }
        $ackRead = Start-DeckProtocolRead @ackParameters
        $reconnectWait = $null
        $reconnectHandshake = $null
        $secondaryListener = $null
        $secondaryWait = $null
        $secondaryHandshake = $null
        $metrics = $null
        $needsRender = $true
        $lastWidth = 0
        $lastHeight = 0
        $notesActions = @('NotesDown', 'NotesUp', 'NotesPageDown', 'NotesPageUp', 'NotesTop', 'NotesBottom')
        $initialRenderPending = $true

        while (-not $state.Exiting) {
            $previousRevision = $state.Revision
            $previousView = $state.View
            $previousNotesOffset = $state.NotesOffset
            $now = & $Clock
            $action = Get-DeckPresenterAction
            if ($action -in $notesActions -and $state.View -eq 'Slide') {
                if ($null -ne $metrics -and -not $metrics.IsBelowMinimum) {
                    $notesParameters = @{
                        Action = $action
                        Offset = $state.NotesOffset
                        MaximumOffset = $metrics.MaximumNotesOffset
                        PageSize = $metrics.NotesPageSize
                    }
                    $state.NotesOffset = Update-PresenterNotesOffset @notesParameters
                }
            } else {
                $reducerAction = if ($action -in $notesActions) { 'NotesScroll' } else { $action }
                $updateParameters = @{
                    State = $state
                    Action = $reducerAction
                    ProgressiveBulletCounts = $bulletCounts
                    AutoAdvanceMilliseconds = $delays
                    Now = $now
                }
                $state = Update-PresenterNavigationState @updateParameters
            }
            if ($state.Exiting) {
                break
            }
            if ($state.Revision -ne $previousRevision) {
                Write-Verbose ("Presenter revision $($state.Revision): slide $($state.SlideIndex), " +
                    "bullets $($state.VisibleBullets[$state.SlideIndex])")
                $audienceStatus = if ($active) { 'Rendering' } else { 'Disconnected' }
                $renderDeadline = if ($active) { $now.AddSeconds(10) } else { $null }
                if ($active) {
                    $connection.QueuedWrite = [pscustomobject]@{
                        Revision = $state.Revision
                        Snapshot = [pscustomobject]@{
                            slideIndex = $state.SlideIndex
                            visibleBulletCounts = [int[]]$state.VisibleBullets.Clone()
                        }
                    }
                }
                $needsRender = $true
            }
            if ($state.View -ne $previousView -or $state.NotesOffset -ne $previousNotesOffset) {
                $needsRender = $true
            }
            if ($active) {
                $timeoutParameters = @{
                    CurrentStatus = $audienceStatus
                    Deadline = $renderDeadline
                    Now = $now
                }
                $timeoutStatus = Update-DeckAudienceTimeout @timeoutParameters
                if ($timeoutStatus -ne $audienceStatus) {
                    $audienceStatus = $timeoutStatus
                    $needsRender = $true
                }
            }

            $disconnect = $false
            $disconnectReason = 'Audience disconnected. Navigation continues locally.'
            if ($active) {
                try {
                    Update-DeckPresenterWrite -Connection $connection -Session $session
                    $message = Complete-DeckProtocolRead -Read $ackRead
                    if ($null -ne $message) {
                        $statusParameters = @{
                            Message = $message
                            CurrentRevision = $state.Revision
                            CurrentStatus = $audienceStatus
                        }
                        $newStatus = Update-DeckAudienceStatus @statusParameters
                        if ($newStatus -ne $audienceStatus) {
                            $audienceStatus = $newStatus
                            $needsRender = $true
                        }
                        if ($audienceStatus -eq 'Synced') {
                            $renderDeadline = $null
                        }
                        $ackParameters.Stream = $session.Listener
                        $ackRead = Start-DeckProtocolRead @ackParameters
                    }
                } catch {
                    $disconnect = $true
                    if ($_.FullyQualifiedErrorId -match '^DeckProtocol') {
                        $disconnectReason = 'Audience protocol failure. The connection was closed.'
                    }
                }
            }
            if ($disconnect) {
                if ($null -ne $secondaryListener) {
                    try {
                        $secondaryListener.Dispose()
                    } catch {
                        Write-Verbose "Additional audience listener disposal failed: $_"
                    }
                }
                $secondaryListener = $null
                $secondaryWait = $null
                $secondaryHandshake = $null
                try { $session.Listener.Dispose() } catch { Write-Verbose "Audience listener disposal failed: $_" }
                $session.Listener = New-DeckPresenterListener -Session $session
                $reconnectWait = $session.Listener.WaitForConnectionAsync()
                $reconnectHandshake = $null
                $active = $false
                $audienceStatus = 'Disconnected'
                $renderDeadline = $null
                $ackRead = $null
                $connection.PendingWrite = $null
                $connection.QueuedWrite = $null
                $needsRender = $true
                Write-Warning $disconnectReason
                Write-Warning "Run Show-Deck -AudienceMode and enter code $($session.PairingCode) to reconnect."
            }

            if (-not $active) {
                $reconnectFailed = $false
                $reconnectResult = $null
                if ($null -ne $reconnectWait -and $reconnectWait.IsCompleted) {
                    try {
                        $null = $reconnectWait.GetAwaiter().GetResult()
                        $snapshot = [pscustomobject]@{
                            slideIndex = $state.SlideIndex
                            visibleBulletCounts = [int[]]$state.VisibleBullets.Clone()
                        }
                        $handshakeParameters.Snapshot = $snapshot
                        $handshakeParameters.Revision = $state.Revision
                        $reconnectHandshake = Start-DeckPresenterHandshake @handshakeParameters
                        $reconnectWait = $null
                    } catch {
                        $reconnectFailed = $true
                    }
                }
                if ($null -ne $reconnectHandshake) {
                    $reconnectHandshake.Snapshot = [pscustomobject]@{
                        slideIndex = $state.SlideIndex
                        visibleBulletCounts = [int[]]$state.VisibleBullets.Clone()
                    }
                    $reconnectHandshake.Revision = $state.Revision
                    try {
                        $reconnectResult = Complete-DeckPresenterHandshake -Handshake $reconnectHandshake
                    } catch {
                        $reconnectFailed = $true
                    }
                    if ($null -ne $reconnectResult) {
                        if ($reconnectResult.Status -eq 'Ready') {
                            $active = $true
                            $audienceStatus = 'Rendering'
                            $renderDeadline = $now.AddSeconds(10)
                            $ackParameters.Stream = $session.Listener
                            $ackRead = Start-DeckProtocolRead @ackParameters
                            $reconnectHandshake = $null
                            $needsRender = $true
                        } else {
                            $reconnectFailed = $true
                        }
                    }
                }
                if ($reconnectFailed) {
                    try {
                        $session.Listener.Dispose()
                    } catch {
                        Write-Verbose "Rejected audience listener disposal failed: $_"
                    }
                    $session.Listener = New-DeckPresenterListener -Session $session
                    $reconnectWait = $session.Listener.WaitForConnectionAsync()
                    $reconnectHandshake = $null
                }
            }

            if ($active -and $session.Listener -is [System.IO.Pipes.NamedPipeServerStream]) {
                if ($null -eq $secondaryListener) {
                    try {
                        $secondaryListener = New-DeckPresenterListener -Session $session -AdditionalInstance
                        $secondaryWait = $secondaryListener.WaitForConnectionAsync()
                    } catch {
                        Write-Verbose "Additional audience listener creation failed: $_"
                        if ($null -ne $secondaryListener) {
                            try {
                                $secondaryListener.Dispose()
                            } catch {
                                Write-Verbose "Additional audience listener disposal failed: $_"
                            }
                        }
                        $secondaryListener = $null
                        $secondaryWait = $null
                    }
                }
                if ($null -ne $secondaryWait -and $secondaryWait.IsCompleted) {
                    try {
                        $null = $secondaryWait.GetAwaiter().GetResult()
                        $secondarySnapshot = [pscustomobject]@{
                            slideIndex = $state.SlideIndex
                            visibleBulletCounts = [int[]]$state.VisibleBullets.Clone()
                        }
                        $secondaryParameters = @{
                            Session = $session
                            Listener = $secondaryListener
                            Presentation = $sanitized
                            Snapshot = $secondarySnapshot
                            Revision = $state.Revision
                            AlreadyConnected = $true
                        }
                        $secondaryHandshake = Start-DeckPresenterHandshake @secondaryParameters
                        $secondaryWait = $null
                    } catch {
                        try {
                            $secondaryListener.Dispose()
                        } catch {
                            Write-Verbose "Rejected additional listener disposal failed: $_"
                        }
                        $secondaryListener = $null
                        $secondaryWait = $null
                        $secondaryHandshake = $null
                    }
                }
                if ($null -ne $secondaryHandshake) {
                    $secondaryHandshake.Snapshot = [pscustomobject]@{
                        slideIndex = $state.SlideIndex
                        visibleBulletCounts = [int[]]$state.VisibleBullets.Clone()
                    }
                    $secondaryHandshake.Revision = $state.Revision
                    $secondaryFailed = $false
                    $secondaryResult = $null
                    try {
                        $secondaryResult = Complete-DeckPresenterHandshake -Handshake $secondaryHandshake
                    } catch {
                        $secondaryFailed = $true
                    }
                    if ($secondaryFailed -or $null -ne $secondaryResult) {
                        try {
                            $secondaryListener.Dispose()
                        } catch {
                            Write-Verbose "Rejected additional listener disposal failed: $_"
                        }
                        $secondaryListener = $null
                        $secondaryWait = $null
                        $secondaryHandshake = $null
                    }
                }
            }

            $dimensions = Get-TerminalDimension
            $width = $dimensions.Width
            $height = $dimensions.Height + 1
            if ($width -ne $lastWidth -or $height -ne $lastHeight) {
                $lastWidth = $width
                $lastHeight = $height
                $needsRender = $true
            }
            if ($needsRender) {
                $viewParameters = @{
                    Presentation = $Presentation
                    State = $state
                    AudienceStatus = $audienceStatus
                    PairingCode = $session.PairingCode
                    Width = $width
                    Height = $height
                    Metrics = $metrics
                }
                $newMetrics = Show-DeckPresenterView @viewParameters
                if ($null -ne $newMetrics) {
                    $metrics = $newMetrics
                    if ($metrics.PSObject.Properties['EffectiveNotesOffset']) {
                        $state.NotesOffset = $metrics.EffectiveNotesOffset
                    }
                }
                $needsRender = $false
                if ($initialRenderPending -and $state.View -eq 'Slide') {
                    $initialDelay = $delays[$state.SlideIndex]
                    $state.AutoAdvanceDueAt = if ($initialDelay -gt 0) {
                        (& $Clock).AddMilliseconds($initialDelay)
                    } else {
                        $null
                    }
                    $initialRenderPending = $false
                }
            }
            Start-Sleep -Milliseconds 10
        }
    } finally {
        if ($null -ne $secondaryListener) {
            try {
                $secondaryListener.Dispose()
            } catch {
                $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                    [System.InvalidOperationException]::new(
                        "Failed to dispose the additional Deck audience listener: $($_.Exception.Message)",
                        $_.Exception),
                    'DeckAudienceListenerDisposeFailed',
                    [System.Management.Automation.ErrorCategory]::InvalidOperation,
                    $secondaryListener
                )
                $PSCmdlet.WriteError($errorRecord)
            }
        }
        if ($null -ne $session) {
            Close-DeckPresenterSession -Session $session
        }
        [System.Console]::TreatControlCAsInput = $previousTreatControlCAsInput
        Write-Host "`e[?25h" -NoNewline
    }
}
