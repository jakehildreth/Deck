BeforeAll {
    . "$PSScriptRoot/../Private/Get-DeckPresenterAction.ps1"
    . "$PSScriptRoot/../Private/Get-DeckAudienceAction.ps1"
    . "$PSScriptRoot/../Private/Get-DeckProtocolDefinition.ps1"
    . "$PSScriptRoot/../Private/Get-DeckPeerIdentity.ps1"
    . "$PSScriptRoot/../Private/ConvertTo-DeckProtocolFrame.ps1"
    . "$PSScriptRoot/../Private/ConvertFrom-DeckProtocolMessage.ps1"
    . "$PSScriptRoot/../Private/Write-DeckProtocolMessageAsync.ps1"
    . "$PSScriptRoot/../Private/Start-DeckProtocolRead.ps1"
    . "$PSScriptRoot/../Private/Complete-DeckProtocolRead.ps1"
    . "$PSScriptRoot/../Private/Start-DeckAudienceConnection.ps1"
    . "$PSScriptRoot/../Private/Complete-DeckAudienceConnection.ps1"
    . "$PSScriptRoot/../Private/Show-DeckAudienceSnapshot.ps1"
    . "$PSScriptRoot/../Private/Get-TerminalDimension.ps1"
    . "$PSScriptRoot/../Private/Test-DeckTerminalRenderingCapability.ps1"
    . "$PSScriptRoot/../Private/Test-DeckAudienceCapability.ps1"
    . "$PSScriptRoot/../Private/Start-DeckAudience.ps1"
    Mock Test-DeckAudienceCapability { }
}

Describe 'Audience startup cancellation' -Tag 'Integration' {
    It 'Cancels a pending connection attempt locally' {
        $endpoint = if ($IsWindows) {
            "deck-audience-cancel-$([guid]::NewGuid().ToString('N'))"
        } else {
            Join-Path $TestDrive 'audience-cancel.sock'
        }
        Mock Get-DeckAudienceAction { 'Exit' }
        Mock Write-Host { }
        $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()

        { Start-DeckAudience -SessionId 'session' -Endpoint $endpoint } | Should -Not -Throw

        $stopwatch.Stop()
        $stopwatch.Elapsed | Should -BeLessThan ([timespan]::FromSeconds(2))
    }

    It 'Cancels a pending initial handshake read and closes the connection' {
        $endpoint = if ($IsWindows) {
            "deck-audience-handshake-$([guid]::NewGuid().ToString('N'))"
        } else {
            Join-Path $TestDrive 'audience-handshake.sock'
        }
        $server = $null
        $serverWait = $null
        try {
            $options = [System.IO.Pipes.PipeOptions]::CurrentUserOnly -bor [System.IO.Pipes.PipeOptions]::Asynchronous
            $server = [System.IO.Pipes.NamedPipeServerStream]::new(
                $endpoint, [System.IO.Pipes.PipeDirection]::InOut, 1,
                [System.IO.Pipes.PipeTransmissionMode]::Byte, $options
            )
            $serverWait = $server.WaitForConnectionAsync()
            $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
            Mock Get-DeckAudienceAction { if ($stopwatch.ElapsedMilliseconds -ge 500) { 'Exit' } else { 'None' } }
            Mock Write-Host { }

            { Start-DeckAudience -SessionId 'session' -Endpoint $endpoint } | Should -Not -Throw

            $stopwatch.Stop()
            $stopwatch.ElapsedMilliseconds | Should -BeGreaterOrEqual 500
            $serverWait.Wait(1000) | Should -BeTrue
        } finally {
            if ($null -ne $server) { $server.Dispose() }
        }
    }
}
