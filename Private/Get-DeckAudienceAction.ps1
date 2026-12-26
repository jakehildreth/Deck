function Get-DeckAudienceAction {
    <#
    .SYNOPSIS
        Reads only local audience exit input.
    .DESCRIPTION
        Polls the host and discards navigation, help, and notes-scrolling actions.
    .EXAMPLE
        Get-DeckAudienceAction
        Returns None when no exit key is available.
    .EXAMPLE
        if ((Get-DeckAudienceAction) -eq 'Exit') { break }
        Exits only the local audience process.
    .EXAMPLE
        $action = Get-DeckAudienceAction
        Reads the current read-only audience action.
    .OUTPUTS
        System.String.
    .NOTES
        Audience input never changes presenter navigation state.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    $action = Get-DeckPresenterAction
    if ($action -eq 'Exit') {
        'Exit'
    } else {
        'None'
    }
}
