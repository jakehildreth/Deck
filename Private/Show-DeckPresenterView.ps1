function Show-DeckPresenterView {
    <#
    .SYNOPSIS
        Renders the current presenter-only view state.
    .DESCRIPTION
        Clears the presenter terminal and renders slide panes, full-screen help, or End of Deck without changing audience content.
    .PARAMETER Presentation
        Full parsed presentation with speaker notes.
    .PARAMETER State
        Current absolute presenter navigation state.
    .PARAMETER AudienceStatus
        Current audience synchronization status: Synced, Rendering, Unsynchronized, or Disconnected.
    .PARAMETER PairingCode
        Four-digit local connection code for this presenter session.
    .PARAMETER Width
        Current terminal width.
    .PARAMETER Height
        Current terminal height.
    .PARAMETER Metrics
        Previous presenter viewport metrics.
    .EXAMPLE
        Show-DeckPresenterView -Presentation $deck -State $state -AudienceStatus Synced -Width 100 -Height 30
        Renders the current slide and notes.
    .EXAMPLE
        Show-DeckPresenterView -Presentation $deck -State $helpState -AudienceStatus Synced -Width 100 -Height 30
        Renders presenter-only help.
    .EXAMPLE
        Show-DeckPresenterView -Presentation $deck -State $endState -AudienceStatus Synced -Width 100 -Height 30
        Renders presenter-only End of Deck.
    .OUTPUTS
        System.Management.Automation.PSCustomObject or previous metrics.
    .NOTES
        Help, End of Deck, and resize emit no navigation revision or audience snapshot.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][psobject]$Presentation,
        [Parameter(Mandatory)][psobject]$State,
        [Parameter(Mandatory)][ValidateSet('Synced', 'Rendering', 'Unsynchronized', 'Disconnected')][string]$AudienceStatus,
        [Parameter(Mandatory)][ValidatePattern('^[0-9]{4}$')][string]$PairingCode,
        [Parameter(Mandatory)][ValidateRange(1, [int]::MaxValue)][int]$Width,
        [Parameter(Mandatory)][ValidateRange(1, [int]::MaxValue)][int]$Height,
        [Parameter()][AllowNull()][psobject]$Metrics
    )

    $useSyncOutput = Get-TerminalSyncSupport
    if ($useSyncOutput) { Write-Host "`e[?2026h" -NoNewline }
    Write-Host "`e[H" -NoNewline
    for ($i = 0; $i -lt $Height - 1; $i++) {
        Write-Host (' ' * $Width)
    }
    Write-Host "`e[H" -NoNewline

    $slide = $Presentation.Slides[$State.SlideIndex]
    $deckName = if ($Presentation.PSObject.Properties['SourcePath']) {
        [System.IO.Path]::GetFileName([string]$Presentation.SourcePath)
    } else {
        ''
    }
    $settings = $Presentation.Settings.Clone()
    if ($slide.PSObject.Properties['Overrides'] -and $slide.Overrides) {
        foreach ($key in $slide.Overrides.Keys) {
            $settings[$key] = $slide.Overrides[$key]
        }
    }

    if ($Width -lt 77 -or $Height -lt 17) {
        $Metrics = Show-PresenterScreen -Slide $slide -Settings $settings -VisibleBullets $State.VisibleBullets[$State.SlideIndex] -CurrentSlide ($State.SlideIndex + 1) -TotalSlides $Presentation.Slides.Count -AudienceStatus $AudienceStatus -PairingCode $PairingCode -DeckName $deckName -NotesOffset $State.NotesOffset -Width $Width -Height $Height
    } elseif ($State.View -eq 'Help') {
        Write-Host 'Presenter help' -ForegroundColor White
        Write-Host "Code $PairingCode" -ForegroundColor Cyan
        Write-Host ''
        Write-Host 'Forward: Right, Down, Space, Enter, n, Page Down'
        Write-Host 'Backward: Left, Up, Backspace, p, Page Up'
        Write-Host 'Notes: j/k line, J/K page, g/G top/bottom'
        Write-Host 'Exit: Escape, q, Ctrl+C'
        Write-Host ''
        Write-Host 'Press any key to return to the presenter. The audience and auto-advance remain paused here.'
    } elseif ($State.View -eq 'End') {
        Write-Host ''
        Write-Host 'End of Deck' -ForegroundColor White
        Write-Host "Code $PairingCode" -ForegroundColor Cyan
        Write-Host 'The audience remains on the final slide.'
        Write-Host 'Press a backward key to return or Escape/q to exit.'
    } else {
        $Metrics = Show-PresenterScreen -Slide $slide -Settings $settings -VisibleBullets $State.VisibleBullets[$State.SlideIndex] -CurrentSlide ($State.SlideIndex + 1) -TotalSlides $Presentation.Slides.Count -AudienceStatus $AudienceStatus -PairingCode $PairingCode -DeckName $deckName -NotesOffset $State.NotesOffset -Width $Width -Height $Height
    }
    if ($useSyncOutput) { Write-Host "`e[?2026l" -NoNewline }
    return $Metrics
}
