function Start-DeckPresenter {
    <#
    .SYNOPSIS
        Runs a presenter session for a parsed Deck presentation.
    .DESCRIPTION
        Validates the terminal, creates an independent endpoint, prints the audience command, and synchronizes absolute navigation with one read-only audience.
    .PARAMETER Presentation
        Parsed presentation returned by ConvertFrom-DeckMarkdown.
    .PARAMETER StartSlide
        One-based initial slide. Zero selects the first slide.
    .PARAMETER Clock
        Controllable UTC clock used for navigation deadlines.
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
        The caller owns source acquisition, strict validation, and temporary-source cleanup. Audience acknowledgement never blocks navigation or auto-advance.
    #>
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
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
            foreach ($segment in (ConvertTo-CodeBlockSegments -Content $slide.Content)) {
                if ($segment.Type -notin @('Code', 'Image', 'Table')) {
                    $count += [regex]::Matches($segment.Content, '(?m)^\s*\*\s+').Count
                }
            }
            $count
        }
    )
    $delays = [double[]]@($Presentation.Slides | ForEach-Object {
        if ($_.Overrides -and $_.Overrides.ContainsKey('autoAdvance')) {
            [double]$_.Overrides.autoAdvance
        } else {
            [double]$Presentation.Settings.autoAdvance
        }
    })
    $state = New-PresenterNavigationState -ProgressiveBulletCounts $bulletCounts -AutoAdvanceMilliseconds $delays -StartSlide $StartSlide -Now (& $Clock)
    $state.AutoAdvanceDueAt = $null
    $session = $null
    $previousTreatControlCAsInput = [System.Console]::TreatControlCAsInput
    try {
        [System.Console]::TreatControlCAsInput = $true
        if (-not $PSCmdlet.ShouldProcess($Presentation.SourcePath, 'Create Deck presenter session and wait for an audience')) {
            return
        }
        $session = New-DeckPresenterSession
        $audienceCommand = Get-DeckAudienceCommand -SessionId $session.SessionId -Endpoint $session.Endpoint
        Write-Host 'Start the audience in a second terminal with this exact command:'
        Write-Host $audienceCommand
        Write-Host 'Use the same OS user. On Windows, presenter and audience elevation must match.'
        Write-Host 'Waiting for the first audience. Press Escape, q, or Ctrl+C to cancel.'
        Write-Host 'If the audience disconnects, rerun the same command to reconnect while this presenter remains active.'
        Write-Host "`e[?25l" -NoNewline

        $wait = $session.Listener.WaitForConnectionAsync()
        while (-not $wait.IsCompleted) {
            if ((Get-DeckPresenterAction) -eq 'Exit') {
                return
            }
            Start-Sleep -Milliseconds 10
        }
        $null = $wait.GetAwaiter().GetResult()
        $snapshot = [pscustomobject]@{
            slideIndex = $state.SlideIndex
            visibleBulletCounts = [int[]]$state.VisibleBullets.Clone()
        }
        Receive-DeckAudience -Session $session -Presentation $sanitized -Snapshot $snapshot -Revision $state.Revision

        $active = $true
        $audienceStatus = 'Rendering'
        $connection = [pscustomobject]@{ PendingWrite = $null; QueuedWrite = $null }
        $ackRead = Start-DeckProtocolRead -Stream $session.Listener -SessionId $session.SessionId -ExpectedMessageType 'renderComplete', 'renderError'
        $reconnectWait = $null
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
            $action = Get-DeckPresenterAction
            if ($action -in $notesActions -and $state.View -eq 'Slide') {
                if ($null -ne $metrics -and -not $metrics.IsBelowMinimum) {
                    $state.NotesOffset = Update-PresenterNotesOffset -Action $action -Offset $state.NotesOffset -MaximumOffset $metrics.MaximumNotesOffset -PageSize $metrics.NotesPageSize
                }
            } else {
                $reducerAction = if ($action -in $notesActions) { 'NotesScroll' } else { $action }
                $state = Update-PresenterNavigationState -State $state -Action $reducerAction -ProgressiveBulletCounts $bulletCounts -AutoAdvanceMilliseconds $delays -Now (& $Clock)
            }
            if ($state.Exiting) {
                break
            }
            if ($state.Revision -ne $previousRevision) {
                Write-Verbose "Presenter revision $($state.Revision): slide $($state.SlideIndex), bullets $($state.VisibleBullets[$state.SlideIndex])"
                $audienceStatus = if ($active) { 'Rendering' } else { 'Disconnected' }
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

            $disconnect = $false
            if ($active) {
                try {
                    Update-DeckPresenterWrite -Connection $connection -Session $session
                    $message = Complete-DeckProtocolRead -Read $ackRead
                    if ($null -ne $message) {
                        $newStatus = Update-DeckAudienceStatus -Message $message -CurrentRevision $state.Revision -CurrentStatus $audienceStatus
                        if ($newStatus -ne $audienceStatus) {
                            $audienceStatus = $newStatus
                            $needsRender = $true
                        }
                        $ackRead = Start-DeckProtocolRead -Stream $session.Listener -SessionId $session.SessionId -ExpectedMessageType 'renderComplete', 'renderError'
                    }
                } catch {
                    $disconnect = $true
                }
            }
            if ($disconnect) {
                try { $session.Listener.Dispose() } catch { Write-Verbose "Audience listener disposal failed: $_" }
                $session.Listener = New-DeckPresenterListener -Session $session
                $reconnectWait = $session.Listener.WaitForConnectionAsync()
                $active = $false
                $audienceStatus = 'Disconnected'
                $ackRead = $null
                $connection.PendingWrite = $null
                $connection.QueuedWrite = $null
                $needsRender = $true
                Write-Host 'Audience disconnected. Navigation continues locally. Reconnect with:'
                Write-Host $audienceCommand
            }

            if (-not $active -and $null -ne $reconnectWait -and $reconnectWait.IsCompleted) {
                try {
                    $null = $reconnectWait.GetAwaiter().GetResult()
                    $snapshot = [pscustomobject]@{
                        slideIndex = $state.SlideIndex
                        visibleBulletCounts = [int[]]$state.VisibleBullets.Clone()
                    }
                    Receive-DeckAudience -Session $session -Presentation $sanitized -Snapshot $snapshot -Revision $state.Revision
                    $active = $true
                    $audienceStatus = 'Rendering'
                    $ackRead = Start-DeckProtocolRead -Stream $session.Listener -SessionId $session.SessionId -ExpectedMessageType 'renderComplete', 'renderError'
                    $reconnectWait = $null
                    $needsRender = $true
                } catch {
                    try { $session.Listener.Dispose() } catch { Write-Verbose "Rejected audience listener disposal failed: $_" }
                    $session.Listener = New-DeckPresenterListener -Session $session
                    $reconnectWait = $session.Listener.WaitForConnectionAsync()
                }
            }

            $dimensions = Get-TerminalDimensions
            $width = $dimensions.Width
            $height = $dimensions.Height + 1
            if ($width -ne $lastWidth -or $height -ne $lastHeight) {
                $lastWidth = $width
                $lastHeight = $height
                $needsRender = $true
            }
            if ($needsRender) {
                $newMetrics = Show-DeckPresenterView -Presentation $Presentation -State $state -AudienceStatus $audienceStatus -Width $width -Height $height -Metrics $metrics
                if ($null -ne $newMetrics) {
                    $metrics = $newMetrics
                    if ($metrics.PSObject.Properties['EffectiveNotesOffset']) {
                        $state.NotesOffset = $metrics.EffectiveNotesOffset
                    }
                }
                $needsRender = $false
                if ($initialRenderPending -and $state.View -eq 'Slide') {
                    $initialDelay = $delays[$state.SlideIndex]
                    $state.AutoAdvanceDueAt = if ($initialDelay -gt 0) { (& $Clock).AddMilliseconds($initialDelay) } else { $null }
                    $initialRenderPending = $false
                }
            }
            Start-Sleep -Milliseconds 10
        }
    } finally {
        if ($null -ne $session) {
            Close-DeckPresenterSession -Session $session
        }
        [System.Console]::TreatControlCAsInput = $previousTreatControlCAsInput
        Write-Host "`e[?25h" -NoNewline
    }
}
