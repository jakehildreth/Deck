function Get-DeckPresenterAction {
    <#
    .SYNOPSIS
        Reads one available presenter key action.
    .DESCRIPTION
        Polls the interactive host without blocking and maps presenter help and existing navigation keys.
    .EXAMPLE
        Get-DeckPresenterAction
        Returns None when no key is available.
    .EXAMPLE
        $action = Get-DeckPresenterAction
        Reads an available navigation, notes, help, or exit action.
    .EXAMPLE
        if ((Get-DeckPresenterAction) -eq 'Exit') { break }
        Polls for local presenter cancellation.
    .OUTPUTS
        System.String.
    .NOTES
        The audience uses a separate read-only input loop.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    if (-not [Console]::KeyAvailable) {
        'None'
    } else {
        $key = $Host.UI.RawUI.ReadKey('NoEcho,IncludeKeyDown')
        if ($key.Character -eq '?') {
            'Help'
        } else {
            $action = Get-SlideNavigation -KeyInfo $key
            if ($action -eq 'None') {
                'Key'
            } else {
                $action
            }
        }
    }
}
