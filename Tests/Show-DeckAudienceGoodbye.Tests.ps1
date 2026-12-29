BeforeAll {
    . "$PSScriptRoot/../Private/Get-TerminalDimension.ps1"
    . "$PSScriptRoot/../Private/Show-DeckAudienceGoodbye.ps1"
}

Describe 'Audience goodbye screen' -Tag 'Integration' {
    It 'Centers the ordinary goodbye message and clears the screen afterward' {
        $script:writes = @()
        Mock Get-TerminalDimension { @{ Width = 20; Height = 5 } }
        Mock Write-Host {
            $script:writes += [pscustomobject]@{
                Text = [string]$Object
                NoNewline = $NoNewline
                ForegroundColor = $ForegroundColor
            }
        }
        Mock Start-Sleep { }
        Mock Clear-Host { }

        Show-DeckAudienceGoodbye

        $script:writes[3].Text | Should -Be (' ' * 4)
        $script:writes[4].Text | Should -Be 'Goodbye! '
        $script:writes[5].Text | Should -Be '<3'
        $script:writes[5].ForegroundColor | Should -Be 'Magenta'
        $script:writes[6].Text | Should -Be (' ' * 5)
        Should -Invoke Start-Sleep -Times 1 -Exactly -ParameterFilter { $Milliseconds -eq 800 }
        Should -Invoke Clear-Host -Times 1 -Exactly
    }

    It 'Does not throw when the terminal is narrower than the goodbye message' {
        Mock Get-TerminalDimension { @{ Width = 8; Height = 3 } }
        Mock Write-Host { }
        Mock Start-Sleep { }
        Mock Clear-Host { }

        { Show-DeckAudienceGoodbye } | Should -Not -Throw
        Should -Invoke Write-Host -Exactly 2 -ParameterFilter { ([string]$Object) -eq '' }
    }
}
