function Resolve-DeckDiscovery {
    [CmdletBinding()]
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

    return [System.IO.File]::ReadAllText($path) | ConvertFrom-Json
}
