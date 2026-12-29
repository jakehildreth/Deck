BeforeAll {
    $modulePath = Split-Path -Parent $PSScriptRoot
    Import-Module PwshSpectreConsole -ErrorAction Stop

    . (Join-Path $modulePath 'Private/Get-TerminalDimension.ps1')
    . (Join-Path $modulePath 'Private/Get-BorderStyleFromSetting.ps1')
    . (Join-Path $modulePath 'Private/Get-SpectreColorFromSetting.ps1')
    . (Join-Path $modulePath 'Private/Format-PaginationText.ps1')
    . (Join-Path $modulePath 'Private/New-FigletText.ps1')
    . (Join-Path $modulePath 'Private/ConvertTo-SpectreMarkup.ps1')
    . (Join-Path $modulePath 'Private/Resolve-FadeStyle.ps1')
    . (Join-Path $modulePath 'Private/Format-ProgressiveBulletLine.ps1')
    . (Join-Path $modulePath 'Private/New-CodeBlockPanel.ps1')
    . (Join-Path $modulePath 'Private/New-TableRenderable.ps1')
    . (Join-Path $modulePath 'Private/ConvertTo-CodeBlockSegment.ps1')
    . (Join-Path $modulePath 'Private/ConvertTo-DeckSemanticSlide.ps1')
    . (Join-Path $modulePath 'Private/Show-ImageSlide.ps1')

    $script:render = {
        param($Renderable)

        $writer = [System.IO.StringWriter]::new()
        $settings = [Spectre.Console.AnsiConsoleSettings]::new()
        $settings.Ansi = [Spectre.Console.AnsiSupport]::No
        $settings.Out = [Spectre.Console.AnsiConsoleOutput]::new($writer)
        $console = [Spectre.Console.AnsiConsole]::Create($settings)
        $console.Write($Renderable)
        $writer.ToString()
    }

    Mock Get-TerminalDimension { @{ Width = 120; Height = 40 } }
    Mock Get-SpectreRenderableSize { [PSCustomObject]@{ Width = 20; Height = 10 } }
    Mock Get-SpectreImage { [Spectre.Console.Text]::new('image') }
    Mock Out-SpectreHost { param($Data) $script:rendered = $Data }
}

Describe 'Show-ImageSlide' -Tag 'Unit' {
    BeforeEach {
        $script:rendered = $null
    }

    It 'Renders a semantic image slide without reparsing its source' {
        $slide = [PSCustomObject]@{
            Number = 1
            SourceFile = Join-Path $TestDrive 'deck.md'
            Content = "### Diagram`n`n* first`n* second`n`n![Architecture](images/architecture.png)"
        }
        $model = ConvertTo-DeckSemanticSlide -Slide $slide -Settings @{} -VisibleBullets 1
        Mock ConvertTo-CodeBlockSegment { throw 'Semantic rendering must not reparse source' }

        { Show-ImageSlide -SemanticSlide $model -Slide $slide -Settings @{ foreground = 'white'; h3 = 'default' } } | Should -Not -Throw

        Should -Invoke Out-SpectreHost -Times 1 -Exactly
        Should -Invoke Get-SpectreImage -Times 1 -Exactly -ParameterFilter { $ImagePath -eq (Join-Path $TestDrive 'images/architecture.png') }
    }

    It 'Preserves empty alt text as decorative image semantics' {
        $slide = [PSCustomObject]@{
            Number = 1
            SourceFile = Join-Path $TestDrive 'deck.md'
            Content = "Caption`n`n![](images/decorative.png)"
        }

        $model = ConvertTo-DeckSemanticSlide -Slide $slide
        $image = @($model.Blocks | Where-Object Type -eq 'Image')[0]

        $image.AltText | Should -Be ''
        $image.IsDecorative | Should -BeTrue
        $image.Source | Should -Be '![](images/decorative.png)'
        $image.SourceFile | Should -Be $slide.SourceFile
    }

    It 'Rejects a slide without an image' {
        $slide = [PSCustomObject]@{
            Number  = 1
            Content = 'Text only'
        }

        { Show-ImageSlide -Slide $slide -Settings @{} } |
            Should -Throw -ExpectedMessage '*Image slide requires an image using*' -ErrorId 'ImageSlideImageMissing,Show-ImageSlide'
    }

    Context 'When code fences contain image examples' {
        It 'Uses the real image outside the fence for the right panel' {
            $slide = [PSCustomObject]@{
                Number     = 1
                SourceFile = Join-Path $TestDrive 'deck.md'
                Content    = @'
```markdown
![example](example.png)
```

![real](real.png)
'@
            }
            $settings = @{ foreground = 'white'; h3 = 'default' }

            Show-ImageSlide -Slide $slide -Settings $settings

            Should -Invoke Get-SpectreImage -Times 1 -Exactly -ParameterFilter { $ImagePath -eq (Join-Path $TestDrive 'real.png') }
            Should -Invoke Get-SpectreImage -Times 0 -Exactly -ParameterFilter { $ImagePath -like '*example.png' }
        }
    }

    Context 'When an image uses the removed width suffix' {
        It 'Renders the slide text and the suffix as literal text' {
            $slide = [PSCustomObject]@{
                Number     = 1
                SourceFile = Join-Path $TestDrive 'deck.md'
                Content    = "Body copy`n`n![Alt](image.png){width=80}"
            }
            $settings = @{
                foreground  = 'white'
                border      = 'white'
                borderStyle = 'rounded'
                h3          = 'default'
                pagination  = $false
            }

            Show-ImageSlide -Slide $slide -Settings $settings
            $output = & $script:render $script:rendered

            $output | Should -Match 'Body copy'
            $output | Should -Match '\{width=80\}'
        }
    }

    Context 'First-slide help' {
        BeforeEach {
            $slide = [PSCustomObject]@{
                Number = 1
                SourceFile = Join-Path $TestDrive 'deck.md'
                Content = "Body`n`n![alt](image.png)"
            }
            $settings = @{ foreground = 'white'; h3 = 'default'; pagination = $false }
        }

        It 'Shows the help hint in an outer panel on the first slide' {
            Show-ImageSlide -Slide $slide -Settings $settings -IsFirstSlide

            $script:rendered.Header.Text | Should -Be '[grey39]press ? for help[/]'
        }

        It 'Keeps pagination instead of help on later slides' {
            $settings.pagination = $true
            $settings.paginationStyle = 'minimal'

            Show-ImageSlide -Slide $slide -Settings $settings -CurrentSlide 2 -TotalSlides 2

            $script:rendered.Header.Text | Should -Not -BeNullOrEmpty
            $script:rendered.Header.Text | Should -Not -Match 'press \? for help'
        }
    }

    Context 'When fadeBullets is enabled' {
        # Fade markup correctness is covered in Format-ProgressiveBulletLine.Tests.ps1.
        # Smoke test: rendering faded colored bullets must not throw. h3 = 'default' keeps
        # the figlet path from hitting a null-path Test-Path error.
        It 'Should render faded colored bullets without errors' {
            $slide = [PSCustomObject]@{
                Number  = 1
                Content = @'
### Left

* <span style="color:red">red point</span>
* <span style="color:blue">blue point</span>

![img](pic.png)
'@
                IsBlank = $false
            }
            $settings = @{ foreground = 'white'; h3 = 'default'; fadeBullets = $true; fadeColor = 'grey19' }

            { Show-ImageSlide -Slide $slide -Settings $settings -VisibleBullets 2 } | Should -Not -Throw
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

![img](pic.png)
'@
                IsBlank = $false
            }
            $settings = @{ foreground = 'white'; h3 = 'default'; fadeBullets = $true; fadeColor = 'grey19' }

            Mock Format-ProgressiveBulletLine { $SemanticLine.Source }
            Show-ImageSlide -Slide $slide -Settings $settings -VisibleBullets 2

            Should -Invoke Format-ProgressiveBulletLine -Times 1 -Exactly -ParameterFilter { $SemanticLine.Source -like '* first' -and $Fade }
            Should -Invoke Format-ProgressiveBulletLine -Times 1 -Exactly -ParameterFilter { $SemanticLine.Source -like '* second' -and -not $Fade }
        }
    }
}

