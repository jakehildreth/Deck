function Test-DeckTerminalRenderingCapability {
    <#
    .SYNOPSIS
        Validates ANSI, UTF-8, box-drawing, and Spectre rendering capabilities.
    .DESCRIPTION
        Renders a local Spectre probe with colors disabled and verifies the cursor, clearing, and rounded-box output required by presenter and audience terminals.
    .EXAMPLE
        Test-DeckTerminalRenderingCapability
        Validates the current terminal rendering capabilities.
    .OUTPUTS
        System.Management.Automation.PSCustomObject
        Describes the validated capabilities.
    .NOTES
        The probe does not require a terminal brand, synchronized output mode 2026, mouse support, image protocols, or true color.
    #>
    [CmdletBinding()]
    param()

    try {
        if ([Console]::OutputEncoding.WebName -ne 'utf-8') {
            throw [System.InvalidOperationException]::new('Deck presenter and audience modes require UTF-8 terminal output.')
        }
        if ($null -eq ('Spectre.Console.Markup' -as [type])) {
            throw [System.InvalidOperationException]::new('Deck presenter and audience modes require Spectre.Console rendering.')
        }

        $writer = [System.IO.StringWriter]::new()
        $settings = [Spectre.Console.AnsiConsoleSettings]::new()
        $settings.Ansi = [Spectre.Console.AnsiSupport]::Yes
        $settings.ColorSystem = [Spectre.Console.ColorSystem]::NoColors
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
        }
        if ($capability.AnsiCursorControl -and $capability.AnsiClearing -and $capability.BoxDrawing -and $capability.SpectreRendering) {
            return $capability
        }
        throw [System.InvalidOperationException]::new('The terminal could not render the required ANSI cursor, clearing, and box-drawing probe.')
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
