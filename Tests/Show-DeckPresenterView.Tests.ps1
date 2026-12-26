BeforeAll {
    . "$PSScriptRoot/../Private/Get-TerminalSyncSupport.ps1"
    . "$PSScriptRoot/../Private/Show-PresenterScreen.ps1"
    . "$PSScriptRoot/../Private/Show-DeckPresenterView.ps1"
}

Describe 'Presenter view lifecycle' -Tag 'Integration' {
    It 'Shows the below-minimum warning instead of <View> and recovers that view' -ForEach @(
        @{ View = 'Help'; ExpectedText = 'Presenter help' }
        @{ View = 'End'; ExpectedText = 'End of Deck' }
    ) {
        $presentation = [pscustomobject]@{
            SourcePath = '/tmp/UAT-MustFix.md'
            Settings = @{ autoAdvance = 0 }
            Slides = @([pscustomobject]@{
                Content = '# Slide'
                Notes = 'Notes'
                Overrides = @{}
            })
        }
        $state = [pscustomobject]@{
            View = $View
            SlideIndex = 0
            VisibleBullets = [int[]]@(0)
            NotesOffset = 4
        }
        $script:hostText = ''

        Mock Get-TerminalSyncSupport { $false }
        Mock Show-PresenterScreen {
            [pscustomobject]@{
                IsBelowMinimum = $true
                EffectiveNotesOffset = $NotesOffset
                MaximumNotesOffset = 0
                NotesPageSize = 0
            }
        }
        Mock Write-Host { $script:hostText += [string]$Object }

        $metrics = Show-DeckPresenterView -Presentation $presentation -State $state -AudienceStatus Synced -PairingCode '0042' -Width 76 -Height 16

        $metrics.IsBelowMinimum | Should -BeTrue
        $metrics.EffectiveNotesOffset | Should -Be 4
        $script:hostText | Should -Not -Match $ExpectedText
        Should -Invoke Show-PresenterScreen -Times 1 -Exactly -ParameterFilter {
            $Width -eq 76 -and $Height -eq 16 -and $NotesOffset -eq 4 -and $PairingCode -eq '0042' -and $DeckName -eq 'UAT-MustFix.md'
        }

        $script:hostText = ''
        $recoveredMetrics = Show-DeckPresenterView -Presentation $presentation -State $state -AudienceStatus Synced -PairingCode '0042' -Width 77 -Height 17 -Metrics $metrics

        $script:hostText | Should -Match $ExpectedText
        $script:hostText | Should -Match 'Code 0042'
        $recoveredMetrics.EffectiveNotesOffset | Should -Be 4
        Should -Invoke Show-PresenterScreen -Times 1 -Exactly
    }
}
