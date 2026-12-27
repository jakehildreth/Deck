function Close-DeckPresenterSession {
    <#
    .SYNOPSIS
        Disposes a presenter listener and cleans its owned endpoint.
    .DESCRIPTION
        Closes the active listener, deletes only the session-owned Unix socket, and removes its directory
        when empty.
    .PARAMETER Session
        The presenter session to close.
    .PARAMETER Force
        Bypasses the additional confirmation before deleting the endpoint.
    .EXAMPLE
        Close-DeckPresenterSession -Session $session
        Closes a presenter session and removes its owned endpoint.
    .EXAMPLE
        Close-DeckPresenterSession -Session $session -WhatIf
        Describes cleanup without closing the listener or deleting paths.
    .EXAMPLE
        Close-DeckPresenterSession -Session $session -Confirm
        Prompts before closing the session and deleting its owned endpoint.
    .OUTPUTS
        None.
    .NOTES
        Every cleanup operation is guarded. Cleanup failures report non-terminating errors without replacing
        the presentation outcome.
    #>
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
    [OutputType([void])]
    param(
        [Parameter(Mandatory = $true)]
        [object]$Session,

        [Parameter()]
        [switch]$Force
    )

    if ($Session.IsClosed) {
        return
    }
    $target = if ($Session.Endpoint) { $Session.Endpoint } else { 'Deck presenter session' }
    if (-not $PSCmdlet.ShouldProcess($target, 'Close Deck presenter session and delete its owned endpoint')) {
        return
    }
    $ownsNonemptyEndpoint = $Session.OwnsEndpoint -and
        -not [string]::IsNullOrWhiteSpace([string]$Session.Endpoint)
    if ($ownsNonemptyEndpoint -and -not $Force.IsPresent -and
        -not $PSCmdlet.ShouldContinue('Delete the Deck-owned endpoint?', 'Confirm endpoint deletion')) {
        return
    }

    try {
        if ($null -ne $Session.Listener) {
            $Session.Listener.Dispose()
        }
    } catch {
        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
            [System.InvalidOperationException]::new(
                "Failed to dispose the Deck presenter listener: $($_.Exception.Message)", $_.Exception),
            'DeckPresenterListenerDisposeFailed',
            [System.Management.Automation.ErrorCategory]::InvalidOperation,
            $Session.Listener
        )
        $PSCmdlet.WriteError($errorRecord)
    }

    if ($Session.OwnsDiscovery -and $Session.DiscoveryPath) {
        try {
            if ([System.IO.File]::Exists([string]$Session.DiscoveryPath)) {
                [System.IO.File]::Delete([string]$Session.DiscoveryPath)
            }
        } catch {
            $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                [System.InvalidOperationException]::new(
                    "Failed to delete the Deck-owned discovery $($Session.DiscoveryPath): $($_.Exception.Message)",
                    $_.Exception),
                'DeckDiscoveryDeleteFailed',
                [System.Management.Automation.ErrorCategory]::InvalidOperation,
                $Session.DiscoveryPath
            )
            $PSCmdlet.WriteError($errorRecord)
        }
    }

    if (-not $IsWindows -and $Session.Directory) {
        if ($Session.OwnsEndpoint -and $Session.Endpoint) {
            try {
                if ([System.IO.File]::Exists([string]$Session.Endpoint)) {
                    [System.IO.File]::Delete([string]$Session.Endpoint)
                }
            } catch {
                $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                    [System.InvalidOperationException]::new(
                        "Failed to delete the Deck-owned endpoint $($Session.Endpoint): $($_.Exception.Message)",
                        $_.Exception),
                    'DeckPresenterEndpointDeleteFailed',
                    [System.Management.Automation.ErrorCategory]::InvalidOperation,
                    $Session.Endpoint
                )
                $PSCmdlet.WriteError($errorRecord)
            }
        }
        if ($Session.OwnsDirectory) {
            try {
                if ([System.IO.Directory]::Exists([string]$Session.Directory) -and
                    [System.IO.Directory]::GetFileSystemEntries([string]$Session.Directory).Count -eq 0) {
                    [System.IO.Directory]::Delete([string]$Session.Directory, $false)
                }
            } catch {
                $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                    [System.InvalidOperationException]::new(
                        ("Failed to delete the Deck-owned session directory $($Session.Directory): " +
                            $_.Exception.Message),
                        $_.Exception),
                    'DeckPresenterSessionDirectoryDeleteFailed',
                    [System.Management.Automation.ErrorCategory]::InvalidOperation,
                    $Session.Directory
                )
                $PSCmdlet.WriteError($errorRecord)
            }
        }
    }

    $Session.Listener = $null
    $Session.IsClosed = $true
}
