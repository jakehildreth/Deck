BeforeAll {
    . $PSScriptRoot/../Private/Import-DeckDependency.ps1
    . $PSScriptRoot/../Private/Show-SadFace.ps1
}

Describe 'Import-DeckDependency' -Tag 'Unit' {
    Context 'When TextMate is available' {
        It 'Should import TextMate successfully' {
            { Import-DeckDependency } | Should -Not -Throw
        }
    }

    Context 'When WhatIf is specified' {
        It 'Should not install or import TextMate' {
            Mock Get-Module { $null }
            Mock Install-PSResource { }
            Mock Import-Module { }

            Import-DeckDependency -WhatIf

            Should -Invoke Install-PSResource -Times 0 -Exactly
            Should -Invoke Import-Module -Times 0 -Exactly
        }
    }
}

Describe 'Show-SadFace' -Tag 'Unit' {
    Context 'When called' {
        It 'Should not throw errors' {
            { Show-SadFace } | Should -Not -Throw
        }
    }
}
