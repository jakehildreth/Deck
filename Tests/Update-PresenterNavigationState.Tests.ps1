BeforeAll {
    . "$PSScriptRoot/../Private/New-PresenterNavigationState.ps1"
    . "$PSScriptRoot/../Private/Update-PresenterNavigationState.ps1"
    $script:now = [DateTimeOffset]::Parse('2026-01-01T00:00:00Z')
}

Describe 'Presenter navigation state' -Tag 'Integration' {
    It 'Starts at the requested slide with absolute zero bullet counts and notes at the top' {

        $state = New-PresenterNavigationState -ProgressiveBulletCounts @(2, 3, 0) -AutoAdvanceMilliseconds @(0, 0, 0) -StartSlide 2 -Now $now

        $state.SlideIndex | Should -Be 1
        $state.VisibleBullets | Should -Be @(0, 0, 0)
        $state.NotesOffset | Should -Be 0
        $state.Revision | Should -Be 0
        $state.View | Should -Be 'Slide'
    }

    It 'Reveals one progressive bullet and increments the revision without scrolling notes' {
        $state = New-PresenterNavigationState -ProgressiveBulletCounts @(2, 0) -AutoAdvanceMilliseconds @(0, 0) -Now $now
        $state.NotesOffset = 4

        $next = Update-PresenterNavigationState -State $state -Action Next -ProgressiveBulletCounts @(2, 0) -AutoAdvanceMilliseconds @(0, 0) -Now $now

        $next.SlideIndex | Should -Be 0
        $next.VisibleBullets | Should -Be @(1, 0)
        $next.Revision | Should -Be 1
        $next.NotesOffset | Should -Be 4
    }

    It 'Advances to an absolute slide with zero bullets and notes at the top' {
        $state = New-PresenterNavigationState -ProgressiveBulletCounts @(2, 3) -AutoAdvanceMilliseconds @(0, 0) -Now $now
        $state.VisibleBullets = [int[]]@(2, 3)
        $state.NotesOffset = 4

        $next = Update-PresenterNavigationState -State $state -Action Next -ProgressiveBulletCounts @(2, 3) -AutoAdvanceMilliseconds @(0, 0) -Now $now

        $next.SlideIndex | Should -Be 1
        $next.VisibleBullets | Should -Be @(2, 0)
        $next.Revision | Should -Be 1
        $next.NotesOffset | Should -Be 0
    }

    It 'Hides one revealed bullet before moving to the previous slide' {
        $state = New-PresenterNavigationState -ProgressiveBulletCounts @(2, 3) -AutoAdvanceMilliseconds @(0, 0) -StartSlide 2 -Now $now
        $state.VisibleBullets = [int[]]@(0, 2)
        $state.NotesOffset = 3

        $previous = Update-PresenterNavigationState -State $state -Action Previous -ProgressiveBulletCounts @(2, 3) -AutoAdvanceMilliseconds @(0, 0) -Now $now

        $previous.SlideIndex | Should -Be 1
        $previous.VisibleBullets | Should -Be @(0, 1)
        $previous.Revision | Should -Be 1
        $previous.NotesOffset | Should -Be 3
    }

    It 'Enters the previous slide with all bullets revealed and notes at the top' {
        $state = New-PresenterNavigationState -ProgressiveBulletCounts @(2, 3) -AutoAdvanceMilliseconds @(0, 0) -StartSlide 2 -Now $now
        $state.VisibleBullets = [int[]]@(1, 0)
        $state.NotesOffset = 3

        $previous = Update-PresenterNavigationState -State $state -Action Previous -ProgressiveBulletCounts @(2, 3) -AutoAdvanceMilliseconds @(0, 0) -Now $now

        $previous.SlideIndex | Should -Be 0
        $previous.VisibleBullets | Should -Be @(2, 0)
        $previous.Revision | Should -Be 1
        $previous.NotesOffset | Should -Be 0
    }

    It 'Pauses auto-advance for presenter-only help and returns on any key without a revision' {
        $state = New-PresenterNavigationState -ProgressiveBulletCounts @(2) -AutoAdvanceMilliseconds @(1000) -Now $now
        $state.NotesOffset = 6
        $state.Revision = 7

        $help = Update-PresenterNavigationState -State $state -Action Help -ProgressiveBulletCounts @(2) -AutoAdvanceMilliseconds @(1000) -Now $now.AddMilliseconds(200)
        $returned = Update-PresenterNavigationState -State $help -Action Next -ProgressiveBulletCounts @(2) -AutoAdvanceMilliseconds @(1000) -Now $now.AddMilliseconds(5000)

        $help.View | Should -Be 'Help'
        $help.AutoAdvanceDueAt | Should -BeNullOrEmpty
        $help.AutoAdvanceRemainingMilliseconds | Should -Be 800
        $returned.View | Should -Be 'Slide'
        $returned.SlideIndex | Should -Be 0
        $returned.VisibleBullets | Should -Be @(0)
        $returned.NotesOffset | Should -Be 6
        $returned.Revision | Should -Be 7
        $returned.AutoAdvanceDueAt | Should -Be $now.AddMilliseconds(5800)
    }

    It 'Shows presenter-only End of Deck without changing the final absolute slide or revision' {
        $state = New-PresenterNavigationState -ProgressiveBulletCounts @(1) -AutoAdvanceMilliseconds @(1000) -Now $now
        $state.VisibleBullets = [int[]]@(1)
        $state.NotesOffset = 6
        $state.Revision = 4

        $end = Update-PresenterNavigationState -State $state -Action Next -ProgressiveBulletCounts @(1) -AutoAdvanceMilliseconds @(1000) -Now $now.AddMilliseconds(100)
        $returned = Update-PresenterNavigationState -State $end -Action Previous -ProgressiveBulletCounts @(1) -AutoAdvanceMilliseconds @(1000) -Now $now.AddMilliseconds(200)

        $end.View | Should -Be 'End'
        $end.SlideIndex | Should -Be 0
        $end.VisibleBullets | Should -Be @(1)
        $end.NotesOffset | Should -Be 6
        $end.Revision | Should -Be 4
        $end.AutoAdvanceDueAt | Should -BeNullOrEmpty
        $returned.View | Should -Be 'Slide'
        $returned.SlideIndex | Should -Be 0
        $returned.VisibleBullets | Should -Be @(1)
        $returned.NotesOffset | Should -Be 6
        $returned.Revision | Should -Be 4
        $returned.AutoAdvanceDueAt | Should -Be $now.AddMilliseconds(1200)
    }

    It 'Uses the same Next reduction when the controllable auto-advance deadline expires' {
        $state = New-PresenterNavigationState -ProgressiveBulletCounts @(1, 0) -AutoAdvanceMilliseconds @(1000, 500) -Now $now

        $early = Update-PresenterNavigationState -State $state -Action None -ProgressiveBulletCounts @(1, 0) -AutoAdvanceMilliseconds @(1000, 500) -Now $now.AddMilliseconds(999)
        $revealed = Update-PresenterNavigationState -State $early -Action None -ProgressiveBulletCounts @(1, 0) -AutoAdvanceMilliseconds @(1000, 500) -Now $now.AddMilliseconds(1000)
        $advanced = Update-PresenterNavigationState -State $revealed -Action None -ProgressiveBulletCounts @(1, 0) -AutoAdvanceMilliseconds @(1000, 500) -Now $now.AddMilliseconds(2000)

        $early.Revision | Should -Be 0
        $early.VisibleBullets | Should -Be @(0, 0)
        $revealed.SlideIndex | Should -Be 0
        $revealed.VisibleBullets | Should -Be @(1, 0)
        $revealed.Revision | Should -Be 1
        $revealed.AutoAdvanceDueAt | Should -Be $now.AddMilliseconds(2000)
        $advanced.SlideIndex | Should -Be 1
        $advanced.VisibleBullets | Should -Be @(1, 0)
        $advanced.Revision | Should -Be 2
        $advanced.AutoAdvanceDueAt | Should -Be $now.AddMilliseconds(2500)
    }

    It 'Emits no navigation revision for <Action>' -ForEach @(
        @{ Action = 'NotesScroll' }
        @{ Action = 'Resize' }
        @{ Action = 'ConnectionStatus' }
    ) {
        $state = New-PresenterNavigationState -ProgressiveBulletCounts @(2) -AutoAdvanceMilliseconds @(1000) -Now $now
        $state.VisibleBullets = [int[]]@(1)
        $state.NotesOffset = 5
        $state.Revision = 9

        $result = Update-PresenterNavigationState -State $state -Action $Action -ProgressiveBulletCounts @(2) -AutoAdvanceMilliseconds @(1000) -Now $now.AddMilliseconds(100)

        $result.SlideIndex | Should -Be 0
        $result.VisibleBullets | Should -Be @(1)
        $result.NotesOffset | Should -Be 5
        $result.Revision | Should -Be 9
        $result.View | Should -Be 'Slide'
    }

    It 'Marks local exit without an absolute navigation revision' {
        $state = New-PresenterNavigationState -ProgressiveBulletCounts @(2) -AutoAdvanceMilliseconds @(1000) -Now $now
        $state.Revision = 3

        $result = Update-PresenterNavigationState -State $state -Action Exit -ProgressiveBulletCounts @(2) -AutoAdvanceMilliseconds @(1000) -Now $now.AddMilliseconds(100)

        $result.Exiting | Should -BeTrue
        $result.SlideIndex | Should -Be 0
        $result.VisibleBullets | Should -Be @(0)
        $result.Revision | Should -Be 3
        $result.AutoAdvanceDueAt | Should -BeNullOrEmpty
    }

    It 'Keeps End of Deck displayed for input other than Previous or Exit' {
        $state = New-PresenterNavigationState -ProgressiveBulletCounts @(0) -AutoAdvanceMilliseconds @(1000) -Now $now
        $state.View = 'End'
        $state.Revision = 3
        $state.NotesOffset = 2

        $result = Update-PresenterNavigationState -State $state -Action Help -ProgressiveBulletCounts @(0) -AutoAdvanceMilliseconds @(1000) -Now $now.AddMilliseconds(100)

        $result.View | Should -Be 'End'
        $result.Revision | Should -Be 3
        $result.NotesOffset | Should -Be 2
        $result.Exiting | Should -BeFalse
    }

    It 'Does not increment the revision when Previous cannot change the initial state' {
        $state = New-PresenterNavigationState -ProgressiveBulletCounts @(2) -AutoAdvanceMilliseconds @(1000) -Now $now

        $result = Update-PresenterNavigationState -State $state -Action Previous -ProgressiveBulletCounts @(2) -AutoAdvanceMilliseconds @(1000) -Now $now.AddMilliseconds(100)

        $result.SlideIndex | Should -Be 0
        $result.VisibleBullets | Should -Be @(0)
        $result.Revision | Should -Be 0
        $result.AutoAdvanceDueAt | Should -Be $now.AddMilliseconds(1000)
    }

    It 'Restores an immediately due timer after Help with <Description>' -ForEach @(
        @{ Description = 'zero remaining'; HelpAt = 1000; ReturnAction = 'Next' }
        @{ Description = 'an overdue timer'; HelpAt = 1500; ReturnAction = 'NotesScroll' }
    ) {
        $state = New-PresenterNavigationState -ProgressiveBulletCounts @(1) -AutoAdvanceMilliseconds @(1000) -Now $now
        $state.NotesOffset = 4

        $help = Update-PresenterNavigationState -State $state -Action Help -ProgressiveBulletCounts @(1) -AutoAdvanceMilliseconds @(1000) -Now $now.AddMilliseconds($HelpAt)
        $returned = Update-PresenterNavigationState -State $help -Action $ReturnAction -ProgressiveBulletCounts @(1) -AutoAdvanceMilliseconds @(1000) -Now $now.AddMilliseconds(2000)
        $advanced = Update-PresenterNavigationState -State $returned -Action None -ProgressiveBulletCounts @(1) -AutoAdvanceMilliseconds @(1000) -Now $now.AddMilliseconds(2000)

        $help.AutoAdvanceRemainingMilliseconds | Should -Be 0
        $returned.AutoAdvanceDueAt | Should -Be $now.AddMilliseconds(2000)
        $returned.SlideIndex | Should -Be 0
        $returned.VisibleBullets | Should -Be @(0)
        $returned.NotesOffset | Should -Be 4
        $returned.Revision | Should -Be 0
        $advanced.VisibleBullets | Should -Be @(1)
        $advanced.Revision | Should -Be 1
    }

    It 'Returns from Help for an unhandled presenter key without navigating' {
        $state = New-PresenterNavigationState -ProgressiveBulletCounts @(1) -AutoAdvanceMilliseconds @(1000) -Now $now
        $state.NotesOffset = 4
        $help = Update-PresenterNavigationState -State $state -Action Help -ProgressiveBulletCounts @(1) -AutoAdvanceMilliseconds @(1000) -Now $now.AddMilliseconds(200)

        $result = Update-PresenterNavigationState -State $help -Action Key -ProgressiveBulletCounts @(1) -AutoAdvanceMilliseconds @(1000) -Now $now.AddMilliseconds(500)

        $result.View | Should -Be 'Slide'
        $result.SlideIndex | Should -Be 0
        $result.VisibleBullets | Should -Be @(0)
        $result.NotesOffset | Should -Be 4
        $result.Revision | Should -Be 0
        $result.AutoAdvanceDueAt | Should -Be $now.AddMilliseconds(1300)
    }

    It 'Preserves Help and paused auto-advance for <Action>' -ForEach @(
        @{ Action = 'None' }
        @{ Action = 'Resize' }
        @{ Action = 'ConnectionStatus' }
    ) {
        $state = New-PresenterNavigationState -ProgressiveBulletCounts @(1) -AutoAdvanceMilliseconds @(1000) -Now $now
        $state.NotesOffset = 4
        $help = Update-PresenterNavigationState -State $state -Action Help -ProgressiveBulletCounts @(1) -AutoAdvanceMilliseconds @(1000) -Now $now.AddMilliseconds(200)

        $result = Update-PresenterNavigationState -State $help -Action $Action -ProgressiveBulletCounts @(1) -AutoAdvanceMilliseconds @(1000) -Now $now.AddMilliseconds(5000)

        $result.View | Should -Be 'Help'
        $result.AutoAdvanceDueAt | Should -BeNullOrEmpty
        $result.AutoAdvanceRemainingMilliseconds | Should -Be 800
        $result.SlideIndex | Should -Be 0
        $result.VisibleBullets | Should -Be @(0)
        $result.NotesOffset | Should -Be 4
        $result.Revision | Should -Be 0
        $result.Exiting | Should -BeFalse
    }
}
