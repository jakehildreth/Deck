function Close-DeckPresenterSession {
    <#
    .SYNOPSIS
        Disposes a presenter listener and cleans its owned endpoint.
    .DESCRIPTION
        Closes the active listener, deletes only the session-owned Unix socket, and removes its directory when empty.
    .PARAMETER Session
        The presenter session to close.
    .OUTPUTS
        None.
    .NOTES
        Cleanup failures produce warnings and do not replace the presentation outcome.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object]$Session
    )

    if ($Session.IsClosed) {
        return
    }

    try {
        if ($null -ne $Session.Listener) {
            $Session.Listener.Dispose()
        }
    } catch {
        Write-Warning -Message "Failed to dispose the Deck presenter listener: $_"
    }

    if (-not $IsWindows -and $Session.Directory) {
        if ($Session.Endpoint -and [System.IO.File]::Exists([string]$Session.Endpoint)) {
            try {
                [System.IO.File]::Delete([string]$Session.Endpoint)
            } catch {
                Write-Warning -Message "Failed to delete the Deck-owned endpoint $($Session.Endpoint): $_"
            }
        }
        if ([System.IO.Directory]::Exists([string]$Session.Directory)) {
            try {
                if ([System.IO.Directory]::GetFileSystemEntries([string]$Session.Directory).Count -eq 0) {
                    [System.IO.Directory]::Delete([string]$Session.Directory, $false)
                }
            } catch {
                Write-Warning -Message "Failed to delete the Deck-owned session directory $($Session.Directory): $_"
            }
        }
    }

    $Session.Listener = $null
    $Session.IsClosed = $true
}
