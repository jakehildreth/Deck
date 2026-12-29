BeforeAll {
    . "$PSScriptRoot/../Private/ConvertTo-DeckSemanticSlide.ps1"
    . "$PSScriptRoot/../Private/ConvertTo-CodeBlockSegment.ps1"
    . "$PSScriptRoot/../Private/ConvertTo-TableCell.ps1"
    . "$PSScriptRoot/../Private/Show-ImageSlide.ps1"
    . "$PSScriptRoot/../Private/Show-DeckSlide.ps1"
    function Show-SectionSlide { }
    function Show-MultiColumnSlide { }
    function Show-ContentSlide { }
}

Describe 'Show-DeckSlide' -Tag 'Unit' {
    It 'Passes content semantics and source metadata to the content renderer' {
        $slide = [pscustomobject]@{
            Content = @'
### **Heading**

Text with **bold**, *italic*, ~~strike~~, <red>color</red>, `**literal**`, and [site](https://example.com).
* first
* second
'@
            Overrides = @{}
        }
        $script:contentSemanticSlide = $null
        $script:contentSourceSlide = $null
        Mock Show-ContentSlide {
            $script:contentSemanticSlide = $SemanticSlide
            $script:contentSourceSlide = $Slide
        }

        Show-DeckSlide -Slide $slide -Settings @{ fadeBullets = $true } -VisibleBullets 1

        $script:contentSourceSlide | Should -Be $slide
        $script:contentSemanticSlide.Type | Should -Be 'Content'
        $script:contentSemanticSlide.Blocks[0].Type | Should -Be 'Heading'
        $script:contentSemanticSlide.Blocks[0].Level | Should -Be 3
        $textLines = @($script:contentSemanticSlide.Blocks[1].Lines)
        ($textLines[0].Inlines | Where-Object Type -eq 'Bold').Text | Should -Be 'bold'
        ($textLines[0].Inlines | Where-Object Type -eq 'Italic').Text | Should -Be 'italic'
        ($textLines[0].Inlines | Where-Object Type -eq 'Strikethrough').Text | Should -Be 'strike'
        ($textLines[0].Inlines | Where-Object Type -eq 'Color').Color | Should -Be 'red'
        ($textLines[0].Inlines | Where-Object Type -eq 'Code').Text | Should -Be '**literal**'
        ($textLines[0].Inlines | Where-Object Type -eq 'Link').Url | Should -Be 'https://example.com'
        $textLines[1].IsVisible | Should -BeTrue
        $textLines[1].IsNewest | Should -BeTrue
        $textLines[1].IsFaded | Should -BeFalse
        $textLines[2].IsVisible | Should -BeFalse
        $script:contentSemanticSlide.RevealState.VisibleProgressiveBullets | Should -Be 1
        $script:contentSemanticSlide.RevealState.TotalProgressiveBullets | Should -Be 2
        $script:contentSemanticSlide.RevealState.IsFinal | Should -BeFalse
    }

    It 'Passes image asset, source, surrounding content, and reveal semantics to the image renderer' {
        $slide = [pscustomobject]@{
            Content = @'
### Architecture

* first
* second

![System overview](images/system.png)
'@
            SourceFile = '/repo/decks/demo.md'
            Overrides = @{}
        }
        $script:imageSemanticSlide = $null
        $script:imageSourceSlide = $null
        Mock Show-ImageSlide {
            $script:imageSemanticSlide = $SemanticSlide
            $script:imageSourceSlide = $Slide
        }

        Show-DeckSlide -Slide $slide -Settings @{ fadeBullets = $true } -VisibleBullets 1

        $script:imageSourceSlide | Should -Be $slide
        $script:imageSemanticSlide.Type | Should -Be 'Image'
        $script:imageSemanticSlide.BodySource | Should -Not -Match '!\['
        $script:imageSemanticSlide.Blocks[0].Type | Should -Be 'Heading'
        $textLines = @($script:imageSemanticSlide.Blocks[1].Lines)
        $textLines[0].IsVisible | Should -BeTrue
        $textLines[0].IsNewest | Should -BeTrue
        $textLines[1].IsVisible | Should -BeFalse
        $image = @($script:imageSemanticSlide.Blocks | Where-Object Type -eq 'Image')[0]
        $image.AltText | Should -Be 'System overview'
        $image.IsDecorative | Should -BeFalse
        $image.Path | Should -Be 'images/system.png'
        $image.Source | Should -Be '![System overview](images/system.png)'
        $image.SourceFile | Should -Be '/repo/decks/demo.md'
        $script:imageSemanticSlide.RevealState.VisibleProgressiveBullets | Should -Be 1
        $script:imageSemanticSlide.RevealState.TotalProgressiveBullets | Should -Be 2
        $script:imageSemanticSlide.RevealState.IsFinal | Should -BeFalse
    }

    It 'Passes ordered columns, mixed blocks, and shared reveal semantics to the multi-column renderer' {
        $slide = [pscustomobject]@{
            Content = @'
### Comparison

Left **bold** and [site](https://example.com)
* first

```text
Get-Process
```

|||

* second

| Name | Value |
| ---- | ---- |
| A    | 1    |

* third

![Diagram](images/diagram.png)
'@
            SourceFile = '/repo/decks/demo.md'
            Overrides = @{}
        }
        $script:multiColumnSemanticSlide = $null
        $script:multiColumnSourceSlide = $null
        Mock Show-MultiColumnSlide {
            $script:multiColumnSemanticSlide = $SemanticSlide
            $script:multiColumnSourceSlide = $Slide
        }

        Show-DeckSlide -Slide $slide -Settings @{ fadeBullets = $true } -VisibleBullets 2

        $script:multiColumnSourceSlide | Should -Be $slide
        $script:multiColumnSemanticSlide.Type | Should -Be 'MultiColumn'
        $script:multiColumnSemanticSlide.Blocks[0].Type | Should -Be 'Heading'
        $script:multiColumnSemanticSlide.Columns.Count | Should -Be 2
        @($script:multiColumnSemanticSlide.Columns[0].Blocks.Type) | Should -Be @('Text', 'Code')
        @($script:multiColumnSemanticSlide.Columns[1].Blocks.Type) | Should -Be @('Text', 'Table', 'Text', 'Image')
        ($script:multiColumnSemanticSlide.Columns[0].Blocks[0].Lines[0].Inlines | Where-Object Type -eq 'Bold').Text | Should -Be 'bold'
        ($script:multiColumnSemanticSlide.Columns[0].Blocks[0].Lines[0].Inlines | Where-Object Type -eq 'Link').Url | Should -Be 'https://example.com'
        $script:multiColumnSemanticSlide.Columns[0].Blocks[1].Content | Should -Be 'Get-Process'
        $script:multiColumnSemanticSlide.Columns[1].Blocks[1].Rows[0][1].Inlines[0].Text | Should -Be '1'
        $script:multiColumnSemanticSlide.Columns[1].Blocks[3].Path | Should -Be 'images/diagram.png'
        $script:multiColumnSemanticSlide.Columns[1].Blocks[3].SourceFile | Should -Be '/repo/decks/demo.md'
        $script:multiColumnSemanticSlide.Columns[0].Blocks[0].Lines[1].IsFaded | Should -BeTrue
        $script:multiColumnSemanticSlide.Columns[1].Blocks[0].Lines[0].IsNewest | Should -BeTrue
        $script:multiColumnSemanticSlide.Columns[1].Blocks[2].Lines[0].IsVisible | Should -BeFalse
        $script:multiColumnSemanticSlide.RevealState.VisibleProgressiveBullets | Should -Be 2
        $script:multiColumnSemanticSlide.RevealState.TotalProgressiveBullets | Should -Be 3
        $script:multiColumnSemanticSlide.RevealState.IsFinal | Should -BeFalse
    }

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
