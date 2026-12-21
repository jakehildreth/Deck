BeforeAll {
    . "$PSScriptRoot/../Private/Write-DeckProtocolMessageAsync.ps1"
    . "$PSScriptRoot/../Private/Update-DeckPresenterWrite.ps1"
    . "$PSScriptRoot/../Private/Update-DeckAudienceStatus.ps1"
}

Describe 'Presenter connection synchronization' {
    It 'Supersedes a queued stale snapshot while a write is pending' {
        $stream = [System.IO.MemoryStream]::new()
        $firstWrite = [System.Threading.Tasks.TaskCompletionSource]::new()
        $secondWrite = [System.Threading.Tasks.TaskCompletionSource]::new()
        $script:writes = @()
        $connection = [pscustomobject]@{ PendingWrite = $null; QueuedWrite = $null }
        $session = [pscustomobject]@{ SessionId = 'session'; Listener = $stream }
        Mock Write-DeckProtocolMessageAsync {
            $script:writes += $Revision
            if ($Revision -eq 1) { $firstWrite.Task } else { $secondWrite.Task }
        }

        $connection.QueuedWrite = [pscustomobject]@{ Revision = 1; Snapshot = @{ slideIndex = 0; visibleBulletCounts = @(1) } }
        Update-DeckPresenterWrite -Connection $connection -Session $session
        $connection.QueuedWrite = [pscustomobject]@{ Revision = 2; Snapshot = @{ slideIndex = 1; visibleBulletCounts = @(1, 0) } }
        Update-DeckPresenterWrite -Connection $connection -Session $session
        $script:writes | Should -Be @(1)

        $firstWrite.SetResult()
        Update-DeckPresenterWrite -Connection $connection -Session $session

        $script:writes | Should -Be @(1, 2)
        $connection.PendingWrite.Revision | Should -Be 2
        $connection.QueuedWrite | Should -BeNullOrEmpty
        $secondWrite.SetResult()
        $stream.Dispose()
    }

    It 'Reports synchronized only for the latest matching render acknowledgement' {
        $stale = [pscustomobject]@{ messageType = 'renderComplete'; revision = 3 }
        $current = [pscustomobject]@{ messageType = 'renderComplete'; revision = 4 }
        $error = [pscustomobject]@{ messageType = 'renderError'; revision = 4 }

        Update-DeckAudienceStatus -Message $stale -CurrentRevision 4 -CurrentStatus Rendering | Should -Be 'Rendering'
        Update-DeckAudienceStatus -Message $current -CurrentRevision 4 -CurrentStatus Rendering | Should -Be 'Synced'
        Update-DeckAudienceStatus -Message $error -CurrentRevision 4 -CurrentStatus Synced | Should -Be 'Rendering'
        Update-DeckAudienceStatus -Message $null -CurrentRevision 4 -CurrentStatus Synced | Should -Be 'Synced'
    }
}
