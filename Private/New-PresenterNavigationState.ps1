function New-PresenterNavigationState {
    <#
    .SYNOPSIS
        Creates absolute presenter navigation state.
    .DESCRIPTION
        Initializes slide, progressive-bullet, notes, revision, and auto-advance state for a presenter session.
    .PARAMETER ProgressiveBulletCounts
        Total progressive-bullet count for each slide.
    .PARAMETER AutoAdvanceMilliseconds
        Auto-advance delay for each slide. Zero disables auto-advance for that slide.
    .PARAMETER StartSlide
        One-based starting slide. Zero selects the first slide.
    .PARAMETER Now
        Current time used to calculate the initial auto-advance deadline.
    .OUTPUTS
        PSCustomObject containing absolute presenter navigation state.
    .EXAMPLE
        $parameters = @{
            ProgressiveBulletCounts = @(2, 0)
            AutoAdvanceMilliseconds = @(1000, 0)
            Now = [DateTimeOffset]::UtcNow
        }
        New-PresenterNavigationState @parameters

        Creates state for two slides and enables a one-second delay on the first slide.
    .EXAMPLE
        $parameters = @{
            ProgressiveBulletCounts = @(2, 3)
            AutoAdvanceMilliseconds = @(0, 500)
            StartSlide = 2
            Now = [DateTimeOffset]::UtcNow
        }
        New-PresenterNavigationState @parameters

        Starts on the second slide with every progressive bullet hidden.
    .EXAMPLE
        $parameters = @{
            ProgressiveBulletCounts = @(1, 1)
            AutoAdvanceMilliseconds = @(0, 0)
            StartSlide = 0
            Now = [DateTimeOffset]::UtcNow
        }
        New-PresenterNavigationState @parameters

        Uses the existing zero-reset behavior to select the first slide.
    .EXAMPLE
        $parameters = @{
            ProgressiveBulletCounts = @(0)
            AutoAdvanceMilliseconds = @(0)
            Now = [DateTimeOffset]::UtcNow
        }
        New-PresenterNavigationState @parameters

        Creates one slide with auto-advance disabled.
    .NOTES
        SlideIndex is zero-based, while StartSlide is one-based. Revision starts at zero.
        The caller supplies Now so tests and presentation loops control time explicitly.
    #>
    [CmdletBinding()]
    [System.Diagnostics.CodeAnalysis.SuppressMessageAttribute(
        'PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Constructs in-memory navigation state without changing external state.')]
    [OutputType([PSCustomObject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [int[]]$ProgressiveBulletCounts,

        [Parameter(Mandatory)]
        [double[]]$AutoAdvanceMilliseconds,

        [ValidateRange(0, [int]::MaxValue)]
        [int]$StartSlide = 1,

        [Parameter(Mandatory)]
        [DateTimeOffset]$Now
    )

    if ($AutoAdvanceMilliseconds.Count -ne $ProgressiveBulletCounts.Count) {
        $exception = [ArgumentException]::new('AutoAdvanceMilliseconds must contain one delay per slide.')
        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
            $exception,
            'AutoAdvanceDelayCountMismatch',
            [System.Management.Automation.ErrorCategory]::InvalidArgument,
            $AutoAdvanceMilliseconds
        )
        $PSCmdlet.ThrowTerminatingError($errorRecord)
    }
    if ($StartSlide -gt $ProgressiveBulletCounts.Count) {
        $exception = [ArgumentOutOfRangeException]::new(
            'StartSlide', $StartSlide, "The presentation has $($ProgressiveBulletCounts.Count) slide(s).")
        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
            $exception,
            'StartSlideOutOfRange',
            [System.Management.Automation.ErrorCategory]::InvalidArgument,
            $StartSlide
        )
        $PSCmdlet.ThrowTerminatingError($errorRecord)
    }

    $slideIndex = if ($StartSlide -gt 0) { $StartSlide - 1 } else { 0 }
    $delay = $AutoAdvanceMilliseconds[$slideIndex]

    [PSCustomObject]@{
        SlideIndex                     = $slideIndex
        VisibleBullets                 = [int[]]::new($ProgressiveBulletCounts.Count)
        Revision                       = [long]0
        NotesOffset                    = 0
        View                           = 'Slide'
        Exiting                        = $false
        AutoAdvanceDueAt               = if ($delay -gt 0) { $Now.AddMilliseconds($delay) } else { $null }
        AutoAdvanceRemainingMilliseconds = 0.0
    }
}
