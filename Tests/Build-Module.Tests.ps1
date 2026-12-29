BeforeAll {
    $script:buildScript = Join-Path $PSScriptRoot '..' 'Build' 'Build-Module.ps1'

    function Invoke-IsolatedGalleryBuild {
        param([Parameter(Mandatory)][string]$Scenario)

        $previousScenario = $env:DECK_TEST_BUILD_SCENARIO
        $previousScript = $env:DECK_TEST_BUILD_SCRIPT
        $previousGalleryKey = $env:PSGALLERY_API_KEY
        try {
            $env:DECK_TEST_BUILD_SCENARIO = $Scenario
            $env:DECK_TEST_BUILD_SCRIPT = $script:buildScript
            $env:PSGALLERY_API_KEY = if ($Scenario -eq 'EnvironmentCredential') { 'environment-gallery-key' } else { $null }
            $output = & pwsh -NoProfile -Command {
                function Get-Module { [PSCustomObject]@{} }
                function Import-Module {}
                function Build-Module { param($ModuleName, $ScriptBlock) }
                function Test-Path { $false }
                function Copy-Item {}
                function dotnet { $global:LASTEXITCODE = 0 }
                function Publish-Module { [CmdletBinding()] param($Path, $NuGetApiKey, $Repository) Write-Error 'gallery rejected' }
                function Publish-PSResource { [CmdletBinding()] param($Path, $ApiKey, $Repository) Write-Error 'gallery rejected' }

                if ($env:DECK_TEST_BUILD_SCENARIO -eq 'PublishFailure') {
                    & $env:DECK_TEST_BUILD_SCRIPT -PublishToPSGallery -PSGalleryAPIKey 'fake-gallery-key'
                } else {
                    & $env:DECK_TEST_BUILD_SCRIPT -PublishToPSGallery
                }
            } 2>&1
            [PSCustomObject]@{
                ExitCode = $LASTEXITCODE
                Output   = $output -join [Environment]::NewLine
            }
        } finally {
            $env:DECK_TEST_BUILD_SCENARIO = $previousScenario
            $env:DECK_TEST_BUILD_SCRIPT = $previousScript
            $env:PSGALLERY_API_KEY = $previousGalleryKey
        }
    }
}

Describe 'Build-Module gallery publishing' -Tag 'Unit' {
    It 'Should fail the process when PSGallery credentials are missing' {
        $result = Invoke-IsolatedGalleryBuild -Scenario 'MissingCredential'

        $result.ExitCode | Should -Not -Be 0
        $result.Output | Should -BeLike '*neither PSGalleryAPIKey nor PSGalleryAPIPath*'
    }

    It 'Should fail the process when the gallery rejects the package' {
        $result = Invoke-IsolatedGalleryBuild -Scenario 'PublishFailure'

        $result.ExitCode | Should -Not -Be 0
        $result.Output | Should -BeLike '*gallery rejected*'
    }

    It 'Should use the gallery credential supplied to a clean child environment' {
        $result = Invoke-IsolatedGalleryBuild -Scenario 'EnvironmentCredential'

        $result.ExitCode | Should -Not -Be 0
        $result.Output | Should -BeLike '*gallery rejected*'
        $result.Output | Should -Not -BeLike '*neither PSGalleryAPIKey nor PSGalleryAPIPath*'
    }
}

Describe 'Build-Module clean child process invocation' -Tag 'Unit' {
    BeforeEach {
        $script:reinvokeLog = Join-Path $TestDrive 'reinvoke.json'
        $previousLog = $env:DECK_TEST_REINVOKE_LOG
        $previousScript = $env:DECK_TEST_BUILD_SCRIPT
        $previousGalleryKey = $env:PSGALLERY_API_KEY
        $previousGitHubKey = $env:GITHUB_TOKEN
        $env:DECK_TEST_REINVOKE_LOG = $script:reinvokeLog
        $env:DECK_TEST_BUILD_SCRIPT = $script:buildScript
        $env:PSGALLERY_API_KEY = $null
        $env:GITHUB_TOKEN = $null
    }

    AfterEach {
        $env:DECK_TEST_REINVOKE_LOG = $previousLog
        $env:DECK_TEST_BUILD_SCRIPT = $previousScript
        $env:PSGALLERY_API_KEY = $previousGalleryKey
        $env:GITHUB_TOKEN = $previousGitHubKey
    }

    It 'Should pass API keys through the child environment instead of its arguments' {
        & pwsh -NoProfile -Command {
            Import-Module PSScriptAnalyzer
            function pwsh {
                @{
                    Arguments     = @($args)
                    PSGalleryKey  = $env:PSGALLERY_API_KEY
                    GitHubKey     = $env:GITHUB_TOKEN
                } | ConvertTo-Json | Set-Content -Path $env:DECK_TEST_REINVOKE_LOG
                $global:LASTEXITCODE = 0
            }

            & $env:DECK_TEST_BUILD_SCRIPT -CalVer '2026.12.221200' -Prerelease 'pre' -PublishToPSGallery -PSGalleryAPIKey 'gallery-secret' -PublishToGitHub -GitHubAPIKey 'github-secret'
        }
        $LASTEXITCODE | Should -Be 0
        $invocation = Get-Content $script:reinvokeLog -Raw | ConvertFrom-Json

        $invocation.Arguments | Should -Not -Contain '-PSGalleryAPIKey'
        $invocation.Arguments | Should -Not -Contain '-GitHubAPIKey'
        $invocation.Arguments | Should -Not -Contain 'gallery-secret'
        $invocation.Arguments | Should -Not -Contain 'github-secret'
        $invocation.PSGalleryKey | Should -Be 'gallery-secret'
        $invocation.GitHubKey | Should -Be 'github-secret'
        $invocation.Arguments | Should -Contain '-CalVer'
        $invocation.Arguments | Should -Contain '2026.12.221200'
        $invocation.Arguments | Should -Contain '-Prerelease'
        $invocation.Arguments | Should -Contain 'pre'
        $invocation.Arguments | Should -Contain '-PublishToPSGallery'
        $invocation.Arguments | Should -Contain '-PublishToGitHub'
    }
}

Describe 'Build-Module PDF engine packaging' -Tag 'Unit' {
    AfterEach {
        Remove-Variable -Name DeckTestPdfEngineArguments -Scope Global -ErrorAction SilentlyContinue
    }

    It 'Publishes the pinned Playwright dependency into the Core library' {
        $global:DeckTestPdfEngineArguments = @()
        function Build-Module { }
        function New-ConfigurationManifest { }
        function New-ConfigurationModule { }
        function New-ConfigurationModuleSkip { }
        function New-ConfigurationFormat { }
        function New-ConfigurationDocumentation { }
        function New-ConfigurationImportModule { }
        function New-ConfigurationBuild { }
        function New-ConfigurationArtefact { }
        Mock Get-Module { [PSCustomObject]@{} }
        Mock Import-Module { }
        Mock Test-Path { $false }
        Mock Copy-Item { }
        Mock Build-Module { param($ModuleName, $ScriptBlock) & $ScriptBlock }
        Mock New-ConfigurationManifest { }
        Mock New-ConfigurationModule { }
        Mock New-ConfigurationModuleSkip { }
        Mock New-ConfigurationFormat { }
        Mock New-ConfigurationDocumentation { }
        Mock New-ConfigurationImportModule { }
        Mock New-ConfigurationBuild { }
        Mock New-ConfigurationArtefact { }
        Mock dotnet {
            $global:DeckTestPdfEngineArguments += @($args)
            $global:LASTEXITCODE = 0
        }

        & $script:buildScript

        $arguments = $global:DeckTestPdfEngineArguments -join ' '
        $arguments | Should -Match 'publish'
        $arguments | Should -Match 'Deck.PdfEngine.csproj'
        $arguments | Should -Match 'Lib'
        $arguments | Should -Match 'Core'
    }
}

Describe 'Build-Module gallery dependencies' -Tag 'Unit' {
    AfterEach {
        Remove-Variable -Name DeckTestExternalModules, DeckTestSkippedModules -Scope Global -ErrorAction SilentlyContinue
    }

    It 'Should keep built-in PowerShell modules out of gallery dependencies' {
        $builtInModules = @(
            'Microsoft.PowerShell.Utility'
            'Microsoft.PowerShell.Archive'
            'Microsoft.PowerShell.Management'
            'Microsoft.PowerShell.Security'
        )
        $manifest = Import-PowerShellDataFile (Join-Path $PSScriptRoot '..' 'Deck.psd1')
        $requiredModules = @($manifest.RequiredModules | ForEach-Object {
            if ($_ -is [string]) { $_ } else { $_.ModuleName }
        })
        foreach ($module in $builtInModules) {
            $requiredModules | Should -Not -Contain $module
            $manifest.PrivateData.PSData.ExternalModuleDependencies | Should -Not -Contain $module
        }

        $global:DeckTestExternalModules = @()
        $global:DeckTestSkippedModules = @()
        function Build-Module { }
        function New-ConfigurationManifest { }
        function New-ConfigurationModule { }
        function New-ConfigurationModuleSkip { }
        function New-ConfigurationFormat { }
        function New-ConfigurationDocumentation { }
        function New-ConfigurationImportModule { }
        function New-ConfigurationBuild { }
        function New-ConfigurationArtefact { }
        Mock Get-Module { [PSCustomObject]@{} }
        Mock Import-Module { }
        Mock Test-Path { $false }
        Mock Copy-Item { }
        Mock Build-Module { param($ModuleName, $ScriptBlock) & $ScriptBlock }
        Mock New-ConfigurationManifest { }
        Mock New-ConfigurationModule {
            param($Type, $Name)
            if ($Type -eq 'ExternalModule') { $global:DeckTestExternalModules += @($Name) }
        }
        Mock New-ConfigurationModuleSkip {
            param($IgnoreModuleName)
            $global:DeckTestSkippedModules += @($IgnoreModuleName)
        }
        Mock New-ConfigurationFormat { }
        Mock New-ConfigurationDocumentation { }
        Mock New-ConfigurationImportModule { }
        Mock New-ConfigurationBuild { }
        Mock New-ConfigurationArtefact { }
        Mock dotnet { $global:LASTEXITCODE = 0 }

        & $script:buildScript

        foreach ($module in $builtInModules) {
            $global:DeckTestExternalModules | Should -Not -Contain $module
            $global:DeckTestSkippedModules | Should -Contain $module
        }
    }
}
