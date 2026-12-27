function Receive-DeckPresentation {
    <#
    .SYNOPSIS
        Receives presentation state and acknowledges a completed audience render.
    .DESCRIPTION
        Validates the presenter handshake, presentation, and absolute snapshot, invokes the audience renderer,
        then sends renderComplete or renderError.
    .PARAMETER Connection
        The connected audience.
    .PARAMETER Render
        A script block that receives the sanitized presentation and absolute snapshot.
    .EXAMPLE
        $result = Receive-DeckPresentation -Connection $connection -Render {
            param($presentation, $snapshot)
            [Console]::WriteLine("Rendering slide $($snapshot.slideIndex)")
        }
        Renders the received state and acknowledges its revision.
    .EXAMPLE
        $result = Receive-DeckPresentation -Connection $connection -Render {
            param($presentation, $snapshot)
            $script:currentPresentation = $presentation
            $script:currentSnapshot = $snapshot
        }
        Stores the sanitized presentation and absolute snapshot during the audience render.
    .EXAMPLE
        try {
            $result = Receive-DeckPresentation -Connection $connection -Render $renderAudience
        } catch {
            Write-Warning 'The presenter rejected the connection or sent invalid state.'
        }
        Handles handshake or protocol failure without acknowledging a render.
    .OUTPUTS
        System.Management.Automation.PSCustomObject
        The received presentation, snapshot, revision, and any render error.
    .NOTES
        No acknowledgement is sent when validation or rendering fails. A render failure sends renderError and
        leaves the connection available for later snapshots.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [object]$Connection,

        [Parameter(Mandatory = $true)]
        [scriptblock]$Render
    )

    $operationError = $null
    try {
        $readParameters = @{
            Stream = $Connection.Stream
            SessionId = $Connection.SessionId
            ExpectedMessageType = 'connectionAccepted', 'connectionRejected'
        }
        $response = Read-DeckProtocolMessage @readParameters
        if ($response.messageType -eq 'connectionRejected') {
            $operationError = [System.Management.Automation.ErrorRecord]::new(
                [System.UnauthorizedAccessException]::new([string]$response.payload.reason),
                'DeckAudienceConnectionRejected',
                [System.Management.Automation.ErrorCategory]::PermissionDenied,
                $Connection.SessionId
            )
        } else {
            $readParameters.ExpectedMessageType = 'presentation'
            $presentationMessage = Read-DeckProtocolMessage @readParameters
            $readParameters.ExpectedMessageType = 'navigationSnapshot'
            $snapshotMessage = Read-DeckProtocolMessage @readParameters
            $snapshotProperties = $snapshotMessage.payload.PSObject.Properties.Name
            if ($snapshotProperties -notcontains 'slideIndex' -or
                $snapshotProperties -notcontains 'visibleBulletCounts') {
                $operationError = [System.Management.Automation.ErrorRecord]::new(
                    [System.IO.InvalidDataException]::new('The navigation snapshot is not absolute.'),
                    'DeckProtocolInvalidSnapshot',
                    [System.Management.Automation.ErrorCategory]::InvalidData,
                    $snapshotMessage.payload
                )
            }
        }
    } catch {
        $operationError = $_
    }

    if ($null -ne $operationError) {
        try {
            $Connection.Stream.Dispose()
        } catch {
            $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                [System.InvalidOperationException]::new(
                    "Failed to dispose the Deck audience connection: $($_.Exception.Message)", $_.Exception),
                'DeckAudienceConnectionDisposeFailed',
                [System.Management.Automation.ErrorCategory]::InvalidOperation,
                $Connection.Stream
            )
            $PSCmdlet.WriteError($errorRecord)
        }
        $PSCmdlet.ThrowTerminatingError($operationError)
    }

    $renderError = $null
    try {
        & $Render $presentationMessage.payload $snapshotMessage.payload |
            Out-Null
    } catch {
        $renderError = $_
        $writeParameters = @{
            Stream = $Connection.Stream
            MessageType = 'renderError'
            SessionId = $Connection.SessionId
            Revision = $snapshotMessage.revision
            Payload = @{ reason = $renderError.Exception.Message }
        }
        Write-DeckProtocolMessage @writeParameters
    }
    if ($null -eq $renderError) {
        $writeParameters = @{
            Stream = $Connection.Stream
            MessageType = 'renderComplete'
            SessionId = $Connection.SessionId
            Revision = $snapshotMessage.revision
            Payload = @{}
        }
        Write-DeckProtocolMessage @writeParameters
    }

    [pscustomobject]@{
        Presentation = $presentationMessage.payload
        Snapshot = $snapshotMessage.payload
        Revision = $snapshotMessage.revision
        RenderError = $renderError
    }
}
