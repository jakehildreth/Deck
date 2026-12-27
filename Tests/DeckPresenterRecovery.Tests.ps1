BeforeAll {
    . "$PSScriptRoot/../Private/Get-DeckProtocolDefinition.ps1"
    . "$PSScriptRoot/../Private/ConvertTo-DeckProtocolFrame.ps1"
    . "$PSScriptRoot/../Private/ConvertFrom-DeckProtocolMessage.ps1"
    . "$PSScriptRoot/../Private/Write-DeckProtocolMessage.ps1"
    . "$PSScriptRoot/../Private/Read-DeckProtocolMessage.ps1"
    . "$PSScriptRoot/../Private/Write-DeckProtocolMessageAsync.ps1"
    . "$PSScriptRoot/../Private/Start-DeckProtocolRead.ps1"
    . "$PSScriptRoot/../Private/Complete-DeckProtocolRead.ps1"
    . "$PSScriptRoot/../Private/Get-DeckPeerIdentity.ps1"
    . "$PSScriptRoot/../Private/Test-DeckPeerIdentity.ps1"
    . "$PSScriptRoot/../Private/New-DeckPresenterListener.ps1"
    . "$PSScriptRoot/../Private/Register-DeckDiscovery.ps1"
    . "$PSScriptRoot/../Private/New-DeckPresenterSession.ps1"
    . "$PSScriptRoot/../Private/Close-DeckPresenterSession.ps1"
    . "$PSScriptRoot/../Private/Start-DeckPresenterHandshake.ps1"
    . "$PSScriptRoot/../Private/Complete-DeckPresenterHandshake.ps1"
}

Describe 'Presenter recovery handshake' -Tag 'Integration' {
    BeforeEach {
        $script:sessions = @()
        $script:clients = @()
        $script:listeners = @()
        $script:temporaryRoot = $TestDrive
    }

    AfterEach {
        foreach ($client in $script:clients) { $client.Dispose() }
        foreach ($listener in $script:listeners) { $listener.Dispose() }
        foreach ($session in $script:sessions) { Close-DeckPresenterSession -Session $session -Force }
    }

    It 'Completes a reconnect handshake without waiting for a silent hello' {
        $session = New-DeckPresenterSession -TemporaryRoot $script:temporaryRoot
        $script:sessions += $session
        $options = [System.IO.Pipes.PipeOptions]::CurrentUserOnly -bor [System.IO.Pipes.PipeOptions]::Asynchronous
        $client = [System.IO.Pipes.NamedPipeClientStream]::new('.', $session.Endpoint, [System.IO.Pipes.PipeDirection]::InOut, $options)
        $script:clients += $client
        $client.Connect(5000)
        $session.Listener.WaitForConnection()
        $handshake = Start-DeckPresenterHandshake -Session $session -Presentation @{ name = 'Deck' } -Snapshot @{ slideIndex = 0; visibleBulletCounts = @(0) } -Revision 4

        Complete-DeckPresenterHandshake -Handshake $handshake | Should -BeNullOrEmpty

        Write-DeckProtocolMessage -Stream $client -MessageType 'audienceHello' -SessionId $session.SessionId -Revision 0 -Payload (Get-DeckPeerIdentity)
        $result = $null
        for ($attempt = 0; $attempt -lt 500 -and $null -eq $result; $attempt++) {
            $result = Complete-DeckPresenterHandshake -Handshake $handshake
            if ($null -eq $result) { Start-Sleep -Milliseconds 5 }
        }

        $result.Status | Should -Be 'Ready'
        (Read-DeckProtocolMessage -Stream $client -SessionId $session.SessionId -ExpectedMessageType 'connectionAccepted').messageType | Should -Be 'connectionAccepted'
        (Read-DeckProtocolMessage -Stream $client -SessionId $session.SessionId -ExpectedMessageType 'presentation').payload.name | Should -Be 'Deck'
        $snapshot = Read-DeckProtocolMessage -Stream $client -SessionId $session.SessionId -ExpectedMessageType 'navigationSnapshot'
        $snapshot.revision | Should -Be 4
        $snapshot.payload.slideIndex | Should -Be 0
    }

    It 'Sends navigation that arrives during the final handshake poll' {
        $session = New-DeckPresenterSession -TemporaryRoot $script:temporaryRoot
        $script:sessions += $session
        $options = [System.IO.Pipes.PipeOptions]::CurrentUserOnly -bor [System.IO.Pipes.PipeOptions]::Asynchronous
        $client = [System.IO.Pipes.NamedPipeClientStream]::new('.', $session.Endpoint, [System.IO.Pipes.PipeDirection]::InOut, $options)
        $script:clients += $client
        $client.Connect(5000)
        $session.Listener.WaitForConnection()
        $handshake = Start-DeckPresenterHandshake -Session $session -Presentation @{ name = 'Deck' } -Snapshot @{ slideIndex = 0; visibleBulletCounts = @(0) } -Revision 4
        Write-DeckProtocolMessage -Stream $client -MessageType 'audienceHello' -SessionId $session.SessionId -Revision 0 -Payload (Get-DeckPeerIdentity)

        for ($attempt = 0; $attempt -lt 500 -and $handshake.Stage -ne 'Snapshot'; $attempt++) {
            $null = Complete-DeckPresenterHandshake -Handshake $handshake
            Start-Sleep -Milliseconds 5
        }
        $handshake.Stage | Should -Be 'Snapshot'
        $null = Read-DeckProtocolMessage -Stream $client -SessionId $session.SessionId -ExpectedMessageType 'connectionAccepted'
        $null = Read-DeckProtocolMessage -Stream $client -SessionId $session.SessionId -ExpectedMessageType 'presentation'
        $firstSnapshot = Read-DeckProtocolMessage -Stream $client -SessionId $session.SessionId -ExpectedMessageType 'navigationSnapshot'
        $firstSnapshot.revision | Should -Be 4

        # This is the navigation update between snapshot serialization and the final Ready poll.
        $handshake.Revision = 5
        $handshake.Snapshot = [pscustomobject]@{ slideIndex = 1; visibleBulletCounts = @(0) }
        $result = $null
        for ($attempt = 0; $attempt -lt 500 -and $null -eq $result; $attempt++) {
            $result = Complete-DeckPresenterHandshake -Handshake $handshake
            if ($null -eq $result) { Start-Sleep -Milliseconds 5 }
        }

        $result.Status | Should -Be 'Ready'
        $result.Revision | Should -Be 5
        $secondRead = Start-DeckProtocolRead -Stream $client -SessionId $session.SessionId -ExpectedMessageType 'navigationSnapshot'
        $secondSnapshot = $null
        for ($attempt = 0; $attempt -lt 100 -and $null -eq $secondSnapshot; $attempt++) {
            $secondSnapshot = Complete-DeckProtocolRead -Read $secondRead
            if ($null -eq $secondSnapshot) { Start-Sleep -Milliseconds 5 }
        }
        $secondSnapshot | Should -Not -BeNullOrEmpty
        $secondSnapshot.revision | Should -Be 5
        $secondSnapshot.payload.slideIndex | Should -Be 1
    }

    It 'Rejects a bad reconnect without sending presentation content' {
        $session = New-DeckPresenterSession -TemporaryRoot $script:temporaryRoot
        $script:sessions += $session
        $options = [System.IO.Pipes.PipeOptions]::CurrentUserOnly -bor [System.IO.Pipes.PipeOptions]::Asynchronous
        $client = [System.IO.Pipes.NamedPipeClientStream]::new('.', $session.Endpoint, [System.IO.Pipes.PipeDirection]::InOut, $options)
        $script:clients += $client
        $client.Connect(5000)
        $session.Listener.WaitForConnection()
        $handshake = Start-DeckPresenterHandshake -Session $session -Presentation @{ secret = 'Notes' } -Snapshot @{ slideIndex = 0; visibleBulletCounts = @(0) } -Revision 0
        Write-DeckProtocolMessage -Stream $client -MessageType 'audienceHello' -SessionId 'wrong-session' -Revision 0 -Payload (Get-DeckPeerIdentity)

        $result = $null
        for ($attempt = 0; $attempt -lt 500 -and $null -eq $result; $attempt++) {
            $result = Complete-DeckPresenterHandshake -Handshake $handshake
            if ($null -eq $result) { Start-Sleep -Milliseconds 5 }
        }

        $result.Status | Should -Be 'Rejected'
        $result.Reason | Should -Match 'session'
        (Read-DeckProtocolMessage -Stream $client -SessionId 'wrong-session' -ExpectedMessageType 'connectionRejected').payload.reason | Should -Match 'session'
        $buffer = [byte[]]::new(1)
        $client.Read($buffer, 0, 1) | Should -Be 0
    }

    It 'Rejects a second simultaneous audience while preserving the active connection' {
        $session = New-DeckPresenterSession -TemporaryRoot $script:temporaryRoot
        $script:sessions += $session
        $options = [System.IO.Pipes.PipeOptions]::CurrentUserOnly -bor [System.IO.Pipes.PipeOptions]::Asynchronous
        $firstClient = [System.IO.Pipes.NamedPipeClientStream]::new('.', $session.Endpoint, [System.IO.Pipes.PipeDirection]::InOut, $options)
        $secondClient = [System.IO.Pipes.NamedPipeClientStream]::new('.', $session.Endpoint, [System.IO.Pipes.PipeDirection]::InOut, $options)
        $script:clients += @($firstClient, $secondClient)
        $firstClient.Connect(5000)
        $session.Listener.WaitForConnection()
        $firstHandshake = Start-DeckPresenterHandshake -Session $session -Presentation @{ name = 'Deck' } -Snapshot @{ slideIndex = 0; visibleBulletCounts = @(0) } -Revision 0
        Write-DeckProtocolMessage -Stream $firstClient -MessageType 'audienceHello' -SessionId $session.SessionId -Revision 0 -Payload (Get-DeckPeerIdentity)
        $firstResult = $null
        for ($attempt = 0; $attempt -lt 500 -and $null -eq $firstResult; $attempt++) {
            $firstResult = Complete-DeckPresenterHandshake -Handshake $firstHandshake
            if ($null -eq $firstResult) { Start-Sleep -Milliseconds 5 }
        }
        $firstResult.Status | Should -Be 'Ready'
        $null = Read-DeckProtocolMessage -Stream $firstClient -SessionId $session.SessionId -ExpectedMessageType 'connectionAccepted'
        $null = Read-DeckProtocolMessage -Stream $firstClient -SessionId $session.SessionId -ExpectedMessageType 'presentation'
        $null = Read-DeckProtocolMessage -Stream $firstClient -SessionId $session.SessionId -ExpectedMessageType 'navigationSnapshot'

        $secondary = New-DeckPresenterListener -Session $session -AdditionalInstance
        $script:listeners += $secondary
        $secondaryWait = $secondary.WaitForConnectionAsync()
        $secondClient.Connect(5000)
        $secondaryWait.GetAwaiter().GetResult()
        $secondHandshake = Start-DeckPresenterHandshake -Session $session -Listener $secondary -Presentation @{ name = 'Deck' } -Snapshot @{ slideIndex = 0; visibleBulletCounts = @(0) } -Revision 0 -AlreadyConnected
        Write-DeckProtocolMessage -Stream $secondClient -MessageType 'audienceHello' -SessionId $session.SessionId -Revision 0 -Payload (Get-DeckPeerIdentity)
        $secondResult = $null
        for ($attempt = 0; $attempt -lt 500 -and $null -eq $secondResult; $attempt++) {
            $secondResult = Complete-DeckPresenterHandshake -Handshake $secondHandshake
            if ($null -eq $secondResult) { Start-Sleep -Milliseconds 5 }
        }

        $secondResult.Status | Should -Be 'Rejected'
        $secondResult.Reason | Should -Match 'already connected'
        (Read-DeckProtocolMessage -Stream $secondClient -SessionId $session.SessionId -ExpectedMessageType 'connectionRejected').payload.reason | Should -Match 'already connected'
        $firstClient.IsConnected | Should -Be $true
        $write = Write-DeckProtocolMessageAsync -Stream $session.Listener -MessageType 'navigationSnapshot' -SessionId $session.SessionId -Revision 1 -Payload @{ slideIndex = 0; visibleBulletCounts = @(1) }
        $write.GetAwaiter().GetResult()
        (Read-DeckProtocolMessage -Stream $firstClient -SessionId $session.SessionId -ExpectedMessageType 'navigationSnapshot').revision | Should -Be 1
    }
}
