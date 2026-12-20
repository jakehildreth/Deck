function New-DeckPresenterSession {
    <#
    .SYNOPSIS
        Creates an independent presenter session and endpoint.
    .DESCRIPTION
        Generates a random session identifier and pipe endpoint, then creates the first presenter-owned listener.
    .PARAMETER TemporaryRoot
        The rooted temporary parent for Unix session directories. The default is /tmp on Unix.
    .EXAMPLE
        $session = New-DeckPresenterSession
        Creates a presenter session in the default temporary location.
    .EXAMPLE
        $session = New-DeckPresenterSession -TemporaryRoot '/tmp/deck-tests'
        Creates a presenter session under a specific Unix temporary root.
    .EXAMPLE
        New-DeckPresenterSession -WhatIf
        Describes session creation without creating a directory, socket, or named pipe.
    .OUTPUTS
        System.Management.Automation.PSCustomObject
        The session identifier, endpoint, owned directory, and listener.
    .NOTES
        Only genuine listener endpoint collisions are retried. Other startup errors are preserved after guarded rollback.
    #>
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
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
        $listenerCreationStarted = $false
        try {
            if ($IsWindows) {
                $endpoint = "deck-$endpointToken"
                $mutationTarget = $endpoint
            } else {
                $directory = Join-Path -Path $TemporaryRoot -ChildPath "deck-$endpointToken"
                $mutationTarget = $directory
            }
            if (-not $PSCmdlet.ShouldProcess($mutationTarget, 'Create Deck presenter session directory and endpoint')) {
                return
            }

            if (-not $IsWindows) {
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
            $listenerCreationStarted = $true
            $listener = New-DeckPresenterListener -Session $session
            $session.Listener = $listener
            return $session
        } catch {
            $primaryError = $_
            $isCollision = $false
            if ($listenerCreationStarted) {
                $exception = $primaryError.Exception
                $ioException = $null
                while ($null -ne $exception) {
                    if ($exception -is [System.IO.IOException]) {
                        $ioException = $exception
                        break
                    }
                    $exception = $exception.InnerException
                }
                if ($null -ne $ioException -and $ioException -isnot [System.IO.PathTooLongException] -and
                    $ioException.Message -match 'All pipe instances are busy|Address already in use|already exists') {
                    $isCollision = $true
                }
            }

            if ($null -ne $listener) {
                try {
                    $listener.Dispose()
                } catch {
                    Write-Warning -Message "Failed to dispose a partial Deck presenter listener: $_" -WarningAction Continue
                }
            }
            if ($ownsDirectory) {
                if ($endpoint) {
                    try {
                        if ([System.IO.File]::Exists($endpoint) -and $PSCmdlet.ShouldProcess($endpoint, 'Delete partial Deck presenter endpoint')) {
                            [System.IO.File]::Delete($endpoint)
                        }
                    } catch {
                        Write-Warning -Message "Failed to remove partial Deck presenter endpoint ${endpoint}: $_" -WarningAction Continue
                    }
                }
                if ($directory) {
                    try {
                        if ([System.IO.Directory]::Exists($directory) -and $PSCmdlet.ShouldProcess($directory, 'Delete partial Deck session directory')) {
                            [System.IO.Directory]::Delete($directory, $false)
                        }
                    } catch {
                        Write-Warning -Message "Failed to remove partial Deck session directory ${directory}: $_" -WarningAction Continue
                    }
                }
            }

            if ($isCollision -and $attempt -lt 9) {
                continue
            }
            $PSCmdlet.ThrowTerminatingError($primaryError)
        }
    }
}
