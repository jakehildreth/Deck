BeforeAll {
    . "$PSScriptRoot/../Private/Get-DeckPresenterAction.ps1"
    . "$PSScriptRoot/../Private/Get-DeckAudienceAction.ps1"
    . "$PSScriptRoot/../Private/Start-DeckAudienceConnection.ps1"
    . "$PSScriptRoot/../Private/Complete-DeckAudienceConnection.ps1"
    . "$PSScriptRoot/../Private/Show-DeckAudienceSnapshot.ps1"
    . "$PSScriptRoot/../Private/ConvertFrom-DeckMarkdown.ps1"
    . "$PSScriptRoot/../Private/Start-DeckProtocolRead.ps1"
    . "$PSScriptRoot/../Private/Complete-DeckProtocolRead.ps1"
    . "$PSScriptRoot/../Private/Write-DeckProtocolMessageAsync.ps1"
    . "$PSScriptRoot/../Private/Start-DeckAudience.ps1"
}

Describe 'Audience CLI integration' {
    It 'Ignores navigation, help, and notes input but accepts local exit' {
        Mock Get-DeckPresenterAction { 'Next' }
        Get-DeckAudienceAction | Should -Be 'None'
        Mock Get-DeckPresenterAction { 'Help' }
        Get-DeckAudienceAction | Should -Be 'None'
        Mock Get-DeckPresenterAction { 'NotesDown' }
        Get-DeckAudienceAction | Should -Be 'None'
        Mock Get-DeckPresenterAction { 'Exit' }
        Get-DeckAudienceAction | Should -Be 'Exit'
    }

    It 'Renders the received sanitized presentation without reading Markdown and exits locally' {
        $stream = [System.IO.MemoryStream]::new()
        $script:testConnection = [pscustomobject]@{ Stream = $stream; SessionId = 'session'; Endpoint = 'endpoint' }
        $script:testDeck = [pscustomobject]@{ Slides = @([pscustomobject]@{ Content = '# Sanitized' }); SourcePath = '/tmp/deck.md' }
        $script:testSnapshot = [pscustomobject]@{ slideIndex = 0; visibleBulletCounts = @(0) }
        $script:messages = @(
            [pscustomobject]@{ messageType = 'connectionAccepted'; revision = 0; payload = @{} },
            [pscustomobject]@{ messageType = 'presentation'; revision = 0; payload = $script:testDeck },
            [pscustomobject]@{ messageType = 'navigationSnapshot'; revision = 0; payload = $script:testSnapshot }
        )

        Mock Start-DeckAudienceConnection { [pscustomobject]@{} }
        Mock Complete-DeckAudienceConnection { $script:testConnection }
        Mock Start-DeckProtocolRead { [pscustomobject]@{} }
        Mock Complete-DeckProtocolRead { $script:messages[0]; $script:messages = @($script:messages | Select-Object -Skip 1) }
        $script:ackSent = $false
        Mock Show-DeckAudienceSnapshot { }
        Mock Get-DeckAudienceAction { if ($script:ackSent) { 'Exit' } else { 'None' } }
        Mock ConvertFrom-DeckMarkdown { }
        Mock Write-DeckProtocolMessageAsync { $script:ackSent = $true; [System.Threading.Tasks.Task]::CompletedTask }
        Mock Write-Host { }

        Start-DeckAudience -SessionId 'session' -Endpoint 'endpoint'

        Should -Invoke Show-DeckAudienceSnapshot -Times 1 -Exactly -ParameterFilter { $Presentation -eq $script:testDeck -and $Snapshot -eq $script:testSnapshot }
        Should -Invoke ConvertFrom-DeckMarkdown -Times 0 -Exactly
        Should -Invoke Start-DeckProtocolRead -Times 3 -Exactly
    }

    It 'Acknowledges a later absolute snapshot only after its render completes' {
        $stream = [System.IO.MemoryStream]::new()
        $script:testConnection = [pscustomobject]@{ Stream = $stream; SessionId = 'session'; Endpoint = 'endpoint' }
        $script:testDeck = [pscustomobject]@{ Slides = @([pscustomobject]@{ Content = '# Sanitized' }); SourcePath = '/tmp/deck.md' }
        $script:initial = [pscustomobject]@{ slideIndex = 0; visibleBulletCounts = @(0) }
        $script:later = [pscustomobject]@{ slideIndex = 0; visibleBulletCounts = @(1) }
        $script:messages = @(
            [pscustomobject]@{ messageType = 'connectionAccepted'; revision = 0; payload = @{} },
            [pscustomobject]@{ messageType = 'presentation'; revision = 0; payload = $script:testDeck },
            [pscustomobject]@{ messageType = 'navigationSnapshot'; revision = 0; payload = $script:initial },
            [pscustomobject]@{ messageType = 'navigationSnapshot'; revision = 4; payload = $script:later }
        )
        $script:renderedRevision = $null
        $script:ackSent = $false

        Mock Start-DeckAudienceConnection { [pscustomobject]@{} }
        Mock Complete-DeckAudienceConnection { $script:testConnection }
        Mock Start-DeckProtocolRead { [pscustomobject]@{} }
        Mock Complete-DeckProtocolRead { $script:messages[0]; $script:messages = @($script:messages | Select-Object -Skip 1) }
        Mock Show-DeckAudienceSnapshot { $script:renderedRevision = if ($Snapshot -eq $script:later) { 4 } else { 0 } }
        Mock Get-DeckAudienceAction { if ($script:ackSent) { 'Exit' } else { 'None' } }
        Mock Write-DeckProtocolMessageAsync {
            if ($Revision -eq 4) {
                $script:renderedRevision | Should -Be 4
                $script:ackSent = $true
            }
            [System.Threading.Tasks.Task]::CompletedTask
        }
        Mock Write-Host { }

        Start-DeckAudience -SessionId 'session' -Endpoint 'endpoint'

        Should -Invoke Write-DeckProtocolMessageAsync -Times 1 -Exactly -ParameterFilter {
            $MessageType -eq 'renderComplete' -and $Revision -eq 4 -and $SessionId -eq 'session'
        }
    }
}
