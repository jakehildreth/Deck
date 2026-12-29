BeforeAll {
    # Import the private function directly for testing
    $modulePath = Split-Path -Parent $PSScriptRoot
    . (Join-Path $modulePath 'Private/Get-TerminalDimension.ps1')
    . (Join-Path $modulePath 'Private/Get-BorderStyleFromSetting.ps1')
    . (Join-Path $modulePath 'Private/Get-SpectreColorFromSetting.ps1')
    . (Join-Path $modulePath 'Private/Format-PaginationText.ps1')
    . (Join-Path $modulePath 'Private/New-FigletText.ps1')
    . (Join-Path $modulePath 'Private/ConvertTo-CodeBlockSegment.ps1')
    . (Join-Path $modulePath 'Private/ConvertTo-DeckSemanticSlide.ps1')
    . (Join-Path $modulePath 'Private/Resolve-DeckHeadingFont.ps1')
    . (Join-Path $modulePath 'Private/Show-SectionSlide.ps1')

    # Import dependency for type availability
    Import-Module PwshSpectreConsole -ErrorAction SilentlyContinue
}

Describe 'ConvertTo-DeckSemanticSlide' {
    It 'Represents section content, inline semantics, links, and final reveal state' {
        $slide = [PSCustomObject]@{
            Content = '## **Deck** <magenta>rocks</magenta> [site](https://example.com)'
        }

        $model = ConvertTo-DeckSemanticSlide -Slide $slide -VisibleBullets 0

        $model.Type | Should -Be 'Section'
        $model.Blocks | Should -HaveCount 1
        $model.Blocks[0].Type | Should -Be 'Heading'
        $model.Blocks[0].Level | Should -Be 2
        ($model.Blocks[0].Inlines.Text -join '') | Should -Be 'Deck rocks site'
        ($model.Blocks[0].Inlines | Where-Object Type -eq 'Bold').Text | Should -Be 'Deck'
        ($model.Blocks[0].Inlines | Where-Object Type -eq 'Color').Color | Should -Be 'magenta'
        ($model.Blocks[0].Inlines | Where-Object Type -eq 'Link').Url | Should -Be 'https://example.com'
        $model.RevealState.VisibleProgressiveBullets | Should -Be 0
        $model.RevealState.TotalProgressiveBullets | Should -Be 0
        $model.RevealState.IsFinal | Should -BeTrue
    }
}

Describe 'Show-SectionSlide' -Tag 'Unit' {
    It 'Adapts semantic section inlines while preserving literal figlet fallbacks' {
        $slide = [PSCustomObject]@{
            Content = '## **Deck** <magenta>rocks</magenta> [site](https://example.com)'
        }
        $model = ConvertTo-DeckSemanticSlide -Slide $slide
        $script:figletText = $null
        Mock New-FigletText {
            $script:figletText = $Text
            [Spectre.Console.FigletText]::new($Text)
        }

        Show-SectionSlide -SemanticSlide $model -Settings @{ foreground = 'white' }

        $script:figletText | Should -Be '**Deck** rocks [site](https://example.com)'
    }

    Context 'When rendering a valid section slide' {
        BeforeAll {
            $slide = [PSCustomObject]@{
                Number  = 2
                Content = '## Getting Started'
                IsBlank = $false
            }
            
            $settings = @{
                background = 'black'
                foreground = 'yellow'
                border     = 'blue'
            }
        }

        It 'Should extract section text from ## heading and render without errors' {
            { Show-SectionSlide -Slide $slide -Settings $settings } | Should -Not -Throw
        }

        It 'Should use foreground color from settings without errors' {
            { Show-SectionSlide -Slide $slide -Settings $settings } | Should -Not -Throw
        }
    }

    Context 'Shared heading font resolution' {
        It 'Passes the resolved section font to the figlet renderer' {
            $slide = [pscustomobject]@{ Number = 1; Content = '## Section'; IsBlank = $false }
            $settings = @{ foreground = 'white'; h2 = 'shared' }
            Mock Resolve-DeckHeadingFont { 'TestDrive:\shared.flf' }
            Mock New-FigletText { [Spectre.Console.FigletText]::new($Text) }
            Mock Get-TerminalDimension { @{ Width = 80; Height = 24 } }
            Mock Out-SpectreHost { }

            Show-SectionSlide -Slide $slide -Settings $settings

            Should -Invoke Resolve-DeckHeadingFont -Exactly 1 -ParameterFilter { $HeadingLevel -eq 2 -and $Section }
            Should -Invoke New-FigletText -Exactly 1 -ParameterFilter { $FontPath -eq 'TestDrive:\shared.flf' }
        }
    }

    Context 'When slide content is invalid' {
        BeforeAll {
            $settings = @{
                foreground = 'green'
            }
        }

        It 'Should throw error when no ## heading found' {
            $slide = [PSCustomObject]@{
                Number  = 2
                Content = 'Just some text without heading'
                IsBlank = $false
            }
            
            { Show-SectionSlide -Slide $slide -Settings $settings } | 
                Should -Throw -ExpectedMessage '*does not contain a valid ## heading*' -ErrorId 'SectionSlideHeadingMissing,Show-SectionSlide'
        }

        It 'Should throw error when slide has # heading instead of ##' {
            $slide = [PSCustomObject]@{
                Number  = 2
                Content = '# Title Heading'
                IsBlank = $false
            }
            
            { Show-SectionSlide -Slide $slide -Settings $settings } | 
                Should -Throw -ExpectedMessage '*does not contain a valid ## heading*' -ErrorId 'SectionSlideHeadingMissing,Show-SectionSlide'
        }

        It 'Should throw error when slide has ### heading instead of ##' {
            $slide = [PSCustomObject]@{
                Number  = 2
                Content = '### Content Heading'
                IsBlank = $false
            }
            
            { Show-SectionSlide -Slide $slide -Settings $settings } | 
                Should -Throw -ExpectedMessage '*does not contain a valid ## heading*' -ErrorId 'SectionSlideHeadingMissing,Show-SectionSlide'
        }
    }

    Context 'When handling whitespace in section text' {
        BeforeAll {
            $settings = @{
                foreground = 'red'
            }
        }

        It 'Should trim leading whitespace from section text' {
            $slide = [PSCustomObject]@{
                Number  = 2
                Content = '##     Extra Spaces'
                IsBlank = $false
            }
            
            { Show-SectionSlide -Slide $slide -Settings $settings } | Should -Not -Throw
        }

        It 'Should trim trailing whitespace from section text' {
            $slide = [PSCustomObject]@{
                Number  = 2
                Content = '## Trailing Spaces     '
                IsBlank = $false
            }
            
            { Show-SectionSlide -Slide $slide -Settings $settings } | Should -Not -Throw
        }
    }

    Context 'When foreground color is not specified' {
        BeforeAll {
            $slide = [PSCustomObject]@{
                Number  = 2
                Content = '## Test Section'
                IsBlank = $false
            }
            
            $settings = @{
                background = 'black'
            }
        }

        It 'Should render without color parameter' {
            { Show-SectionSlide -Slide $slide -Settings $settings } | Should -Not -Throw
        }
    }

    Context 'First-slide help' {
        BeforeEach {
            $script:renderedPanel = $null
            Mock Out-SpectreHost { param($Data) $script:renderedPanel = $Data }
            $slide = [PSCustomObject]@{ Number = 1; Content = '## Section' }
            $settings = @{ foreground = 'white'; pagination = $true; paginationStyle = 'minimal' }
        }

        It 'Shows the help hint on the first slide' {
            Show-SectionSlide -Slide $slide -Settings $settings -IsFirstSlide

            $script:renderedPanel.Header.Text | Should -Be '[grey39]press ? for help[/]'
        }

        It 'Keeps pagination instead of help on later slides' {
            Show-SectionSlide -Slide $slide -Settings $settings -CurrentSlide 2 -TotalSlides 2

            $script:renderedPanel.Header.Text | Should -Not -BeNullOrEmpty
            $script:renderedPanel.Header.Text | Should -Not -Match 'press \? for help'
        }
    }
}
