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
        Only genuine listener and pre-existing-directory collisions are retried. Collision paths are preserved;
        other startup errors use guarded rollback.
    #>
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
    [OutputType([pscustomobject])]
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
        $ownsEndpoint = $false
        $ownsDiscovery = $false
        $listener = $null
        $directoryCreationStarted = $false
        $listenerCreationStarted = $false
        $discoveryRegistrationStarted = $false
        $pairingCode = (Get-Random -Minimum 0 -Maximum 10000).ToString('D4')
        $discoveryPath = Join-Path -Path $TemporaryRoot -ChildPath "deck-$pairingCode.json"
        try {
            if ($IsWindows) {
                $endpoint = "deck-$endpointToken"
                $mutationTarget = $endpoint
            } else {
                $directory = Join-Path -Path $TemporaryRoot -ChildPath "deck-$endpointToken"
                $mutationTarget = $directory
            }
            if (-not $PSCmdlet.ShouldProcess(
                $mutationTarget, 'Create Deck presenter session directory and endpoint')) {
                return
            }

            if (-not $IsWindows) {
                $directoryCreationStarted = $true
                New-Item -Path $directory -ItemType Directory -ErrorAction Stop |
                    Out-Null
                $ownsDirectory = $true
                $directoryMode = [System.IO.UnixFileMode]::UserRead -bor
                    [System.IO.UnixFileMode]::UserWrite -bor [System.IO.UnixFileMode]::UserExecute
                [System.IO.File]::SetUnixFileMode($directory, $directoryMode)
                $endpoint = Join-Path -Path $directory -ChildPath 'p.sock'
            }

            $ownsEndpoint = -not $IsWindows
            $session = [pscustomobject]@{
                SessionId = $sessionId
                Endpoint = $endpoint
                Directory = $directory
                Listener = $null
                OwnsDirectory = $ownsDirectory
                OwnsEndpoint = $ownsEndpoint
                OwnsDiscovery = $false
                PairingCode = $pairingCode
                DiscoveryPath = $discoveryPath
                IsClosed = $false
            }
            $listenerCreationStarted = $true
            $listener = New-DeckPresenterListener -Session $session
            $session.Listener = $listener
            $discoveryRegistrationStarted = $true
            $discoveryParameters = @{
                TemporaryRoot = $TemporaryRoot
                PairingCode = $pairingCode
                SessionId = $sessionId
                Endpoint = $endpoint
            }
            Register-DeckDiscovery @discoveryParameters | Out-Null
            $ownsDiscovery = $true
            $session.OwnsDiscovery = $true
            $session
            return
        } catch {
            $primaryError = $_
            $isCollision = $false
            $isDiscoveryCollision = $discoveryRegistrationStarted -and
                $primaryError.FullyQualifiedErrorId -eq 'DeckDiscoveryCodeCollision,Register-DeckDiscovery'
            if ($isDiscoveryCollision) {
                $isCollision = $true
            }
            if ($directoryCreationStarted -and -not $ownsDirectory -and
                $primaryError.FullyQualifiedErrorId -eq
                    'DirectoryExist,Microsoft.PowerShell.Commands.NewItemCommand' -and
                $primaryError.CategoryInfo.Category -eq
                    [System.Management.Automation.ErrorCategory]::ResourceExists) {
                $isCollision = $true
            }
            if ($listenerCreationStarted) {
                $exception = $primaryError.Exception
                $ioException = $null
                $unauthorizedAccessException = $null
                while ($null -ne $exception) {
                    if ($exception -is [System.IO.IOException]) {
                        $ioException = $exception
                        break
                    }
                    if ($exception -is [System.UnauthorizedAccessException]) {
                        $unauthorizedAccessException = $exception
                        break
                    }
                    $exception = $exception.InnerException
                }
                if ($null -ne $ioException -and $ioException -isnot [System.IO.PathTooLongException] -and
                    $ioException.Message -match
                        'All pipe instances are busy|Address already in use|already exists') {
                    $isCollision = $true
                }
                # .NET 8 maps an existing Unix socket to this exact UnauthorizedAccessException with
                # FirstPipeInstance.
                # Use the listener exception itself; never probe another session's path.
                $firstInstanceMessage = "Access to the path '$endpoint' is denied."
                if (-not $IsWindows -and $null -ne $unauthorizedAccessException -and
                    $unauthorizedAccessException.Message -eq $firstInstanceMessage) {
                    $isCollision = $true
                }
            }

            if ($isCollision -and -not $isDiscoveryCollision) {
                $ownsDirectory = $false
                $ownsEndpoint = $false
            }

            if ($null -ne $listener) {
                try {
                    $listener.Dispose()
                } catch {
                    $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                        [System.InvalidOperationException]::new(
                            "Failed to dispose a partial Deck presenter listener: $($_.Exception.Message)",
                            $_.Exception),
                        'DeckPresenterPartialListenerDisposeFailed',
                        [System.Management.Automation.ErrorCategory]::InvalidOperation,
                        $listener
                    )
                    $PSCmdlet.WriteError($errorRecord)
                }
            }
            if ($ownsDiscovery -and $discoveryPath) {
                try {
                    if ([System.IO.File]::Exists($discoveryPath)) {
                        [System.IO.File]::Delete($discoveryPath)
                    }
                } catch {
                    $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                        [System.InvalidOperationException]::new(
                            "Failed to remove partial Deck discovery ${discoveryPath}: $($_.Exception.Message)",
                            $_.Exception),
                        'DeckDiscoveryRollbackFailed',
                        [System.Management.Automation.ErrorCategory]::InvalidOperation,
                        $discoveryPath
                    )
                    $PSCmdlet.WriteError($errorRecord)
                }
            }
            if ($ownsEndpoint -and $endpoint) {
                try {
                    if ([System.IO.File]::Exists($endpoint) -and
                        $PSCmdlet.ShouldProcess($endpoint, 'Delete partial Deck presenter endpoint')) {
                        [System.IO.File]::Delete($endpoint)
                    }
                } catch {
                    $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                        [System.InvalidOperationException]::new(
                            ("Failed to remove partial Deck presenter endpoint ${endpoint}: " +
                                $_.Exception.Message),
                            $_.Exception),
                        'DeckPresenterEndpointRollbackFailed',
                        [System.Management.Automation.ErrorCategory]::InvalidOperation,
                        $endpoint
                    )
                    $PSCmdlet.WriteError($errorRecord)
                }
            }
            if ($ownsDirectory -and $directory) {
                try {
                    if ([System.IO.Directory]::Exists($directory) -and
                        $PSCmdlet.ShouldProcess($directory, 'Delete partial Deck session directory')) {
                        [System.IO.Directory]::Delete($directory, $false)
                    }
                } catch {
                    $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                        [System.InvalidOperationException]::new(
                            ("Failed to remove partial Deck session directory ${directory}: " +
                                $_.Exception.Message),
                            $_.Exception),
                        'DeckPresenterSessionDirectoryRollbackFailed',
                        [System.Management.Automation.ErrorCategory]::InvalidOperation,
                        $directory
                    )
                    $PSCmdlet.WriteError($errorRecord)
                }
            }

            if ($isCollision -and $attempt -lt 9) {
                continue
            }
            $PSCmdlet.ThrowTerminatingError($primaryError)
        }
    }
}
