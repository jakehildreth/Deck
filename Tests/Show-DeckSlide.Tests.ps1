BeforeAll {
    . "$PSScriptRoot/../Private/Show-ImageSlide.ps1"
    . "$PSScriptRoot/../Private/Show-DeckSlide.ps1"
}

Describe 'Show-DeckSlide' {
    It 'Passes source metadata to relative image rendering' {
        $slide = [pscustomobject]@{
            Content = "![diagram](images/diagram.png)`nCaption"
            Overrides = @{}
        }
        $script:renderedSlide = $null
        Mock Show-ImageSlide { $script:renderedSlide = $Slide }

        Show-DeckSlide -Slide $slide -Settings @{} -SourceFile '/repo/decks/demo.md'

        $script:renderedSlide.SourceFile | Should -Be '/repo/decks/demo.md'
    }
}
