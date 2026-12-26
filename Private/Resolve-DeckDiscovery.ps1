function Resolve-DeckDiscovery {
    <#
    .SYNOPSIS
        Resolves a presenter pairing code to its session information.
    .DESCRIPTION
        Reads the discovery registration for a four-digit pairing code and returns the presenter session
        identifier and endpoint.
    .PARAMETER TemporaryRoot
        The directory containing discovery registration files. Defaults to the system temporary directory on
        Windows and /tmp on other platforms.
    .PARAMETER PairingCode
        The four-digit pairing code whose presenter session information should be resolved.
    .EXAMPLE
        Resolve-DeckDiscovery -PairingCode '0042'
        Resolves a pairing code using the default temporary directory.
    .EXAMPLE
        Resolve-DeckDiscovery -TemporaryRoot '/tmp/deck-tests' -PairingCode '0042'
        Resolves a pairing code from a specific temporary directory.
    .OUTPUTS
        System.Management.Automation.PSCustomObject
        An object containing the SessionId and Endpoint properties.
    .NOTES
        The pairing code must contain exactly four digits. A terminating error is reported when the code is
        invalid or no matching registration exists.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter()]
        [ValidateScript({ [System.IO.Path]::IsPathRooted($_) })]
        [string]$TemporaryRoot = $(if ($IsWindows) { [System.IO.Path]::GetTempPath() } else { '/tmp' }),

        [Parameter(Mandatory = $true)]
        [string]$PairingCode
    )

    if ($PairingCode -notmatch '^\d{4}$') {
        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
            [System.ArgumentException]::new('The presenter code must contain exactly four digits.'),
            'DeckDiscoveryInvalidCode',
            [System.Management.Automation.ErrorCategory]::InvalidArgument,
            $PairingCode
        )
        $PSCmdlet.ThrowTerminatingError($errorRecord)
    }

    $path = Join-Path -Path $TemporaryRoot -ChildPath "deck-$PairingCode.json"
    if (-not [System.IO.File]::Exists($path)) {
        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
            [System.IO.FileNotFoundException]::new("No presenter was found for code $PairingCode."),
            'DeckDiscoveryNotFound',
            [System.Management.Automation.ErrorCategory]::ObjectNotFound,
            $PairingCode
        )
        $PSCmdlet.ThrowTerminatingError($errorRecord)
    }

    [System.IO.File]::ReadAllText($path) |
        ConvertFrom-Json
}
