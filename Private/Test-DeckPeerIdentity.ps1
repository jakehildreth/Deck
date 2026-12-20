function Test-DeckPeerIdentity {
    <#
    .SYNOPSIS
        Compares presenter and audience connection identities.
    .DESCRIPTION
        Requires the same user on every platform and matching elevation on Windows before presentation content is exchanged.
    .PARAMETER Presenter
        The presenter identity.
    .PARAMETER Audience
        The audience identity supplied in its hello envelope.
    .PARAMETER Platform
        The platform whose identity rules apply.
    .OUTPUTS
        System.Boolean
        True when the peer identity is accepted; otherwise false.
    .NOTES
        NamedPipeServerStream with CurrentUserOnly supplies the operating-system same-user boundary.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object]$Presenter,

        [Parameter(Mandatory = $true)]
        [object]$Audience,

        [Parameter(Mandatory = $true)]
        [ValidateSet('Windows', 'Unix')]
        [string]$Platform
    )

    if ([string]$Presenter.User -cne [string]$Audience.User) {
        return $false
    }
    if ($Platform -eq 'Windows' -and [bool]$Presenter.IsElevated -ne [bool]$Audience.IsElevated) {
        return $false
    }

    return $true
}
