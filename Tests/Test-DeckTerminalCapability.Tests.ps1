BeforeAll {
    Import-Module PwshSpectreConsole -ErrorAction Stop
    . "$PSScriptRoot/../Private/Get-TerminalDimensions.ps1"
    . "$PSScriptRoot/../Private/Test-DeckTerminalRenderingCapability.ps1"
    . "$PSScriptRoot/../Private/Test-DeckPresenterCapability.ps1"
}

Describe 'Presenter terminal capabilities' {
    It 'Validates ANSI cursor control clearing UTF-8 box drawing and Spectre rendering' {
        $capability = Test-DeckTerminalRenderingCapability

        $capability.AnsiCursorControl | Should -BeTrue
        $capability.AnsiClearing | Should -BeTrue
        $capability.Utf8 | Should -BeTrue
        $capability.BoxDrawing | Should -BeTrue
        $capability.SpectreRendering | Should -BeTrue
    }

    It 'Rejects non-UTF-8 output' {
        $previousEncoding = [Console]::OutputEncoding
        try {
            [Console]::OutputEncoding = [System.Text.Encoding]::ASCII
            { Test-DeckTerminalRenderingCapability } |
                Should -Throw -ErrorId 'DeckTerminalRenderingUnsupported,Test-DeckTerminalRenderingCapability'
        } finally {
            [Console]::OutputEncoding = $previousEncoding
        }
    }

    It 'Does not require a terminal brand synchronized output or true color' {
        $previousTerm = $env:TERM
        $previousWt = $env:WT_SESSION
        $previousTermProgram = $env:TERM_PROGRAM
        try {
            $env:TERM = 'dumb'
            Remove-Item Env:WT_SESSION -ErrorAction SilentlyContinue
            Remove-Item Env:TERM_PROGRAM -ErrorAction SilentlyContinue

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
