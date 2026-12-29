BeforeAll {
    . "$PSScriptRoot/../Private/Get-TerminalDimension.ps1"
    . "$PSScriptRoot/../Private/Get-TerminalSyncSupport.ps1"
    . "$PSScriptRoot/../Private/Show-TitleSlide.ps1"
    . "$PSScriptRoot/../Private/Show-ContentSlide.ps1"
    . "$PSScriptRoot/../Private/ConvertTo-DeckSemanticSlide.ps1"
    . "$PSScriptRoot/../Private/ConvertTo-CodeBlockSegment.ps1"
    . "$PSScriptRoot/../Private/Show-DeckSlide.ps1"
    . "$PSScriptRoot/../Private/Show-DeckAudienceSnapshot.ps1"
}

Describe 'Audience snapshot rendering' -Tag 'Integration' {
    It 'Renders the absolute slide and bullet state with retained source metadata' {
        $slide = [pscustomobject]@{ Content = '### Audience'; SourceFile = '/tmp/source.md'; TotalProgressiveBullets = 2; Overrides = [pscustomobject]@{ autoAdvance = 100 } }
        $presentation = [pscustomobject]@{
            Settings = [pscustomobject]@{ foreground = 'White'; autoAdvance = 0 }
            Slides = @($slide)
            SourcePath = '/tmp/source.md'
        }
        $snapshot = [pscustomobject]@{ slideIndex = 0; visibleBulletCounts = @(2) }

        Mock Get-TerminalDimension { @{ Width = 80; Height = 23 } }
        Mock Get-TerminalSyncSupport { $false }
        Mock Show-DeckSlide { $script:effectiveSettings = $Settings }
        Mock Write-Host { }

        Show-DeckAudienceSnapshot -Presentation $presentation -Snapshot $snapshot

        Should -Invoke Show-DeckSlide -Times 1 -Exactly -ParameterFilter {
            $Slide -eq $slide -and
            $Slide.SourceFile -eq '/tmp/source.md' -and
            $VisibleBullets -eq 2 -and
            $CurrentSlide -eq 1 -and
            $TotalSlides -eq 1 -and
            $IsFirstSlide
        }
        $script:effectiveSettings.autoAdvance | Should -Be 100
        $script:effectiveSettings.foreground | Should -Be 'White'
    }

    It 'Routes title slides through the ordinary Deck renderer' {
        $slide = [pscustomobject]@{ Content = '# Title only' }
        Mock Show-TitleSlide { }
        Mock Show-ContentSlide { }

        Show-DeckSlide -Slide $slide -Settings @{} -VisibleBullets 0 -CurrentSlide 1 -TotalSlides 1 -IsFirstSlide

        Should -Invoke Show-TitleSlide -Times 1 -Exactly
        Should -Invoke Show-ContentSlide -Times 0 -Exactly
    }

    It 'Routes body slides through the ordinary content renderer' {
        $slide = [pscustomobject]@{ Content = "### Heading`nBody" }
        Mock Show-ContentSlide { }

        Show-DeckSlide -Slide $slide -Settings @{} -VisibleBullets 0 -CurrentSlide 1 -TotalSlides 1

        Should -Invoke Show-ContentSlide -Times 1 -Exactly -ParameterFilter { $Slide -eq $slide }
    }
}
