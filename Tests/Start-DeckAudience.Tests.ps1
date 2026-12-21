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

    It 'Retries an initial connection failure before accepting the audience' {
        $stream = [System.IO.MemoryStream]::new()
        $script:testConnection = [pscustomobject]@{ Stream = $stream; SessionId = 'session'; Endpoint = 'endpoint' }
        $script:testDeck = [pscustomobject]@{ Slides = @([pscustomobject]@{ Content = '# Sanitized' }); SourcePath = '/tmp/deck.md' }
        $script:testSnapshot = [pscustomobject]@{ slideIndex = 0; visibleBulletCounts = @(0) }
        $script:messages = @(
            [pscustomobject]@{ messageType = 'connectionAccepted'; revision = 0; payload = @{} },
            [pscustomobject]@{ messageType = 'presentation'; revision = 0; payload = $script:testDeck },
            [pscustomobject]@{ messageType = 'navigationSnapshot'; revision = 0; payload = $script:testSnapshot }
        )
        $script:startCalls = 0
        $script:completeCalls = 0
        $script:ackSent = $false
        Mock Start-DeckAudienceConnection {
            $script:startCalls++
            [pscustomobject]@{ Client = [System.IO.MemoryStream]::new() }
        }
        Mock Complete-DeckAudienceConnection {
            $script:completeCalls++
            if ($script:completeCalls -eq 1) {
                $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                    [System.IO.IOException]::new('No listener yet'),
                    'DeckAudienceConnectionFailed',
                    [System.Management.Automation.ErrorCategory]::ConnectionError,
                    'endpoint'
                )
                $PSCmdlet.ThrowTerminatingError($errorRecord)
            }
            $script:testConnection
        }
        Mock Start-DeckProtocolRead { [pscustomobject]@{} }
        Mock Complete-DeckProtocolRead { $script:messages[0]; $script:messages = @($script:messages | Select-Object -Skip 1) }
        Mock Show-DeckAudienceSnapshot { }
        Mock Get-DeckAudienceAction { if ($script:ackSent) { 'Exit' } else { 'None' } }
        Mock Write-DeckProtocolMessageAsync { $script:ackSent = $true; [System.Threading.Tasks.Task]::CompletedTask }
        Mock Write-Host { }

        Start-DeckAudience -SessionId 'session' -Endpoint 'endpoint'

        $script:startCalls | Should -Be 2
        $script:completeCalls | Should -Be 2
    }

    It 'Returns an error outcome for an audience protocol failure' {
        $stream = [System.IO.MemoryStream]::new()
        $script:testConnection = [pscustomobject]@{ Stream = $stream; SessionId = 'session'; Endpoint = 'endpoint' }
        $script:testDeck = [pscustomobject]@{ Slides = @([pscustomobject]@{ Content = '# Sanitized' }); SourcePath = '/tmp/deck.md' }
        $script:testSnapshot = [pscustomobject]@{ slideIndex = 0; visibleBulletCounts = @(0) }
        $script:messages = @(
            [pscustomobject]@{ messageType = 'connectionAccepted'; revision = 0; payload = @{} },
            [pscustomobject]@{ messageType = 'presentation'; revision = 0; payload = $script:testDeck },
            [pscustomobject]@{ messageType = 'navigationSnapshot'; revision = 0; payload = $script:testSnapshot }
        )
        $script:readCalls = 0
        Mock Start-DeckAudienceConnection { [pscustomobject]@{} }
        Mock Complete-DeckAudienceConnection { $script:testConnection }
        Mock Start-DeckProtocolRead { [pscustomobject]@{} }
        Mock Complete-DeckProtocolRead {
            $script:readCalls++
            if ($script:readCalls -le 3) {
                $script:messages[$script:readCalls - 1]
            } else {
                $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                    [System.IO.InvalidDataException]::new('Malformed audience frame'),
                    'DeckProtocolMalformedJson',
                    [System.Management.Automation.ErrorCategory]::InvalidData,
                    $null
                )
                $PSCmdlet.ThrowTerminatingError($errorRecord)
            }
        }
        Mock Show-DeckAudienceSnapshot { }
        Mock Get-DeckAudienceAction { if ($script:readCalls -ge 4) { 'Exit' } else { 'None' } }
        Mock Write-DeckProtocolMessageAsync { [System.Threading.Tasks.Task]::CompletedTask }
        Mock Write-Host { }

        { Start-DeckAudience -SessionId 'session' -Endpoint 'endpoint' } |
            Should -Throw '*Malformed audience frame*'
    }

    It 'Returns an error outcome for a fatal audience render failure' {
        $stream = [System.IO.MemoryStream]::new()
        $script:testConnection = [pscustomobject]@{ Stream = $stream; SessionId = 'session'; Endpoint = 'endpoint' }
        $script:testDeck = [pscustomobject]@{ Slides = @([pscustomobject]@{ Content = '# Sanitized' }); SourcePath = '/tmp/deck.md' }
        $script:testSnapshot = [pscustomobject]@{ slideIndex = 0; visibleBulletCounts = @(0) }
        $script:messages = @(
            [pscustomobject]@{ messageType = 'connectionAccepted'; revision = 0; payload = @{} },
            [pscustomobject]@{ messageType = 'presentation'; revision = 0; payload = $script:testDeck },
            [pscustomobject]@{ messageType = 'navigationSnapshot'; revision = 0; payload = $script:testSnapshot }
        )
        $script:renderErrorSent = $false
        Mock Start-DeckAudienceConnection { [pscustomobject]@{} }
        Mock Complete-DeckAudienceConnection { $script:testConnection }
        Mock Start-DeckProtocolRead { [pscustomobject]@{} }
        Mock Complete-DeckProtocolRead { $script:messages[0]; $script:messages = @($script:messages | Select-Object -Skip 1) }
        Mock Show-DeckAudienceSnapshot { throw [System.IO.IOException]::new('Fatal render failure') }
        Mock Get-DeckAudienceAction { if ($script:renderErrorSent) { 'Exit' } else { 'None' } }
        Mock Write-DeckProtocolMessageAsync {
            if ($MessageType -eq 'renderError') { $script:renderErrorSent = $true }
            [System.Threading.Tasks.Task]::CompletedTask
        }
        Mock Write-Host { }

        { Start-DeckAudience -SessionId 'session' -Endpoint 'endpoint' } |
            Should -Throw '*Fatal render failure*'
        $script:renderErrorSent | Should -Be $true
    }

    It 'Reports a nonfatal render error and recovers on a later snapshot' {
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
        $script:renderCalls = 0
        $script:ackSent = $false
        $script:frames = @()
        Mock Start-DeckAudienceConnection { [pscustomobject]@{} }
        Mock Complete-DeckAudienceConnection { $script:testConnection }
        Mock Start-DeckProtocolRead { [pscustomobject]@{} }
        Mock Complete-DeckProtocolRead { $script:messages[0]; $script:messages = @($script:messages | Select-Object -Skip 1) }
        Mock Show-DeckAudienceSnapshot {
            $script:renderCalls++
            if ($script:renderCalls -eq 1) { throw [System.InvalidOperationException]::new('Recoverable render failure') }
        }
        Mock Get-DeckAudienceAction { if ($script:ackSent) { 'Exit' } else { 'None' } }
        Mock Write-DeckProtocolMessageAsync {
            $script:frames += [pscustomobject]@{ Type = $MessageType; Revision = $Revision }
            if ($MessageType -eq 'renderComplete' -and $Revision -eq 4) { $script:ackSent = $true }
            [System.Threading.Tasks.Task]::CompletedTask
        }
        Mock Write-Host { }

        Start-DeckAudience -SessionId 'session' -Endpoint 'endpoint'

        $script:frames.Type | Should -Be @('renderError', 'renderComplete')
        $script:frames[0].Revision | Should -Be 0
        $script:frames[1].Revision | Should -Be 4
        $script:renderCalls | Should -Be 2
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
