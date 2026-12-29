BeforeAll {
    . "$PSScriptRoot/../Private/Get-DeckProtocolDefinition.ps1"
    . "$PSScriptRoot/../Private/ConvertTo-DeckProtocolFrame.ps1"
    . "$PSScriptRoot/../Private/ConvertFrom-DeckProtocolMessage.ps1"
    . "$PSScriptRoot/../Private/Write-DeckProtocolMessage.ps1"
    . "$PSScriptRoot/../Private/Read-DeckProtocolMessage.ps1"
    . "$PSScriptRoot/../Private/Write-DeckProtocolMessageAsync.ps1"
    . "$PSScriptRoot/../Private/Start-DeckProtocolRead.ps1"
    . "$PSScriptRoot/../Private/Complete-DeckProtocolRead.ps1"
}

Describe 'Asynchronous Deck protocol IO' -Tag 'Integration' {
    It 'Writes and reads an absolute navigation snapshot without blocking the caller' {
        $stream = [System.IO.MemoryStream]::new()
        $snapshot = [ordered]@{ slideIndex = 2; visibleBulletCounts = @(0, 1, 0) }

        $write = Write-DeckProtocolMessageAsync -Stream $stream -MessageType 'navigationSnapshot' -SessionId 'session' -Revision 7 -Payload $snapshot
        $write.GetAwaiter().GetResult()
        $stream.Position = 0
        $read = Start-DeckProtocolRead -Stream $stream -SessionId 'session' -ExpectedMessageType 'navigationSnapshot'
        $message = Complete-DeckProtocolRead -Read $read

        $message.revision | Should -Be 7
        $message.payload.slideIndex | Should -Be 2
        $message.payload.visibleBulletCounts | Should -Be @(0, 1, 0)
        $read.Stage | Should -Be 'Done'
        $stream.Dispose()
    }

    It 'Leaves a pipe read pending until a frame arrives' {
        $server = [System.IO.Pipes.AnonymousPipeServerStream]::new([System.IO.Pipes.PipeDirection]::In)
        $client = [System.IO.Pipes.AnonymousPipeClientStream]::new([System.IO.Pipes.PipeDirection]::Out, $server.ClientSafePipeHandle)
        try {
            $read = Start-DeckProtocolRead -Stream $server -SessionId 'session' -ExpectedMessageType 'renderComplete'
            Complete-DeckProtocolRead -Read $read | Should -BeNullOrEmpty

            $write = Write-DeckProtocolMessageAsync -Stream $client -MessageType 'renderComplete' -SessionId 'session' -Revision 4 -Payload @{}
            $write.GetAwaiter().GetResult()
            $message = $null
            for ($attempt = 0; $attempt -lt 100 -and $null -eq $message; $attempt++) {
                $message = Complete-DeckProtocolRead -Read $read
            }

            $message.messageType | Should -Be 'renderComplete'
            $message.revision | Should -Be 4
        } finally {
            $client.Dispose()
            $server.Dispose()
        }
    }

    It 'Uses the existing protocol validation for asynchronous reads' {
        $stream = [System.IO.MemoryStream]::new()
        $json = [System.Text.Encoding]::UTF8.GetBytes('{"protocolVersion":1,"messageType":"renderComplete","sessionId":"other","revision":1,"payload":{}}')
        $stream.Write([System.BitConverter]::GetBytes($json.Length), 0, 4)
        $stream.Write($json, 0, $json.Length)
        $stream.Position = 0
        $read = Start-DeckProtocolRead -Stream $stream -SessionId 'expected' -ExpectedMessageType 'renderComplete'

        { Complete-DeckProtocolRead -Read $read } | Should -Throw -ErrorId 'DeckProtocolWrongSession,Complete-DeckProtocolRead'
        $stream.Dispose()
    }
}
