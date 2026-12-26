function Register-DeckDiscovery {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [string]$TemporaryRoot,

        [Parameter(Mandatory = $true)]
        [string]$PairingCode,

        [Parameter(Mandatory = $true)]
        [string]$SessionId,

        [Parameter(Mandatory = $true)]
        [string]$Endpoint
    )

    $path = Join-Path -Path $TemporaryRoot -ChildPath "deck-$PairingCode.json"
    $stream = $null
    try {
        if (-not $PSCmdlet.ShouldProcess($path, 'Create Deck discovery registration')) {
            return
        }
        $stream = [System.IO.FileStream]::new(
            $path,
            [System.IO.FileMode]::CreateNew,
            [System.IO.FileAccess]::Write,
            [System.IO.FileShare]::None
        )
        $writer = [System.IO.StreamWriter]::new($stream, [System.Text.UTF8Encoding]::new($false))
        try {
            $writer.Write((@{ SessionId = $SessionId; Endpoint = $Endpoint } | ConvertTo-Json -Compress))
        } finally {
            $writer.Dispose()
        }
        if (-not $IsWindows) {
            $fileMode = [System.IO.UnixFileMode]::UserRead -bor [System.IO.UnixFileMode]::UserWrite
            [System.IO.File]::SetUnixFileMode($path, $fileMode)
        }
        return $path
    } catch [System.IO.IOException] {
        if ($null -eq $stream -and [System.IO.File]::Exists($path)) {
            $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                $_.Exception,
                'DeckDiscoveryCodeCollision',
                [System.Management.Automation.ErrorCategory]::ResourceExists,
                $path
            )
            $PSCmdlet.ThrowTerminatingError($errorRecord)
        }
        if ($null -ne $stream) {
            $stream.Dispose()
            [System.IO.File]::Delete($path)
        }
        throw
    } catch {
        if ($null -ne $stream) {
            $stream.Dispose()
            [System.IO.File]::Delete($path)
        }
        throw
    }
}
