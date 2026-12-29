BeforeAll {
    . "$PSScriptRoot/../Private/Resolve-DeckHeadingFont.ps1"
}

Describe 'Resolve-DeckHeadingFont' -Tag 'Unit' {
    It 'Uses the Spectre built-in font for a default title heading' {
        Resolve-DeckHeadingFont -HeadingLevel 1 -Settings @{ h1 = 'default' } |
            Should -BeNullOrEmpty
    }

    It 'Uses the Spectre built-in font for default content H1 and H2 headings' {
        Resolve-DeckHeadingFont -HeadingLevel 1 -Settings @{} | Should -BeNullOrEmpty
        Resolve-DeckHeadingFont -HeadingLevel 2 -Settings @{} | Should -BeNullOrEmpty
    }

    It 'Uses small for a default section heading' {
        $expected = Join-Path (Split-Path -Parent $PSScriptRoot) 'Fonts/small.flf'
        Resolve-DeckHeadingFont -HeadingLevel 2 -Settings @{} -Section | Should -Be $expected
    }

    It 'Uses mini for a default content H3 heading' {
        $expected = Join-Path (Split-Path -Parent $PSScriptRoot) 'Fonts/mini.flf'
        Resolve-DeckHeadingFont -HeadingLevel 3 -Settings @{} | Should -Be $expected
    }

    It 'Resolves a configured font name from the module Fonts directory' {
        $expected = Join-Path (Split-Path -Parent $PSScriptRoot) 'Fonts/small.flf'
        Resolve-DeckHeadingFont -HeadingLevel 1 -Settings @{ h1 = 'small' } | Should -Be $expected
    }
}
