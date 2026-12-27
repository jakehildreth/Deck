BeforeAll {
    . "$PSScriptRoot/../Private/Get-DeckProtocolDefinition.ps1"
    . "$PSScriptRoot/../Private/ConvertTo-DeckProtocolFrame.ps1"
    . "$PSScriptRoot/../Private/ConvertFrom-DeckProtocolMessage.ps1"
    . "$PSScriptRoot/../Private/Write-DeckProtocolMessage.ps1"
    . "$PSScriptRoot/../Private/Read-DeckProtocolMessage.ps1"
    . "$PSScriptRoot/../Private/Get-DeckPeerIdentity.ps1"
    . "$PSScriptRoot/../Private/Test-DeckPeerIdentity.ps1"
    . "$PSScriptRoot/../Private/New-DeckPresenterListener.ps1"
    . "$PSScriptRoot/../Private/Register-DeckDiscovery.ps1"
    . "$PSScriptRoot/../Private/New-DeckPresenterSession.ps1"
    . "$PSScriptRoot/../Private/Connect-DeckAudience.ps1"
    . "$PSScriptRoot/../Private/Receive-DeckAudience.ps1"
    . "$PSScriptRoot/../Private/Receive-DeckPresentation.ps1"
    . "$PSScriptRoot/../Private/Close-DeckPresenterSession.ps1"
}

Describe 'Deck presenter transport' -Tag 'Integration' {
    BeforeEach {
        $script:sessions = @()
        $script:connections = @()
        $script:temporaryRoot = $TestDrive
    }

    AfterEach {
        foreach ($connection in $script:connections) {
            if ($null -ne $connection.Stream) {
                $connection.Stream.Dispose()
            }
        }
        foreach ($session in $script:sessions) {
            Close-DeckPresenterSession -Session $session -Force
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

    It 'Reports an initial render error without acknowledging or closing the connection' {
        $session = New-DeckPresenterSession -TemporaryRoot $script:temporaryRoot
        $script:sessions += $session
        $connection = Connect-DeckAudience -SessionId $session.SessionId -Endpoint $session.Endpoint
        $script:connections += $connection
        $presentation = [ordered]@{ slides = @([ordered]@{ content = 'Bad slide' }) }
        $snapshot = [ordered]@{ slideIndex = 0; visibleBulletCounts = @(0) }
        Receive-DeckAudience -Session $session -Presentation $presentation -Snapshot $snapshot -Revision 7

        $result = Receive-DeckPresentation -Connection $connection -Render { throw 'Injected render failure' }
        $errorMessage = Read-DeckProtocolMessage -Stream $session.Listener -SessionId $session.SessionId -ExpectedMessageType 'renderError'

        $result.RenderError.Exception.Message | Should -Match 'Injected render failure'
        $result.Revision | Should -Be 7
        $errorMessage.revision | Should -Be 7
        $errorMessage.payload.reason | Should -Match 'Injected render failure'
        $connection.Stream.IsConnected | Should -BeTrue
    }

    It 'Accepts a listener whose asynchronous wait already completed' {
        $session = New-DeckPresenterSession -TemporaryRoot $script:temporaryRoot
        $script:sessions += $session
        $wait = $session.Listener.WaitForConnectionAsync()
        $connection = Connect-DeckAudience -SessionId $session.SessionId -Endpoint $session.Endpoint
        $script:connections += $connection
        $null = $wait.GetAwaiter().GetResult()
        $presentation = [ordered]@{ slides = @([ordered]@{ content = 'Sanitized deck' }) }
        $snapshot = [ordered]@{ slideIndex = 0; visibleBulletCounts = @(0) }

        { Receive-DeckAudience -Session $session -Presentation $presentation -Snapshot $snapshot -Revision 0 } | Should -Not -Throw
        $result = Receive-DeckPresentation -Connection $connection -Render { param($deck, $state) }

        $result.Presentation.slides[0].content | Should -Be 'Sanitized deck'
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
            Should -Throw -ExpectedMessage '*session identifier does not match*' -ErrorId 'DeckProtocolSessionRejected,Receive-DeckAudience'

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
            Should -Throw -ExpectedMessage '*user or elevation does not match*' -ErrorId 'DeckPeerIdentityRejected,Receive-DeckAudience'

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
            Should -Throw -ErrorId 'DeckProtocolMalformedJson,Receive-DeckAudience'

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

        Close-DeckPresenterSession -Session $firstSession -Force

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

    It 'Reports a non-terminating error when controlled cleanup fails' {
        $listener = [pscustomobject]@{}
        $listener | Add-Member -MemberType ScriptMethod -Name Dispose -Value { throw 'Injected disposal failure' }
        $session = [pscustomobject]@{
            SessionId = 'session-1'
            Endpoint = 'unused'
            Directory = $null
            Listener = $listener
            IsClosed = $false
        }

        $script:cleanupErrors = $null
        { Close-DeckPresenterSession -Session $session -Force -ErrorVariable script:cleanupErrors -ErrorAction SilentlyContinue } |
            Should -Not -Throw
        $script:cleanupErrors.FullyQualifiedErrorId | Should -Contain 'DeckPresenterListenerDisposeFailed,Close-DeckPresenterSession'
        $cleanupError = $script:cleanupErrors | Where-Object FullyQualifiedErrorId -EQ 'DeckPresenterListenerDisposeFailed,Close-DeckPresenterSession'
        $cleanupError.Exception.Message | Should -Match 'Failed to dispose the Deck presenter listener'
        $session.IsClosed | Should -Be $true
    }

    It 'Honors ErrorAction Stop for controlled cleanup failures' {
        $listener = [pscustomobject]@{}
        $listener | Add-Member -MemberType ScriptMethod -Name Dispose -Value { throw 'Injected disposal failure' }
        $session = [pscustomobject]@{
            SessionId = 'session-1'
            Endpoint = 'unused'
            Directory = $null
            Listener = $listener
            IsClosed = $false
        }

        { Close-DeckPresenterSession -Session $session -Force -ErrorAction Stop } |
            Should -Throw -ErrorId 'DeckPresenterListenerDisposeFailed,Close-DeckPresenterSession'
    }

    It 'Generates a different endpoint after a collision without reclaiming the first path' {
        $script:listenerCalls = 0
        $script:originalListener = (Get-Command New-DeckPresenterListener).ScriptBlock
        $script:collisionHolder = $null
        Mock New-DeckPresenterListener {
            param($Session)
            $script:listenerCalls++
            if ($script:listenerCalls -eq 1) {
                $script:collidedEndpoint = $Session.Endpoint
                $script:collidedDirectory = $Session.Directory
                $script:collisionHolder = & $script:originalListener $Session
            }
            & $script:originalListener $Session
        }

        try {
            $session = New-DeckPresenterSession -TemporaryRoot $script:temporaryRoot
            $script:sessions += $session

            $script:listenerCalls | Should -Be 2
            $session.Endpoint | Should -Not -Be $script:collidedEndpoint
            if (-not $IsWindows) {
                [System.IO.File]::Exists($script:collidedEndpoint) | Should -Be $true
                [System.IO.Directory]::Exists($script:collidedDirectory) | Should -Be $true
                [System.IO.Directory]::Exists($session.Directory) | Should -Be $true
            }

            $options = [System.IO.Pipes.PipeOptions]::CurrentUserOnly -bor [System.IO.Pipes.PipeOptions]::Asynchronous
            $holderClient = [System.IO.Pipes.NamedPipeClientStream]::new('.', $script:collidedEndpoint, [System.IO.Pipes.PipeDirection]::InOut, $options)
            $holderClient.Connect(5000)
            $script:collisionHolder.WaitForConnection()
            $script:connections += [pscustomobject]@{ Stream = $holderClient; SessionId = 'holder-check'; Endpoint = $script:collidedEndpoint }
            $script:collisionHolder.IsConnected | Should -Be $true
            $holderClient.IsConnected | Should -Be $true
        } finally {
            if ($null -ne $script:collisionHolder) {
                $script:collisionHolder.Dispose()
            }
        }
    }

    It 'Preserves a cross-process holder socket and retries on a different endpoint' -Skip:$IsWindows {
        $readyFile = Join-Path $script:temporaryRoot ("holder-ready-" + [guid]::NewGuid().ToString('N'))
        $acceptedFile = Join-Path $script:temporaryRoot ("holder-accepted-" + [guid]::NewGuid().ToString('N'))
        $holderScript = Join-Path $script:temporaryRoot ("holder-" + [guid]::NewGuid().ToString('N') + '.ps1')
        $holderOutput = Join-Path $script:temporaryRoot ("holder-output-" + [guid]::NewGuid().ToString('N') + '.txt')
        $holderError = Join-Path $script:temporaryRoot ("holder-error-" + [guid]::NewGuid().ToString('N') + '.txt')
        $holderScriptContent = @'
param(
    [Parameter(Mandatory = $true)][string]$Endpoint,
    [Parameter(Mandatory = $true)][string]$ReadyFile,
    [Parameter(Mandatory = $true)][string]$AcceptedFile
)
$options = [System.IO.Pipes.PipeOptions]::CurrentUserOnly -bor [System.IO.Pipes.PipeOptions]::Asynchronous -bor [System.IO.Pipes.PipeOptions]::FirstPipeInstance
$listener = [System.IO.Pipes.NamedPipeServerStream]::new($Endpoint, [System.IO.Pipes.PipeDirection]::InOut, 1, [System.IO.Pipes.PipeTransmissionMode]::Byte, $options)
try {
    [System.IO.File]::WriteAllText($ReadyFile, 'ready')
    $listener.WaitForConnection()
    [System.IO.File]::WriteAllText($AcceptedFile, 'accepted')
    $listener.Disconnect()
} finally {
    $listener.Dispose()
}
'@
        Set-Content -Path $holderScript -Value $holderScriptContent
        $script:listenerCalls = 0
        $script:collidedEndpoint = $null
        $script:collidedDirectory = $null
        $script:holderProcess = $null
        $script:originalListener = (Get-Command New-DeckPresenterListener).ScriptBlock
        Mock New-DeckPresenterListener {
            param($Session)
            $script:listenerCalls++
            if ($script:listenerCalls -eq 1) {
                $script:collidedEndpoint = $Session.Endpoint
                $script:collidedDirectory = $Session.Directory
                $script:holderProcess = Start-Process -FilePath (Get-Process -Id $PID).Path -ArgumentList @('-NoLogo', '-NoProfile', '-File', $holderScript, '-Endpoint', $Session.Endpoint, '-ReadyFile', $readyFile, '-AcceptedFile', $acceptedFile) -RedirectStandardOutput $holderOutput -RedirectStandardError $holderError -PassThru
                $readyDeadline = [DateTime]::UtcNow.AddSeconds(10)
                while (-not [System.IO.File]::Exists($readyFile) -and [DateTime]::UtcNow -lt $readyDeadline) {
                    if ($script:holderProcess.HasExited) {
                        throw "Holder exited before advertising readiness: $(Get-Content -Raw $holderError)"
                    }
                    Start-Sleep -Milliseconds 50
                }
                if (-not [System.IO.File]::Exists($readyFile)) {
                    throw 'Holder did not advertise readiness within 10 seconds.'
                }
            }
            & $script:originalListener $Session
        }

        try {
            $session = New-DeckPresenterSession -TemporaryRoot $script:temporaryRoot
            $script:sessions += $session

            $script:listenerCalls | Should -Be 2
            $session.Endpoint | Should -Not -Be $script:collidedEndpoint
            [System.IO.File]::Exists($script:collidedEndpoint) | Should -Be $true
            [System.IO.Directory]::Exists($script:collidedDirectory) | Should -Be $true

            $options = [System.IO.Pipes.PipeOptions]::CurrentUserOnly -bor [System.IO.Pipes.PipeOptions]::Asynchronous
            $holderClient = [System.IO.Pipes.NamedPipeClientStream]::new('.', $script:collidedEndpoint, [System.IO.Pipes.PipeDirection]::InOut, $options)
            $holderClient.Connect(5000)
            $script:connections += [pscustomobject]@{ Stream = $holderClient; SessionId = 'cross-process-holder-check'; Endpoint = $script:collidedEndpoint }
            $acceptedDeadline = [DateTime]::UtcNow.AddSeconds(5)
            while (-not [System.IO.File]::Exists($acceptedFile) -and [DateTime]::UtcNow -lt $acceptedDeadline) {
                Start-Sleep -Milliseconds 50
            }
            [System.IO.File]::Exists($acceptedFile) | Should -Be $true
            $script:holderProcess.WaitForExit(5000) | Should -Be $true
        } finally {
            if ($null -ne $script:holderProcess) {
                if (-not $script:holderProcess.HasExited) {
                    $script:holderProcess.Kill()
                    $script:holderProcess.WaitForExit(5000)
                }
                $script:holderProcess.Dispose()
            }
            if ($script:collidedDirectory -and [System.IO.Directory]::Exists($script:collidedDirectory)) {
                Remove-Item -Path $script:collidedDirectory -Recurse -Force
            }
            foreach ($path in @($readyFile, $acceptedFile, $holderScript, $holderOutput, $holderError)) {
                if ([System.IO.File]::Exists($path)) {
                    Remove-Item -Path $path -Force
                }
            }
        }
    }

    It 'Retries a pre-existing Unix directory collision without changing the existing directory' -Skip:$IsWindows {
        $script:newItemCalls = 0
        $script:listenerCalls = 0
        $script:existingDirectory = $null
        $script:originalListener = (Get-Command New-DeckPresenterListener).ScriptBlock
        Mock New-Item {
            param($Path, $ItemType, $ErrorAction)
            $script:newItemCalls++
            if ($script:newItemCalls -eq 1) {
                $script:existingDirectory = $Path
                [System.IO.Directory]::CreateDirectory($Path) | Out-Null
                $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                    [System.IO.IOException]::new("An item with the specified name $Path already exists."),
                    'DirectoryExist,Microsoft.PowerShell.Commands.NewItemCommand',
                    [System.Management.Automation.ErrorCategory]::ResourceExists,
                    $Path
                )
                $PSCmdlet.ThrowTerminatingError($errorRecord)
            }
            return [System.IO.Directory]::CreateDirectory($Path)
        }
        Mock New-DeckPresenterListener {
            param($Session)
            $script:listenerCalls++
            & $script:originalListener $Session
        }

        try {
            $session = New-DeckPresenterSession -TemporaryRoot $script:temporaryRoot
            $script:sessions += $session

            $script:newItemCalls | Should -Be 2
            $script:listenerCalls | Should -Be 1
            $session.Directory | Should -Not -Be $script:existingDirectory
            [System.IO.Directory]::Exists($script:existingDirectory) | Should -Be $true
            @([System.IO.Directory]::GetFileSystemEntries($script:existingDirectory)).Count | Should -Be 0
        } finally {
            if ($script:existingDirectory -and [System.IO.Directory]::Exists($script:existingDirectory)) {
                [System.IO.Directory]::Delete($script:existingDirectory, $false)
            }
        }
    }

    It 'Rejects a missing Windows elevation value before presentation content' {
        Mock Get-DeckPeerIdentity {
            [pscustomobject]@{ User = 'S-1-5-21-user'; IsElevated = $false; Platform = 'Windows' }
        }
        $session = New-DeckPresenterSession -TemporaryRoot $script:temporaryRoot
        $script:sessions += $session
        $options = [System.IO.Pipes.PipeOptions]::CurrentUserOnly -bor [System.IO.Pipes.PipeOptions]::Asynchronous
        $client = [System.IO.Pipes.NamedPipeClientStream]::new('.', $session.Endpoint, [System.IO.Pipes.PipeDirection]::InOut, $options)
        $client.Connect(5000)
        $connection = [pscustomobject]@{ Stream = $client; SessionId = $session.SessionId; Endpoint = $session.Endpoint }
        $script:connections += $connection
        $identity = @{ User = 'S-1-5-21-user'; Platform = 'Windows' }
        Write-DeckProtocolMessage -Stream $client -MessageType 'audienceHello' -SessionId $session.SessionId -Revision 0 -Payload $identity

        { Receive-DeckAudience -Session $session -Presentation @{ secret = 'Speaker notes' } -Snapshot @{ slideIndex = 0; visibleBulletCounts = @() } -Revision 0 } |
            Should -Throw -ExpectedMessage '*user or elevation does not match*' -ErrorId 'DeckPeerIdentityRejected,Receive-DeckAudience'

        $rejection = Read-DeckProtocolMessage -Stream $client -SessionId $session.SessionId -ExpectedMessageType 'connectionRejected'
        $rejection.payload.reason | Should -Match 'rejected'
        $buffer = [byte[]]::new(1)
        $client.Read($buffer, 0, 1) | Should -Be 0
    }

    It 'Does not retry a non-collision listener failure' {
        $script:listenerCalls = 0
        Mock New-DeckPresenterListener {
            $script:listenerCalls++
            throw [System.IO.IOException]::new('Injected non-collision listener failure')
        }

        { New-DeckPresenterSession -TemporaryRoot $script:temporaryRoot } |
            Should -Throw '*Injected non-collision listener failure*'
        $script:listenerCalls | Should -Be 1
    }

    It 'Does not use an existing path to retry a listener permission failure' {
        $script:listenerCalls = 0
        $script:originalListener = (Get-Command New-DeckPresenterListener).ScriptBlock
        Mock New-DeckPresenterListener {
            param($Session)
            $script:listenerCalls++
            if ($script:listenerCalls -eq 1) {
                [System.IO.File]::WriteAllText($Session.Endpoint, 'unrelated existing path')
                throw [System.UnauthorizedAccessException]::new('Injected listener permission failure')
            }
            & $script:originalListener $Session
        }

        { New-DeckPresenterSession -TemporaryRoot $script:temporaryRoot } |
            Should -Throw '*Injected listener permission failure*'
        $script:listenerCalls | Should -Be 1
    }

    It 'Cleans an owned socket and directory after a post-bind listener failure' -Skip:$IsWindows {
        $script:postBindListener = $null
        $script:postBindEndpoint = $null
        $script:postBindDirectory = $null
        $script:originalListener = (Get-Command New-DeckPresenterListener).ScriptBlock
        Mock New-DeckPresenterListener {
            param($Session)
            $script:postBindEndpoint = $Session.Endpoint
            $script:postBindDirectory = $Session.Directory
            $script:postBindListener = & $script:originalListener $Session
            throw [System.IO.IOException]::new('Injected post-bind listener failure')
        }

        try {
            { New-DeckPresenterSession -TemporaryRoot $script:temporaryRoot } |
                Should -Throw '*Injected post-bind listener failure*'
            [System.IO.File]::Exists($script:postBindEndpoint) | Should -Be $false
            [System.IO.Directory]::Exists($script:postBindDirectory) | Should -Be $false
        } finally {
            if ($null -ne $script:postBindListener) {
                $script:postBindListener.Dispose()
            }
        }
    }

    It 'Does not retry a listener path-length failure' {
        $script:listenerCalls = 0
        Mock New-DeckPresenterListener {
            $script:listenerCalls++
            throw [System.IO.PathTooLongException]::new('Injected path-length failure')
        }

        { New-DeckPresenterSession -TemporaryRoot $script:temporaryRoot } |
            Should -Throw '*Injected path-length failure*'
        $script:listenerCalls | Should -Be 1
    }

    It 'Does not retry a Unix directory creation failure' -Skip:$IsWindows {
        Mock New-Item {
            throw [System.UnauthorizedAccessException]::new('Injected directory permission failure')
        }
        Mock New-DeckPresenterListener { }

        { New-DeckPresenterSession -TemporaryRoot $script:temporaryRoot } |
            Should -Throw '*Injected directory permission failure*'
        Should -Invoke New-Item -Exactly 1
        Should -Invoke New-DeckPresenterListener -Exactly 0
    }

    It 'Preserves the primary endpoint error when partial rollback fails' -Skip:$IsWindows {
        $script:partialDirectory = $null
        Mock New-DeckPresenterListener {
            param($Session)
            $script:partialDirectory = $Session.Directory
            Set-Content -Path (Join-Path $Session.Directory 'unexpected.txt') -Value 'Do not delete'
            throw [System.IO.IOException]::new('Primary listener failure')
        }
        $script:cleanupErrors = $null
        try {
            { New-DeckPresenterSession -TemporaryRoot $script:temporaryRoot -ErrorVariable script:cleanupErrors -ErrorAction SilentlyContinue } |
                Should -Throw '*Primary listener failure*'
            $script:cleanupErrors.FullyQualifiedErrorId | Should -Contain 'DeckPresenterSessionDirectoryRollbackFailed,New-DeckPresenterSession'
            $cleanupError = $script:cleanupErrors | Where-Object FullyQualifiedErrorId -EQ 'DeckPresenterSessionDirectoryRollbackFailed,New-DeckPresenterSession'
            $cleanupError.Exception.Message | Should -Match 'partial Deck session directory'
        } finally {
            if ($script:partialDirectory -and [System.IO.Directory]::Exists($script:partialDirectory)) {
                Remove-Item -Path $script:partialDirectory -Recurse -Force
            }
        }
    }

    It 'Does not create session directories or endpoints with WhatIf' {
        $root = if ($IsWindows) { $TestDrive } else { Join-Path $TestDrive 'whatif-session' }
        if (-not $IsWindows) {
            New-Item -Path $root -ItemType Directory | Out-Null
        }

        $session = New-DeckPresenterSession -TemporaryRoot $root -WhatIf

        $session | Should -BeNullOrEmpty
        if (-not $IsWindows) {
            @(Get-ChildItem -Path $root).Count | Should -Be 0
        }
    }

    It 'Bypasses only endpoint confirmation with Force' {
        $session = New-DeckPresenterSession -TemporaryRoot $script:temporaryRoot
        $script:sessions += $session

        Close-DeckPresenterSession -Session $session -Force -WhatIf

        $session.IsClosed | Should -Be $false
        if (-not $IsWindows) {
            [System.IO.File]::Exists($session.Endpoint) | Should -Be $true
        }

        Close-DeckPresenterSession -Session $session -Force

        $session.IsClosed | Should -Be $true
        if (-not $IsWindows) {
            [System.IO.File]::Exists($session.Endpoint) | Should -Be $false
        }
    }

    It 'Leaves the endpoint intact when endpoint confirmation is refused' {
        $command = @"
. '$PSScriptRoot/../Private/Close-DeckPresenterSession.ps1'
`$directory = Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
`$endpoint = Join-Path `$directory 'deck.sock'
[System.IO.Directory]::CreateDirectory(`$directory) | Out-Null
[System.IO.File]::WriteAllText(`$endpoint, 'endpoint')
`$listener = [pscustomobject]@{}
`$listener | Add-Member -MemberType ScriptMethod -Name Dispose -Value {}
`$session = [pscustomobject]@{
    Listener = `$listener
    IsClosed = `$false
    Endpoint = `$endpoint
    OwnsEndpoint = `$true
    Directory = `$directory
    OwnsDirectory = `$true
    OwnsDiscovery = `$false
    DiscoveryPath = `$null
}
try {
    Close-DeckPresenterSession -Session `$session -Confirm:`$false
    [pscustomobject]@{
        EndpointExists = [System.IO.File]::Exists(`$endpoint)
        IsClosed = `$session.IsClosed
    } | ConvertTo-Json -Compress
} finally {
    Remove-Item -Path `$directory -Recurse -Force -ErrorAction SilentlyContinue
}
"@
        $encodedCommand = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($command))

        $output = 'N' | & (Get-Process -Id $PID).Path -NoProfile -EncodedCommand $encodedCommand

        $result = $output | Select-Object -Last 1 | ConvertFrom-Json
        $result.EndpointExists | Should -Be $true
        $result.IsClosed | Should -Be $false
    }

    It 'Closes without endpoint confirmation when the session owns no endpoint' {
        $command = @"
. '$PSScriptRoot/../Private/Close-DeckPresenterSession.ps1'
`$listener = [pscustomobject]@{ Disposed = `$false }
`$listener | Add-Member -MemberType ScriptMethod -Name Dispose -Value { `$this.Disposed = `$true }
`$session = [pscustomobject]@{
    Listener = `$listener
    IsClosed = `$false
    Endpoint = `$null
    OwnsEndpoint = `$false
    Directory = `$null
    OwnsDirectory = `$false
    OwnsDiscovery = `$false
    DiscoveryPath = `$null
}
Close-DeckPresenterSession -Session `$session -Confirm:`$false
[pscustomobject]@{
    ListenerDisposed = `$listener.Disposed
    IsClosed = `$session.IsClosed
} | ConvertTo-Json -Compress
"@
        $encodedCommand = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($command))

        $output = 'N' | & (Get-Process -Id $PID).Path -NoProfile -EncodedCommand $encodedCommand

        $result = $output | Select-Object -Last 1 | ConvertFrom-Json
        $result.ListenerDisposed | Should -Be $true
        $result.IsClosed | Should -Be $true
    }

    It 'Does not close or delete a presenter session with WhatIf' {
        $session = New-DeckPresenterSession -TemporaryRoot $script:temporaryRoot
        $script:sessions += $session

        Close-DeckPresenterSession -Session $session -WhatIf

        $session.IsClosed | Should -Be $false
        $session.Listener | Should -Not -BeNullOrEmpty
        if (-not $IsWindows) {
            [System.IO.File]::Exists($session.Endpoint) | Should -Be $true
            [System.IO.Directory]::Exists($session.Directory) | Should -Be $true
        }
    }

    It 'Rejects listener creation for a closed session with a meaningful error' {
        $session = New-DeckPresenterSession -TemporaryRoot $script:temporaryRoot
        $script:sessions += $session
        Close-DeckPresenterSession -Session $session -Force

        { New-DeckPresenterListener -Session $session } |
            Should -Throw -ErrorId 'DeckPresenterSessionClosed,New-DeckPresenterListener'
    }
}
