function New-DeckPresenterSession {
    <#
    .SYNOPSIS
        Creates an independent presenter session and endpoint.
    .DESCRIPTION
        Generates a random session identifier and pipe endpoint, then creates the first presenter-owned listener.
    .PARAMETER TemporaryRoot
        The rooted temporary parent for Unix session directories. The default is /tmp on Unix.
    .OUTPUTS
        System.Management.Automation.PSCustomObject
        The session identifier, endpoint, owned directory, and listener.
    .NOTES
        Endpoint collisions are retried with new random values without reclaiming an existing path.
    #>
    [CmdletBinding()]
    param(
        [Parameter()]
        [ValidateScript({ [System.IO.Path]::IsPathRooted($_) })]
        [string]$TemporaryRoot = $(if ($IsWindows) { [System.IO.Path]::GetTempPath() } else { '/tmp' })
    )

    $sessionId = [guid]::NewGuid().ToString('N')
    for ($attempt = 0; $attempt -lt 10; $attempt++) {
        $endpointToken = [guid]::NewGuid().ToString('N')
        $endpoint = $null
        $directory = $null
        $ownsDirectory = $false
        $listener = $null
        try {
            if ($IsWindows) {
                $endpoint = "deck-$endpointToken"
            } else {
                $directory = Join-Path -Path $TemporaryRoot -ChildPath "deck-$endpointToken"
                New-Item -Path $directory -ItemType Directory -ErrorAction Stop | Out-Null
                $ownsDirectory = $true
                $directoryMode = [System.IO.UnixFileMode]::UserRead -bor [System.IO.UnixFileMode]::UserWrite -bor [System.IO.UnixFileMode]::UserExecute
                [System.IO.File]::SetUnixFileMode($directory, $directoryMode)
                $endpoint = Join-Path -Path $directory -ChildPath 'p.sock'
            }

            $session = [pscustomobject]@{
                SessionId = $sessionId
                Endpoint = $endpoint
                Directory = $directory
                Listener = $null
                IsClosed = $false
            }
            $listener = New-DeckPresenterListener -Session $session
            $session.Listener = $listener
            return $session
        } catch [System.IO.IOException] {
            if ($null -ne $listener) {
                $listener.Dispose()
            }
            if ($ownsDirectory) {
                if ($endpoint -and [System.IO.File]::Exists($endpoint)) {
                    [System.IO.File]::Delete($endpoint)
                }
                if ($directory -and [System.IO.Directory]::Exists($directory)) {
                    [System.IO.Directory]::Delete($directory, $false)
                }
            }
            if ($attempt -eq 9) {
                throw
            }
        } catch {
            if ($null -ne $listener) {
                $listener.Dispose()
            }
            if ($ownsDirectory) {
                if ($endpoint -and [System.IO.File]::Exists($endpoint)) {
                    [System.IO.File]::Delete($endpoint)
                }
                if ($directory -and [System.IO.Directory]::Exists($directory)) {
                    [System.IO.Directory]::Delete($directory, $false)
                }
            }
            throw
        }
    }
}
