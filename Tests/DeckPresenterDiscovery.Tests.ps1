BeforeAll {
    $modulePath = Split-Path -Parent $PSScriptRoot
    Import-Module (Join-Path $modulePath 'Deck.psd1') -Force
}

Describe 'Presenter discovery' -Tag 'Integration' {
    BeforeEach {
        $script:temporaryRoot = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -Path $script:temporaryRoot -ItemType Directory -Force | Out-Null
    }

    It 'Reports invalid and unknown pairing codes clearly' {
        InModuleScope Deck -Parameters @{ TemporaryRoot = $script:temporaryRoot } {
            param($TemporaryRoot)

            { Resolve-DeckDiscovery -TemporaryRoot $TemporaryRoot -PairingCode '12A4' } |
                Should -Throw -ErrorId 'DeckDiscoveryInvalidCode,Resolve-DeckDiscovery'
            { Resolve-DeckDiscovery -TemporaryRoot $TemporaryRoot -PairingCode '9999' } |
                Should -Throw -ErrorId 'DeckDiscoveryNotFound,Resolve-DeckDiscovery'
        }
    }

    It 'Does not create discovery state for WhatIf' {
        InModuleScope Deck -Parameters @{ TemporaryRoot = $script:temporaryRoot } {
            param($TemporaryRoot)
            Mock Get-Random { 7 }

            New-DeckPresenterSession -TemporaryRoot $TemporaryRoot -WhatIf

            @(Get-ChildItem -Path $TemporaryRoot -Filter 'deck-*.json' -File) | Should -BeNullOrEmpty
        }
    }

    It 'Does not write a discovery registration directly for WhatIf' {
        InModuleScope Deck -Parameters @{ TemporaryRoot = $script:temporaryRoot } {
            param($TemporaryRoot)

            Register-DeckDiscovery -TemporaryRoot $TemporaryRoot -PairingCode '0042' -SessionId 'session' -Endpoint 'endpoint' -WhatIf

            [System.IO.File]::Exists((Join-Path $TemporaryRoot 'deck-0042.json')) | Should -BeFalse
        }
    }

    It 'Restricts the discovery registration to the current user on Unix' -Skip:$IsWindows {
        InModuleScope Deck -Parameters @{ TemporaryRoot = $script:temporaryRoot } {
            param($TemporaryRoot)

            $path = Register-DeckDiscovery -TemporaryRoot $TemporaryRoot -PairingCode '0042' -SessionId 'session' -Endpoint 'endpoint'

            $expectedMode = [System.IO.UnixFileMode]::UserRead -bor [System.IO.UnixFileMode]::UserWrite
            [System.IO.File]::GetUnixFileMode($path) | Should -Be $expectedMode
        }
    }

    It 'Removes only the owned discovery registration when the session closes' {
        $unrelatedPath = Join-Path $script:temporaryRoot 'deck-9999.json'
        [System.IO.File]::WriteAllText($unrelatedPath, 'unrelated registration')
        InModuleScope Deck -Parameters @{ TemporaryRoot = $script:temporaryRoot } {
            param($TemporaryRoot)
            Mock Get-Random { 1234 }

            $session = New-DeckPresenterSession -TemporaryRoot $TemporaryRoot
            [System.IO.File]::Exists($session.DiscoveryPath) | Should -BeTrue
            Close-DeckPresenterSession -Session $session -Force

            [System.IO.File]::Exists($session.DiscoveryPath) | Should -BeFalse
            [System.IO.File]::ReadAllText((Join-Path $TemporaryRoot 'deck-9999.json')) | Should -Be 'unrelated registration'
        }
    }

    It 'Retries a discovery collision without overwriting the existing registration' {
        $collisionPath = Join-Path $script:temporaryRoot 'deck-0007.json'
        [System.IO.File]::WriteAllText($collisionPath, 'unrelated registration')
        InModuleScope Deck -Parameters @{ TemporaryRoot = $script:temporaryRoot } {
            param($TemporaryRoot)
            $script:pairingCodes = [System.Collections.Generic.Queue[int]]::new()
            $script:pairingCodes.Enqueue(7)
            $script:pairingCodes.Enqueue(8)
            Mock Get-Random { $script:pairingCodes.Dequeue() }

            $session = New-DeckPresenterSession -TemporaryRoot $TemporaryRoot
            try {
                $session.PairingCode | Should -Be '0008'
                [System.IO.File]::ReadAllText((Join-Path $TemporaryRoot 'deck-0007.json')) | Should -Be 'unrelated registration'
                (Resolve-DeckDiscovery -TemporaryRoot $TemporaryRoot -PairingCode '0008').SessionId | Should -Be $session.SessionId
            } finally {
                Close-DeckPresenterSession -Session $session -Force
            }
        }
        [System.IO.File]::Exists($collisionPath) | Should -BeTrue
    }

    It 'Resolves a pairing code to its random session and endpoint' {
        InModuleScope Deck -Parameters @{ TemporaryRoot = $script:temporaryRoot } {
            param($TemporaryRoot)
            Mock Get-Random { 42 }

            $session = New-DeckPresenterSession -TemporaryRoot $TemporaryRoot
            try {
                $resolved = Resolve-DeckDiscovery -TemporaryRoot $TemporaryRoot -PairingCode '0042'

                $resolved.SessionId | Should -Be $session.SessionId
                $resolved.Endpoint | Should -Be $session.Endpoint
                $resolved.SessionId | Should -Not -Be '0042'
            } finally {
                Close-DeckPresenterSession -Session $session -Force
            }
        }
    }

    It 'Creates a four-digit pairing code with leading zeros' {
        InModuleScope Deck -Parameters @{ TemporaryRoot = $script:temporaryRoot } {
            param($TemporaryRoot)
            Mock Get-Random { 7 }

            $session = New-DeckPresenterSession -TemporaryRoot $TemporaryRoot
            try {
                $session.PairingCode | Should -Be '0007'
                $session.DiscoveryPath | Should -Be (Join-Path $TemporaryRoot 'deck-0007.json')
                [System.IO.File]::Exists($session.DiscoveryPath) | Should -BeTrue
            } finally {
                Close-DeckPresenterSession -Session $session -Force
            }
        }
    }
}
