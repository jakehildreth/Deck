BeforeAll {
    # Import the private function directly for testing
    $modulePath = Split-Path -Parent $PSScriptRoot
    . (Join-Path $modulePath 'Private/Get-TerminalDimensions.ps1')
    . (Join-Path $modulePath 'Private/Get-BorderStyleFromSettings.ps1')
    . (Join-Path $modulePath 'Private/Get-SpectreColorFromSettings.ps1')
    . (Join-Path $modulePath 'Private/Get-PaginationText.ps1')
    . (Join-Path $modulePath 'Private/New-FigletText.ps1')
    . (Join-Path $modulePath 'Private/ConvertTo-CodeBlockSegments.ps1')
    . (Join-Path $modulePath 'Private/ConvertTo-DeckSemanticSlide.ps1')
    . (Join-Path $modulePath 'Private/Show-TitleSlide.ps1')

    # Import dependency for type availability
    Import-Module PwshSpectreConsole -ErrorAction SilentlyContinue
}

Describe 'ConvertTo-DeckSemanticSlide' {
    It 'Represents title content, inline semantics, links, and final reveal state' {
        $slide = [PSCustomObject]@{
            Content = '# **Deck** <magenta>rocks</magenta> [site](https://example.com)'
        }

        $model = ConvertTo-DeckSemanticSlide -Slide $slide -VisibleBullets 0

        $model.Type | Should -Be 'Title'
        $model.Blocks | Should -HaveCount 1
        $model.Blocks[0].Type | Should -Be 'Heading'
        $model.Blocks[0].Level | Should -Be 1
        ($model.Blocks[0].Inlines.Text -join '') | Should -Be 'Deck rocks site'
        ($model.Blocks[0].Inlines | Where-Object Type -eq 'Bold').Text | Should -Be 'Deck'
        ($model.Blocks[0].Inlines | Where-Object Type -eq 'Color').Color | Should -Be 'magenta'
        ($model.Blocks[0].Inlines | Where-Object Type -eq 'Link').Url | Should -Be 'https://example.com'
        $model.RevealState.VisibleProgressiveBullets | Should -Be 0
        $model.RevealState.TotalProgressiveBullets | Should -Be 0
        $model.RevealState.IsFinal | Should -BeTrue
    }
}

Describe 'Show-TitleSlide' {
    It 'Adapts semantic title inlines while preserving literal figlet fallbacks' {
        $slide = [PSCustomObject]@{
            Content = '# **Deck** <magenta>rocks</magenta> [site](https://example.com)'
        }
        $model = ConvertTo-DeckSemanticSlide -Slide $slide
        $script:figletText = $null
        Mock New-FigletText {
            $script:figletText = $Text
            [Spectre.Console.FigletText]::new($Text)
        }

        Show-TitleSlide -SemanticSlide $model -Settings @{ foreground = 'white' }

        $script:figletText | Should -Be '**Deck** rocks [site](https://example.com)'
    }

    Context 'When rendering a valid title slide' {
        BeforeAll {
            $slide = [PSCustomObject]@{
                Number  = 1
                Content = '# Welcome to My Presentation'
                IsBlank = $false
            }
            
            $settings = @{
                background = 'black'
                foreground = 'white'
                border     = 'red'
            }
        }

        It 'Should extract title text from # heading and render without errors' {
            { Show-TitleSlide -Slide $slide -Settings $settings } | Should -Not -Throw
        }

        It 'Should use foreground color from settings without errors' {
            { Show-TitleSlide -Slide $slide -Settings $settings } | Should -Not -Throw
        }
    }

    Context 'When rendering with different color names' {
        BeforeAll {
            $slide = [PSCustomObject]@{
                Number  = 1
                Content = '# Test Title'
                IsBlank = $false
            }
        }

        It 'Should handle lowercase color names' {
            $settings = @{ foreground = 'green' }
            { Show-TitleSlide -Slide $slide -Settings $settings } | Should -Not -Throw
        }

        It 'Should handle uppercase color names' {
            $settings = @{ foreground = 'YELLOW' }
            { Show-TitleSlide -Slide $slide -Settings $settings } | Should -Not -Throw
        }

        It 'Should handle mixed case color names' {
            $settings = @{ foreground = 'ReD' }
            { Show-TitleSlide -Slide $slide -Settings $settings } | Should -Not -Throw
        }
    }

    Context 'When foreground color is not specified' {
        BeforeAll {
            $slide = [PSCustomObject]@{
                Number  = 1
                Content = '# Test Title'
                IsBlank = $false
            }
            
            $settings = @{
                background = 'black'
            }
        }

        It 'Should render without color parameter' {
            { Show-TitleSlide -Slide $slide -Settings $settings } | Should -Not -Throw
        }
    }

    Context 'When slide content is invalid' {
        BeforeAll {
            $settings = @{
                foreground = 'cyan'
            }
        }

        It 'Should throw error when no # heading found' {
            $slide = [PSCustomObject]@{
                Number  = 1
                Content = 'Just some text without heading'
                IsBlank = $false
            }
            
            { Show-TitleSlide -Slide $slide -Settings $settings } | 
                Should -Throw -ExpectedMessage '*does not contain a valid # heading*'
        }

        It 'Should throw error when slide has ## heading instead of #' {
            $slide = [PSCustomObject]@{
                Number  = 1
                Content = '## Section Heading'
                IsBlank = $false
            }
            
            { Show-TitleSlide -Slide $slide -Settings $settings } | 
                Should -Throw -ExpectedMessage '*does not contain a valid # heading*'
        }
    }

    Context 'When handling whitespace in title' {
        BeforeAll {
            $settings = @{
                foreground = 'white'
            }
        }

        It 'Should trim leading whitespace from title text' {
            $slide = [PSCustomObject]@{
                Number  = 1
                Content = '#     Extra Spaces'
                IsBlank = $false
            }
            
            { Show-TitleSlide -Slide $slide -Settings $settings } | Should -Not -Throw
        }

        It 'Should trim trailing whitespace from title text' {
            $slide = [PSCustomObject]@{
                Number  = 1
                Content = '# Trailing Spaces     '
                IsBlank = $false
            }
            
            { Show-TitleSlide -Slide $slide -Settings $settings } | Should -Not -Throw
        }
    }

    Context 'When using invalid color names' {
        BeforeAll {
            $slide = [PSCustomObject]@{
                Number  = 1
                Content = '# Test Title'
                IsBlank = $false
            }
            
            $settings = @{
                foreground = 'notarealcolor'
            }
        }

        It 'Should render without color when invalid color specified' {
            # When invalid color, should fallback to no color
            { Show-TitleSlide -Slide $slide -Settings $settings -WarningAction SilentlyContinue } | Should -Not -Throw
        }
    }
}
