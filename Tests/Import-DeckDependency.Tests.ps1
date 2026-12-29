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

    Context 'When only TextMate is already loaded' {
        It 'Should still import PwshSpectreConsole' {
            Mock Get-Module {
                if ($ListAvailable) {
                    return [PSCustomObject]@{ Name = $Name }
                }
                if ($Name -eq 'TextMate') {
                    return [PSCustomObject]@{ Name = 'TextMate' }
                }
                return $null
            }
            Mock Import-Module { }

            Import-DeckDependency

            Should -Invoke Import-Module -Times 1 -Exactly -ParameterFilter {
                $Name -contains 'TextMate' -and $Name -contains 'PwshSpectreConsole'
            }
        }
    }

    Context 'When rendering dependencies are not installed' {
        It 'Should install both with PSResourceGet before importing them' {
            Mock Get-Module { $null }
            Mock Install-PSResource { }
            Mock Import-Module { }

            Import-DeckDependency

            Should -Invoke Install-PSResource -Times 1 -Exactly -ParameterFilter {
                $Name -contains 'TextMate' -and
                $Name -contains 'PwshSpectreConsole' -and
                $Repository -eq 'PSGallery' -and
                $TrustRepository
            }
            Should -Invoke Import-Module -Times 1 -Exactly -ParameterFilter {
                $Name -contains 'TextMate' -and $Name -contains 'PwshSpectreConsole'
            }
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
