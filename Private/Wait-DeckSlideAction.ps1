function Wait-DeckSlideAction {
    <#
    .SYNOPSIS
        Waits for slide navigation or the auto-advance deadline.
    .PARAMETER AutoAdvanceMilliseconds
        Delay before returning the Next action. Zero disables auto-advance.
    .OUTPUTS
        An object containing the pressed key and its navigation action.
    #>
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [int]$AutoAdvanceMilliseconds
    )

    $navTimer = [System.Diagnostics.Stopwatch]::StartNew()
    while ($true) {
        if (Test-DeckConsoleKeyAvailable) {
            $key = $Host.UI.RawUI.ReadKey('NoEcho,IncludeKeyDown')
            return [pscustomobject]@{
                Key = $key
                Action = Get-SlideNavigation -KeyInfo $key
            }
        }
        if ($AutoAdvanceMilliseconds -gt 0 -and $navTimer.Elapsed.TotalMilliseconds -ge $AutoAdvanceMilliseconds) {
            return [pscustomobject]@{ Key = $null; Action = 'Next' }
        }
        Start-Sleep -Milliseconds 10
    }
}
