function Get-DeckPeerIdentity {
    <#
    .SYNOPSIS
        Gets the current process identity for a Deck connection.
    .DESCRIPTION
        Returns the current user and, on Windows, whether the process is elevated.
    .EXAMPLE
        $identity = Get-DeckPeerIdentity
        Gets the current process connection identity.
    .EXAMPLE
        $identity = Get-DeckPeerIdentity
        $identity.User
        Displays the current user identity sent during the audience handshake.
    .EXAMPLE
        $identity = Get-DeckPeerIdentity
        $parameters = @{
            Stream = $client
            MessageType = 'audienceHello'
            SessionId = $sessionId
            Revision = 0
            Payload = $identity
        }
        Write-DeckProtocolMessage @parameters
        Sends the current identity in an audience hello.
    .OUTPUTS
        System.Management.Automation.PSCustomObject
        The local user, elevation state, and platform.
    .NOTES
        The audience sends this identity in its hello envelope before receiving presentation content.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    if ($IsWindows) {
        $identity = [System.Security.Principal.WindowsIdentity]::GetCurrent()
        try {
            $principal = [System.Security.Principal.WindowsPrincipal]::new($identity)
            $user = $identity.User.Value
            $isElevated = $principal.IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)
        } finally {
            $identity.Dispose()
        }
        $platform = 'Windows'
    } else {
        $user = [System.Environment]::UserName
        $isElevated = $false
        $platform = 'Unix'
    }

    [pscustomobject]@{
        User = $user
        IsElevated = $isElevated
        Platform = $platform
    }
}
