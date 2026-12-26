BeforeAll {
    . "$PSScriptRoot/../Private/Test-DeckPeerIdentity.ps1"
}

Describe 'Test-DeckPeerIdentity' -Tag 'Integration' {
    It 'Allows matching non-elevated Windows peers' {
        $presenter = [pscustomobject]@{ User = 'S-1-5-21-user'; IsElevated = $false }
        $audience = [pscustomobject]@{ User = 'S-1-5-21-user'; IsElevated = $false }

        Test-DeckPeerIdentity -Presenter $presenter -Audience $audience -Platform 'Windows' |
            Should -Be $true
    }

    It 'Rejects mixed-elevation Windows peers' {
        $presenter = [pscustomobject]@{ User = 'S-1-5-21-user'; IsElevated = $true }
        $audience = [pscustomobject]@{ User = 'S-1-5-21-user'; IsElevated = $false }

        Test-DeckPeerIdentity -Presenter $presenter -Audience $audience -Platform 'Windows' |
            Should -Be $false
    }

    It 'Uses only the user identity for Unix peers' {
        $presenter = [pscustomobject]@{ User = 'presenter'; IsElevated = $false }
        $audience = [pscustomobject]@{ User = 'presenter'; IsElevated = $true }

        Test-DeckPeerIdentity -Presenter $presenter -Audience $audience -Platform 'Unix' |
            Should -Be $true
    }

    It 'Rejects different users' {
        $presenter = [pscustomobject]@{ User = 'presenter'; IsElevated = $false }
        $audience = [pscustomobject]@{ User = 'audience'; IsElevated = $false }

        Test-DeckPeerIdentity -Presenter $presenter -Audience $audience -Platform 'Unix' |
            Should -Be $false
    }

    It 'Rejects a Windows audience elevation value that is <Name>' -ForEach @(
        @{ Name = 'missing'; Audience = [pscustomobject]@{ User = 'S-1-5-21-user' } }
        @{ Name = 'null'; Audience = [pscustomobject]@{ User = 'S-1-5-21-user'; IsElevated = $null } }
        @{ Name = 'a string'; Audience = [pscustomobject]@{ User = 'S-1-5-21-user'; IsElevated = '' } }
        @{ Name = 'an integer'; Audience = [pscustomobject]@{ User = 'S-1-5-21-user'; IsElevated = 0 } }
    ) {
        $presenter = [pscustomobject]@{ User = 'S-1-5-21-user'; IsElevated = $false }

        Test-DeckPeerIdentity -Presenter $presenter -Audience $Audience -Platform 'Windows' |
            Should -Be $false
    }

    It 'Rejects a non-Boolean presenter elevation value on Windows' {
        $presenter = [pscustomobject]@{ User = 'S-1-5-21-user'; IsElevated = 'false' }
        $audience = [pscustomobject]@{ User = 'S-1-5-21-user'; IsElevated = $false }

        Test-DeckPeerIdentity -Presenter $presenter -Audience $audience -Platform 'Windows' |
            Should -Be $false
    }
}
