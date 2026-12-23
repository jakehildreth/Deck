BeforeAll {
    . "$PSScriptRoot/../Private/ConvertTo-DeckSemanticSlide.ps1"
    . "$PSScriptRoot/../Private/ConvertTo-CodeBlockSegments.ps1"
    . "$PSScriptRoot/../Private/Show-ImageSlide.ps1"
    . "$PSScriptRoot/../Private/Show-DeckSlide.ps1"
    function Show-SectionSlide { }
    function Show-MultiColumnSlide { }
    function Show-ContentSlide { }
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

    It 'Routes <Name> as content instead of columns' -ForEach @(
        @{ Name = 'an inline delimiter'; Content = 'Use `|||` literally' }
        @{ Name = 'a fenced delimiter'; Content = (@('```text', '|||', '```') -join "`n") }
    ) {
        $slide = [pscustomobject]@{ Content = $Content; Overrides = @{} }
        Mock Show-MultiColumnSlide { }
        Mock Show-ContentSlide { }

        Show-DeckSlide -Slide $slide -Settings @{}

        Should -Invoke Show-ContentSlide -Times 1 -Exactly
        Should -Invoke Show-MultiColumnSlide -Times 0 -Exactly
    }

    It 'Routes real column delimiters to the multi-column renderer' {
        $slide = [pscustomobject]@{ Content = 'Left|||Right'; Overrides = @{} }
        Mock Show-MultiColumnSlide { }

        Show-DeckSlide -Slide $slide -Settings @{}

        Should -Invoke Show-MultiColumnSlide -Times 1 -Exactly
    }

    It 'Ignores image syntax inside inline code when selecting a renderer' {
        $slide = [pscustomobject]@{ Content = 'Use `![alt](image.png)` literally'; Overrides = @{} }
        Mock Show-ImageSlide { }
        Mock Show-ContentSlide { }

        Show-DeckSlide -Slide $slide -Settings @{}

        Should -Invoke Show-ContentSlide -Times 1 -Exactly
        Should -Invoke Show-ImageSlide -Times 0 -Exactly
    }

    It 'Selects a real image that follows a fenced image example' {
        $slide = [pscustomobject]@{
            Content = (@('```markdown', '![example](example.png)', '```', '', '![real](real.png)') -join "`n")
            Overrides = @{}
        }
        Mock Show-ImageSlide { }
        Mock Show-ContentSlide { }

        Show-DeckSlide -Slide $slide -Settings @{}

        Should -Invoke Show-ImageSlide -Times 1 -Exactly
        Should -Invoke Show-ContentSlide -Times 0 -Exactly
    }

    It 'Passes first-slide state to the <Name> renderer' -ForEach @(
        @{ Name = 'section'; Content = '## Section'; Renderer = 'Show-SectionSlide' }
        @{ Name = 'content'; Content = 'Body'; Renderer = 'Show-ContentSlide' }
        @{ Name = 'multi-column'; Content = 'Left|||Right'; Renderer = 'Show-MultiColumnSlide' }
        @{ Name = 'image'; Content = "Body`n`n![alt](image.png)"; Renderer = 'Show-ImageSlide' }
    ) {
        $slide = [pscustomobject]@{ Content = $Content; Overrides = @{} }
        $script:rendererIsFirstSlide = $null
        Mock $Renderer {
            param([switch]$IsFirstSlide)
            $script:rendererIsFirstSlide = $IsFirstSlide
        }

        Show-DeckSlide -Slide $slide -Settings @{} -IsFirstSlide

        $script:rendererIsFirstSlide | Should -BeTrue
    }
}
