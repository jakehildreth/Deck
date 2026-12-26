function Test-DeckAudienceCapability {
    <#
    .SYNOPSIS
        Validates audience terminal capabilities before connecting.
    .DESCRIPTION
        Checks interactive keyboard input, readable dimensions, UTF-8 output, ANSI cursor and clearing,
        box drawing, and Spectre rendering without imposing the presenter minimum size.
    .EXAMPLE
        Test-DeckAudienceCapability
        Validates the current audience terminal.
    .EXAMPLE
        Test-DeckAudienceCapability -Verbose
        Validates the current audience terminal with verbose command output.
    .EXAMPLE
        Test-DeckAudienceCapability
        Start-DeckAudience -SessionId $sessionId -Endpoint $endpoint
        Validates local capabilities before opening the audience connection.
    .OUTPUTS
        None. Unsupported terminals produce a terminating local error.
    .NOTES
        Audience capability failures do not create a connection and cannot terminate the presenter.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param()

    try {
        if ([Console]::IsInputRedirected) {
            $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                [System.InvalidOperationException]::new('Audience mode requires interactive keyboard input.'),
                'AudienceKeyboardInputRequired',
                [System.Management.Automation.ErrorCategory]::InvalidOperation,
                $Host
            )
            $PSCmdlet.ThrowTerminatingError($errorRecord)
        }
        if ([Console]::IsOutputRedirected) {
            $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                [System.InvalidOperationException]::new('Audience mode requires an interactive terminal display.'),
                'AudienceTerminalDisplayRequired',
                [System.Management.Automation.ErrorCategory]::InvalidOperation,
                $Host
            )
            $PSCmdlet.ThrowTerminatingError($errorRecord)
        }
        $rawUi = $Host.UI.RawUI
        $null = $rawUi.KeyAvailable
        $dimensions = Get-TerminalDimension
        if ($dimensions.Width -lt 1 -or $dimensions.Height -lt 0) {
            $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                [System.InvalidOperationException]::new('Audience mode requires readable terminal dimensions.'),
                'AudienceTerminalDimensionsUnavailable',
                [System.Management.Automation.ErrorCategory]::InvalidOperation,
                $dimensions
            )
            $PSCmdlet.ThrowTerminatingError($errorRecord)
        }
        $null = Test-DeckTerminalRenderingCapability
    } catch {
        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
            $_.Exception,
            'AudienceTerminalUnsupported',
            [System.Management.Automation.ErrorCategory]::InvalidOperation,
            $Host
        )
        $PSCmdlet.ThrowTerminatingError($errorRecord)
    }
}
