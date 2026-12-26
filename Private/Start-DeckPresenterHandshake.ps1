function Start-DeckPresenterHandshake {
    <#
    .SYNOPSIS
        Starts a nonblocking presenter audience handshake.
    .DESCRIPTION
        Starts an asynchronous audience-hello read and retains the sanitized presentation and absolute snapshot
        for subsequent frame writes.
    .PARAMETER Session
        The presenter session and its endpoint identity.
    .PARAMETER Listener
        The connected listener to use. The default is the session's primary listener.
    .PARAMETER Presentation
        The sanitized presentation. It must not contain speaker notes.
    .PARAMETER Snapshot
        The current absolute navigation snapshot.
    .PARAMETER Revision
        The current navigation revision.
    .PARAMETER AlreadyConnected
        Rejects a valid additional audience with an already-connected reason instead of sending deck content.
    .EXAMPLE
        $parameters = @{
            Session = $session
            Presentation = $presentation
            Snapshot = $snapshot
            Revision = 4
        }
        $handshake = Start-DeckPresenterHandshake @parameters
        Starts a normal reconnect handshake.
    .EXAMPLE
        $parameters = @{
            Session = $session
            Listener = $secondary
            Presentation = $presentation
            Snapshot = $snapshot
            Revision = 4
            AlreadyConnected = $true
        }
        $handshake = Start-DeckPresenterHandshake @parameters
        Starts a rejection handshake for a second simultaneous audience.
    .EXAMPLE
        $parameters = @{
            Session = $session
            Presentation = $presentation
            Snapshot = $snapshot
            Revision = 0
        }
        $handshake = Start-DeckPresenterHandshake @parameters
        Starts the initial audience handshake after the listener connects.
    .OUTPUTS
        System.Management.Automation.PSCustomObject
        Pending handshake state for Complete-DeckPresenterHandshake.
    .NOTES
        The function never waits for peer IO. The caller polls completion while continuing presenter navigation.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    [System.Diagnostics.CodeAnalysis.SuppressMessageAttribute(
        'PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Constructs pending operation state; ' +
            'the caller owns the state-changing handshake action.')]
    param(
        [Parameter(Mandatory = $true)]
        [object]$Session,

        [Parameter()]
        [AllowNull()]
        [System.IO.Stream]$Listener,

        [Parameter(Mandatory = $true)]
        [object]$Presentation,

        [Parameter(Mandatory = $true)]
        [object]$Snapshot,

        [Parameter(Mandatory = $true)]
        [ValidateRange(0, [long]::MaxValue)]
        [long]$Revision,

        [Parameter()]
        [switch]$AlreadyConnected
    )

    if ($null -eq $Listener) {
        $Listener = $Session.Listener
    }
    $read = Start-DeckProtocolRead -Stream $Listener -ExpectedMessageType 'audienceHello'
    Write-Verbose 'Presenter handshake stage: Hello (waiting for audienceHello)'
    [pscustomobject]@{
        Session = $Session
        Listener = $Listener
        Presentation = $Presentation
        Snapshot = $Snapshot
        Revision = $Revision
        SentRevision = $null
        AlreadyConnected = $AlreadyConnected.IsPresent
        Stage = 'Hello'
        Read = $read
        PendingWrite = $null
        RejectionReason = $null
    }
}
