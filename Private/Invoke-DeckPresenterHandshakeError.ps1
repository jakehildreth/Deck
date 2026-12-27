function Invoke-DeckPresenterHandshakeError {
    <#
    .SYNOPSIS
        Throws a presenter handshake error through the caller's error boundary.
    .DESCRIPTION
        Uses a child advanced function so the presenter's handshake recovery catch can handle expected audience
        rejections.
    .PARAMETER ErrorRecord
        The handshake error to throw.
    .EXAMPLE
        Invoke-DeckPresenterHandshakeError -ErrorRecord $errorRecord
        Throws the supplied handshake error.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param(
        [Parameter(Mandatory)]
        [System.Management.Automation.ErrorRecord]$ErrorRecord
    )

    $PSCmdlet.ThrowTerminatingError($ErrorRecord)
}
