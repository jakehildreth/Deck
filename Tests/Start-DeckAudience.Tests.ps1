BeforeAll {
    . "$PSScriptRoot/../Private/Get-DeckPresenterAction.ps1"
    . "$PSScriptRoot/../Private/Get-DeckAudienceAction.ps1"
    . "$PSScriptRoot/../Private/Start-DeckAudienceConnection.ps1"
    . "$PSScriptRoot/../Private/Complete-DeckAudienceConnection.ps1"
    . "$PSScriptRoot/../Private/Show-DeckAudienceSnapshot.ps1"
    . "$PSScriptRoot/../Private/Show-DeckAudienceGoodbye.ps1"
    . "$PSScriptRoot/../Private/Get-TerminalDimension.ps1"
    . "$PSScriptRoot/../Private/Test-DeckTerminalRenderingCapability.ps1"
    . "$PSScriptRoot/../Private/Test-DeckAudienceCapability.ps1"
    . "$PSScriptRoot/../Private/ConvertFrom-DeckMarkdown.ps1"
    . "$PSScriptRoot/../Private/Start-DeckProtocolRead.ps1"
    . "$PSScriptRoot/../Private/Complete-DeckProtocolRead.ps1"
    . "$PSScriptRoot/../Private/Write-DeckProtocolMessageAsync.ps1"
    . "$PSScriptRoot/../Private/Start-DeckAudience.ps1"
    Mock Test-DeckAudienceCapability { }
}

Describe 'Audience CLI integration' -Tag 'Integration' {
    It 'Rejects unsupported audience capabilities before connecting' {
        Mock Test-DeckAudienceCapability {
            $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                [System.InvalidOperationException]::new('Audience ANSI rendering unavailable'),
                'AudienceTerminalUnsupported',
                [System.Management.Automation.ErrorCategory]::InvalidOperation,
                $Host
            )
            $PSCmdlet.ThrowTerminatingError($errorRecord)
        }
        Mock Start-DeckAudienceConnection { throw 'Connection attempted before capability validation' }

        { Start-DeckAudience -SessionId 'session' -Endpoint 'endpoint' } |
            Should -Throw -ErrorId 'AudienceTerminalUnsupported'
        Should -Invoke Start-DeckAudienceConnection -Times 0 -Exactly
    }

    It 'Previews audience startup without connecting or processing input' {
        Mock Start-DeckAudienceConnection { }
        Mock Get-DeckAudienceAction { }
        Mock Write-Host { }

        Start-DeckAudience -SessionId 'session' -Endpoint 'endpoint' -WhatIf

        Should -Invoke Start-DeckAudienceConnection -Times 0 -Exactly
        Should -Invoke Get-DeckAudienceAction -Times 0 -Exactly
        Should -Invoke Write-Host -Times 0 -Exactly
    }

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
        Should -Invoke Write-Host -Times 0 -Exactly -ParameterFilter { $Object -eq 'Goodbye! ' }
    }

    It 'Shows the goodbye screen when the presenter disconnects' {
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
                throw [System.IO.IOException]::new('Presenter disconnected')
            }
        }
        Mock Show-DeckAudienceSnapshot { }
        Mock Get-DeckAudienceAction { 'None' }
        Mock Get-TerminalDimension { @{ Width = 20; Height = 5 } }
        Mock Write-DeckProtocolMessageAsync { [System.Threading.Tasks.Task]::CompletedTask }
        Mock Write-Host { }

        Start-DeckAudience -SessionId 'session' -Endpoint 'endpoint'

        Should -Invoke Write-Host -Times 1 -Exactly -ParameterFilter { $Object -eq 'Goodbye! ' }
        Should -Invoke Write-Host -Times 1 -Exactly -ParameterFilter { $Object -eq '<3' -and $ForegroundColor -eq 'Magenta' }
    }

    It 'Reads the presenter handshake while the audience hello write is pending' {
        $stream = [System.IO.MemoryStream]::new()
        $helloWrite = [System.Threading.Tasks.TaskCompletionSource]::new()
        $pending = [pscustomobject]@{
            Stage = 'Hello'
            Client = $stream
            SessionId = 'session'
            Endpoint = 'endpoint'
            WriteTask = $helloWrite.Task
        }
        $script:testDeck = [pscustomobject]@{ Slides = @([pscustomobject]@{ Content = '# Sanitized' }); SourcePath = '/tmp/deck.md' }
        $script:testSnapshot = [pscustomobject]@{ slideIndex = 0; visibleBulletCounts = @(0) }
        $script:messages = @(
            [pscustomobject]@{ messageType = 'connectionAccepted'; revision = 0; payload = @{} },
            [pscustomobject]@{ messageType = 'presentation'; revision = 0; payload = $script:testDeck },
            [pscustomobject]@{ messageType = 'navigationSnapshot'; revision = 0; payload = $script:testSnapshot }
        )
        $script:renderCount = 0
        $script:ackSent = $false
        $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()

        Mock Start-DeckAudienceConnection { $pending }
        Mock Start-DeckProtocolRead { [pscustomobject]@{} }
        Mock Complete-DeckProtocolRead {
            if ($script:messages.Count -eq 0) { return $null }
            $script:messages[0]
            $script:messages = @($script:messages | Select-Object -Skip 1)
        }
        Mock Show-DeckAudienceSnapshot { $script:renderCount++ }
        Mock Get-DeckAudienceAction {
            if ($script:ackSent -or $stopwatch.ElapsedMilliseconds -ge 2000) { 'Exit' } else { 'None' }
        }
        Mock Write-DeckProtocolMessageAsync { $script:ackSent = $true; [System.Threading.Tasks.Task]::CompletedTask }
        Mock Write-Host { }

        Start-DeckAudience -SessionId 'session' -Endpoint 'endpoint'

        $script:renderCount | Should -Be 1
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
        Should -Invoke Write-Host -Times 0 -Exactly -ParameterFilter { $Object -eq 'Goodbye! ' }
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
        Mock Write-Warning { }

        { Start-DeckAudience -SessionId 'session' -Endpoint 'endpoint' } |
            Should -Throw '*Fatal render failure*'
        $script:renderErrorSent | Should -Be $true
        Should -Invoke Write-Warning -ParameterFilter { $Message -eq 'Audience render error: Fatal render failure' }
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
        Mock Write-Warning { }

        Start-DeckAudience -SessionId 'session' -Endpoint 'endpoint'

        $script:frames.Type | Should -Be @('renderError', 'renderComplete')
        $script:frames[0].Revision | Should -Be 0
        $script:frames[1].Revision | Should -Be 4
        $script:renderCalls | Should -Be 2
        Should -Invoke Write-Warning -ParameterFilter { $Message -eq 'Audience render error: Recoverable render failure' }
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

    It 'Rerenders the latest snapshot after an audience-only resize and acknowledges the same revision' {
        $stream = [System.IO.MemoryStream]::new()
        $script:testConnection = [pscustomobject]@{ Stream = $stream; SessionId = 'session'; Endpoint = 'endpoint' }
        $script:testDeck = [pscustomobject]@{ Slides = @([pscustomobject]@{ Content = '# Sanitized' }); SourcePath = '/tmp/deck.md' }
        $script:testSnapshot = [pscustomobject]@{ slideIndex = 0; visibleBulletCounts = @(1) }
        $script:messages = @(
            [pscustomobject]@{ messageType = 'connectionAccepted'; revision = 0; payload = @{} },
            [pscustomobject]@{ messageType = 'presentation'; revision = 0; payload = $script:testDeck },
            [pscustomobject]@{ messageType = 'navigationSnapshot'; revision = 4; payload = $script:testSnapshot }
        )
        $script:renderCalls = 0
        $script:dimensionCalls = 0
        $script:actionCalls = 0
        $script:resizeAckSent = $false
        $script:frames = @()

        Mock Start-DeckAudienceConnection { [pscustomobject]@{} }
        Mock Complete-DeckAudienceConnection { $script:testConnection }
        Mock Start-DeckProtocolRead { [pscustomobject]@{} }
        Mock Complete-DeckProtocolRead {
            if ($script:messages.Count -gt 0) {
                $script:messages[0]
                $script:messages = @($script:messages | Select-Object -Skip 1)
            } else {
                $null
            }
        }
        Mock Show-DeckAudienceSnapshot {
            $script:renderCalls++
            $Snapshot | Should -Be $script:testSnapshot
        }
        Mock Get-TerminalDimension {
            $script:dimensionCalls++
            if ($script:dimensionCalls -eq 1) {
                @{ Width = 100; Height = 29 }
            } else {
                @{ Width = 80; Height = 23 }
            }
        }
        Mock Get-DeckAudienceAction {
            $script:actionCalls++
            if ($script:resizeAckSent -or $script:actionCalls -gt 20) { 'Exit' } else { 'None' }
        }
        Mock Write-DeckProtocolMessageAsync {
            $script:frames += [pscustomobject]@{ Type = $MessageType; Revision = $Revision }
            if ($script:frames.Count -eq 2 -and $MessageType -eq 'renderComplete' -and $Revision -eq 4) {
                $script:resizeAckSent = $true
            }
            [System.Threading.Tasks.Task]::CompletedTask
        }
        Mock Write-Host { }

        Start-DeckAudience -SessionId 'session' -Endpoint 'endpoint'

        $script:renderCalls | Should -Be 2
        $script:frames.Type | Should -Be @('renderComplete', 'renderComplete')
        $script:frames.Revision | Should -Be @(4, 4)
        $script:dimensionCalls | Should -BeGreaterThan 0
    }

    It 'Reports a nonfatal resize render error for the current revision without acknowledging it' {
        $stream = [System.IO.MemoryStream]::new()
        $script:testConnection = [pscustomobject]@{ Stream = $stream; SessionId = 'session'; Endpoint = 'endpoint' }
        $script:testDeck = [pscustomobject]@{ Slides = @([pscustomobject]@{ Content = '# Sanitized' }); SourcePath = '/tmp/deck.md' }
        $script:testSnapshot = [pscustomobject]@{ slideIndex = 0; visibleBulletCounts = @(1) }
        $script:messages = @(
            [pscustomobject]@{ messageType = 'connectionAccepted'; revision = 0; payload = @{} },
            [pscustomobject]@{ messageType = 'presentation'; revision = 0; payload = $script:testDeck },
            [pscustomobject]@{ messageType = 'navigationSnapshot'; revision = 4; payload = $script:testSnapshot }
        )
        $script:renderCalls = 0
        $script:dimensionCalls = 0
        $script:actionCalls = 0
        $script:resizeErrorSent = $false
        $script:frames = @()

        Mock Start-DeckAudienceConnection { [pscustomobject]@{} }
        Mock Complete-DeckAudienceConnection { $script:testConnection }
        Mock Start-DeckProtocolRead { [pscustomobject]@{} }
        Mock Complete-DeckProtocolRead {
            if ($script:messages.Count -gt 0) {
                $script:messages[0]
                $script:messages = @($script:messages | Select-Object -Skip 1)
            } else {
                $null
            }
        }
        Mock Show-DeckAudienceSnapshot {
            $script:renderCalls++
            if ($script:renderCalls -eq 2) {
                throw [System.InvalidOperationException]::new('Resize render failed')
            }
        }
        Mock Get-TerminalDimension {
            $script:dimensionCalls++
            if ($script:dimensionCalls -eq 1) {
                @{ Width = 100; Height = 29 }
            } else {
                @{ Width = 80; Height = 23 }
            }
        }
        Mock Get-DeckAudienceAction {
            $script:actionCalls++
            if ($script:resizeErrorSent -or $script:actionCalls -gt 20) { 'Exit' } else { 'None' }
        }
        Mock Write-DeckProtocolMessageAsync {
            $script:frames += [pscustomobject]@{ Type = $MessageType; Revision = $Revision }
            if ($MessageType -eq 'renderError' -and $Revision -eq 4) {
                $script:resizeErrorSent = $true
            }
            [System.Threading.Tasks.Task]::CompletedTask
        }
        Mock Write-Host { }
        Mock Write-Warning { }

        Start-DeckAudience -SessionId 'session' -Endpoint 'endpoint'

        $script:renderCalls | Should -Be 2
        $script:frames.Type | Should -Be @('renderComplete', 'renderError')
        $script:frames.Revision | Should -Be @(4, 4)
        Should -Invoke Write-Warning -ParameterFilter { $Message -eq 'Audience render error: Resize render failed' }
    }
}
