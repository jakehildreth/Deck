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
    $result = $null
    while ($null -eq $result) {
        if (Test-DeckConsoleKeyAvailable) {
            $key = $Host.UI.RawUI.ReadKey('NoEcho,IncludeKeyDown')
            $result = [pscustomobject]@{
                Key = $key
                Action = Get-SlideNavigation -KeyInfo $key
            }
            continue
        }
        if ($AutoAdvanceMilliseconds -gt 0 -and $navTimer.Elapsed.TotalMilliseconds -ge $AutoAdvanceMilliseconds) {
            $result = [pscustomobject]@{ Key = $null; Action = 'Next' }
            continue
        }
        Start-Sleep -Milliseconds 10
    }
    $result
}
