function Update-DeckAudienceStatus {
    <#
    .SYNOPSIS
        Reduces an audience acknowledgement into presenter synchronization status.
    .DESCRIPTION
        Accepts only renderComplete for the current revision as synchronized, marks a current render error
        unsynchronized, and ignores stale acknowledgements and errors.
    .PARAMETER Message
        Received renderComplete or renderError envelope, or null while pending.
    .PARAMETER CurrentRevision
        Current presenter navigation revision.
    .PARAMETER CurrentStatus
        Current audience status.
    .EXAMPLE
        Update-DeckAudienceStatus -Message $ack -CurrentRevision 4 -CurrentStatus Rendering
        Returns Synced for a matching renderComplete acknowledgement.
    .EXAMPLE
        Update-DeckAudienceStatus -Message $staleAck -CurrentRevision 5 -CurrentStatus Rendering
        Preserves Rendering for a stale acknowledgement.
    .EXAMPLE
        Update-DeckAudienceStatus -Message $renderError -CurrentRevision 5 -CurrentStatus Synced
        Returns Unsynchronized for a current render error.
    .OUTPUTS
        System.String.
    .NOTES
        Timeout and stale messages never imply peer loss.
    #>
    [CmdletBinding()]
    [System.Diagnostics.CodeAnalysis.SuppressMessageAttribute(
        'PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Returns reduced status without changing external state.')]
    [OutputType([string])]
    param(
        [Parameter()][AllowNull()][psobject]$Message,
        [Parameter(Mandatory)][ValidateRange(0, [long]::MaxValue)][long]$CurrentRevision,
        [Parameter(Mandatory)]
        [ValidateSet('Synced', 'Rendering', 'Unsynchronized', 'Disconnected')]
        [string]$CurrentStatus
    )

    if ($null -eq $Message -or $Message.revision -ne $CurrentRevision) {
        $CurrentStatus
    } elseif ($Message.messageType -eq 'renderComplete') {
        'Synced'
    } else {
        'Unsynchronized'
    }
}
