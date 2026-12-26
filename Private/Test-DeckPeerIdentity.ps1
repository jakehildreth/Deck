function Test-DeckPeerIdentity {
    <#
    .SYNOPSIS
        Compares presenter and audience connection identities.
    .DESCRIPTION
        Requires the same user on every platform and matching elevation on Windows before presentation content
        is exchanged.
    .PARAMETER Presenter
        The presenter identity.
    .PARAMETER Audience
        The audience identity supplied in its hello envelope.
    .PARAMETER Platform
        The platform whose identity rules apply.
    .EXAMPLE
        Test-DeckPeerIdentity -Presenter $presenter -Audience $audience -Platform 'Windows'
        Checks the user and elevation of two Windows peers.
    .EXAMPLE
        Test-DeckPeerIdentity -Presenter $presenter -Audience $audience -Platform 'Unix'
        Checks the user identity of two Unix peers.
    .EXAMPLE
        $parameters = @{
            Presenter = $presenter
            Audience = $hello.payload
            Platform = $presenter.Platform
        }
        $accepted = Test-DeckPeerIdentity @parameters
        Validates an audience hello payload before presentation content is sent.
    .OUTPUTS
        System.Boolean
        True when the peer identity is accepted; otherwise false.
    .NOTES
        NamedPipeServerStream with CurrentUserOnly supplies the operating-system same-user boundary.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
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
        $false
    } elseif ($Platform -eq 'Windows') {
        $invalidElevation = $false
        foreach ($identity in @($Presenter, $Audience)) {
            $elevationProperty = $identity.PSObject.Properties['IsElevated']
            if ($null -eq $elevationProperty -or $identity.IsElevated -isnot [bool]) {
                $invalidElevation = $true
            }
        }
        if ($invalidElevation -or $Presenter.IsElevated -ne $Audience.IsElevated) {
            $false
        } else {
            $true
        }
    } else {
        $true
    }
}
