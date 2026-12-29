BeforeAll {
    # Import the private function directly for testing
    $modulePath = Split-Path -Parent $PSScriptRoot
    . (Join-Path $modulePath 'Private/Get-TerminalDimension.ps1')
    . (Join-Path $modulePath 'Private/Get-BorderStyleFromSetting.ps1')
    . (Join-Path $modulePath 'Private/Get-SpectreColorFromSetting.ps1')
    . (Join-Path $modulePath 'Private/Format-PaginationText.ps1')
    . (Join-Path $modulePath 'Private/New-FigletText.ps1')
    . (Join-Path $modulePath 'Private/Resolve-DeckHeadingFont.ps1')
    . (Join-Path $modulePath 'Private/ConvertTo-SpectreMarkup.ps1')
    . (Join-Path $modulePath 'Private/Resolve-FadeStyle.ps1')
    . (Join-Path $modulePath 'Private/Format-ProgressiveBulletLine.ps1')
    . (Join-Path $modulePath 'Private/New-CodeBlockPanel.ps1')
    . (Join-Path $modulePath 'Private/New-TableRenderable.ps1')
    . (Join-Path $modulePath 'Private/ConvertTo-TableCell.ps1')
    . (Join-Path $modulePath 'Private/ConvertTo-CodeBlockSegment.ps1')
    . (Join-Path $modulePath 'Private/ConvertTo-DeckSemanticSlide.ps1')
    . (Join-Path $modulePath 'Private/Show-ContentSlide.ps1')

    # Import dependency for type availability
    Import-Module PwshSpectreConsole -ErrorAction SilentlyContinue
    
    # Mock commands
    Mock Out-SpectreHost { }
    Mock Get-SpectreRenderableSize { [PSCustomObject]@{ Width = 80; Height = 10 } }
}

Describe 'Show-ContentSlide' -Tag 'Unit' {
    It 'Renders a semantic content slide without reparsing its source' {
        $slide = [PSCustomObject]@{
            Number = 1
            Content = "### Heading`n`nText with **bold** and ``**literal**``.`n* first`n* second"
        }
        $model = ConvertTo-DeckSemanticSlide -Slide $slide -Settings @{} -VisibleBullets 1

        { Show-ContentSlide -SemanticSlide $model -Settings @{ foreground = 'white' } } | Should -Not -Throw
        Should -Invoke Out-SpectreHost -Times 1 -Exactly
    }

    It 'Represents highlighted code as semantic tokens and adapts them to Spectre' {
        $slide = [PSCustomObject]@{
            Number = 1
            Content = @'
```powershell
Get-Process
```
'@
        }

        $model = ConvertTo-DeckSemanticSlide -Slide $slide
        $block = $model.Blocks[0]

        $block.IsHighlighted | Should -BeTrue
        ($block.Lines.Tokens.Text -join '') | Should -Be 'Get-Process'
        { New-CodeBlockPanel -SemanticBlock $block } | Should -Not -Throw
    }

    It 'Retains plain-text semantics for unsupported code languages' {
        $slide = [PSCustomObject]@{
            Number = 1
            Content = @'
```brainfuck
**literal**
```
'@
        }

        $model = ConvertTo-DeckSemanticSlide -Slide $slide
        $block = $model.Blocks[0]

        $block.IsHighlighted | Should -BeFalse
        $block.Content | Should -Be '**literal**'
        { New-CodeBlockPanel -SemanticBlock $block } | Should -Not -Throw
    }

    It 'Represents table cells, alignment, and links in shared semantics' {
        $slide = [PSCustomObject]@{
            Number = 1
            Content = @'
| **Name** | Value |
| :------- | ----: |
| `**literal**` | [site](https://example.com) |
'@
        }

        $model = ConvertTo-DeckSemanticSlide -Slide $slide
        $block = $model.Blocks[0]

        $block.Columns[0].Alignment | Should -Be 'Left'
        $block.Columns[1].Alignment | Should -Be 'Right'
        ($block.Columns[0].Inlines | Where-Object Type -eq 'Bold').Text | Should -Be 'Name'
        $block.Rows[0][0].Inlines[0].Type | Should -Be 'Code'
        $block.Rows[0][0].Inlines[0].Text | Should -Be '**literal**'
        $block.Rows[0][1].Inlines[0].Url | Should -Be 'https://example.com'
        { New-TableRenderable -SemanticTable $block } | Should -Not -Throw
    }

    It 'Preserves heading color semantics without stripping color-like text from inline code' {
        $slide = [PSCustomObject]@{
            Number = 1
            Content = '### **<red>Heading</red>** and `<red>literal</red>`'
        }
        $script:figletText = $null
        $script:figletColor = $null
        Mock New-FigletText {
            $script:figletText = $Text
            $script:figletColor = $Color
            [Spectre.Console.FigletText]::new($Text)
        }

        Show-ContentSlide -Slide $slide -Settings @{ foreground = 'white' }

        $script:figletText | Should -Be '**Heading** and `<red>literal</red>`'
        $script:figletColor.ToString() | Should -Be 'red'
    }

    Context 'When rendering a content slide with header' {
        BeforeAll {
            $slide = [PSCustomObject]@{
                Number  = 3
                Content = @'
### Key Points

This is some content text.
More content here.
'@
                IsBlank = $false
            }
            
            $settings = @{
                background = 'black'
                foreground = 'white'
                border     = 'green'
            }
        }

        It 'Should render without errors' {
            { Show-ContentSlide -Slide $slide -Settings $settings } | Should -Not -Throw
        }

        It 'Should render using Out-SpectreHost' {
            Show-ContentSlide -Slide $slide -Settings $settings
            
            Should -Invoke Out-SpectreHost -Times 1
        }
    }

    Context 'When rendering content without header' {
        BeforeAll {
            $slide = [PSCustomObject]@{
                Number  = 3
                Content = @'
Just some content text without a heading.
More content here.
'@
                IsBlank = $false
            }
            
            $settings = @{
                foreground = 'white'
            }
        }

        It 'Should render without errors' {
            { Show-ContentSlide -Slide $slide -Settings $settings } | Should -Not -Throw
        }

        It 'Should render using Out-SpectreHost' {
            Show-ContentSlide -Slide $slide -Settings $settings
            
            Should -Invoke Out-SpectreHost -Times 1
        }
    }

    Context 'When handling whitespace in header' {
        BeforeAll {
            $settings = @{
                foreground = 'yellow'
            }
        }

        It 'Should trim leading whitespace from header text' {
            $slide = [PSCustomObject]@{
                Number  = 3
                Content = '###     Extra Spaces'
                IsBlank = $false
            }
            
            { Show-ContentSlide -Slide $slide -Settings $settings } | Should -Not -Throw
        }

        It 'Should trim trailing whitespace from header text' {
            $slide = [PSCustomObject]@{
                Number  = 3
                Content = '### Trailing Spaces     '
                IsBlank = $false
            }
            
            { Show-ContentSlide -Slide $slide -Settings $settings } | Should -Not -Throw
        }
    }
    Context 'When rendering H1 heading with body content' {
        BeforeAll {
            $slide = [PSCustomObject]@{
                Number  = 1
                Content = @'
# Deck Title

Some body text under the H1 heading.
* progressive bullet one
* progressive bullet two
'@
                IsBlank = $false
            }

            $settings = @{
                foreground = 'white'
                h1         = 'small'
                h1Color    = 'Yellow'
            }
        }

        It 'Should render without errors' {
            { Show-ContentSlide -Slide $slide -Settings $settings } | Should -Not -Throw
        }

        It 'Should render using Out-SpectreHost' {
            Show-ContentSlide -Slide $slide -Settings $settings

            Should -Invoke Out-SpectreHost -Times 1
        }

        It 'Should count progressive bullets in the body' {
            Show-ContentSlide -Slide $slide -Settings $settings

            $slide.TotalProgressiveBullets | Should -Be 2
        }
    }

    Context 'When rendering H2 heading with body content' {
        BeforeAll {
            $slide = [PSCustomObject]@{
                Number  = 2
                Content = @'
## Section With Body

Body text under an H2 heading.
'@
                IsBlank = $false
            }

            $settings = @{
                foreground = 'white'
                h2         = 'mini'
                h2Color    = 'Cyan'
            }
        }

        It 'Should render without errors' {
            { Show-ContentSlide -Slide $slide -Settings $settings } | Should -Not -Throw
        }

        It 'Should render using Out-SpectreHost' {
            Show-ContentSlide -Slide $slide -Settings $settings

            Should -Invoke Out-SpectreHost -Times 1
        }
    }

    Context 'When rendering H1 heading mixed with a table' {
        BeforeAll {
            $slide = [PSCustomObject]@{
                Number  = 1
                Content = @'
# Mixed Content

| Name  | Value |
| ----- | ----- |
| foo   | 1     |
'@
                IsBlank = $false
            }

            $settings = @{
                foreground = 'white'
            }
        }

        It 'Should render without errors' {
            { Show-ContentSlide -Slide $slide -Settings $settings } | Should -Not -Throw
        }
    }

    Context 'When code fences contain renderable Markdown examples' {
        It 'Keeps a fenced image as code and does not duplicate trailing text' {
            $slide = [PSCustomObject]@{
                Number     = 1
                SourceFile = Join-Path $TestDrive 'deck.md'
                Content    = @'
```markdown
![example](example.png)
```

After
'@
                IsBlank    = $false
            }
            $settings = @{ foreground = 'white' }
            Mock New-CodeBlockPanel { [Spectre.Console.Text]::new($SemanticBlock.Content) }
            Mock Get-SpectreImage { [Spectre.Console.Text]::new('image') }

            Show-ContentSlide -Slide $slide -Settings $settings

            Should -Invoke New-CodeBlockPanel -Times 1 -Exactly -ParameterFilter { $SemanticBlock.Content -eq '![example](example.png)' }
            Should -Invoke Get-SpectreImage -Times 0 -Exactly
        }
    }

    Context 'When fadeBullets is enabled' {
        # Fade markup correctness is covered in Format-ProgressiveBulletLine.Tests.ps1.
        # These are smoke tests: rendering with fade on (plain and colored bullets) must not throw.

        It 'Should render faded colored and plain bullets without errors' {
            $slide = [PSCustomObject]@{
                Number  = 1
                Content = @'
* <span style="color:red">red point</span>
* <span style="color:blue">blue point</span>
* plain point
'@
                IsBlank = $false
            }
            $settings = @{ foreground = 'white'; fadeBullets = $true; fadeColor = 'grey19' }

            { Show-ContentSlide -Slide $slide -Settings $settings -VisibleBullets 2 } | Should -Not -Throw
            $slide.TotalProgressiveBullets | Should -Be 3
        }

        It 'Should render with dim fade (no fadeColor) without errors' {
            $slide = [PSCustomObject]@{
                Number  = 1
                Content = "* first`n* second"
                IsBlank = $false
            }
            $settings = @{ foreground = 'white'; fadeBullets = $true }

            { Show-ContentSlide -Slide $slide -Settings $settings -VisibleBullets 2 } | Should -Not -Throw
        }
        It 'Should fade bullets against a slide-global reveal index across segments' {
            # Regression: a per-segment render counter restarted at zero, so with bullets
            # split by a code block and VisibleBullets 2, BOTH bullets were faded and no
            # current bullet stayed full strength.
            $slide = [PSCustomObject]@{
                Number  = 1
                Content = @'
* first

```powershell
Get-Process
```

* second
'@
                IsBlank = $false
            }
            $settings = @{ foreground = 'white'; fadeBullets = $true; fadeColor = 'grey19' }

            Mock Format-ProgressiveBulletLine { $SemanticLine.Source }
            Show-ContentSlide -Slide $slide -Settings $settings -VisibleBullets 2

            Should -Invoke Format-ProgressiveBulletLine -Times 1 -Exactly -ParameterFilter { $SemanticLine.Source -like '* first' -and $Fade }
            Should -Invoke Format-ProgressiveBulletLine -Times 1 -Exactly -ParameterFilter { $SemanticLine.Source -like '* second' -and -not $Fade }
        }
    }

    Context 'Shared heading font resolution' {
        It 'Passes the resolved content font to the figlet renderer' {
            $slide = [pscustomobject]@{ Number = 1; Content = '### Header'; IsBlank = $false }
            $settings = @{ foreground = 'white'; h3 = 'shared' }
            Mock Resolve-DeckHeadingFont { 'TestDrive:\shared.flf' }
            Mock New-FigletText { [Spectre.Console.FigletText]::new($Text) }

            Show-ContentSlide -Slide $slide -Settings $settings

            Should -Invoke Resolve-DeckHeadingFont -Exactly 1 -ParameterFilter { $HeadingLevel -eq 3 }
            Should -Invoke New-FigletText -Exactly 1 -ParameterFilter { $FontPath -eq 'TestDrive:\shared.flf' }
        }
    }

    Context 'First-slide help' {
        BeforeEach {
            $script:renderedPanel = $null
            Mock Out-SpectreHost { param($Data) $script:renderedPanel = $Data }
            $slide = [PSCustomObject]@{ Number = 1; Content = "### Header`n`nBody" }
            $settings = @{ foreground = 'white'; h3 = 'default'; pagination = $true; paginationStyle = 'minimal' }
        }

        It 'Shows the help hint on the first slide' {
            Show-ContentSlide -Slide $slide -Settings $settings -IsFirstSlide

            $script:renderedPanel.Header.Text | Should -Be '[grey39]press ? for help[/]'
        }

        It 'Keeps pagination instead of help on later slides' {
            Show-ContentSlide -Slide $slide -Settings $settings -CurrentSlide 2 -TotalSlides 2

            $script:renderedPanel.Header.Text | Should -Not -BeNullOrEmpty
            $script:renderedPanel.Header.Text | Should -Not -Match 'press \? for help'
        }
    }
}

