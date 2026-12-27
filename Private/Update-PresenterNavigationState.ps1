function Update-PresenterNavigationState {
    <#
    .SYNOPSIS
        Reduces a presenter action into absolute navigation state.
    .DESCRIPTION
        Returns updated slide, progressive-bullet, notes, revision, view, and auto-advance state without waiting
        for an audience.
    .PARAMETER State
        Current absolute presenter navigation state.
    .PARAMETER Action
        Presenter action to reduce.
    .PARAMETER ProgressiveBulletCounts
        Total progressive-bullet count for each slide.
    .PARAMETER AutoAdvanceMilliseconds
        Auto-advance delay for each slide. Zero disables auto-advance for that slide.
    .PARAMETER Now
        Current time used for deterministic auto-advance calculations.
    .OUTPUTS
        PSCustomObject containing the next absolute presenter navigation state.
    .EXAMPLE
        $parameters = @{
            State = $state
            Action = 'Next'
            ProgressiveBulletCounts = @(2, 0)
            AutoAdvanceMilliseconds = @(1000, 0)
            Now = [DateTimeOffset]::UtcNow
        }
        Update-PresenterNavigationState @parameters

        Reveals one progressive bullet or advances to the next slide.
    .EXAMPLE
        $parameters.Action = 'Previous'
        Update-PresenterNavigationState @parameters

        Hides one revealed bullet or enters the previous slide with all bullets revealed.
    .EXAMPLE
        $parameters.Action = 'Help'
        Update-PresenterNavigationState @parameters

        Enters presenter-only help and pauses auto-advance without changing the revision.
    .EXAMPLE
        $parameters.Action = 'None'
        Update-PresenterNavigationState @parameters

        Polls the explicit deadline and reduces an expired timer through the Next action.
    .NOTES
        Actual slide and bullet changes increment Revision exactly once. Help, notes scrolling,
        resize, connection status, End of Deck, and exit do not increment Revision.
        The function is synchronous and never waits for an audience acknowledgement.
    #>
    [CmdletBinding()]
    [System.Diagnostics.CodeAnalysis.SuppressMessageAttribute(
        'PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Returns reduced navigation state without changing external state.')]
    [OutputType([PSCustomObject])]
    param(
        [Parameter(Mandatory)]
        [PSCustomObject]$State,

        [Parameter(Mandatory)]
        [ValidateSet(
            'Next', 'Previous', 'Help', 'None', 'Key', 'NotesScroll', 'Resize', 'ConnectionStatus', 'Exit')]
        [string]$Action,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [int[]]$ProgressiveBulletCounts,

        [Parameter(Mandatory)]
        [double[]]$AutoAdvanceMilliseconds,

        [Parameter(Mandatory)]
        [DateTimeOffset]$Now
    )

    $next = $State.PSObject.Copy()
    $next.VisibleBullets = [int[]]$State.VisibleBullets.Clone()
    $slideIndex = $State.SlideIndex

    if ($State.View -eq 'Help') {
        if ($Action -in @('None', 'Resize', 'ConnectionStatus')) {
            $next
        } else {
            $next.View = 'Slide'
            if ($State.AutoAdvanceRemainingMilliseconds -gt 0) {
                $next.AutoAdvanceDueAt = $Now.AddMilliseconds($State.AutoAdvanceRemainingMilliseconds)
            } elseif ($AutoAdvanceMilliseconds[$State.SlideIndex] -gt 0) {
                $next.AutoAdvanceDueAt = $Now
            }
            $next.AutoAdvanceRemainingMilliseconds = 0.0
            $next
        }
    } elseif ($Action -eq 'Exit') {
        $next.Exiting = $true
        $next.AutoAdvanceDueAt = $null
        $next
    } elseif ($State.View -eq 'End') {
        if ($Action -eq 'Previous') {
            $next.View = 'Slide'
            $delay = $AutoAdvanceMilliseconds[$slideIndex]
            $next.AutoAdvanceDueAt = if ($delay -gt 0) { $Now.AddMilliseconds($delay) } else { $null }
        }
        $next
    } elseif ($Action -eq 'Help') {
        $next.View = 'Help'
        $next.AutoAdvanceRemainingMilliseconds = if ($null -ne $State.AutoAdvanceDueAt) {
            [math]::Max(0, ($State.AutoAdvanceDueAt - $Now).TotalMilliseconds)
        } else {
            0.0
        }
        $next.AutoAdvanceDueAt = $null
        $next
    } else {
        $effectiveAction = $Action
        if ($Action -eq 'None' -and $null -ne $State.AutoAdvanceDueAt -and $Now -ge $State.AutoAdvanceDueAt) {
            $effectiveAction = 'Next'
        }

        $changed = $false
        if ($effectiveAction -eq 'Next') {
            if ($State.VisibleBullets[$slideIndex] -lt $ProgressiveBulletCounts[$slideIndex]) {
                $next.VisibleBullets[$slideIndex]++
                $changed = $true
            } elseif ($slideIndex -lt $ProgressiveBulletCounts.Count - 1) {
                $next.SlideIndex++
                $next.VisibleBullets[$next.SlideIndex] = 0
                $next.NotesOffset = 0
                $changed = $true
            } else {
                $next.View = 'End'
                $next.AutoAdvanceDueAt = $null
            }
        } elseif ($effectiveAction -eq 'Previous') {
            if ($State.VisibleBullets[$slideIndex] -gt 0) {
                $next.VisibleBullets[$slideIndex]--
                $changed = $true
            } elseif ($slideIndex -gt 0) {
                $next.SlideIndex--
                $next.VisibleBullets[$next.SlideIndex] = $ProgressiveBulletCounts[$next.SlideIndex]
                $next.NotesOffset = 0
                $changed = $true
            }
        }

        if ($changed) {
            $next.Revision = $State.Revision + 1
            $delay = $AutoAdvanceMilliseconds[$next.SlideIndex]
            $next.AutoAdvanceDueAt = if ($delay -gt 0) { $Now.AddMilliseconds($delay) } else { $null }
        }

        $next
    }
}
