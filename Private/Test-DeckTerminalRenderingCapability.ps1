function Test-DeckTerminalRenderingCapability {
    <#
    .SYNOPSIS
        Validates detected terminal, ANSI, UTF-8, box-drawing, and Spectre capabilities.
    .DESCRIPTION
        Uses Spectre AnsiSupport.Detect with the actual output and host capabilities, then checks a local
        rendering probe for the cursor, clearing, and rounded-box content required by presenter and audience
        terminals.
    .PARAMETER DetectedCapability
        Previously detected terminal capabilities. When omitted, detection uses the actual connected terminal,
        output encoding, and host.
    .EXAMPLE
        Test-DeckTerminalRenderingCapability
        Validates the actual connected terminal before presenter or audience startup.
    .EXAMPLE
        $capability = Test-DeckTerminalRenderingCapability
        $capability.AnsiCursorControl
        Validates the current terminal and inspects the detected cursor capability.
    .EXAMPLE
        Test-DeckTerminalRenderingCapability -Verbose
        Validates the current terminal with verbose command output.
    .OUTPUTS
        System.Management.Automation.PSCustomObject
        Describes the detected and content-validated capabilities.
    .NOTES
        Detection does not require a terminal brand, synchronized output mode 2026, mouse support, image
        protocols, or true color. The content probe uses a StringWriter only after actual terminal detection
        succeeds; forced probe output is never treated as proof of connected-terminal support.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter()]
        [psobject]$DetectedCapability
    )

    try {
        if ($null -eq $DetectedCapability) {
            $detectSettings = [Spectre.Console.AnsiConsoleSettings]::new()
            $detectSettings.Ansi = [Spectre.Console.AnsiSupport]::Detect
            $detectSettings.ColorSystem = [Spectre.Console.ColorSystemSupport]::NoColors
            $detectConsole = [Spectre.Console.AnsiConsole]::Create($detectSettings)
            $DetectedCapability = [pscustomobject]@{
                Ansi = $detectConsole.Profile.Capabilities.Ansi
                IsTerminal = $detectConsole.Profile.Capabilities.IsTerminal
                Unicode = $detectConsole.Profile.Capabilities.Unicode
                Encoding = $detectConsole.Profile.Encoding.WebName
                OutputEncoding = [Console]::OutputEncoding.WebName
                HostSupportsVirtualTerminal = $Host.UI.SupportsVirtualTerminal
                OutputRedirected = [Console]::IsOutputRedirected
            }
        }

        if (-not $DetectedCapability.Ansi -or
            -not $DetectedCapability.IsTerminal -or
            -not $DetectedCapability.Unicode -or
            -not $DetectedCapability.HostSupportsVirtualTerminal -or
            $DetectedCapability.OutputRedirected -or
            $DetectedCapability.Encoding -ne 'utf-8' -or
            $DetectedCapability.OutputEncoding -ne 'utf-8') {
            $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                [System.InvalidOperationException]::new(
                    'The connected terminal does not provide the required detected ANSI, UTF-8, interactive ' +
                    'display, and host virtual-terminal capabilities.'),
                'DeckTerminalCapabilityMissing',
                [System.Management.Automation.ErrorCategory]::InvalidOperation,
                $DetectedCapability
            )
            $PSCmdlet.ThrowTerminatingError($errorRecord)
        }
        if ($null -eq ('Spectre.Console.Markup' -as [type])) {
            $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                [System.InvalidOperationException]::new(
                    'Deck presenter and audience modes require Spectre.Console rendering.'),
                'SpectreRenderingUnavailable',
                [System.Management.Automation.ErrorCategory]::InvalidOperation,
                $DetectedCapability
            )
            $PSCmdlet.ThrowTerminatingError($errorRecord)
        }

        $writer = [System.IO.StringWriter]::new()
        $settings = [Spectre.Console.AnsiConsoleSettings]::new()
        $settings.Ansi = [Spectre.Console.AnsiSupport]::Yes
        $settings.ColorSystem = [Spectre.Console.ColorSystemSupport]::NoColors
        $settings.Out = [Spectre.Console.AnsiConsoleOutput]::new($writer)
        $console = [Spectre.Console.AnsiConsole]::Create($settings)
        $console.Profile.Width = 77
        $console.Profile.Height = 17
        $console.Clear($true)
        $console.Cursor.SetPosition(0, 0)
        $panel = [Spectre.Console.Panel]::new([Spectre.Console.Text]::new('Deck'))
        $panel.Border = [Spectre.Console.BoxBorder]::Rounded
        $console.Write($panel)
        $output = $writer.ToString()

        $escape = [char]27
        $capability = [pscustomobject]@{
            AnsiCursorControl = [regex]::IsMatch($output, "$escape\[[0-9;]*H")
            AnsiClearing = $output.Contains("$escape[2J")
            Utf8 = $true
            BoxDrawing = @('╭', '─', '╮', '│', '╰', '╯').ForEach({ $output.Contains($_) }) -notcontains $false
            SpectreRendering = $output.Contains('Deck')
            DetectedAnsi = $DetectedCapability.Ansi
            DetectedTerminal = $DetectedCapability.IsTerminal
            HostVirtualTerminal = $DetectedCapability.HostSupportsVirtualTerminal
        }
        if ($capability.AnsiCursorControl -and $capability.AnsiClearing -and
            $capability.BoxDrawing -and $capability.SpectreRendering) {
            $capability
        } else {
            $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                [System.InvalidOperationException]::new(
                    'The terminal could not render the required ANSI cursor, clearing, and box-drawing probe.'),
                'DeckTerminalRenderingProbeFailed',
                [System.Management.Automation.ErrorCategory]::InvalidOperation,
                $capability
            )
            $PSCmdlet.ThrowTerminatingError($errorRecord)
        }
    } catch {
        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
            $_.Exception,
            'DeckTerminalRenderingUnsupported',
            [System.Management.Automation.ErrorCategory]::InvalidOperation,
            $Host
        )
        $PSCmdlet.ThrowTerminatingError($errorRecord)
    }
}
