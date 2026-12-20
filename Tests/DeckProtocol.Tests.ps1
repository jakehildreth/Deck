BeforeAll {
    . "$PSScriptRoot/../Private/Write-DeckProtocolMessage.ps1"
    . "$PSScriptRoot/../Private/Read-DeckProtocolMessage.ps1"
}

Describe 'Deck protocol framing' {
    It 'Round-trips an absolute navigation snapshot in a little-endian length-prefixed envelope' {
        $stream = [System.IO.MemoryStream]::new()
        $payload = @{
            slideIndex = 3
            visibleBulletCounts = @(1, 2)
        }

        Write-DeckProtocolMessage -Stream $stream -MessageType 'navigationSnapshot' -SessionId 'session-1' -Revision 42 -Payload $payload
        $stream.Position = 0

        $header = [byte[]]::new(4)
        $stream.ReadExactly($header, 0, 4)
        [System.BitConverter]::ToInt32($header, 0) | Should -Be ($stream.Length - 4)

        $stream.Position = 0
        $message = Read-DeckProtocolMessage -Stream $stream -SessionId 'session-1' -ExpectedMessageType 'navigationSnapshot'
        $message.protocolVersion | Should -Be 1
        $message.messageType | Should -Be 'navigationSnapshot'
        $message.sessionId | Should -Be 'session-1'
        $message.revision | Should -Be 42
        $message.payload.slideIndex | Should -Be 3
        $message.payload.visibleBulletCounts | Should -Be @(1, 2)
    }

    It 'Rejects invalid or oversized payload length <Length> for <MessageType>' -ForEach @(
        @{ Length = 0; MessageType = 'navigationSnapshot' }
        @{ Length = -1; MessageType = 'navigationSnapshot' }
        @{ Length = 65537; MessageType = 'navigationSnapshot' }
        @{ Length = 16777217; MessageType = 'presentation' }
    ) {
        $stream = [System.IO.MemoryStream]::new()
        $header = [System.BitConverter]::GetBytes([int]$Length)
        $stream.Write($header, 0, $header.Length)
        $stream.Position = 0

        { Read-DeckProtocolMessage -Stream $stream -ExpectedMessageType $MessageType } |
            Should -Throw '*Invalid protocol payload length*'
    }

    It 'Rejects an oversized control frame before writing it' {
        $stream = [System.IO.MemoryStream]::new()
        $payload = @{ reason = [string]::new('x', 64KB) }

        { Write-DeckProtocolMessage -Stream $stream -MessageType 'renderError' -SessionId 'session-1' -Revision 1 -Payload $payload } |
            Should -Throw '*exceeds*'
        $stream.Length | Should -Be 0
    }

    It 'Rejects an oversized sanitized-presentation frame before writing it' {
        $stream = [System.IO.MemoryStream]::new()
        $payload = @{ content = [string]::new('x', 16MB) }

        { Write-DeckProtocolMessage -Stream $stream -MessageType 'presentation' -SessionId 'session-1' -Revision 1 -Payload $payload } |
            Should -Throw '*exceeds*'
        $stream.Length | Should -Be 0
    }

    It 'Rejects malformed JSON' {
        $stream = [System.IO.MemoryStream]::new()
        $bytes = [System.Text.Encoding]::UTF8.GetBytes('{not json')
        $header = [System.BitConverter]::GetBytes($bytes.Length)
        $stream.Write($header, 0, $header.Length)
        $stream.Write($bytes, 0, $bytes.Length)
        $stream.Position = 0

        { Read-DeckProtocolMessage -Stream $stream } | Should -Throw
    }

    It 'Rejects an envelope without a payload property' {
        $stream = [System.IO.MemoryStream]::new()
        $json = ConvertTo-Json -InputObject ([ordered]@{
            protocolVersion = 1
            messageType = 'navigationSnapshot'
            sessionId = 'session-1'
            revision = 1
        }) -Compress
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($json)
        $header = [System.BitConverter]::GetBytes($bytes.Length)
        $stream.Write($header, 0, $header.Length)
        $stream.Write($bytes, 0, $bytes.Length)
        $stream.Position = 0

        { Read-DeckProtocolMessage -Stream $stream } | Should -Throw '*missing payload*'
    }

    It 'Rejects a wrong session before returning the envelope' {
        $stream = [System.IO.MemoryStream]::new()
        Write-DeckProtocolMessage -Stream $stream -MessageType 'navigationSnapshot' -SessionId 'session-1' -Revision 1 -Payload @{}
        $stream.Position = 0

        { Read-DeckProtocolMessage -Stream $stream -SessionId 'session-2' } |
            Should -Throw '*session identifier does not match*'
    }

    It 'Rejects an incompatible protocol version' {
        $stream = [System.IO.MemoryStream]::new()
        Write-DeckProtocolMessage -Stream $stream -MessageType 'navigationSnapshot' -SessionId 'session-1' -Revision 1 -Payload @{} -ProtocolVersion 2
        $stream.Position = 0

        { Read-DeckProtocolMessage -Stream $stream } | Should -Throw '*Unsupported protocol version*'
    }
}
