function Update-DeckAudienceTimeout {
    <#
    .SYNOPSIS
        Applies the status-only render deadline.
    .DESCRIPTION
        Changes a rendering audience to unsynchronized when its current revision deadline expires. It never
        closes or resends a connection.
    .PARAMETER CurrentStatus
        The current audience synchronization status.
    .PARAMETER Deadline
        The current revision's render deadline, or null when no deadline is active.
    .PARAMETER Now
        The current time supplied by the caller's controllable clock.
    .EXAMPLE
        Update-DeckAudienceTimeout -CurrentStatus Rendering -Deadline $deadline -Now (& $Clock)
        Returns Unsynchronized after the current revision's ten-second deadline.
    .EXAMPLE
        Update-DeckAudienceTimeout -CurrentStatus Synced -Deadline $null -Now (& $Clock)
        Preserves a synchronized audience without a deadline.
    .EXAMPLE
        Update-DeckAudienceTimeout -CurrentStatus Disconnected -Deadline $deadline -Now (& $Clock)
        Preserves the disconnected state without inferring peer loss from a timeout.
    .OUTPUTS
        System.String.
    .NOTES
        A newer navigation revision supplies a new deadline. A later matching acknowledgement can restore Synced.
    #>
    [CmdletBinding()]
    [System.Diagnostics.CodeAnalysis.SuppressMessageAttribute(
        'PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Returns reduced timeout status without changing external state.')]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateSet('Synced', 'Rendering', 'Unsynchronized', 'Disconnected')]
        [string]$CurrentStatus,

        [Parameter()]
        [AllowNull()]
        [Nullable[DateTimeOffset]]$Deadline,

        [Parameter(Mandatory = $true)]
        [DateTimeOffset]$Now
    )

    if ($CurrentStatus -eq 'Rendering' -and $null -ne $Deadline -and $Now -ge $Deadline) {
        'Unsynchronized'
    } else {
        $CurrentStatus
    }
}
