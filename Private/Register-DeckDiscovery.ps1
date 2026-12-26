function Register-DeckDiscovery {
    <#
    .SYNOPSIS
        Registers a presenter session for discovery by pairing code.
    .DESCRIPTION
        Creates a discovery file that maps a four-digit pairing code to a presenter session identifier and
        endpoint. The file is created exclusively so an existing registration is never overwritten.
    .PARAMETER TemporaryRoot
        The directory in which to create the discovery registration file.
    .PARAMETER PairingCode
        The four-digit pairing code used to identify the presenter session.
    .PARAMETER SessionId
        The identifier of the presenter session to register.
    .PARAMETER Endpoint
        The presenter session endpoint to store in the discovery registration.
    .EXAMPLE
        $parameters = @{
            TemporaryRoot = '/tmp'
            PairingCode = '0042'
            SessionId = '8f0c3f2a'
            Endpoint = '/tmp/deck-8f0c3f2a/p.sock'
        }
        Register-DeckDiscovery @parameters
        Creates the discovery registration and returns its file path.
    .EXAMPLE
        $parameters = @{
            TemporaryRoot = '/tmp'
            PairingCode = '0042'
            SessionId = '8f0c3f2a'
            Endpoint = '/tmp/deck-8f0c3f2a/p.sock'
            WhatIf = $true
        }
        Register-DeckDiscovery @parameters
        Describes the registration without creating a discovery file.
    .OUTPUTS
        System.String
        The path to the discovery registration file. No output is returned when ShouldProcess declines the
        operation.
    .NOTES
        On Unix, the discovery file is restricted to the current user. Failed registrations remove partially
        created files; pairing-code collisions leave existing registrations unchanged.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([string])]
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
        $writer = [System.IO.StreamWriter]::new(
            $stream, [System.Text.UTF8Encoding]::new($false))
        try {
            $writer.Write((@{ SessionId = $SessionId; Endpoint = $Endpoint } |
                ConvertTo-Json -Compress))
        } finally {
            $writer.Dispose()
        }
        if (-not $IsWindows) {
            $fileMode = [System.IO.UnixFileMode]::UserRead -bor [System.IO.UnixFileMode]::UserWrite
            [System.IO.File]::SetUnixFileMode($path, $fileMode)
        }
        $path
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
