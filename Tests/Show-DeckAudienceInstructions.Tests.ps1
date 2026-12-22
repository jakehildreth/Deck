BeforeAll {
    . "$PSScriptRoot/../Private/Show-DeckAudienceInstructions.ps1"
}

Describe 'Audience instructions' {
    BeforeEach {
        Mock Write-Host { }
    }

    It 'Shows the short audience command and four-digit code without using the clipboard' {
        Mock Set-Clipboard { }

        Show-DeckAudienceInstructions -PairingCode '0042'

        Should -Invoke Write-Host -Times 1 -Exactly -ParameterFilter {
            $Object -eq 'A second terminal is required for the audience. Open a new terminal and run this exact command there:'
        }
        Should -Invoke Write-Host -Times 1 -Exactly -ParameterFilter {
            $Object -eq 'Show-Deck -AudienceMode' -and $ForegroundColor -eq 'Cyan'
        }
        Should -Invoke Write-Host -Times 1 -Exactly -ParameterFilter {
            $Object -eq 'When prompted, enter the following code:'
        }
        Should -Invoke Write-Host -Times 1 -Exactly -ParameterFilter {
            $Object -eq '0042' -and $ForegroundColor -eq 'Cyan'
        }
        Should -Invoke Write-Host -ParameterFilter {
            $Object -eq 'Use the same OS user. On Windows, presenter and audience elevation must match.'
        }
        Should -Invoke Write-Host -ParameterFilter {
            $Object -eq 'Waiting for the first audience. Press Escape, q, or Ctrl+C to cancel.'
        }
        Should -Invoke Write-Host -ParameterFilter {
            $Object -eq 'If the audience disconnects, run Show-Deck -AudienceMode and enter the same code to reconnect.'
        }
        Should -Invoke Set-Clipboard -Times 0 -Exactly
        Should -Invoke Write-Host -Times 0 -Exactly -ParameterFilter { $Object -match 'SessionId|Endpoint|clipboard' }
    }

    It 'Requires exactly four digits' {
        { Show-DeckAudienceInstructions -PairingCode '42' } | Should -Throw
        { Show-DeckAudienceInstructions -PairingCode '0042' } | Should -Not -Throw
    }
}
