BeforeAll {
    . "$PSScriptRoot/../Private/Get-DeckAudienceCommand.ps1"
    . "$PSScriptRoot/../Private/Test-DeckPresenterCapability.ps1"
    . "$PSScriptRoot/../Private/New-DeckPresenterSession.ps1"
    . "$PSScriptRoot/../Private/Close-DeckPresenterSession.ps1"
    . "$PSScriptRoot/../Private/ConvertTo-DeckSanitizedPresentation.ps1"
    . "$PSScriptRoot/../Private/ConvertTo-CodeBlockSegments.ps1"
    . "$PSScriptRoot/../Private/New-PresenterNavigationState.ps1"
    . "$PSScriptRoot/../Private/Get-DeckPresenterAction.ps1"
    . "$PSScriptRoot/../Private/Receive-DeckAudience.ps1"
    . "$PSScriptRoot/../Private/Update-PresenterNavigationState.ps1"
    . "$PSScriptRoot/../Private/Start-DeckPresenter.ps1"
}

Describe 'Presenter startup' {
    It 'Formats opaque audience connection data as PowerShell single-quoted literals' {
        $command = Get-DeckAudienceCommand -SessionId "session'1" -Endpoint "/tmp/deck'endpoint"
        $command | Should -BeExactly "Show-Deck -AudienceMode -SessionId 'session''1' -Endpoint '/tmp/deck''endpoint'"
    }

    It 'Accepts exactly the 77x17 minimum presenter terminal' {
        { Test-DeckPresenterCapability -Width 77 -Height 17 } | Should -Not -Throw
    }

    It 'Rejects a terminal below the minimum before creating an endpoint' {
        { Test-DeckPresenterCapability -Width 76 -Height 17 } |
            Should -Throw -ErrorId 'PresenterTerminalTooSmall,Test-DeckPresenterCapability'
        { Test-DeckPresenterCapability -Width 77 -Height 16 } |
            Should -Throw -ErrorId 'PresenterTerminalTooSmall,Test-DeckPresenterCapability'
    }

    It 'Validates capabilities before creating a presenter session' {
        Mock Test-DeckPresenterCapability { throw 'Unsupported terminal' }
        Mock New-DeckPresenterSession { }
        $presentation = [pscustomobject]@{
            Settings = @{ autoAdvance = 0 }
            Slides = @([pscustomobject]@{ Content = '# Slide'; Notes = ''; Overrides = @{}; TotalProgressiveBullets = 0 })
            SourcePath = '/tmp/deck.md'
        }

        { Start-DeckPresenter -Presentation $presentation -StartSlide 1 } | Should -Throw '*Unsupported terminal*'
        Should -Invoke New-DeckPresenterSession -Times 0 -Exactly
    }

    It 'Cancels the initial audience wait without navigation or handshake and cleans the endpoint' {
        $listener = [pscustomobject]@{}
        $listener | Add-Member -MemberType ScriptMethod -Name WaitForConnectionAsync -Value {
            [System.Threading.Tasks.TaskCompletionSource]::new().Task
        }
        $script:testSession = [pscustomobject]@{
            SessionId = 'session-id'
            Endpoint = '/tmp/deck-endpoint'
            Listener = $listener
        }
        $state = [pscustomobject]@{ SlideIndex = 0; VisibleBullets = [int[]]@(0); Revision = 0; NotesOffset = 0 }
        $presentation = [pscustomobject]@{
            Settings = @{ autoAdvance = 0 }
            Slides = @([pscustomobject]@{ Content = ("# Slide`n* one`n* two`n" + '```text' + "`n* not a bullet`n" + '```'); Notes = 'Notes'; Overrides = @{} })
            SourcePath = '/tmp/deck.md'
        }

        Mock Test-DeckPresenterCapability { }
        Mock New-DeckPresenterSession { $script:testSession }
        Mock Close-DeckPresenterSession { }
        Mock ConvertTo-DeckSanitizedPresentation { [pscustomobject]@{ Slides = @() } }
        Mock New-PresenterNavigationState { $state }
        Mock Get-DeckPresenterAction { 'Exit' }
        Mock Receive-DeckAudience { }
        Mock Update-PresenterNavigationState { }
        Mock Write-Host { }

        Start-DeckPresenter -Presentation $presentation -StartSlide 1

        Should -Invoke Receive-DeckAudience -Times 0 -Exactly
        Should -Invoke Update-PresenterNavigationState -Times 0 -Exactly
        Should -Invoke New-PresenterNavigationState -Times 1 -Exactly -ParameterFilter { $ProgressiveBulletCounts.Count -eq 1 -and $ProgressiveBulletCounts[0] -eq 2 }
        Should -Invoke Close-DeckPresenterSession -Times 1 -Exactly -ParameterFilter { $Session -eq $script:testSession }
        Should -Invoke Write-Host -ParameterFilter { $Object -eq "Show-Deck -AudienceMode -SessionId 'session-id' -Endpoint '/tmp/deck-endpoint'" }
    }
}
