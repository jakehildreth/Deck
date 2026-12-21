function Start-DeckAudience {
    <#
    .SYNOPSIS
        Connects a read-only audience to a Deck presenter.
    .DESCRIPTION
        Receives a sanitized presentation and absolute snapshots, renders completed states, sends acknowledgements, and accepts only local exit input.
    .PARAMETER SessionId
        Opaque presenter session identifier.
    .PARAMETER Endpoint
        Opaque presenter named-pipe endpoint.
    .EXAMPLE
        Start-DeckAudience -SessionId $id -Endpoint $endpoint
        Connects to a presenter and renders its current slide.
    .EXAMPLE
        Start-DeckAudience -SessionId 'abc123' -Endpoint '/tmp/deck/p.sock'
        Connects to a Unix presenter endpoint.
    .EXAMPLE
        Start-DeckAudience -SessionId 'abc123' -Endpoint 'deck-pipe'
        Connects to a Windows presenter endpoint.
    .OUTPUTS
        None.
    .NOTES
        The audience never reads or parses the Markdown source and never deletes presenter endpoints or sources.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$SessionId,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Endpoint
    )

    $connection = $null
    try {
        $connection = Connect-DeckAudience -SessionId $SessionId -Endpoint $Endpoint
        Write-Host "`e[?25l" -NoNewline
        $received = Receive-DeckPresentation -Connection $connection -Render {
            param($presentation, $snapshot)
            Write-Verbose "Audience initial snapshot: slide $($snapshot.slideIndex), bullets $($snapshot.visibleBulletCounts[$snapshot.slideIndex])"
            Show-DeckAudienceSnapshot -Presentation $presentation -Snapshot $snapshot
        }
        $presentation = $received.Presentation
        if ($null -ne $received.RenderError) {
            Write-Host "Audience render error: $($received.RenderError.Exception.Message)"
            if ($received.RenderError.Exception -is [System.IO.IOException]) {
                return
            }
        }

        while ($true) {
            if ((Get-DeckAudienceAction) -eq 'Exit') {
                return
            }
            $read = Start-DeckProtocolRead -Stream $connection.Stream -SessionId $SessionId -ExpectedMessageType 'navigationSnapshot'
            $message = $null
            while ($null -eq $message) {
                if ((Get-DeckAudienceAction) -eq 'Exit') {
                    return
                }
                try {
                    $message = Complete-DeckProtocolRead -Read $read
                } catch {
                    Write-Host 'The presenter disconnected. Audience view closed.'
                    return
                }
                if ($null -eq $message) {
                    Start-Sleep -Milliseconds 10
                }
            }

            try {
                Write-Verbose "Audience snapshot revision $($message.revision): slide $($message.payload.slideIndex), bullets $($message.payload.visibleBulletCounts[$message.payload.slideIndex])"
                Show-DeckAudienceSnapshot -Presentation $presentation -Snapshot $message.payload
            } catch {
                $renderError = $_
                try {
                    $task = Write-DeckProtocolMessageAsync -Stream $connection.Stream -MessageType 'renderError' -SessionId $SessionId -Revision $message.revision -Payload @{ reason = $renderError.Exception.Message }
                    $null = $task.GetAwaiter().GetResult()
                } catch {
                    Write-Host 'The presenter disconnected. Audience view closed.'
                    return
                }
                Write-Host "Audience render error: $($renderError.Exception.Message)"
                if ($renderError.Exception -is [System.IO.IOException]) {
                    return
                }
                continue
            }

            try {
                $task = Write-DeckProtocolMessageAsync -Stream $connection.Stream -MessageType 'renderComplete' -SessionId $SessionId -Revision $message.revision -Payload @{}
                $null = $task.GetAwaiter().GetResult()
            } catch {
                Write-Host 'The presenter disconnected. Audience view closed.'
                return
            }
        }
    } finally {
        if ($null -ne $connection) {
            $connection.Stream.Dispose()
        }
        Write-Host "`e[?25h" -NoNewline
    }
}
