BeforeAll {
    . "$PSScriptRoot/../Private/Write-DeckProtocolMessage.ps1"
    . "$PSScriptRoot/../Private/Read-DeckProtocolMessage.ps1"
    . "$PSScriptRoot/../Private/Get-DeckPeerIdentity.ps1"
    . "$PSScriptRoot/../Private/Test-DeckPeerIdentity.ps1"
    . "$PSScriptRoot/../Private/New-DeckPresenterListener.ps1"
    . "$PSScriptRoot/../Private/New-DeckPresenterSession.ps1"
    . "$PSScriptRoot/../Private/Connect-DeckAudience.ps1"
    . "$PSScriptRoot/../Private/Receive-DeckAudience.ps1"
    . "$PSScriptRoot/../Private/Receive-DeckPresentation.ps1"
    . "$PSScriptRoot/../Private/Close-DeckPresenterSession.ps1"
}

Describe 'Deck presenter transport' {
    BeforeEach {
        $script:sessions = @()
        $script:connections = @()
        $script:temporaryRoot = if ($IsWindows) { $TestDrive } else { '/tmp' }
    }

    AfterEach {
        foreach ($connection in $script:connections) {
            if ($null -ne $connection.Stream) {
                $connection.Stream.Dispose()
            }
        }
        foreach ($session in $script:sessions) {
            Close-DeckPresenterSession -Session $session
        }
    }

    It 'Exchanges a sanitized presentation and absolute snapshot before acknowledging the completed render' {
        $session = New-DeckPresenterSession -TemporaryRoot $script:temporaryRoot
        $script:sessions += $session
        $connection = Connect-DeckAudience -SessionId $session.SessionId -Endpoint $session.Endpoint
        $script:connections += $connection

        $presentation = [ordered]@{
            settings = @{ foreground = 'White' }
            source = [ordered]@{ path = '/tmp/example.md' }
            slides = @([ordered]@{ content = 'Audience content only' })
        }
        $snapshot = [ordered]@{
            slideIndex = 2
            visibleBulletCounts = @(0, 1, 0)
        }
        Receive-DeckAudience -Session $session -Presentation $presentation -Snapshot $snapshot -Revision 7

        $acknowledgementHeader = [byte[]]::new(4)
        $acknowledgementRead = $session.Listener.ReadAsync($acknowledgementHeader, 0, 4)
        $script:rendered = $false
        $result = Receive-DeckPresentation -Connection $connection -Render {
            param($deck, $state)
            $acknowledgementRead.IsCompleted | Should -Be $false
            $deck.slides[0].content | Should -Be 'Audience content only'
            $state.slideIndex | Should -Be 2
            $script:rendered = $true
        }

        $script:rendered | Should -Be $true
        $result.Revision | Should -Be 7
        $result.Snapshot.visibleBulletCounts | Should -Be @(0, 1, 0)
        $acknowledgementRead.GetAwaiter().GetResult() | Should -Be 4
        $acknowledgementLength = [System.BitConverter]::ToInt32($acknowledgementHeader, 0)
        $acknowledgementBytes = [byte[]]::new($acknowledgementLength)
        $session.Listener.ReadExactly($acknowledgementBytes, 0, $acknowledgementLength)
        $acknowledgement = ConvertFrom-Json -InputObject ([System.Text.Encoding]::UTF8.GetString($acknowledgementBytes))
        $acknowledgement.messageType | Should -Be 'renderComplete'
        $acknowledgement.sessionId | Should -Be $session.SessionId
        $acknowledgement.revision | Should -Be 7
    }

    It 'Resends the same presentation and current snapshot idempotently on reconnect' {
        $session = New-DeckPresenterSession -TemporaryRoot $script:temporaryRoot
        $script:sessions += $session
        $presentation = [ordered]@{ slides = @([ordered]@{ content = 'Sanitized deck' }) }
        $snapshot = [ordered]@{ slideIndex = 4; visibleBulletCounts = @(2, 0) }

        $firstConnection = Connect-DeckAudience -SessionId $session.SessionId -Endpoint $session.Endpoint
        $script:connections += $firstConnection
        Receive-DeckAudience -Session $session -Presentation $presentation -Snapshot $snapshot -Revision 11
        $firstResult = Receive-DeckPresentation -Connection $firstConnection -Render { param($deck, $state) }
        $firstConnection.Stream.Dispose()
        $session.Listener.Dispose()

        $session.Listener = New-DeckPresenterListener -Session $session
        $secondConnection = Connect-DeckAudience -SessionId $session.SessionId -Endpoint $session.Endpoint
        $script:connections += $secondConnection
        Receive-DeckAudience -Session $session -Presentation $presentation -Snapshot $snapshot -Revision 11
        $secondResult = Receive-DeckPresentation -Connection $secondConnection -Render { param($deck, $state) }

        $secondResult.Revision | Should -Be $firstResult.Revision
        $secondResult.Presentation.slides[0].content | Should -Be $firstResult.Presentation.slides[0].content
        $secondResult.Snapshot.slideIndex | Should -Be 4
        $secondResult.Snapshot.visibleBulletCounts | Should -Be @(2, 0)
        $secondConnection.Endpoint | Should -Be $firstConnection.Endpoint
        $secondConnection.SessionId | Should -Be $firstConnection.SessionId
    }

    It 'Rejects a wrong session without sending presentation content' {
        $session = New-DeckPresenterSession -TemporaryRoot $script:temporaryRoot
        $script:sessions += $session
        $connection = Connect-DeckAudience -SessionId 'wrong-session' -Endpoint $session.Endpoint
        $script:connections += $connection

        { Receive-DeckAudience -Session $session -Presentation @{ secret = 'Speaker notes' } -Snapshot @{ slideIndex = 0; visibleBulletCounts = @() } -Revision 0 } |
            Should -Throw '*session identifier does not match*'

        $rejection = Read-DeckProtocolMessage -Stream $connection.Stream -SessionId 'wrong-session' -ExpectedMessageType 'connectionRejected'
        $rejection.payload.reason | Should -Match 'rejected'
        $buffer = [byte[]]::new(1)
        $connection.Stream.Read($buffer, 0, 1) | Should -Be 0
    }

    It 'Rejects a different user identity without sending presentation content' {
        $session = New-DeckPresenterSession -TemporaryRoot $script:temporaryRoot
        $script:sessions += $session
        $options = [System.IO.Pipes.PipeOptions]::CurrentUserOnly -bor [System.IO.Pipes.PipeOptions]::Asynchronous
        $client = [System.IO.Pipes.NamedPipeClientStream]::new('.', $session.Endpoint, [System.IO.Pipes.PipeDirection]::InOut, $options)
        $client.Connect(5000)
        $connection = [pscustomobject]@{ Stream = $client; SessionId = $session.SessionId; Endpoint = $session.Endpoint }
        $script:connections += $connection
        $identity = @{ User = 'not-the-presenter-user'; IsElevated = $false; Platform = 'Unix' }
        Write-DeckProtocolMessage -Stream $client -MessageType 'audienceHello' -SessionId $session.SessionId -Revision 0 -Payload $identity

        { Receive-DeckAudience -Session $session -Presentation @{ secret = 'Speaker notes' } -Snapshot @{ slideIndex = 0; visibleBulletCounts = @() } -Revision 0 } |
            Should -Throw '*user or elevation does not match*'

        $rejection = Read-DeckProtocolMessage -Stream $client -SessionId $session.SessionId -ExpectedMessageType 'connectionRejected'
        $rejection.payload.reason | Should -Match 'rejected'
        $buffer = [byte[]]::new(1)
        $client.Read($buffer, 0, 1) | Should -Be 0
    }

    It 'Closes a malformed test peer without sending presentation content' {
        $session = New-DeckPresenterSession -TemporaryRoot $script:temporaryRoot
        $script:sessions += $session
        $options = [System.IO.Pipes.PipeOptions]::CurrentUserOnly -bor [System.IO.Pipes.PipeOptions]::Asynchronous
        $client = [System.IO.Pipes.NamedPipeClientStream]::new('.', $session.Endpoint, [System.IO.Pipes.PipeDirection]::InOut, $options)
        $client.Connect(5000)
        $connection = [pscustomobject]@{ Stream = $client; SessionId = $session.SessionId; Endpoint = $session.Endpoint }
        $script:connections += $connection
        $bytes = [System.Text.Encoding]::UTF8.GetBytes('{malformed')
        $header = [System.BitConverter]::GetBytes($bytes.Length)
        $client.Write($header, 0, $header.Length)
        $client.Write($bytes, 0, $bytes.Length)
        $client.Flush()

        { Receive-DeckAudience -Session $session -Presentation @{ secret = 'Speaker notes' } -Snapshot @{ slideIndex = 0; visibleBulletCounts = @() } -Revision 0 } |
            Should -Throw

        $buffer = [byte[]]::new(1)
        $client.Read($buffer, 0, 1) | Should -Be 0
    }

    It 'Keeps simultaneous presentation sessions independent' {
        $firstSession = New-DeckPresenterSession -TemporaryRoot $script:temporaryRoot
        $secondSession = New-DeckPresenterSession -TemporaryRoot $script:temporaryRoot
        $script:sessions += @($firstSession, $secondSession)
        $firstSession.SessionId | Should -Not -Be $secondSession.SessionId
        $firstSession.Endpoint | Should -Not -Be $secondSession.Endpoint
        if (-not $IsWindows) {
            [System.IO.Path]::IsPathRooted($firstSession.Endpoint) | Should -Be $true
            $firstSession.Endpoint.Length | Should -BeLessOrEqual 100
            $expectedMode = [System.IO.UnixFileMode]::UserRead -bor [System.IO.UnixFileMode]::UserWrite -bor [System.IO.UnixFileMode]::UserExecute
            [System.IO.File]::GetUnixFileMode($firstSession.Directory) | Should -Be $expectedMode
        }

        $firstConnection = Connect-DeckAudience -SessionId $firstSession.SessionId -Endpoint $firstSession.Endpoint
        $secondConnection = Connect-DeckAudience -SessionId $secondSession.SessionId -Endpoint $secondSession.Endpoint
        $script:connections += @($firstConnection, $secondConnection)
        Receive-DeckAudience -Session $firstSession -Presentation @{ name = 'First deck' } -Snapshot @{ slideIndex = 0; visibleBulletCounts = @() } -Revision 1
        Receive-DeckAudience -Session $secondSession -Presentation @{ name = 'Second deck' } -Snapshot @{ slideIndex = 1; visibleBulletCounts = @(1) } -Revision 2

        $firstResult = Receive-DeckPresentation -Connection $firstConnection -Render { param($deck, $state) }
        $secondResult = Receive-DeckPresentation -Connection $secondConnection -Render { param($deck, $state) }
        $firstResult.Presentation.name | Should -Be 'First deck'
        $firstResult.Revision | Should -Be 1
        $secondResult.Presentation.name | Should -Be 'Second deck'
        $secondResult.Revision | Should -Be 2
    }

    It 'Cleans only the closing presenter-owned endpoint and session directory' {
        $firstSession = New-DeckPresenterSession -TemporaryRoot $script:temporaryRoot
        $secondSession = New-DeckPresenterSession -TemporaryRoot $script:temporaryRoot
        $script:sessions += @($firstSession, $secondSession)
        $firstEndpoint = $firstSession.Endpoint
        $firstDirectory = $firstSession.Directory
        $secondEndpoint = $secondSession.Endpoint

        Close-DeckPresenterSession -Session $firstSession

        $firstSession.IsClosed | Should -Be $true
        $firstSession.Listener | Should -BeNullOrEmpty
        $secondSession.IsClosed | Should -Be $false
        $secondSession.Endpoint | Should -Be $secondEndpoint
        if (-not $IsWindows) {
            [System.IO.File]::Exists($firstEndpoint) | Should -Be $false
            [System.IO.Directory]::Exists($firstDirectory) | Should -Be $false
            [System.IO.File]::Exists($secondEndpoint) | Should -Be $true
        }
    }

    It 'Warns without throwing when controlled cleanup fails' {
        $listener = [pscustomobject]@{}
        $listener | Add-Member -MemberType ScriptMethod -Name Dispose -Value { throw 'Injected disposal failure' }
        $session = [pscustomobject]@{
            SessionId = 'session-1'
            Endpoint = 'unused'
            Directory = $null
            Listener = $listener
            IsClosed = $false
        }

        $script:cleanupWarnings = $null
        { Close-DeckPresenterSession -Session $session -WarningVariable script:cleanupWarnings -WarningAction SilentlyContinue } |
            Should -Not -Throw
        $script:cleanupWarnings | Should -Match 'Failed to dispose the Deck presenter listener'
        $session.IsClosed | Should -Be $true
    }

    It 'Generates a different endpoint after a collision without reclaiming the first path' {
        $script:listenerCalls = 0
        $script:originalListener = (Get-Command New-DeckPresenterListener).ScriptBlock
        Mock New-DeckPresenterListener {
            param($Session)
            $script:listenerCalls++
            if ($script:listenerCalls -eq 1) {
                $script:collidedEndpoint = $Session.Endpoint
                $script:collidedDirectory = $Session.Directory
                throw [System.IO.IOException]::new('Injected endpoint collision')
            }
            & $script:originalListener $Session
        }

        $session = New-DeckPresenterSession -TemporaryRoot $script:temporaryRoot
        $script:sessions += $session

        $script:listenerCalls | Should -Be 2
        $session.Endpoint | Should -Not -Be $script:collidedEndpoint
        if (-not $IsWindows) {
            [System.IO.Directory]::Exists($script:collidedDirectory) | Should -Be $false
            [System.IO.Directory]::Exists($session.Directory) | Should -Be $true
        }
    }
}
