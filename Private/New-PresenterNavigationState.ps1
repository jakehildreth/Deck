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
        New-PresenterNavigationState -ProgressiveBulletCounts @(2, 0) -AutoAdvanceMilliseconds @(1000, 0) -Now ([DateTimeOffset]::UtcNow)
    #>
    [CmdletBinding()]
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
        throw [ArgumentException]::new('AutoAdvanceMilliseconds must contain one delay per slide.')
    }
    if ($StartSlide -gt $ProgressiveBulletCounts.Count) {
        throw [ArgumentOutOfRangeException]::new('StartSlide', $StartSlide, "The presentation has $($ProgressiveBulletCounts.Count) slide(s).")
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
