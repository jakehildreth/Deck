BeforeAll {
    $modulePath = Split-Path -Parent $PSScriptRoot
    Import-Module (Join-Path $modulePath 'Deck.psd1') -Force
    Import-Module Microsoft.PowerShell.ThreadJob -ErrorAction Stop

    function Start-TestDeckWebServer {
        param([Parameter(Mandatory)][string]$Content)
        $tcpListener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
        $tcpListener.Start()
        $port = $tcpListener.LocalEndpoint.Port
        $tcpListener.Stop()
        $listener = [System.Net.HttpListener]::new()
        $listener.Prefixes.Add("http://127.0.0.1:$port/")
        $listener.Start()
        $job = Start-ThreadJob -ArgumentList $listener, $Content -ScriptBlock {
            param($Listener, $Markdown)
            $context = $Listener.GetContext()
            $buffer = [System.Text.Encoding]::UTF8.GetBytes($Markdown)
            $context.Response.ContentType = 'text/markdown; charset=utf-8'
            $context.Response.ContentLength64 = $buffer.Length
            $context.Response.OutputStream.Write($buffer, 0, $buffer.Length)
            $context.Response.OutputStream.Close()
            $Listener.Stop()
        }
        [pscustomobject]@{
            Url = "http://127.0.0.1:$port/deck.md"
            Listener = $listener
            Job = $job
        }
    }
}

Describe 'Show-Deck presenter startup integration' -Tag 'Integration' {
    It 'Passes the parsed presentation and StartSlide to presenter mode' {
        InModuleScope Deck {
            $file = Join-Path $TestDrive 'presenter.md'
            Set-Content -Path $file -Value '# Slide'
            $presentation = [pscustomobject]@{
                Settings = @{ autoAdvance = 0 }
                Slides = @([pscustomobject]@{ Content = '# Slide'; Notes = ''; Overrides = @{}; TotalProgressiveBullets = 0 })
                SourcePath = $file
            }
            Mock Import-DeckDependency { }
            Mock ConvertFrom-DeckMarkdown { $presentation }
            Mock Test-DeckPresenterCapability { }
            Mock Start-DeckPresenter { }
            Mock Start-DeckAudience { }
            Mock Write-Host { }

            Show-Deck -Path $file -PresenterMode -StartSlide 1

            Should -Invoke Start-DeckPresenter -Times 1 -Exactly -ParameterFilter { $Presentation -eq $presentation -and $StartSlide -eq 1 }
            Should -Invoke Import-DeckDependency -Times 1 -Exactly
            Should -Invoke Start-DeckAudience -Times 0 -Exactly
        }
    }

    It 'Rejects an out-of-range StartSlide before presenter startup' {
        InModuleScope Deck {
            $file = Join-Path $TestDrive 'range.md'
            Set-Content -Path $file -Value '# Slide'
            $presentation = [pscustomobject]@{
                Settings = @{ autoAdvance = 0 }
                Slides = @([pscustomobject]@{ Content = '# Slide'; Notes = ''; Overrides = @{}; TotalProgressiveBullets = 0 })
                SourcePath = $file
            }
            Mock Import-DeckDependency { }
            Mock ConvertFrom-DeckMarkdown { $presentation }
            Mock Start-DeckPresenter { }
            Mock Write-Host { }

            { Show-Deck -Path $file -PresenterMode -StartSlide 2 } |
                Should -Throw -ErrorId 'StartSlideOutOfRange,Show-Deck'
            Should -Invoke Start-DeckPresenter -Times 0 -Exactly
        }
    }

    It 'Validates presenter capabilities before Strict validation and endpoint startup' {
        InModuleScope Deck {
            $file = Join-Path $TestDrive 'ordered.md'
            Set-Content -Path $file -Value '# Slide'
            $presentation = [pscustomobject]@{
                Settings = @{ autoAdvance = 0 }
                Slides = @([pscustomobject]@{ Content = '# Slide'; Notes = ''; Overrides = @{} })
                SourcePath = $file
            }
            $script:startupOrder = @()
            Mock Import-DeckDependency { }
            Mock ConvertFrom-DeckMarkdown { $script:startupOrder += 'parse'; $presentation }
            Mock Test-DeckPresenterCapability { $script:startupOrder += 'capability' }
            Mock Get-SpectreRenderableSize {
                $script:startupOrder += 'strict'
                [pscustomobject]@{ Height = 10000; Width = 10 }
            }
            Mock Start-DeckPresenter { $script:startupOrder += 'endpoint' }
            Mock Write-Host { }

            { Show-Deck -Path $file -PresenterMode -Strict } | Should -Throw -ErrorId 'StrictModeValidationFailed,Show-Deck'

            $script:startupOrder | Should -Be @('parse', 'capability', 'strict')
            Should -Invoke Start-DeckPresenter -Times 0 -Exactly
        }
    }

    It 'Rejects StartSlide before presenter capability validation' {
        InModuleScope Deck {
            $file = Join-Path $TestDrive 'range-first.md'
            Set-Content -Path $file -Value '# Slide'
            $presentation = [pscustomobject]@{
                Settings = @{ autoAdvance = 0 }
                Slides = @([pscustomobject]@{ Content = '# Slide'; Notes = ''; Overrides = @{} })
                SourcePath = $file
            }
            Mock Import-DeckDependency { }
            Mock ConvertFrom-DeckMarkdown { $presentation }
            Mock Test-DeckPresenterCapability { }
            Mock Start-DeckPresenter { }

            { Show-Deck -Path $file -PresenterMode -StartSlide 2 } | Should -Throw -ErrorId 'StartSlideOutOfRange,Show-Deck'

            Should -Invoke Test-DeckPresenterCapability -Times 0 -Exactly
            Should -Invoke Start-DeckPresenter -Times 0 -Exactly
        }
    }

    It 'Supports presenter WhatIf without starting endpoint orchestration' {
        InModuleScope Deck {
            $file = Join-Path $TestDrive 'whatif.md'
            Set-Content -Path $file -Value '# Slide'
            $presentation = [pscustomobject]@{
                Settings = @{ autoAdvance = 0 }
                Slides = @([pscustomobject]@{ Content = '# Slide'; Notes = ''; Overrides = @{} })
                SourcePath = $file
            }
            Mock Import-DeckDependency { }
            Mock ConvertFrom-DeckMarkdown { $presentation }
            Mock Test-DeckPresenterCapability { }
            Mock Start-DeckPresenter { }
            Mock Write-Host { }

            Show-Deck -Path $file -PresenterMode -WhatIf

            Should -Invoke Test-DeckPresenterCapability -Times 1 -Exactly
            Should -Invoke Import-DeckDependency -Times 1 -Exactly
            Should -Invoke Start-DeckPresenter -Times 0 -Exactly
        }
    }

    It 'Supports ordinary WhatIf without importing dependencies or rendering' {
        InModuleScope Deck {
            $file = Join-Path $TestDrive 'ordinary-whatif.md'
            Set-Content -Path $file -Value '# Slide'
            $presentation = [pscustomobject]@{
                Settings = @{ autoAdvance = 0 }
                Slides = @([pscustomobject]@{ Content = '# Slide'; Notes = ''; Overrides = @{} })
                SourcePath = $file
            }
            Mock Import-DeckDependency { }
            Mock ConvertFrom-DeckMarkdown { $presentation }
            Mock Show-DeckSlide { }
            Mock Write-Host { }

            { Show-Deck -Path $file -WhatIf } | Should -Not -Throw

            Should -Invoke Import-DeckDependency -Times 1 -Exactly
            Should -Invoke Show-DeckSlide -Times 0 -Exactly
        }
    }

    It 'Supports ordinary URL WhatIf without downloading or creating a temp file' {
        InModuleScope Deck {
            Mock Import-DeckDependency { }
            Mock ConvertFrom-DeckMarkdown { }
            Mock Show-DeckSlide { }
            $tempFilesBefore = @(Get-ChildItem -Path ([System.IO.Path]::GetTempPath()) -File | Select-Object -ExpandProperty FullName)

            { Show-Deck -Path 'https://127.0.0.1:1/deck.md' -WhatIf } | Should -Not -Throw

            $tempFilesAfter = @(Get-ChildItem -Path ([System.IO.Path]::GetTempPath()) -File | Select-Object -ExpandProperty FullName)
            @($tempFilesAfter | Where-Object { $_ -notin $tempFilesBefore }) | Should -BeNullOrEmpty
            Should -Invoke Import-DeckDependency -Times 1 -Exactly
            Should -Invoke ConvertFrom-DeckMarkdown -Times 0 -Exactly
            Should -Invoke Show-DeckSlide -Times 0 -Exactly
        }
    }

    It 'Supports presenter URL WhatIf without downloading or creating a temp file' {
        InModuleScope Deck {
            Mock Import-DeckDependency { }
            Mock ConvertFrom-DeckMarkdown { }
            Mock Test-DeckPresenterCapability { }
            Mock Start-DeckPresenter { }
            $tempFilesBefore = @(Get-ChildItem -Path ([System.IO.Path]::GetTempPath()) -File | Select-Object -ExpandProperty FullName)

            { Show-Deck -Path 'https://127.0.0.1:1/deck.md' -PresenterMode -WhatIf } | Should -Not -Throw

            $tempFilesAfter = @(Get-ChildItem -Path ([System.IO.Path]::GetTempPath()) -File | Select-Object -ExpandProperty FullName)
            @($tempFilesAfter | Where-Object { $_ -notin $tempFilesBefore }) | Should -BeNullOrEmpty
            Should -Invoke Import-DeckDependency -Times 1 -Exactly
            Should -Invoke ConvertFrom-DeckMarkdown -Times 0 -Exactly
            Should -Invoke Test-DeckPresenterCapability -Times 0 -Exactly
            Should -Invoke Start-DeckPresenter -Times 0 -Exactly
        }
    }

    It 'Supports audience WhatIf without importing dependencies or connecting' {
        InModuleScope Deck {
            Mock Import-DeckDependency { }
            Mock Start-DeckAudience { }

            { Show-Deck -AudienceMode -SessionId 'opaque-session' -Endpoint 'opaque-endpoint' -WhatIf } | Should -Not -Throw

            Should -Invoke Import-DeckDependency -Times 1 -Exactly
            Should -Invoke Start-DeckAudience -Times 0 -Exactly
        }
    }

    It 'Reports a stable error when a Markdown download fails' {
        InModuleScope Deck {
            Mock Import-DeckDependency { }
            Mock Write-Host { }

            { Show-Deck -Path 'http://[::1' } |
                Should -Throw -ExpectedMessage '*Failed to download markdown from URL:*' -ErrorId 'DeckMarkdownDownloadFailed,Show-Deck'
        }
    }

    It 'Rejects an invalid pairing code before discovery or connection' {
        InModuleScope Deck {
            Mock Import-DeckDependency { }
            Mock Read-DeckPairingCode { '12A4' }
            Mock Resolve-DeckDiscovery { }
            Mock Start-DeckAudience { }

            { Show-Deck -AudienceMode } |
                Should -Throw -ExpectedMessage '*exactly four digits*' -ErrorId 'DeckPairingCodeInvalid,Show-Deck'

            Should -Invoke Resolve-DeckDiscovery -Times 0 -Exactly
            Should -Invoke Start-DeckAudience -Times 0 -Exactly
        }
    }

    It 'Requires explicit SessionId and Endpoint values together' {
        InModuleScope Deck {
            Mock Import-DeckDependency { }
            Mock Read-DeckPairingCode { }
            Mock Start-DeckAudience { }

            { Show-Deck -AudienceMode -SessionId 'session-only' } |
                Should -Throw -ExpectedMessage '*must be supplied together*' -ErrorId 'DeckAudienceConnectionParametersIncomplete,Show-Deck'
            { Show-Deck -AudienceMode -Endpoint 'endpoint-only' } |
                Should -Throw -ExpectedMessage '*must be supplied together*' -ErrorId 'DeckAudienceConnectionParametersIncomplete,Show-Deck'

            Should -Invoke Read-DeckPairingCode -Times 0 -Exactly
            Should -Invoke Start-DeckAudience -Times 0 -Exactly
        }
    }

    It 'Prompts for a pairing code and connects using discovered session data' {
        InModuleScope Deck {
            Mock Import-DeckDependency { }
            Mock Read-DeckPairingCode { '0042' }
            Mock Resolve-DeckDiscovery { [pscustomobject]@{ SessionId = 'random-session'; Endpoint = 'random-endpoint' } }
            Mock Start-DeckAudience { }

            Show-Deck -AudienceMode

            Should -Invoke Read-DeckPairingCode -Times 1 -Exactly
            Should -Invoke Resolve-DeckDiscovery -Times 1 -Exactly -ParameterFilter { $PairingCode -eq '0042' }
            Should -Invoke Start-DeckAudience -Times 1 -Exactly -ParameterFilter { $SessionId -eq 'random-session' -and $Endpoint -eq 'random-endpoint' }
        }
    }

    It 'Uses opaque connection data for audience mode without parsing a source' {
        InModuleScope Deck {
            Mock Import-DeckDependency { }
            Mock ConvertFrom-DeckMarkdown { }
            Mock Start-DeckAudience { }
            Mock Start-DeckPresenter { }
            Mock Write-Host { }

            Show-Deck -AudienceMode -SessionId 'opaque-session' -Endpoint 'opaque-endpoint'

            Should -Invoke Start-DeckAudience -Times 1 -Exactly -ParameterFilter { $SessionId -eq 'opaque-session' -and $Endpoint -eq 'opaque-endpoint' }
            Should -Invoke ConvertFrom-DeckMarkdown -Times 0 -Exactly
            Should -Invoke Start-DeckPresenter -Times 0 -Exactly
        }
    }

    It 'Retains both downloaded source paths through presenter lifetime and removes them at final cleanup' {
        $server = Start-TestDeckWebServer -Content '# Web slide'
        InModuleScope Deck -Parameters @{ Server = $server } {
            param($Server)
            $script:sourcePath = $null
            $script:originalTempPath = $null
            $script:markdownExistsDuringPresenter = $false
            $script:originalExistsDuringPresenter = $false
            Mock Import-DeckDependency { }
            Mock ConvertFrom-DeckMarkdown {
                [pscustomobject]@{
                    Settings = @{ autoAdvance = 0 }
                    Slides = @([pscustomobject]@{ Content = '# Web slide'; Notes = ''; Overrides = @{} })
                    SourcePath = $Path
                }
            }
            Mock Test-DeckPresenterCapability { }
            Mock Start-DeckPresenter {
                $script:sourcePath = $Presentation.SourcePath
                $script:originalTempPath = [System.IO.Path]::ChangeExtension($script:sourcePath, '.tmp')
                $script:markdownExistsDuringPresenter = [System.IO.File]::Exists($script:sourcePath)
                $script:originalExistsDuringPresenter = [System.IO.File]::Exists($script:originalTempPath)
            }
            Mock Write-Host { }

            try {
                Show-Deck -Path $Server.Url -PresenterMode

                $script:markdownExistsDuringPresenter | Should -BeTrue
                $script:originalExistsDuringPresenter | Should -BeTrue
                [System.IO.File]::Exists($script:sourcePath) | Should -BeFalse
                [System.IO.File]::Exists($script:originalTempPath) | Should -BeFalse
            } finally {
                if ($Server.Listener.IsListening) {
                    $Server.Listener.Stop()
                }
                $Server.Job | Remove-Job -Force -ErrorAction SilentlyContinue
                if ($script:sourcePath -and [System.IO.File]::Exists($script:sourcePath)) {
                    [System.IO.File]::Delete($script:sourcePath)
                }
                if ($script:originalTempPath -and [System.IO.File]::Exists($script:originalTempPath)) {
                    [System.IO.File]::Delete($script:originalTempPath)
                }
            }
        }
    }

    It 'Keeps ordinary URL cleanup silent and limited to the Markdown temp file' {
        $server = Start-TestDeckWebServer -Content '# Web slide'
        InModuleScope Deck -Parameters @{ Server = $server } {
            param($Server)
            $script:sourcePath = $null
            $script:originalTempPath = $null
            $script:removedPaths = @()
            Mock Import-DeckDependency { }
            Mock ConvertFrom-DeckMarkdown {
                $script:sourcePath = $Path
                $script:originalTempPath = [System.IO.Path]::ChangeExtension($Path, '.tmp')
                [pscustomobject]@{
                    Settings = @{ autoAdvance = 0 }
                    Slides = @([pscustomobject]@{ Content = '# Web slide'; Notes = ''; Overrides = @{} })
                    SourcePath = $Path
                }
            }
            Mock Remove-Item { $script:removedPaths += $LiteralPath }
            Mock Write-Warning { }
            Mock Write-Host { }

            try {
                { Show-Deck -Path $Server.Url -StartSlide 2 } |
                    Should -Throw -ErrorId 'StartSlideOutOfRange,Show-Deck'

                $script:removedPaths | Should -Be @($script:sourcePath)
                [System.IO.File]::Exists($script:originalTempPath) | Should -BeTrue
                Should -Invoke Write-Warning -Times 0 -Exactly
            } finally {
                if ($Server.Listener.IsListening) {
                    $Server.Listener.Stop()
                }
                $Server.Job | Remove-Job -Force -ErrorAction SilentlyContinue
                if ($script:sourcePath -and [System.IO.File]::Exists($script:sourcePath)) {
                    [System.IO.File]::Delete($script:sourcePath)
                }
                if ($script:originalTempPath -and [System.IO.File]::Exists($script:originalTempPath)) {
                    [System.IO.File]::Delete($script:originalTempPath)
                }
            }
        }
    }

    It 'Reports temporary source cleanup failures without replacing the primary outcome' {
        $server = Start-TestDeckWebServer -Content '# Web slide'
        InModuleScope Deck -Parameters @{ Server = $server } {
            param($Server)
            $script:sourcePath = $null
            $script:originalTempPath = $null
            Mock Import-DeckDependency { }
            Mock ConvertFrom-DeckMarkdown {
                [pscustomobject]@{
                    Settings = @{ autoAdvance = 0 }
                    Slides = @([pscustomobject]@{ Content = '# Web slide'; Notes = ''; Overrides = @{} })
                    SourcePath = $Path
                }
            }
            Mock Test-DeckPresenterCapability { }
            Mock Start-DeckPresenter {
                $script:sourcePath = $Presentation.SourcePath
                $script:originalTempPath = [System.IO.Path]::ChangeExtension($script:sourcePath, '.tmp')
                throw [System.InvalidOperationException]::new('Primary presenter failure')
            }
            Mock Remove-Item { throw 'Injected cleanup failure' }
            Mock Write-Host { }

            try {
                $thrown = $null
                try {
                    Show-Deck -Path $Server.Url -PresenterMode -ErrorVariable script:cleanupErrors -ErrorAction SilentlyContinue
                } catch {
                    $thrown = $_
                }

                $thrown.FullyQualifiedErrorId | Should -Be 'PresentationFailed,Show-Deck'
                $thrown.Exception.Message | Should -Match 'Primary presenter failure'
                $script:cleanupErrors.FullyQualifiedErrorId | Should -Contain 'DeckTemporarySourceCleanupFailed,Show-Deck'
                $cleanupError = $script:cleanupErrors | Where-Object FullyQualifiedErrorId -EQ 'DeckTemporarySourceCleanupFailed,Show-Deck'
                $cleanupError.Exception.Message | Should -Match 'Failed to clean up Deck temporary source'
            } finally {
                if ($Server.Listener.IsListening) {
                    $Server.Listener.Stop()
                }
                $Server.Job | Remove-Job -Force -ErrorAction SilentlyContinue
                if ($script:sourcePath -and [System.IO.File]::Exists($script:sourcePath)) {
                    [System.IO.File]::Delete($script:sourcePath)
                }
                if ($script:originalTempPath -and [System.IO.File]::Exists($script:originalTempPath)) {
                    [System.IO.File]::Delete($script:originalTempPath)
                }
            }
        }
    }
}
