function Show-DeckSlide {
    <#
    .SYNOPSIS
        Renders one parsed slide through the ordinary Deck slide renderers.
    .DESCRIPTION
        Selects title, section, multi-column, image, or content rendering from sanitized slide content.
    .PARAMETER Slide
        Parsed slide with content and optional absolute SourceFile metadata.
    .PARAMETER Settings
        Effective presentation and per-slide settings.
    .PARAMETER VisibleBullets
        Number of progressive bullets to reveal.
    .PARAMETER CurrentSlide
        One-based current slide number.
    .PARAMETER TotalSlides
        Total slide count.
    .PARAMETER IsFirstSlide
        Shows the first-slide help hint where supported.
    .PARAMETER SourceFile
        Absolute Markdown source path used to resolve relative local images.
    .EXAMPLE
        Show-DeckSlide -Slide $slide -Settings $settings
        Renders a slide with no revealed progressive bullets.
    .EXAMPLE
        Show-DeckSlide -Slide $slide -Settings $settings -VisibleBullets 2 -CurrentSlide 3 -TotalSlides 8
        Renders absolute progressive-bullet state.
    .EXAMPLE
        Show-DeckSlide -Slide $slide -Settings $settings -IsFirstSlide
        Renders the first slide with its ordinary help hint.
    .OUTPUTS
        None.
    .NOTES
        Both ordinary and audience rendering use this function; speaker notes are never read here.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][psobject]$Slide,
        [Parameter(Mandatory)][hashtable]$Settings,
        [ValidateRange(0, [int]::MaxValue)][int]$VisibleBullets = 0,
        [ValidateRange(1, [int]::MaxValue)][int]$CurrentSlide = 1,
        [ValidateRange(1, [int]::MaxValue)][int]$TotalSlides = 1,
        [switch]$IsFirstSlide,
        [string]$SourceFile
    )

    if ($SourceFile -and -not $Slide.PSObject.Properties['SourceFile']) {
        Add-Member -InputObject $Slide -NotePropertyName 'SourceFile' -NotePropertyValue $SourceFile -Force
    }

    $semanticSlide = ConvertTo-DeckSemanticSlide -Slide $Slide -VisibleBullets $VisibleBullets -Settings $Settings
    if ($semanticSlide.Type -eq 'Title') {
        Write-Verbose "Rendering title slide $CurrentSlide/$TotalSlides"
        Show-TitleSlide -SemanticSlide $semanticSlide -Settings $Settings -IsFirstSlide:$IsFirstSlide -VisibleBullets $VisibleBullets -CurrentSlide $CurrentSlide -TotalSlides $TotalSlides
    } elseif ($semanticSlide.Type -eq 'Section') {
        Write-Verbose "Rendering section slide $CurrentSlide/$TotalSlides"
        Show-SectionSlide -SemanticSlide $semanticSlide -Settings $Settings -IsFirstSlide:$IsFirstSlide -VisibleBullets $VisibleBullets -CurrentSlide $CurrentSlide -TotalSlides $TotalSlides
    } elseif ($semanticSlide.Type -eq 'Content') {
        Write-Verbose "Rendering content slide $CurrentSlide/$TotalSlides with $VisibleBullets bullets"
        Show-ContentSlide -SemanticSlide $semanticSlide -Slide $Slide -Settings $Settings -IsFirstSlide:$IsFirstSlide -VisibleBullets $VisibleBullets -CurrentSlide $CurrentSlide -TotalSlides $TotalSlides
    } elseif (@(Split-DeckColumnContent -Content $Slide.Content).Count -gt 1) {
        Write-Verbose "Rendering multi-column slide $CurrentSlide/$TotalSlides"
        Show-MultiColumnSlide -Slide $Slide -Settings $Settings -IsFirstSlide:$IsFirstSlide -VisibleBullets $VisibleBullets -CurrentSlide $CurrentSlide -TotalSlides $TotalSlides
    } elseif ($Slide.Content -match '!\[[^\]]*\]\([^)]+\)' -and ($Slide.Content -replace '!\[[^\]]*\]\([^)]+\)', '').Trim().Length -gt 0) {
        $imageSegment = ConvertTo-CodeBlockSegments -Content $Slide.Content -IncludeImages |
            Where-Object Type -eq 'Image' |
            Select-Object -First 1
        if ($imageSegment) {
            Write-Verbose "Rendering image slide $CurrentSlide/$TotalSlides with $VisibleBullets bullets"
            Show-ImageSlide -Slide $Slide -Settings $Settings -IsFirstSlide:$IsFirstSlide -VisibleBullets $VisibleBullets -CurrentSlide $CurrentSlide -TotalSlides $TotalSlides
        } else {
            Write-Verbose "Rendering content slide $CurrentSlide/$TotalSlides with $VisibleBullets bullets"
            Show-ContentSlide -Slide $Slide -Settings $Settings -IsFirstSlide:$IsFirstSlide -VisibleBullets $VisibleBullets -CurrentSlide $CurrentSlide -TotalSlides $TotalSlides
        }
    } else {
        Write-Verbose "Rendering content slide $CurrentSlide/$TotalSlides with $VisibleBullets bullets"
        Show-ContentSlide -Slide $Slide -Settings $Settings -IsFirstSlide:$IsFirstSlide -VisibleBullets $VisibleBullets -CurrentSlide $CurrentSlide -TotalSlides $TotalSlides
    }
}
