BeforeAll {
    $modulePath = Split-Path -Parent $PSScriptRoot
    Import-Module (Join-Path $modulePath 'Deck.psd1') -Force
}

Describe 'Show-Deck presenter startup integration' {
    It 'Passes the parsed presentation and StartSlide to presenter mode' {
        InModuleScope Deck {
            $file = Join-Path $TestDrive 'presenter.md'
            Set-Content -Path $file -Value '# Slide'
            $presentation = [pscustomobject]@{
                Settings = @{ autoAdvance = 0 }
                Slides = @([pscustomobject]@{ Content = '# Slide'; Notes = ''; Overrides = @{}; TotalProgressiveBullets = 0 })
                SourcePath = $file
            }
            Mock Import-DeckDependency { }
            Mock ConvertFrom-DeckMarkdown { $presentation }
            Mock Test-DeckPresenterCapability { }
            Mock Start-DeckPresenter { }
            Mock Start-DeckAudience { }
            Mock Write-Host { }

            Show-Deck -Path $file -PresenterMode -StartSlide 1

            Should -Invoke Start-DeckPresenter -Times 1 -Exactly -ParameterFilter { $Presentation -eq $presentation -and $StartSlide -eq 1 }
            Should -Invoke Import-DeckDependency -Times 1 -Exactly
            Should -Invoke Start-DeckAudience -Times 0 -Exactly
        }
    }

    It 'Rejects an out-of-range StartSlide before presenter startup' {
        InModuleScope Deck {
            $file = Join-Path $TestDrive 'range.md'
            Set-Content -Path $file -Value '# Slide'
            $presentation = [pscustomobject]@{
                Settings = @{ autoAdvance = 0 }
                Slides = @([pscustomobject]@{ Content = '# Slide'; Notes = ''; Overrides = @{}; TotalProgressiveBullets = 0 })
                SourcePath = $file
            }
            Mock Import-DeckDependency { }
            Mock ConvertFrom-DeckMarkdown { $presentation }
            Mock Start-DeckPresenter { }
            Mock Write-Host { }

            { Show-Deck -Path $file -PresenterMode -StartSlide 2 } |
                Should -Throw -ErrorId 'StartSlideOutOfRange,Show-Deck'
            Should -Invoke Start-DeckPresenter -Times 0 -Exactly
        }
    }

    It 'Validates presenter capabilities before Strict validation and endpoint startup' {
        InModuleScope Deck {
            $file = Join-Path $TestDrive 'ordered.md'
            Set-Content -Path $file -Value '# Slide'
            $presentation = [pscustomobject]@{
                Settings = @{ autoAdvance = 0 }
                Slides = @([pscustomobject]@{ Content = '# Slide'; Notes = ''; Overrides = @{} })
                SourcePath = $file
            }
            $script:startupOrder = @()
            Mock Import-DeckDependency { }
            Mock ConvertFrom-DeckMarkdown { $script:startupOrder += 'parse'; $presentation }
            Mock Test-DeckPresenterCapability { $script:startupOrder += 'capability' }
            Mock Get-SpectreRenderableSize {
                $script:startupOrder += 'strict'
                [pscustomobject]@{ Height = 10000; Width = 10 }
            }
            Mock Start-DeckPresenter { $script:startupOrder += 'endpoint' }
            Mock Write-Host { }

            { Show-Deck -Path $file -PresenterMode -Strict } | Should -Throw -ErrorId 'StrictModeValidationFailed,Show-Deck'

            $script:startupOrder | Should -Be @('parse', 'capability', 'strict')
            Should -Invoke Start-DeckPresenter -Times 0 -Exactly
        }
    }

    It 'Rejects StartSlide before presenter capability validation' {
        InModuleScope Deck {
            $file = Join-Path $TestDrive 'range-first.md'
            Set-Content -Path $file -Value '# Slide'
            $presentation = [pscustomobject]@{
                Settings = @{ autoAdvance = 0 }
                Slides = @([pscustomobject]@{ Content = '# Slide'; Notes = ''; Overrides = @{} })
                SourcePath = $file
            }
            Mock Import-DeckDependency { }
            Mock ConvertFrom-DeckMarkdown { $presentation }
            Mock Test-DeckPresenterCapability { }
            Mock Start-DeckPresenter { }

            { Show-Deck -Path $file -PresenterMode -StartSlide 2 } | Should -Throw -ErrorId 'StartSlideOutOfRange,Show-Deck'

            Should -Invoke Test-DeckPresenterCapability -Times 0 -Exactly
            Should -Invoke Start-DeckPresenter -Times 0 -Exactly
        }
    }

    It 'Supports presenter WhatIf without starting endpoint orchestration' {
        InModuleScope Deck {
            $file = Join-Path $TestDrive 'whatif.md'
            Set-Content -Path $file -Value '# Slide'
            $presentation = [pscustomobject]@{
                Settings = @{ autoAdvance = 0 }
                Slides = @([pscustomobject]@{ Content = '# Slide'; Notes = ''; Overrides = @{} })
                SourcePath = $file
            }
            Mock Import-DeckDependency { }
            Mock ConvertFrom-DeckMarkdown { $presentation }
            Mock Test-DeckPresenterCapability { }
            Mock Start-DeckPresenter { }
            Mock Write-Host { }

            Show-Deck -Path $file -PresenterMode -WhatIf

            Should -Invoke Test-DeckPresenterCapability -Times 1 -Exactly
            Should -Invoke Import-DeckDependency -Times 0 -Exactly
            Should -Invoke Start-DeckPresenter -Times 0 -Exactly
        }
    }

    It 'Supports ordinary WhatIf without importing dependencies or rendering' {
        InModuleScope Deck {
            $file = Join-Path $TestDrive 'ordinary-whatif.md'
            Set-Content -Path $file -Value '# Slide'
            $presentation = [pscustomobject]@{
                Settings = @{ autoAdvance = 0 }
                Slides = @([pscustomobject]@{ Content = '# Slide'; Notes = ''; Overrides = @{} })
                SourcePath = $file
            }
            Mock Import-DeckDependency { }
            Mock ConvertFrom-DeckMarkdown { $presentation }
            Mock Show-DeckSlide { }
            Mock Write-Host { }

            { Show-Deck -Path $file -WhatIf } | Should -Not -Throw

            Should -Invoke Import-DeckDependency -Times 0 -Exactly
            Should -Invoke Show-DeckSlide -Times 0 -Exactly
        }
    }

    It 'Supports ordinary URL WhatIf without downloading or creating a temp file' {
        InModuleScope Deck {
            Mock Import-DeckDependency { }
            Mock ConvertFrom-DeckMarkdown { }
            Mock Show-DeckSlide { }
            $tempFilesBefore = @(Get-ChildItem -Path ([System.IO.Path]::GetTempPath()) -File | Select-Object -ExpandProperty FullName)

            { Show-Deck -Path 'https://127.0.0.1:1/deck.md' -WhatIf } | Should -Not -Throw

            $tempFilesAfter = @(Get-ChildItem -Path ([System.IO.Path]::GetTempPath()) -File | Select-Object -ExpandProperty FullName)
            @($tempFilesAfter | Where-Object { $_ -notin $tempFilesBefore }) | Should -BeNullOrEmpty
            Should -Invoke Import-DeckDependency -Times 0 -Exactly
            Should -Invoke ConvertFrom-DeckMarkdown -Times 0 -Exactly
            Should -Invoke Show-DeckSlide -Times 0 -Exactly
        }
    }

    It 'Supports presenter URL WhatIf without downloading or creating a temp file' {
        InModuleScope Deck {
            Mock Import-DeckDependency { }
            Mock ConvertFrom-DeckMarkdown { }
            Mock Test-DeckPresenterCapability { }
            Mock Start-DeckPresenter { }
            $tempFilesBefore = @(Get-ChildItem -Path ([System.IO.Path]::GetTempPath()) -File | Select-Object -ExpandProperty FullName)

            { Show-Deck -Path 'https://127.0.0.1:1/deck.md' -PresenterMode -WhatIf } | Should -Not -Throw

            $tempFilesAfter = @(Get-ChildItem -Path ([System.IO.Path]::GetTempPath()) -File | Select-Object -ExpandProperty FullName)
            @($tempFilesAfter | Where-Object { $_ -notin $tempFilesBefore }) | Should -BeNullOrEmpty
            Should -Invoke Import-DeckDependency -Times 0 -Exactly
            Should -Invoke ConvertFrom-DeckMarkdown -Times 0 -Exactly
            Should -Invoke Test-DeckPresenterCapability -Times 0 -Exactly
            Should -Invoke Start-DeckPresenter -Times 0 -Exactly
        }
    }

    It 'Supports audience WhatIf without importing dependencies or connecting' {
        InModuleScope Deck {
            Mock Import-DeckDependency { }
            Mock Start-DeckAudience { }

            { Show-Deck -AudienceMode -SessionId 'opaque-session' -Endpoint 'opaque-endpoint' -WhatIf } | Should -Not -Throw

            Should -Invoke Import-DeckDependency -Times 0 -Exactly
            Should -Invoke Start-DeckAudience -Times 0 -Exactly
        }
    }

    It 'Uses opaque connection data for audience mode without parsing a source' {
        InModuleScope Deck {
            Mock Import-DeckDependency { }
            Mock ConvertFrom-DeckMarkdown { }
            Mock Start-DeckAudience { }
            Mock Start-DeckPresenter { }
            Mock Write-Host { }

            Show-Deck -AudienceMode -SessionId 'opaque-session' -Endpoint 'opaque-endpoint'

            Should -Invoke Start-DeckAudience -Times 1 -Exactly -ParameterFilter { $SessionId -eq 'opaque-session' -and $Endpoint -eq 'opaque-endpoint' }
            Should -Invoke ConvertFrom-DeckMarkdown -Times 0 -Exactly
            Should -Invoke Start-DeckPresenter -Times 0 -Exactly
        }
    }
}
