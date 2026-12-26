BeforeAll {
    Import-Module PwshSpectreConsole -ErrorAction Stop
    . "$PSScriptRoot/../Private/Show-DeckAudienceInstruction.ps1"
    . "$PSScriptRoot/../Private/Test-DeckTerminalRenderingCapability.ps1"
    . "$PSScriptRoot/../Private/Test-DeckPresenterCapability.ps1"
    . "$PSScriptRoot/../Private/New-DeckPresenterSession.ps1"
    . "$PSScriptRoot/../Private/New-DeckPresenterListener.ps1"
    . "$PSScriptRoot/../Private/Close-DeckPresenterSession.ps1"
    . "$PSScriptRoot/../Private/ConvertTo-DeckSanitizedPresentation.ps1"
    . "$PSScriptRoot/../Private/ConvertTo-CodeBlockSegment.ps1"
    . "$PSScriptRoot/../Private/New-PresenterNavigationState.ps1"
    . "$PSScriptRoot/../Private/Get-DeckPresenterAction.ps1"
    . "$PSScriptRoot/../Private/Receive-DeckAudience.ps1"
    . "$PSScriptRoot/../Private/Update-PresenterNavigationState.ps1"
    . "$PSScriptRoot/../Private/Start-DeckProtocolRead.ps1"
    . "$PSScriptRoot/../Private/Complete-DeckProtocolRead.ps1"
    . "$PSScriptRoot/../Private/Update-DeckPresenterWrite.ps1"
    . "$PSScriptRoot/../Private/Update-DeckAudienceTimeout.ps1"
    . "$PSScriptRoot/../Private/Start-DeckPresenterHandshake.ps1"
    . "$PSScriptRoot/../Private/Complete-DeckPresenterHandshake.ps1"
    . "$PSScriptRoot/../Private/Invoke-DeckPresenterHandshakeError.ps1"
    . "$PSScriptRoot/../Private/Get-TerminalDimension.ps1"
    . "$PSScriptRoot/../Private/Show-DeckPresenterView.ps1"
    . "$PSScriptRoot/../Private/Start-DeckPresenter.ps1"
    Mock Test-DeckTerminalRenderingCapability { }
}

Describe 'Presenter startup' -Tag 'Integration' {
    It 'Accepts exactly the 77x17 minimum presenter terminal' {
        { Test-DeckPresenterCapability -Width 77 -Height 17 } | Should -Not -Throw
    }

    It 'Rejects a terminal below the minimum before creating an endpoint' {
        { Test-DeckPresenterCapability -Width 76 -Height 17 } |
            Should -Throw -ErrorId 'PresenterTerminalTooSmall,Test-DeckPresenterCapability'
        { Test-DeckPresenterCapability -Width 77 -Height 16 } |
            Should -Throw -ErrorId 'PresenterTerminalTooSmall,Test-DeckPresenterCapability'
    }

    It 'Cancels the initial audience wait without navigation or handshake and cleans the endpoint' {
        $listener = [pscustomobject]@{}
        $listener | Add-Member -MemberType ScriptMethod -Name WaitForConnectionAsync -Value {
            [System.Threading.Tasks.TaskCompletionSource]::new().Task
        }
        $script:testSession = [pscustomobject]@{
            SessionId = 'session-id'; PairingCode = '0042'
            Endpoint = '/tmp/deck-endpoint'
            Listener = $listener
        }
        $state = [pscustomobject]@{ SlideIndex = 0; VisibleBullets = [int[]]@(0); Revision = 0; NotesOffset = 0; AutoAdvanceDueAt = $null }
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
        Mock Set-Clipboard { }
        Mock Write-Host { }

        { Start-DeckPresenter -Presentation $presentation -StartSlide 1 } | Should -Not -Throw

        Should -Invoke Set-Clipboard -Times 0 -Exactly
        Should -Invoke Write-Host -ParameterFilter { $Object -eq 'Show-Deck -AudienceMode' }
        Should -Invoke Write-Host -ParameterFilter { $Object -eq '0042' -and $ForegroundColor -eq 'Cyan' }
        Should -Invoke Receive-DeckAudience -Times 0 -Exactly
        Should -Invoke Update-PresenterNavigationState -Times 0 -Exactly
        Should -Invoke New-PresenterNavigationState -Times 1 -Exactly -ParameterFilter { $ProgressiveBulletCounts.Count -eq 1 -and $ProgressiveBulletCounts[0] -eq 2 }
        Should -Invoke Close-DeckPresenterSession -Times 1 -Exactly -ParameterFilter { $Session -eq $script:testSession }
        Should -Invoke Write-Host -Times 0 -Exactly -ParameterFilter { $Object -match 'SessionId|Endpoint' }
    }

    It 'Cancels a pending initial asynchronous handshake without synchronous receive' {
        $listener = [System.IO.MemoryStream]::new()
        $listener | Add-Member -MemberType ScriptMethod -Name WaitForConnectionAsync -Value {
            [System.Threading.Tasks.Task]::CompletedTask
        }
        $script:testSession = [pscustomobject]@{ SessionId = 'session-id'; PairingCode = '0042'; Endpoint = '/tmp/deck-endpoint'; Listener = $listener }
        $state = [pscustomobject]@{
            SlideIndex = 0; VisibleBullets = [int[]]@(0); Revision = 0; NotesOffset = 0
            View = 'Slide'; Exiting = $false; AutoAdvanceDueAt = $null
        }
        $presentation = [pscustomobject]@{
            Settings = @{ autoAdvance = 0 }
            Slides = @([pscustomobject]@{ Content = '# Slide'; Notes = ''; Overrides = @{} })
            SourcePath = '/tmp/deck.md'
        }

        Mock New-DeckPresenterSession { $script:testSession }
        Mock Close-DeckPresenterSession { }
        Mock ConvertTo-DeckSanitizedPresentation { [pscustomobject]@{ Slides = @() } }
        Mock New-PresenterNavigationState { $state }
        Mock Get-DeckPresenterAction { 'Exit' }
        Mock Receive-DeckAudience { throw 'Synchronous initial handshake was used' }
        Mock Start-DeckPresenterHandshake { [pscustomobject]@{ Snapshot = $null; Revision = 0 } }
        Mock Complete-DeckPresenterHandshake { $null }
        Mock Write-Host { }

        { Start-DeckPresenter -Presentation $presentation -StartSlide 1 } | Should -Not -Throw

        Should -Invoke Receive-DeckAudience -Times 0 -Exactly
        Should -Invoke Start-DeckPresenterHandshake -Times 1 -Exactly
        Should -Invoke Complete-DeckPresenterHandshake -Times 1 -Exactly
        Should -Invoke Close-DeckPresenterSession -Times 1 -Exactly
    }

    It 'Starts the initial auto-advance deadline only after the first presenter render' {
        $listener = [System.IO.MemoryStream]::new()
        $listener | Add-Member -MemberType ScriptMethod -Name WaitForConnectionAsync -Value {
            [System.Threading.Tasks.Task]::CompletedTask
        }
        $script:testSession = [pscustomobject]@{ SessionId = 'session-id'; PairingCode = '0042'; Endpoint = '/tmp/deck-endpoint'; Listener = $listener }
        $state = [pscustomobject]@{
            SlideIndex = 0; VisibleBullets = [int[]]@(0); Revision = 0; NotesOffset = 0
            View = 'Slide'; Exiting = $false; AutoAdvanceDueAt = [DateTimeOffset]::Parse('2025-01-01T00:00:00Z')
        }
        $presentation = [pscustomobject]@{
            Settings = @{ autoAdvance = 1000 }
            Slides = @([pscustomobject]@{ Content = '# Slide'; Notes = ''; Overrides = @{} })
            SourcePath = '/tmp/deck.md'
        }
        $script:actions = @('None', 'Exit')
        $script:dueAtHandshake = 'unset'
        $script:dueAtFirstRender = 'unset'
        $clock = { [DateTimeOffset]::Parse('2026-01-01T00:00:00Z') }

        Mock Test-DeckPresenterCapability { }
        Mock New-DeckPresenterSession { $script:testSession }
        Mock Close-DeckPresenterSession { }
        Mock ConvertTo-DeckSanitizedPresentation { [pscustomobject]@{ Slides = @() } }
        Mock New-PresenterNavigationState { $state }
        Mock Get-DeckPresenterAction { $script:actions[0]; $script:actions = @($script:actions | Select-Object -Skip 1) }
        Mock Start-DeckPresenterHandshake { $script:dueAtHandshake = $state.AutoAdvanceDueAt; [pscustomobject]@{ Snapshot = $null; Revision = 0 } }
        Mock Complete-DeckPresenterHandshake { [pscustomobject]@{ Status = 'Ready' } }
        Mock Start-DeckProtocolRead { [pscustomobject]@{} }
        Mock Complete-DeckProtocolRead { $null }
        Mock Update-DeckPresenterWrite { }
        Mock Get-TerminalDimension { [pscustomobject]@{ Width = 100; Height = 29 } }
        Mock Show-DeckPresenterView { $script:dueAtFirstRender = $state.AutoAdvanceDueAt; $null }
        Mock Update-PresenterNavigationState {
            if ($Action -eq 'Exit') { $State.Exiting = $true }
            $State
        }
        Mock Write-Host { }

        Start-DeckPresenter -Presentation $presentation -StartSlide 1 -Clock $clock

        $script:dueAtHandshake | Should -BeNullOrEmpty
        $script:dueAtFirstRender | Should -BeNullOrEmpty
        $state.AutoAdvanceDueAt | Should -Be ([DateTimeOffset]::Parse('2026-01-01T00:00:01Z'))
        Should -Invoke Show-DeckPresenterView -ParameterFilter { $PairingCode -eq '0042' }
    }

    It 'Preserves the full initial delay when Help is the first action' {
        $listener = [System.IO.MemoryStream]::new()
        $listener | Add-Member -MemberType ScriptMethod -Name WaitForConnectionAsync -Value {
            [System.Threading.Tasks.Task]::CompletedTask
        }
        $script:testSession = [pscustomobject]@{ SessionId = 'session-id'; PairingCode = '0042'; Endpoint = '/tmp/deck-endpoint'; Listener = $listener }
        $state = [pscustomobject]@{
            SlideIndex = 0; VisibleBullets = [int[]]@(0); Revision = 0; NotesOffset = 0
            View = 'Slide'; Exiting = $false; AutoAdvanceDueAt = $null
        }
        $presentation = [pscustomobject]@{
            Settings = @{ autoAdvance = 1000 }
            Slides = @([pscustomobject]@{ Content = '# Slide'; Notes = ''; Overrides = @{} })
            SourcePath = '/tmp/deck.md'
        }
        $script:actions = @('Help', 'Key', 'Exit')
        $script:renderedViews = @()
        $script:dueAtHelp = 'unset'
        $clock = { [DateTimeOffset]::Parse('2026-01-01T00:00:00Z') }

        Mock New-DeckPresenterSession { $script:testSession }
        Mock Close-DeckPresenterSession { }
        Mock ConvertTo-DeckSanitizedPresentation { [pscustomobject]@{ Slides = @() } }
        Mock New-PresenterNavigationState { $state }
        Mock Get-DeckPresenterAction { $script:actions[0]; $script:actions = @($script:actions | Select-Object -Skip 1) }
        Mock Start-DeckPresenterHandshake { [pscustomobject]@{ Snapshot = $null; Revision = 0 } }
        Mock Complete-DeckPresenterHandshake { [pscustomobject]@{ Status = 'Ready' } }
        Mock Start-DeckProtocolRead { [pscustomobject]@{} }
        Mock Complete-DeckProtocolRead { $null }
        Mock Update-DeckPresenterWrite { }
        Mock Get-TerminalDimension { [pscustomobject]@{ Width = 100; Height = 29 } }
        Mock Show-DeckPresenterView {
            $script:renderedViews += $State.View
            if ($State.View -eq 'Help') { $script:dueAtHelp = $State.AutoAdvanceDueAt }
            $null
        }
        Mock Update-PresenterNavigationState {
            if ($Action -eq 'Help') { $State.View = 'Help' }
            if ($Action -eq 'Key') { $State.View = 'Slide' }
            if ($Action -eq 'Exit') { $State.Exiting = $true }
            $State
        }
        Mock Write-Host { }

        Start-DeckPresenter -Presentation $presentation -StartSlide 1 -Clock $clock

        $script:renderedViews | Should -Be @('Help', 'Slide')
        $script:dueAtHelp | Should -BeNullOrEmpty
        $state.AutoAdvanceDueAt | Should -Be ([DateTimeOffset]::Parse('2026-01-01T00:00:01Z'))
    }

    It 'Keeps the presenter available after an initial handshake rejection' {
        $script:listenerCount = 0
        $script:receiveCalls = 0
        $script:testSession = [pscustomobject]@{ SessionId = 'session-id'; PairingCode = '0042'; Endpoint = '/tmp/deck-endpoint'; Listener = $null }
        $script:testSession.Listener = [System.IO.MemoryStream]::new()
        $script:testSession.Listener | Add-Member -MemberType ScriptMethod -Name WaitForConnectionAsync -Value { [System.Threading.Tasks.Task]::CompletedTask }
        $state = [pscustomobject]@{ SlideIndex = 0; VisibleBullets = [int[]]@(0); Revision = 0; NotesOffset = 0; View = 'Slide'; Exiting = $false; AutoAdvanceDueAt = $null }
        $presentation = [pscustomobject]@{
            Settings = @{ autoAdvance = 0 }
            Slides = @([pscustomobject]@{ Content = '# Slide'; Notes = ''; Overrides = @{} })
            SourcePath = '/tmp/deck.md'
        }
        $script:actions = @('None', 'Exit')

        Mock New-DeckPresenterSession { $script:testSession }
        Mock New-DeckPresenterListener {
            $script:listenerCount++
            $listener = [System.IO.MemoryStream]::new()
            $listener | Add-Member -MemberType ScriptMethod -Name WaitForConnectionAsync -Value { [System.Threading.Tasks.Task]::CompletedTask }
            $listener
        }
        Mock Close-DeckPresenterSession { }
        Mock ConvertTo-DeckSanitizedPresentation { [pscustomobject]@{ Slides = @() } }
        Mock New-PresenterNavigationState { $state }
        Mock Start-DeckPresenterHandshake { [pscustomobject]@{ Snapshot = $null; Revision = 0 } }
        Mock Complete-DeckPresenterHandshake {
            $script:receiveCalls++
            if ($script:receiveCalls -eq 1) {
                return [pscustomobject]@{ Status = 'Rejected'; Reason = 'Bad initial hello' }
            }
            [pscustomobject]@{ Status = 'Ready' }
        }
        Mock Get-DeckPresenterAction { $script:actions[0]; $script:actions = @($script:actions | Select-Object -Skip 1) }
        Mock Start-DeckProtocolRead { [pscustomobject]@{} }
        Mock Complete-DeckProtocolRead { $null }
        Mock Update-DeckPresenterWrite { }
        Mock Get-TerminalDimension { [pscustomobject]@{ Width = 100; Height = 29 } }
        Mock Show-DeckPresenterView { $null }
        Mock Update-PresenterNavigationState { if ($Action -eq 'Exit') { $State.Exiting = $true }; $State }
        Mock Write-Host { }
        Mock Write-Warning { }

        { Start-DeckPresenter -Presentation $presentation -StartSlide 1 } | Should -Not -Throw

        $script:receiveCalls | Should -Be 2
        $script:listenerCount | Should -Be 1
        Should -Invoke Write-Warning -ParameterFilter { $Message -eq 'Run Show-Deck -AudienceMode and enter code 0042 to connect.' }
        Should -Invoke Close-DeckPresenterSession -Exactly 1
    }

    It 'Continues navigation while reconnect handshake IO is pending' {
        $script:receiveCalls = 0
        $script:handshakeCalls = 0
        $script:testSession = [pscustomobject]@{ SessionId = 'session-id'; PairingCode = '0042'; Endpoint = '/tmp/deck-endpoint'; Listener = $null }
        $script:testSession.Listener = [System.IO.MemoryStream]::new()
        $script:testSession.Listener | Add-Member -MemberType ScriptMethod -Name WaitForConnectionAsync -Value { [System.Threading.Tasks.Task]::CompletedTask }
        $state = [pscustomobject]@{ SlideIndex = 0; VisibleBullets = [int[]]@(0); Revision = 0; NotesOffset = 0; View = 'Slide'; Exiting = $false; AutoAdvanceDueAt = $null }
        $presentation = [pscustomobject]@{
            Settings = @{ autoAdvance = 0 }
            Slides = @([pscustomobject]@{ Content = '# Slide'; Notes = ''; Overrides = @{} })
            SourcePath = '/tmp/deck.md'
        }
        $script:actions = @('None', 'Next', 'Next', 'Exit')
        $script:readCalls = 0

        Mock New-DeckPresenterSession { $script:testSession }
        Mock New-DeckPresenterListener {
            $listener = [System.IO.MemoryStream]::new()
            $listener | Add-Member -MemberType ScriptMethod -Name WaitForConnectionAsync -Value { [System.Threading.Tasks.Task]::CompletedTask }
            $listener
        }
        Mock Close-DeckPresenterSession { }
        Mock ConvertTo-DeckSanitizedPresentation { [pscustomobject]@{ Slides = @() } }
        Mock New-PresenterNavigationState { $state }
        Mock Receive-DeckAudience { $script:receiveCalls++; throw 'Synchronous handshake was used' }
        Mock Start-DeckPresenterHandshake { $script:handshakeCalls++; [pscustomobject]@{ Snapshot = $null; Revision = 0 } }
        Mock Complete-DeckPresenterHandshake {
            if ($script:handshakeCalls -eq 1) {
                return [pscustomobject]@{ Status = 'Ready' }
            }
            $null
        }
        Mock Get-DeckPresenterAction {
            if ($script:actions.Count -eq 0) { return 'Exit' }
            $script:actions[0]
            $script:actions = @($script:actions | Select-Object -Skip 1)
        }
        Mock Start-DeckProtocolRead { [pscustomobject]@{} }
        Mock Complete-DeckProtocolRead {
            $script:readCalls++
            if ($script:readCalls -eq 1) { throw [System.IO.IOException]::new('Audience disconnected') }
            $null
        }
        Mock Update-DeckPresenterWrite { }
        Mock Get-TerminalDimension { [pscustomobject]@{ Width = 100; Height = 29 } }
        Mock Show-DeckPresenterView { $null }
        Mock Update-PresenterNavigationState {
            if ($Action -eq 'Next') { $State.Revision++ }
            if ($Action -eq 'Exit') { $State.Exiting = $true }
            $State
        }
        Mock Write-Host { }
        Mock Write-Warning { }

        { Start-DeckPresenter -Presentation $presentation -StartSlide 1 } | Should -Not -Throw

        $state.Revision | Should -Be 2
        $script:handshakeCalls | Should -Be 2
        $script:receiveCalls | Should -Be 0
        Should -Invoke Write-Warning -ParameterFilter { $Message -eq 'Run Show-Deck -AudienceMode and enter code 0042 to reconnect.' }
    }

    It 'Preserves unexpected initial handshake failures' {
        $listener = [System.IO.MemoryStream]::new()
        $listener | Add-Member -MemberType ScriptMethod -Name WaitForConnectionAsync -Value { [System.Threading.Tasks.Task]::CompletedTask }
        $script:testSession = [pscustomobject]@{ SessionId = 'session-id'; PairingCode = '0042'; Endpoint = '/tmp/deck-endpoint'; Listener = $listener }
        $state = [pscustomobject]@{ SlideIndex = 0; VisibleBullets = [int[]]@(0); Revision = 0; NotesOffset = 0; View = 'Slide'; Exiting = $false; AutoAdvanceDueAt = $null }
        $presentation = [pscustomobject]@{
            Settings = @{ autoAdvance = 0 }
            Slides = @([pscustomobject]@{ Content = '# Slide'; Notes = ''; Overrides = @{} })
            SourcePath = '/tmp/deck.md'
        }

        Mock New-DeckPresenterSession { $script:testSession }
        Mock New-DeckPresenterListener { throw 'Initial handshake retry must not occur' }
        Mock Close-DeckPresenterSession { }
        Mock ConvertTo-DeckSanitizedPresentation { [pscustomobject]@{ Slides = @() } }
        Mock New-PresenterNavigationState { $state }
        Mock Start-DeckPresenterHandshake { [pscustomobject]@{ Snapshot = $null; Revision = 0 } }
        Mock Complete-DeckPresenterHandshake {
            $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                [System.InvalidOperationException]::new('Unexpected initial handshake failure'),
                'UnexpectedInitialHandshakeFailure',
                [System.Management.Automation.ErrorCategory]::InvalidOperation,
                'session-id'
            )
            $PSCmdlet.ThrowTerminatingError($errorRecord)
        }
        Mock Write-Host { }

        { Start-DeckPresenter -Presentation $presentation -StartSlide 1 } |
            Should -Throw -ErrorId 'UnexpectedInitialHandshakeFailure,Start-DeckPresenter'
        Should -Invoke Complete-DeckPresenterHandshake -Exactly 1
        Should -Invoke New-DeckPresenterListener -Times 0 -Exactly
    }

    It 'Disposes a secondary listener when starting its wait fails' {
        $primaryName = "p$([guid]::NewGuid().ToString('N').Substring(0, 8))"
        $secondaryName = "s$([guid]::NewGuid().ToString('N').Substring(0, 8))"
        $options = [System.IO.Pipes.PipeOptions]::CurrentUserOnly -bor [System.IO.Pipes.PipeOptions]::Asynchronous
        $primary = [System.IO.Pipes.NamedPipeServerStream]::new($primaryName, [System.IO.Pipes.PipeDirection]::InOut, 1, [System.IO.Pipes.PipeTransmissionMode]::Byte, $options)
        $secondary = [System.IO.Pipes.NamedPipeServerStream]::new($secondaryName, [System.IO.Pipes.PipeDirection]::InOut, 1, [System.IO.Pipes.PipeTransmissionMode]::Byte, $options)
        $script:secondaryDisposeCalls = 0
        $primary | Add-Member -Force -MemberType ScriptMethod -Name WaitForConnectionAsync -Value { [System.Threading.Tasks.Task]::CompletedTask }
        $secondary | Add-Member -Force -MemberType ScriptMethod -Name WaitForConnectionAsync -Value { throw [System.InvalidOperationException]::new('Secondary wait failed') }
        $secondary | Add-Member -Force -MemberType ScriptMethod -Name Dispose -Value {
            $script:secondaryDisposeCalls++
            [System.IO.Pipes.NamedPipeServerStream].GetMethod('Dispose', [Type[]]@()).Invoke($this, @())
        }
        $script:testSession = [pscustomobject]@{ SessionId = 'session-id'; PairingCode = '0042'; Endpoint = '/tmp/deck-endpoint'; Listener = $primary }
        $state = [pscustomobject]@{ SlideIndex = 0; VisibleBullets = [int[]]@(0); Revision = 0; NotesOffset = 0; View = 'Slide'; Exiting = $false; AutoAdvanceDueAt = $null }
        $presentation = [pscustomobject]@{
            Settings = @{ autoAdvance = 0 }
            Slides = @([pscustomobject]@{ Content = '# Slide'; Notes = ''; Overrides = @{} })
            SourcePath = '/tmp/deck.md'
        }
        $script:actions = @('None', 'Exit')

        Mock New-DeckPresenterSession { $script:testSession }
        Mock New-DeckPresenterListener { $secondary }
        Mock Close-DeckPresenterSession { }
        Mock ConvertTo-DeckSanitizedPresentation { [pscustomobject]@{ Slides = @() } }
        Mock New-PresenterNavigationState { $state }
        Mock Start-DeckPresenterHandshake { [pscustomobject]@{ Snapshot = $null; Revision = 0 } }
        Mock Complete-DeckPresenterHandshake { [pscustomobject]@{ Status = 'Ready' } }
        Mock Start-DeckProtocolRead { [pscustomobject]@{} }
        Mock Complete-DeckProtocolRead { $null }
        Mock Update-DeckPresenterWrite { }
        Mock Get-DeckPresenterAction { $script:actions[0]; $script:actions = @($script:actions | Select-Object -Skip 1) }
        Mock Get-TerminalDimension { [pscustomobject]@{ Width = 100; Height = 29 } }
        Mock Show-DeckPresenterView { $null }
        Mock Update-PresenterNavigationState { if ($Action -eq 'Exit') { $State.Exiting = $true }; $State }
        Mock Write-Host { }

        try {
            Start-DeckPresenter -Presentation $presentation -StartSlide 1
            $script:secondaryDisposeCalls | Should -Be 1
        } finally {
            $primary.Dispose()
            $secondary.Dispose()
        }
    }

    It 'Redraws on resize without a snapshot and keeps navigation alive below minimum' {
        $listener = [System.IO.MemoryStream]::new()
        $listener | Add-Member -MemberType ScriptMethod -Name WaitForConnectionAsync -Value {
            [System.Threading.Tasks.Task]::CompletedTask
        }
        $script:testSession = [pscustomobject]@{ SessionId = 'session-id'; PairingCode = '0042'; Endpoint = '/tmp/deck-endpoint'; Listener = $listener }
        $state = [pscustomobject]@{
            SlideIndex = 0; VisibleBullets = [int[]]@(0); Revision = 0; NotesOffset = 0
            View = 'Slide'; Exiting = $false; AutoAdvanceDueAt = $null
        }
        $presentation = [pscustomobject]@{
            Settings = @{ autoAdvance = 0 }
            Slides = @([pscustomobject]@{ Content = '# Slide`n* bullet'; Notes = ''; Overrides = @{} })
            SourcePath = '/tmp/deck.md'
        }
        $script:actions = @('None', 'None', 'Next', 'None', 'Exit')
        $script:dimensionSequence = @(
            @{ Width = 100; Height = 29 },
            @{ Width = 90; Height = 28 },
            @{ Width = 76; Height = 15 },
            @{ Width = 77; Height = 16 },
            @{ Width = 77; Height = 16 }
        )
        $script:renderedDimensions = @()
        $script:queuedRevisions = @()

        Mock New-DeckPresenterSession { $script:testSession }
        Mock Close-DeckPresenterSession { }
        Mock ConvertTo-DeckSanitizedPresentation { [pscustomobject]@{ Slides = @() } }
        Mock New-PresenterNavigationState { $state }
        Mock Start-DeckPresenterHandshake { [pscustomobject]@{ Snapshot = $null; Revision = 0 } }
        Mock Complete-DeckPresenterHandshake { [pscustomobject]@{ Status = 'Ready' } }
        Mock Get-DeckPresenterAction {
            if ($script:actions.Count -eq 0) { return 'Exit' }
            $script:actions[0]
            $script:actions = @($script:actions | Select-Object -Skip 1)
        }
        Mock Start-DeckProtocolRead { [pscustomobject]@{} }
        Mock Complete-DeckProtocolRead { $null }
        Mock Update-DeckPresenterWrite {
            if ($null -ne $Connection.QueuedWrite) {
                $script:queuedRevisions += $Connection.QueuedWrite.Revision
                $Connection.PendingWrite = $Connection.QueuedWrite
                $Connection.QueuedWrite = $null
            }
        }
        Mock Get-TerminalDimension {
            if ($script:dimensionSequence.Count -gt 0) {
                $script:dimensionSequence[0]
                $script:dimensionSequence = @($script:dimensionSequence | Select-Object -Skip 1)
            } else {
                @{ Width = 77; Height = 16 }
            }
        }
        Mock Show-DeckPresenterView {
            $script:renderedDimensions += "${Width}x${Height}"
            [pscustomobject]@{
                IsBelowMinimum = $Width -lt 77 -or $Height -lt 17
                EffectiveNotesOffset = $State.NotesOffset
                MaximumNotesOffset = 0
                NotesPageSize = 10
            }
        }
        Mock Update-PresenterNavigationState {
            if ($Action -eq 'Next') {
                $State.Revision++
                $State.VisibleBullets[0] = 1
            }
            if ($Action -eq 'Exit') { $State.Exiting = $true }
            $State
        }
        Mock Write-Host { }

        Start-DeckPresenter -Presentation $presentation -StartSlide 1

        $script:renderedDimensions | Should -Be @('100x30', '90x29', '76x16', '77x17')
        $state.Revision | Should -Be 1
        $script:queuedRevisions | Should -Be @(1)
        Should -Invoke Start-DeckPresenterHandshake -Times 1 -Exactly
        Should -Invoke Close-DeckPresenterSession -Times 1 -Exactly
    }

    It 'Supports WhatIf without creating a presenter endpoint' {
        $presentation = [pscustomobject]@{
            Settings = @{ autoAdvance = 0 }
            Slides = @([pscustomobject]@{ Content = '# Slide'; Notes = ''; Overrides = @{} })
            SourcePath = '/tmp/deck.md'
        }
        Mock Test-DeckPresenterCapability { }
        Mock New-DeckPresenterSession { }
        Mock ConvertTo-DeckSanitizedPresentation { [pscustomobject]@{ Slides = @() } }
        Mock New-PresenterNavigationState { [pscustomobject]@{ SlideIndex = 0; VisibleBullets = [int[]]@(0); Revision = 0; AutoAdvanceDueAt = $null } }
        Mock Write-Host { }

        Start-DeckPresenter -Presentation $presentation -WhatIf

        Should -Invoke New-DeckPresenterSession -Times 0 -Exactly
    }
}
