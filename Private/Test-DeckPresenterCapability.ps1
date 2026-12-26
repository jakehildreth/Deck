function Test-DeckPresenterCapability {
    <#
    .SYNOPSIS
        Validates presenter terminal capabilities and dimensions.
    .DESCRIPTION
        Checks interactive host access, UTF-8 output, Spectre availability, and the 77x17 minimum presenter
        terminal.
    .PARAMETER Width
        Terminal width. Zero reads the current host dimension.
    .PARAMETER Height
        Terminal height. Zero reads the current host dimension.
    .EXAMPLE
        Test-DeckPresenterCapability
        Validates the current interactive terminal.
    .EXAMPLE
        Test-DeckPresenterCapability -Width 77 -Height 17
        Validates the exact minimum dimensions.
    .EXAMPLE
        Test-DeckPresenterCapability -Width 100 -Height 30
        Validates a larger presenter terminal.
    .OUTPUTS
        None. Unsupported terminals produce a terminating error.
    .NOTES
        No terminal-brand allowlist or optional terminal feature is required.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param(
        [ValidateRange(0, [int]::MaxValue)]
        [int]$Width = 0,

        [ValidateRange(0, [int]::MaxValue)]
        [int]$Height = 0
    )

    if ($Width -eq 0 -or $Height -eq 0) {
        try {
            if ([Console]::IsInputRedirected) {
                $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                    [System.InvalidOperationException]::new('Presenter mode requires interactive keyboard input.'),
                    'PresenterKeyboardInputRequired',
                    [System.Management.Automation.ErrorCategory]::InvalidOperation,
                    $Host
                )
                $PSCmdlet.ThrowTerminatingError($errorRecord)
            }
            if ([Console]::IsOutputRedirected) {
                $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                    [System.InvalidOperationException]::new(
                        'Presenter mode requires an interactive terminal display.'),
                    'PresenterTerminalDisplayRequired',
                    [System.Management.Automation.ErrorCategory]::InvalidOperation,
                    $Host
                )
                $PSCmdlet.ThrowTerminatingError($errorRecord)
            }
            $rawUi = $Host.UI.RawUI
            $null = $rawUi.KeyAvailable
            $dimensions = Get-TerminalDimension
            if ($Width -eq 0) { $Width = $dimensions.Width }
            if ($Height -eq 0) { $Height = $dimensions.Height + 1 }
        } catch {
            $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                $_.Exception,
                'PresenterTerminalUnsupported',
                [System.Management.Automation.ErrorCategory]::InvalidOperation,
                $Host
            )
            $PSCmdlet.ThrowTerminatingError($errorRecord)
        }
    }

    try {
        $null = Test-DeckTerminalRenderingCapability
    } catch {
        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
            $_.Exception,
            'PresenterTerminalUnsupported',
            [System.Management.Automation.ErrorCategory]::InvalidOperation,
            $Host
        )
        $PSCmdlet.ThrowTerminatingError($errorRecord)
    }

    if ($Width -lt 77 -or $Height -lt 17) {
        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
            [System.InvalidOperationException]::new(
                "Presenter mode requires a 77x17 terminal. Current dimensions are ${Width}x${Height}."),
            'PresenterTerminalTooSmall',
            [System.Management.Automation.ErrorCategory]::InvalidOperation,
            @{ Width = $Width; Height = $Height }
        )
        $PSCmdlet.ThrowTerminatingError($errorRecord)
    }
}
