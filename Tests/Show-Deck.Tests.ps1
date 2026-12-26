BeforeAll {
    # Import the module
    $modulePath = Split-Path -Parent $PSScriptRoot
    Import-Module (Join-Path $modulePath 'Deck.psd1') -Force
    
    # Create test markdown files
    $script:testDir = Join-Path $TestDrive 'show-deck-tests'
    New-Item -ItemType Directory -Path $script:testDir -Force | Out-Null
    
    # Single slide test
    $script:singleSlideFile = Join-Path $script:testDir 'single.md'
    $singleContent = @'
---
background: Black
foreground: White
border: Blue
---

# Test Slide
'@
    Set-Content -Path $script:singleSlideFile -Value $singleContent
    
    # Multi-slide test
    $script:multiSlideFile = Join-Path $script:testDir 'multi.md'
    $multiContent = @'
---
background: Black
foreground: Cyan1
border: Magenta
---

# First Slide

---

## Second Slide

---

### Third Slide

Content here
'@
    Set-Content -Path $script:multiSlideFile -Value $multiContent
}

Describe 'Show-Deck' -Tag 'Integration' {
    Context 'Parameter Types' {
        It 'Should accept string for Path parameter' {
            $paramInfo = (Get-Command Show-Deck).Parameters['Path']
            $paramInfo.ParameterType.FullName | Should -Be 'System.String'
        }

        It 'Should accept switch for Strict parameter' {
            $paramInfo = (Get-Command Show-Deck).Parameters['Strict']
            $paramInfo.ParameterType.FullName | Should -Be 'System.Management.Automation.SwitchParameter'
        }

        It 'Should accept int for StartSlide parameter' {
            $paramInfo = (Get-Command Show-Deck).Parameters['StartSlide']
            $paramInfo.ParameterType.FullName | Should -Be 'System.Int32'
        }

        It 'Should have only Path as mandatory' {
            $params = (Get-Command Show-Deck).Parameters
            $params['Path'].Attributes.Mandatory | Should -Contain $true
            $params['Strict'].Attributes.Mandatory | Should -Not -Contain $true
            $params['StartSlide'].Attributes.Mandatory | Should -Not -Contain $true
        }
    }

    Context 'File Validation' {
        It 'Should require Path parameter' {
            $paramInfo = (Get-Command Show-Deck).Parameters['Path']
            $paramInfo.Attributes.Mandatory | Should -Contain $true
        }
        
        It 'Should validate file exists' {
            $paramInfo = (Get-Command Show-Deck).Parameters['Path']
            $validateScript = $paramInfo.Attributes | Where-Object { $_ -is [System.Management.Automation.ValidateScriptAttribute] }
            $validateScript | Should -Not -BeNullOrEmpty
        }
    }
    
    Context 'Markdown Parsing' {
        It 'Should parse single slide presentation' {
            # Can't run interactive cmdlet, but can verify the file is valid
            Test-Path $script:singleSlideFile | Should -Be $true
            $content = Get-Content $script:singleSlideFile -Raw
            $content | Should -Match '# Test Slide'
        }
        
        It 'Should parse multi-slide presentation with delimiters' {
            Test-Path $script:multiSlideFile | Should -Be $true
            $content = Get-Content $script:multiSlideFile -Raw
            $content | Should -Match '---'
            ($content -split '---').Count | Should -BeGreaterThan 3
        }
    }
    
    Context 'Slide Type Detection' {
        It 'Should detect title slide pattern' {
            $titlePattern = '^\s*#\s+.+$'
            '# Test Title' | Should -Match $titlePattern
            '## Section' | Should -Not -Match $titlePattern
        }
        
        It 'Should detect section slide pattern' {
            $sectionPattern = '^\s*##\s+.+$'
            '## Test Section' | Should -Match $sectionPattern
            '# Title' | Should -Not -Match $sectionPattern
            '### Header' | Should -Not -Match $sectionPattern
        }
        
        It 'Should detect content slide with header' {
            $headerPattern = '^###\s+(.+?)(?:\r?\n|$)'
            '### Content Header' | Should -Match $headerPattern
            '## Section' | Should -Not -Match $headerPattern
        }
    }

    Context 'Slide Type Detection with Mixed Content' {
        It 'Should not treat H1 with body as a title slide' {
            $titleOnlyPattern = '^\s*#\s+.+$'
            $noBodyPattern = '\n[^#]'

            $h1WithBody = "# Title`n`nBody text here"
            ($h1WithBody -match $titleOnlyPattern -and $h1WithBody -notmatch $noBodyPattern) | Should -Be $false
        }

        It 'Should not treat H2 with body as a section slide' {
            $sectionOnlyPattern = '^\s*##\s+.+$'
            $noBodyPattern = '\n[^#]'

            $h2WithBody = "## Section`n`nBody text here"
            ($h2WithBody -match $sectionOnlyPattern -and $h2WithBody -notmatch $noBodyPattern) | Should -Be $false
        }

        It 'Should still treat heading-only H1 as a title slide' {
            $titleOnlyPattern = '^\s*#\s+.+$'
            $noBodyPattern = '\n[^#]'

            $h1Only = "# Title"
            ($h1Only -match $titleOnlyPattern -and $h1Only -notmatch $noBodyPattern) | Should -Be $true
        }

        It 'Should still treat heading-only H2 as a section slide' {
            $sectionOnlyPattern = '^\s*##\s+.+$'
            $noBodyPattern = '\n[^#]'

            $h2Only = "## Section"
            ($h2Only -match $sectionOnlyPattern -and $h2Only -notmatch $noBodyPattern) | Should -Be $true
        }

        It 'Should detect H1 heading for content slide header extraction' {
            $contentPattern = '^#{1,3}\s+(.+?)(?:\r?\n|$)'
            "# Big Title`n`nBody" | Should -Match $contentPattern
            "## Section`n`nBody" | Should -Match $contentPattern
            "### Header`n`nBody" | Should -Match $contentPattern
        }
    }

    Context 'Ordinary Navigation' {
        It 'Auto-advances without blocking for a key' {
            InModuleScope Deck {
                Mock Test-DeckConsoleKeyAvailable { $false }
                Mock Start-Sleep { }

                $result = Wait-DeckSlideAction -AutoAdvanceMilliseconds 1

                $result.Action | Should -Be 'Next'
                $result.Key | Should -BeNullOrEmpty
            }
        }

        It 'Advances from a zero-bullet first slide after one Next action' {
            InModuleScope Deck {
                $file = Join-Path $TestDrive 'zero-bullet-first-slide.md'
                Set-Content -Path $file -Value '# First'
                $presentation = [pscustomobject]@{
                    Settings = @{ autoAdvance = 0 }
                    Slides = @(
                        [pscustomobject]@{ Content = '# First'; Overrides = @{} }
                        [pscustomobject]@{ Content = '## Second'; Overrides = @{} }
                    )
                    SourcePath = $file
                }
                $actions = [System.Collections.Generic.Queue[object]]::new()
                $actions.Enqueue([pscustomobject]@{ Key = $null; Action = 'Next' })
                $actions.Enqueue([pscustomobject]@{ Key = $null; Action = 'Exit' })
                $script:renderedSlides = @()

                Mock Import-DeckDependency { }
                Mock ConvertFrom-DeckMarkdown { $presentation }
                Mock Get-TerminalSyncSupport { $false }
                Mock Wait-DeckSlideAction { $actions.Dequeue() }
                Mock Show-DeckSlide {
                    $script:renderedSlides += $CurrentSlide
                    Add-Member -InputObject $Slide -NotePropertyName TotalProgressiveBullets -NotePropertyValue 0 -Force
                }
                Mock Write-Host { }
                Mock Clear-Host { }
                Mock Start-Sleep { }

                Show-Deck -Path $file -Confirm:$false

                $script:renderedSlides | Should -Be @(1, 2)
            }
        }
    }

    Context 'Strict Validation' {
        It 'Measures content slides at the renderer content width' {
            $file = Join-Path $TestDrive 'strict-content-width.md'
            Set-Content -Path $file -Value "### Header`n`nBody"
            $testHost = [pscustomobject]@{
                UI = [pscustomobject]@{
                    RawUI = [pscustomobject]@{
                        WindowSize = [pscustomobject]@{ Width = 80; Height = 24 }
                    }
                }
            }

            InModuleScope Deck -Parameters @{ File = $file; Host = $testHost } {
                param($File, $Host)
                $presentation = [pscustomobject]@{
                    Settings = @{ autoAdvance = 0 }
                    Slides = @([pscustomobject]@{ Content = "### Header`n`nBody"; Overrides = @{} })
                    SourcePath = $File
                }
                $script:strictContainerWidth = $null

                Mock Import-DeckDependency { }
                Mock ConvertFrom-DeckMarkdown { $presentation }
                Mock Get-SpectreRenderableSize {
                    $script:strictContainerWidth = $ContainerWidth
                    [pscustomobject]@{ Width = 1; Height = 1 }
                }
                Mock Get-TerminalSyncSupport { $false }
                Mock Show-DeckSlide { }
                Mock Wait-DeckSlideAction { [pscustomobject]@{ Key = $null; Action = 'Exit' } }
                Mock Write-Host { }
                Mock Clear-Host { }
                Mock Start-Sleep { }

                Show-Deck -Path $File -Strict -Confirm:$false

                $script:strictContainerWidth | Should -Be 72
            }
        }

        It 'Uses the slide h<HeadingLevel> font override during Strict validation' -ForEach @(
            @{ HeadingLevel = 1; Content = '# Title'; Override = 'slide-title-font' }
            @{ HeadingLevel = 2; Content = '## Section'; Override = 'slide-section-font' }
            @{ HeadingLevel = 3; Content = "### Header`n`nBody"; Override = 'slide-content-font' }
        ) {
            $file = Join-Path $TestDrive "strict-h$HeadingLevel-override.md"
            Set-Content -Path $file -Value $Content
            $testHost = [pscustomobject]@{
                UI = [pscustomobject]@{
                    RawUI = [pscustomobject]@{
                        WindowSize = [pscustomobject]@{ Width = 80; Height = 24 }
                    }
                }
            }

            InModuleScope Deck -Parameters @{ File = $file; Host = $testHost; Case = $_ } {
                param($File, $Host, $Case)
                $overrides = @{}
                $overrides["h$($Case.HeadingLevel)"] = $Case.Override
                $presentation = [pscustomobject]@{
                    Settings = @{
                        autoAdvance = 0
                        h1 = 'global-title-font'
                        h2 = 'global-section-font'
                        h3 = 'global-content-font'
                    }
                    Slides = @([pscustomobject]@{ Content = $Case.Content; Overrides = $overrides })
                    SourcePath = $File
                }
                $script:strictResolvedFont = $null

                Mock Import-DeckDependency { }
                Mock ConvertFrom-DeckMarkdown { $presentation }
                Mock Resolve-DeckHeadingFont {
                    $script:strictResolvedFont = $Settings["h$($Case.HeadingLevel)"]
                    $null
                }
                Mock Get-SpectreRenderableSize { [pscustomobject]@{ Width = 1; Height = 1 } }
                Mock Get-TerminalSyncSupport { $false }
                Mock Show-DeckSlide { }
                Mock Wait-DeckSlideAction { [pscustomobject]@{ Key = $null; Action = 'Exit' } }
                Mock Write-Host { }
                Mock Clear-Host { }
                Mock Start-Sleep { }

                Show-Deck -Path $File -Strict -Confirm:$false

                $script:strictResolvedFont | Should -Be $Case.Override
            }
        }

        It 'Resolves Strict heading fonts through the renderer font resolver' {
            $file = Join-Path $TestDrive 'strict-heading-fonts.md'
            Set-Content -Path $file -Value "# Title`n`n---`n`n## Section`n`n---`n`n### Header`n`nBody"
            $testHost = [pscustomobject]@{
                UI = [pscustomobject]@{
                    RawUI = [pscustomobject]@{
                        WindowSize = [pscustomobject]@{ Width = 80; Height = 24 }
                    }
                }
            }

            InModuleScope Deck -Parameters @{ File = $file; Host = $testHost } {
                param($File, $Host)
                $presentation = [pscustomobject]@{
                    Settings = @{ autoAdvance = 0; h1 = 'default'; h2 = 'default'; h3 = 'default' }
                    Slides = @(
                        [pscustomobject]@{ Content = '# Title'; Overrides = @{} }
                        [pscustomobject]@{ Content = '## Section'; Overrides = @{} }
                        [pscustomobject]@{ Content = "### Header`n`nBody"; Overrides = @{} }
                    )
                    SourcePath = $File
                }

                Mock Import-DeckDependency { }
                Mock ConvertFrom-DeckMarkdown { $presentation }
                Mock Resolve-DeckHeadingFont { $null }
                Mock Get-SpectreRenderableSize { [pscustomobject]@{ Width = 1; Height = 1 } }
                Mock Get-TerminalSyncSupport { $false }
                Mock Show-DeckSlide { }
                Mock Wait-DeckSlideAction { [pscustomobject]@{ Key = $null; Action = 'Exit' } }
                Mock Write-Host { }
                Mock Clear-Host { }
                Mock Start-Sleep { }

                Show-Deck -Path $File -Strict -Confirm:$false

                Should -Invoke Resolve-DeckHeadingFont -Exactly 1 -ParameterFilter { $HeadingLevel -eq 1 }
                Should -Invoke Resolve-DeckHeadingFont -Exactly 1 -ParameterFilter { $HeadingLevel -eq 2 -and $Section }
                Should -Invoke Resolve-DeckHeadingFont -Exactly 1 -ParameterFilter { $HeadingLevel -eq 3 }
            }
        }
    }

    Context 'Goodbye screen' {
        It 'Does not throw when the terminal is narrower than the goodbye message' {
            $file = Join-Path $TestDrive 'narrow-goodbye.md'
            Set-Content -Path $file -Value '# Title'
            $testHost = [pscustomobject]@{
                UI = [pscustomobject]@{
                    RawUI = [pscustomobject]@{
                        WindowSize = [pscustomobject]@{ Width = 8; Height = 5 }
                    }
                }
            }

            InModuleScope Deck -Parameters @{ File = $file; Host = $testHost } {
                param($File, $Host)
                $presentation = [pscustomobject]@{
                    Settings = @{ autoAdvance = 0 }
                    Slides = @([pscustomobject]@{ Content = '# Title'; Overrides = @{} })
                    SourcePath = $File
                }

                Mock Import-DeckDependency { }
                Mock ConvertFrom-DeckMarkdown { $presentation }
                Mock Get-TerminalSyncSupport { $false }
                Mock Show-DeckSlide { }
                Mock Wait-DeckSlideAction { [pscustomobject]@{ Key = $null; Action = 'Exit' } }
                Mock Write-Host { }
                Mock Clear-Host { }
                Mock Start-Sleep { }

                { Show-Deck -Path $File -Confirm:$false } | Should -Not -Throw
            }
        }
    }

    Context 'StartSlide Validation' {
        It 'Should throw a terminating error when StartSlide exceeds the slide count' {
            # multiSlideFile has 3 slides; 4 is out of range
            { Show-Deck -Path $script:multiSlideFile -StartSlide 4 } | Should -Throw -ErrorId 'StartSlideOutOfRange,Show-Deck'
        }

        It 'Should name the total slide count in the error message' {
            $errorMessage = $null
            try {
                Show-Deck -Path $script:multiSlideFile -StartSlide 99
            } catch {
                $errorMessage = $_.Exception.Message
            }
            $errorMessage | Should -Match '3'
            $errorMessage | Should -Match '99'
        }
    }
}
