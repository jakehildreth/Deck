function Show-DeckAudienceSnapshot {
    <#
    .SYNOPSIS
        Renders one absolute audience navigation snapshot.
    .DESCRIPTION
        Clears the audience terminal and renders the selected sanitized slide for the audience's own dimensions.
    .PARAMETER Presentation
        Sanitized presentation received from the presenter.
    .PARAMETER Snapshot
        Absolute slide index and per-slide visible-bullet counts.
    .EXAMPLE
        Show-DeckAudienceSnapshot -Presentation $deck -Snapshot $snapshot
        Renders the received absolute state.
    .EXAMPLE
        $snapshot = @{ slideIndex = 2; visibleBulletCounts = @(0, 1, 0) }
        Show-DeckAudienceSnapshot -Presentation $deck -Snapshot $snapshot
        Renders the third slide with its absolute bullet state.
    .EXAMPLE
        Show-DeckAudienceSnapshot -Presentation $deck -Snapshot @{ slideIndex = 0; visibleBulletCounts = @(0) }
        Renders the first slide with no revealed bullets.
    .OUTPUTS
        None.
    .NOTES
        SourceFile metadata on each sanitized slide preserves local and web image behavior.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param(
        [Parameter(Mandatory)][psobject]$Presentation,
        [Parameter(Mandatory)][psobject]$Snapshot
    )

    $dimensions = Get-TerminalDimension
    $width = $dimensions.Width
    $height = $dimensions.Height
    $useSyncOutput = Get-TerminalSyncSupport
    if ($useSyncOutput) { Write-Host "`e[?2026h" -NoNewline }
    Write-Host "`e[H" -NoNewline
    for ($i = 0; $i -lt $height; $i++) {
        Write-Host (' ' * $width)
    }
    Write-Host "`e[H" -NoNewline

    $slideIndex = [int]$Snapshot.slideIndex
    $slide = $Presentation.Slides[$slideIndex]
    if ($Presentation.Settings -is [System.Collections.IDictionary]) {
        $slideSettings = $Presentation.Settings.Clone()
    } else {
        $slideSettings = @{}
        foreach ($property in $Presentation.Settings.PSObject.Properties) {
            $slideSettings[$property.Name] = $property.Value
        }
    }
    if ($slide.PSObject.Properties['Overrides'] -and $slide.Overrides) {
        if ($slide.Overrides -is [System.Collections.IDictionary]) {
            foreach ($key in $slide.Overrides.Keys) {
                $slideSettings[$key] = $slide.Overrides[$key]
            }
        } else {
            foreach ($property in $slide.Overrides.PSObject.Properties) {
                $slideSettings[$property.Name] = $property.Value
            }
        }
    }
    $slideParameters = @{
        Slide = $slide
        Settings = $slideSettings
        VisibleBullets = [int]$Snapshot.visibleBulletCounts[$slideIndex]
        CurrentSlide = $slideIndex + 1
        TotalSlides = $Presentation.Slides.Count
        IsFirstSlide = $slideIndex -eq 0
    }
    Show-DeckSlide @slideParameters
    if ($useSyncOutput) { Write-Host "`e[?2026l" -NoNewline }
}
