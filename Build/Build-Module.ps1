param (
    # A CalVer string if you need to manually override the default yyyy.M.dHHmm version string.
    [string]$CalVer,
    # A prerelease tag to append to the module version (e.g., 'alpha', 'beta', 'rc1').
    [string]$Prerelease,
    [switch]$PublishToPSGallery,
    [string]$PSGalleryAPIPath,
    [string]$PSGalleryAPIKey,
    # When present, creates a GitHub release and attaches the artefact as a zip asset.
    [switch]$PublishToGitHub,
    # GitHub token for creating releases. Used in CI via a secret environment variable.
    [string]$GitHubAPIKey
)

if (-not $PSGalleryAPIKey) { $PSGalleryAPIKey = $env:PSGALLERY_API_KEY }
if (-not $GitHubAPIKey) { $GitHubAPIKey = $env:GITHUB_TOKEN }

# The VS Code PowerShell Extension pre-loads PSScriptAnalyzer into the host
# process. PSPublishModule imports PSScriptAnalyzer internally, and loading a
# second copy of its assembly into the same appdomain throws an assembly-already-
# loaded error. Re-invoke in a clean pwsh -NoProfile child process to avoid it.
if ($Host.Name -eq 'Visual Studio Code Host' -or
    $null -ne [System.AppDomain]::CurrentDomain.GetAssemblies().Where({
            $_.GetName().Name -eq 'Microsoft.Windows.PowerShell.ScriptAnalyzer'
        }, 'First')[0]) {
    Write-Host 'Re-invoking in a clean pwsh process to avoid PSScriptAnalyzer assembly conflict...'
    $passThrough = @('-NoProfile', '-File', $PSCommandPath)
    if ($CalVer) { $passThrough += '-CalVer'; $passThrough += $CalVer }
    if ($Prerelease) { $passThrough += '-Prerelease'; $passThrough += $Prerelease }
    if ($PublishToPSGallery.IsPresent) { $passThrough += '-PublishToPSGallery' }
    if ($PSGalleryAPIPath) { $passThrough += '-PSGalleryAPIPath'; $passThrough += $PSGalleryAPIPath }
    if ($PublishToGitHub.IsPresent) { $passThrough += '-PublishToGitHub' }

    $previousPSGalleryAPIKey = $env:PSGALLERY_API_KEY
    $previousGitHubAPIKey = $env:GITHUB_TOKEN
    try {
        if ($PSGalleryAPIKey) { $env:PSGALLERY_API_KEY = $PSGalleryAPIKey }
        if ($GitHubAPIKey) { $env:GITHUB_TOKEN = $GitHubAPIKey }
        & pwsh @passThrough
        $childExitCode = $LASTEXITCODE
    } finally {
        $env:PSGALLERY_API_KEY = $previousPSGalleryAPIKey
        $env:GITHUB_TOKEN = $previousGitHubAPIKey
    }
    exit $childExitCode
}

if (Get-Module -Name 'PSPublishModule' -ListAvailable) {
    Write-Verbose 'PSPublishModule is installed.'
} else {
    Write-Verbose 'PSPublishModule is not installed. Attempting installation.'
    try {
        Install-Module -Name Pester -AllowClobber -Scope CurrentUser -SkipPublisherCheck -Force
        Install-Module -Name PSScriptAnalyzer -AllowClobber -Scope CurrentUser -Force
        Install-Module -Name PSPublishModule -AllowClobber -MaximumVersion 2.0.27 -Scope CurrentUser -Force
    } catch {
        Write-Error "PSPublishModule installation failed. $_"
    }
}

# Update-Module -Name PSPublishModule
Import-Module -Name PSPublishModule -Force

$CopyrightYear = if ($Calver) { $CalVer.Split('.')[0] } else { (Get-Date -Format yyyy) }

# Pre-build: explicitly remove the target artefact directory so PSPublishModule
# does not nest output inside a stale folder. The built-in -DeleteTargetModuleBeforeBuild
# flag uses backslash paths that fail silently on macOS.
$cleanTarget = Join-Path -Path $PSScriptRoot -ChildPath '..' 'Artefacts' 'Unpacked' 'Deck'
if (Test-Path $cleanTarget) {
    Write-Host "Cleaning $cleanTarget..." -ForegroundColor Cyan
    Remove-Item $cleanTarget -Recurse -Force
}

Build-Module -ModuleName 'Deck' {
    # Usual defaults as per standard module
    $Manifest = [ordered] @{
        ModuleVersion          = if ($Calver) { $CalVer } else { (Get-Date -Format yyyy.M.dHHmm) }
        CompatiblePSEditions   = @('Core')
        GUID                   = '409fc543-77b9-48d6-87cc-8bee16c2a20d'
        Author                 = 'Jake Hildreth'
        CompanyName            = 'Gilmour Technologies Ltd'
        Copyright              = "(c) 2025 - $CopyrightYear Jake Hildreth @ Gilmour Technologies Ltd. " +
            'All rights reserved.'
        Description            = 'Deck makes terminal presentations easy!'
        PowerShellVersion      = '7.6'
        IconUri                = 'https://raw.githubusercontent.com/jakehildreth/Deck/main/Deck.png'
        LicenseUri             = 'https://github.com/jakehildreth/Deck/blob/main/LICENSE'
        ProjectUri             = 'https://github.com/jakehildreth/Deck'
        Tags                   = @('Windows', 'MacOS', 'Linux')
    }
    if ($Prerelease) {
        $Manifest['Prerelease'] = $Prerelease
    }
    New-ConfigurationManifest @Manifest

    # Add standard module dependencies (directly, but can be used with loop as well)
    $moduleParameters = @{
        Type = 'RequiredModule'
        Name = 'Microsoft.PowerShell.PSResourceGet'
        Guid = 'Auto'
        Version = 'Latest'
    }
    New-ConfigurationModule @moduleParameters

    # Add approved modules that can be dependencies only when specific functions from those modules are used
    # And on that time only that function and dependant functions will be copied over
    # Copying functions has limits; for example, copied functions must not depend on DLLs or external files
    # $approvedModules = @{
    #     Type = 'ApprovedModule'
    #     Name = 'PSSharedGoods', 'PSWriteColor', 'Connectimo', 'PSUnifi', 'PSWebToolbox', 'PSMyPassword'
    # }
    # New-ConfigurationModule @approvedModules

    #New-ConfigurationModuleSkip -IgnoreFunctionName 'Invoke-Formatter', 'Find-Module' -IgnoreModuleName 'platyPS'
    $skipParameters = @{
        IgnoreFunctionName = @(
            'Clear-Host', 'Get-TrueColorBg', 'Get-TrueColorFg', 'Format-TextMate', 'Test-TextMate',
            'Format-SpectreAligned', 'Format-SpectreRows', 'Format-SpectreTable', 'Get-SpectreImage',
            'Get-SpectreRenderableSize', 'New-SpectreLayout', 'Out-SpectreHost'
        )
        IgnoreModuleName = @(
            'platyPS', 'Microsoft.PowerShell.Utility', 'Microsoft.PowerShell.Archive',
            'Microsoft.PowerShell.Management', 'Microsoft.PowerShell.Security'
        )
    }
    New-ConfigurationModuleSkip @skipParameters

    $ConfigurationFormat = [ordered] @{
        RemoveComments                              = $false

        PlaceOpenBraceEnable                        = $true
        PlaceOpenBraceOnSameLine                    = $true
        PlaceOpenBraceNewLineAfter                  = $true
        PlaceOpenBraceIgnoreOneLineBlock            = $false

        PlaceCloseBraceEnable                       = $true
        PlaceCloseBraceNewLineAfter                 = $true
        PlaceCloseBraceIgnoreOneLineBlock           = $false
        PlaceCloseBraceNoEmptyLineBefore            = $true

        UseConsistentIndentationEnable              = $true
        UseConsistentIndentationKind                = 'space'
        UseConsistentIndentationPipelineIndentation = 'IncreaseIndentationAfterEveryPipeline'
        UseConsistentIndentationIndentationSize     = 4

        UseConsistentWhitespaceEnable               = $true
        UseConsistentWhitespaceCheckInnerBrace      = $true
        UseConsistentWhitespaceCheckOpenBrace       = $true
        UseConsistentWhitespaceCheckOpenParen       = $true
        UseConsistentWhitespaceCheckOperator        = $true
        UseConsistentWhitespaceCheckPipe            = $true
        UseConsistentWhitespaceCheckSeparator       = $true

        AlignAssignmentStatementEnable              = $true
        AlignAssignmentStatementCheckHashtable      = $true

        UseCorrectCasingEnable                      = $true
    }
    # DefaultPSD1 is intentionally excluded: PSPublishModule rewrites the source PSD1 during the
    # build and produces mixed CRLF/LF endings, which causes PSScriptAnalyzer to throw.
    # Use 'Minimal' style only on the merged output PSD1 to avoid populating FileList with
    # source-directory files (LICENSE, README, fonts) that are not present in the build output.
    New-ConfigurationFormat -ApplyTo 'OnMergePSD1' -PSD1Style 'Minimal'

    # configuration for documentation, at the same time it enables documentation processing
    $documentationParameters = @{
        Enable = $false
        StartClean = $true
        UpdateWhenNew = $true
        PathReadme = 'Docs\Readme.md'
        Path = 'Docs'
    }
    New-ConfigurationDocumentation @documentationParameters

    New-ConfigurationImportModule -ImportSelf -ImportRequiredModules

    $buildParameters = @{
        Enable = $true
        SignModule = $false
        DeleteTargetModuleBeforeBuild = $true
        MergeModuleOnBuild = $true
        MergeFunctionsFromApprovedModules = $true
        DoNotAttemptToFixRelativePaths = $true
    }
    New-ConfigurationBuild @buildParameters

    New-ConfigurationArtefact -Type Unpacked -Enable -Path "$PSScriptRoot\..\Artefacts\Unpacked"
    New-ConfigurationArtefact -Type Packed -Enable -Path "$PSScriptRoot\..\Artefacts\Packed" -IncludeTagName

    # NOTE: Publishing is intentionally NOT configured inside Build-Module {}.
    # PSPublishModule publishes from its internal temp directory which does not
    # include the Fonts/ directory. We copy fonts into the artefact and publish
    # from there instead, so the PSGallery package includes the .flf files.
}

# ── Post-build: copy fonts into artefact and optionally publish ───────────────
$artefactPath = Join-Path -Path $PSScriptRoot -ChildPath '..' 'Artefacts' 'Unpacked' 'Deck'

Write-Host "Copying Fonts/ into build artefact..." -ForegroundColor Cyan
Copy-Item -Path (Join-Path -Path $PSScriptRoot -ChildPath '..' 'Fonts') -Destination $artefactPath -Recurse -Force
Write-Host "Fonts copied." -ForegroundColor Green

if ($PublishToPSGallery.IsPresent) {
    if ($PSGalleryAPIKey) {
        Publish-PSResource -Path $artefactPath -ApiKey $PSGalleryAPIKey -Repository PSGallery -ErrorAction Stop
    } elseif ($PSGalleryAPIPath) {
        $key = (Get-Content $PSGalleryAPIPath -Raw).Trim()
        Publish-PSResource -Path $artefactPath -ApiKey $key -Repository PSGallery -ErrorAction Stop
    } else {
        throw "PublishToPSGallery specified but neither PSGalleryAPIKey nor PSGalleryAPIPath provided."
    }
}

if ($PublishToGitHub.IsPresent) {
    . (Join-Path -Path $PSScriptRoot -ChildPath 'Invoke-DeckGitHubRelease.ps1')
    $releaseParams = @{
        ArtefactRoot = $artefactPath
        Prerelease   = $Prerelease
    }
    if ($GitHubAPIKey) { $releaseParams['GitHubAPIKey'] = $GitHubAPIKey }
    Invoke-DeckGitHubRelease @releaseParams -ErrorAction Stop
}
