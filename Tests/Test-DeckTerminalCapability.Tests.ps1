BeforeAll {
    Import-Module PwshSpectreConsole -ErrorAction Stop
    . "$PSScriptRoot/../Private/Get-TerminalDimension.ps1"
    . "$PSScriptRoot/../Private/Test-DeckTerminalRenderingCapability.ps1"
    . "$PSScriptRoot/../Private/Test-DeckPresenterCapability.ps1"

    function New-TestDetectedCapability {
        [pscustomobject]@{
            Ansi = $true
            IsTerminal = $true
            Unicode = $true
            Encoding = 'utf-8'
            OutputEncoding = 'utf-8'
            HostSupportsVirtualTerminal = $true
            OutputRedirected = $false
        }
    }
}

Describe 'Presenter terminal capabilities' -Tag 'Integration' {
    It 'Validates ANSI cursor control clearing UTF-8 box drawing and Spectre rendering' {
        $capability = Test-DeckTerminalRenderingCapability -DetectedCapability (New-TestDetectedCapability)

        $capability.AnsiCursorControl | Should -BeTrue
        $capability.AnsiClearing | Should -BeTrue
        $capability.Utf8 | Should -BeTrue
        $capability.BoxDrawing | Should -BeTrue
        $capability.SpectreRendering | Should -BeTrue
    }

    It 'Rejects unsupported detected <Property> even though the forced content probe can emit ANSI and box drawing' -ForEach @(
        @{ Property = 'Ansi'; Value = $false }
        @{ Property = 'IsTerminal'; Value = $false }
        @{ Property = 'Unicode'; Value = $false }
        @{ Property = 'HostSupportsVirtualTerminal'; Value = $false }
        @{ Property = 'OutputRedirected'; Value = $true }
        @{ Property = 'OutputEncoding'; Value = 'ascii' }
    ) {
        $detected = New-TestDetectedCapability
        $detected.$Property = $Value

        { Test-DeckTerminalRenderingCapability -DetectedCapability $detected } |
            Should -Throw -ErrorId 'DeckTerminalRenderingUnsupported,Test-DeckTerminalRenderingCapability'
    }

    It 'Does not require a terminal brand synchronized output or true color' {
        $previousTerm = $env:TERM
        $previousWt = $env:WT_SESSION
        $previousTermProgram = $env:TERM_PROGRAM
        try {
            $env:TERM = 'dumb'
            Remove-Item Env:WT_SESSION -ErrorAction SilentlyContinue
            Remove-Item Env:TERM_PROGRAM -ErrorAction SilentlyContinue

            { Test-DeckTerminalRenderingCapability -DetectedCapability (New-TestDetectedCapability) } | Should -Not -Throw
            Mock Test-DeckTerminalRenderingCapability { New-TestDetectedCapability }
            { Test-DeckPresenterCapability -Width 77 -Height 17 } | Should -Not -Throw
        } finally {
            $env:TERM = $previousTerm
            $env:WT_SESSION = $previousWt
            $env:TERM_PROGRAM = $previousTermProgram
        }
    }

    It 'Wraps rendering capability failures as presenter startup failures' {
        Mock Test-DeckTerminalRenderingCapability {
            throw [System.InvalidOperationException]::new('ANSI rendering unavailable')
        }

        { Test-DeckPresenterCapability -Width 77 -Height 17 } |
            Should -Throw -ErrorId 'PresenterTerminalUnsupported,Test-DeckPresenterCapability'
    }
}
