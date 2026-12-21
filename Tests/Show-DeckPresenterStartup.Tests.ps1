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
            Mock Start-DeckPresenter { }
            Mock Start-DeckAudience { }
            Mock Write-Host { }

            Show-Deck -Path $file -PresenterMode -StartSlide 1

            Should -Invoke Start-DeckPresenter -Times 1 -Exactly -ParameterFilter { $Presentation -eq $presentation -and $StartSlide -eq 1 }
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
