function Invoke-DeckGitHubRelease {
    <#
    .SYNOPSIS
    Creates a GitHub release for the Deck module artefact and attaches it as a zip asset.

    .DESCRIPTION
    Compresses the unpacked build artefact (with a top-level Deck folder inside the zip),
    creates a GitHub release via the REST API, and uploads the zip.

    On true releases (no -Prerelease), all existing prereleases and their git tags are
    deleted after the replacement release and asset have been published, per
    docs/adr/0001-github-releases.md.

    .PARAMETER ArtefactRoot
    Full path to the unpacked module artefact directory (contains Deck.psd1).

    .PARAMETER GitHubAPIKey
    GitHub token in clear text. Used in CI via a secret environment variable.

    .PARAMETER GitHubAPIPath
    Path to a file containing the GitHub token. Used for local developer workflows.

    .PARAMETER GitHubOwner
    GitHub owner for release publishing. Defaults to 'jakehildreth'.

    .PARAMETER GitHubRepository
    GitHub repository name for release publishing. Defaults to 'Deck'.

    .PARAMETER Prerelease
    Prerelease tag appended to the module version. When present, the release is marked
    as a prerelease and no prerelease cleanup runs.

    .PARAMETER GitHubSha
    Commit SHA to use as target_commitish. Defaults to $env:GITHUB_SHA. Releases are
    only allowed when this value is available.

    .EXAMPLE
    Invoke-DeckGitHubRelease -ArtefactRoot '.\Artefacts\Unpacked\Deck' -GitHubAPIKey $env:GITHUB_TOKEN

    .OUTPUTS
    None. Writes host messages only.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([void])]
    param (
        [Parameter(Mandatory)]
        [string]$ArtefactRoot,

        [Parameter()]
        [string]$GitHubAPIKey,

        [Parameter()]
        [string]$GitHubAPIPath,

        [Parameter()]
        [string]$GitHubOwner = 'jakehildreth',

        [Parameter()]
        [string]$GitHubRepository = 'Deck',

        [Parameter()]
        [string]$Prerelease,

        [Parameter()]
        [string]$GitHubSha = $env:GITHUB_SHA
    )

    $resolvedPsd1 = Get-ChildItem -Path $ArtefactRoot -Filter 'Deck.psd1' -Recurse -File |
        Select-Object -First 1
    if (-not $resolvedPsd1) {
        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
            [System.Exception]::new("No Deck.psd1 found under '$ArtefactRoot'."),
            'DeckManifestNotFound',
            [System.Management.Automation.ErrorCategory]::ObjectNotFound,
            $ArtefactRoot
        )
        $PSCmdlet.WriteError($errorRecord)
        return
    }

    if (-not ($GitHubAPIKey -or $GitHubAPIPath)) {
        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
            [System.Exception]::new('Neither -GitHubAPIKey nor -GitHubAPIPath was provided.'),
            'MissingGitHubCredential',
            [System.Management.Automation.ErrorCategory]::InvalidArgument,
            $PSCmdlet.MyInvocation
        )
        $PSCmdlet.WriteError($errorRecord)
        return
    }

    if ([string]::IsNullOrEmpty($GitHubSha)) {
        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
            [System.Exception]::new(
                '-GitHubSha was not provided and $env:GITHUB_SHA is not set. ' +
                'GitHub releases must be created from GitHub Actions.'),
            'MissingGitHubSha',
            [System.Management.Automation.ErrorCategory]::InvalidOperation,
            $PSCmdlet.MyInvocation
        )
        $PSCmdlet.WriteError($errorRecord)
        return
    }

    if ($GitHubAPIKey) {
        $gitHubToken = $GitHubAPIKey
    } else {
        $gitHubToken = Get-Content -Path $GitHubAPIPath -ErrorAction Stop -Encoding UTF8 |
            Select-Object -First 1
    }

    $headers = @{
        Authorization          = "Bearer $gitHubToken"
        Accept                 = 'application/vnd.github+json'
        'X-GitHub-Api-Version' = '2022-11-28'
    }

    $moduleRoot = $resolvedPsd1.Directory.FullName
    $moduleVersion = (Import-PowerShellDataFile -Path $resolvedPsd1.FullName).ModuleVersion
    $releaseTag = if ($Prerelease) { "$moduleVersion-$Prerelease" } else { $moduleVersion }
    $releaseName = "Deck $releaseTag"
    $zipName = "Deck-$releaseTag.zip"
    $zipPath = Join-Path -Path (Split-Path $moduleRoot -Parent) -ChildPath $zipName
    $releasesUri = "https://api.github.com/repos/$GitHubOwner/$GitHubRepository/releases"

    if (-not $PSCmdlet.ShouldProcess($releasesUri, 'Create GitHub release')) {
        return
    }

    if (Test-Path $zipPath) {
        Remove-Item -Path $zipPath -Force
    }

    $stagingParameters = @{
        Path = [System.IO.Path]::GetTempPath()
        ChildPath = [System.Guid]::NewGuid().ToString()
    }
    $stagingRoot = Join-Path @stagingParameters
    $stagingPath = Join-Path -Path $stagingRoot -ChildPath 'Deck'
    New-Item -ItemType Directory -Path $stagingPath -Force | Out-Null
    Get-ChildItem -Path $moduleRoot | Copy-Item -Destination $stagingPath -Recurse -Force

    Write-Host "   [>] Compressing artefact to $zipName" -ForegroundColor Yellow
    Compress-Archive -Path $stagingPath -DestinationPath $zipPath -Force
    Remove-Item -Path $stagingRoot -Recurse -Force -ErrorAction SilentlyContinue

    $releaseData = @{
        tag_name               = $releaseTag
        target_commitish       = $GitHubSha
        name                   = $releaseName
        body                   = "Deck release $releaseTag"
        draft                  = $true
        prerelease             = -not [string]::IsNullOrWhiteSpace($Prerelease) -and $Prerelease -ne 'false'
        generate_release_notes = $true
    } | ConvertTo-Json

    Write-Host "   [>] Creating GitHub release $releaseTag" -ForegroundColor Yellow
    try {
        $releaseParameters = @{
            Uri = $releasesUri
            Method = 'Post'
            Headers = $headers
            Body = $releaseData
            ContentType = 'application/json'
        }
        $release = Invoke-RestMethod @releaseParameters
        Write-Host "   [+] GitHub release created" -ForegroundColor Green

        $uploadUri = $release.upload_url -replace '{\?name,[^}]*}', "?name=$zipName"
        Write-Host "   [>] Uploading $zipName to GitHub release" -ForegroundColor Yellow
        $uploadParameters = @{
            Uri = $uploadUri
            Method = 'Post'
            Headers = $headers
            InFile = $zipPath
            ContentType = 'application/zip'
        }
        Invoke-RestMethod @uploadParameters | Out-Null
        Write-Host "   [+] Uploaded $zipName to GitHub release" -ForegroundColor Green

        $publishData = @{ draft = $false } | ConvertTo-Json
        $publishParameters = @{
            Uri = "$releasesUri/$($release.id)"
            Method = 'Patch'
            Headers = $headers
            Body = $publishData
            ContentType = 'application/json'
        }
        Invoke-RestMethod @publishParameters | Out-Null
        Write-Host "   [+] GitHub release published" -ForegroundColor Green
    } catch {
        Write-Host "   [x] GitHub release failed: $_" -ForegroundColor Red
        $PSCmdlet.WriteError($_)
        return
    }

    # True release: delete accumulated prereleases and their tags only after
    # the replacement release and asset are available (ADR 0001).
    if (-not $Prerelease) {
        $prereleaseReleases = @(Get-DeckPrereleaseRelease -Uri $releasesUri -Headers $headers)
        foreach ($existing in $prereleaseReleases) {
            $removeParameters = @{
                Release = $existing
                Owner = $GitHubOwner
                Repository = $GitHubRepository
                Headers = $headers
            }
            Remove-DeckRelease @removeParameters
        }
    }
}

function Get-DeckPrereleaseRelease {
    # Walks every page of the releases endpoint and returns only prereleases.
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory)]
        [string]$Uri,

        [Parameter(Mandatory)]
        [hashtable]$Headers
    )

    $nextUri = "${Uri}?per_page=100"
    while ($nextUri) {
        $response = Invoke-WebRequest -Uri $nextUri -Method Get -Headers $Headers
        $releases = $response.Content | ConvertFrom-Json
        foreach ($release in @($releases)) {
            if ($release.prerelease) {
                $release
            }
        }
        $nextUri = Get-DeckNextPageUri -LinkHeader $response.Headers['Link']
    }
}

function Get-DeckNextPageUri {
    # Extracts the rel="next" URL from a GitHub Link header; $null when absent.
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter()]
        [AllowNull()]
        [AllowEmptyString()]
        [string[]]$LinkHeader
    )

    if (-not $LinkHeader) {
        return $null
    }
    $linkValue = @($LinkHeader) -join ','
    if ($linkValue -match '<([^>]+)>;\s*rel="next"') {
        $Matches[1]
    } else {
        return $null
    }
}

function Remove-DeckRelease {
    # Deletes one release and its git tag.
    [CmdletBinding()]
    [OutputType([void])]
    param (
        [Parameter(Mandatory)]
        [object]$Release,

        [Parameter(Mandatory)]
        [string]$Owner,

        [Parameter(Mandatory)]
        [string]$Repository,

        [Parameter(Mandatory)]
        [hashtable]$Headers
    )

    $baseUri = "https://api.github.com/repos/$Owner/$Repository"
    Invoke-RestMethod -Uri "$baseUri/releases/$($Release.id)" -Method Delete -Headers $Headers
    Invoke-RestMethod -Uri "$baseUri/git/refs/tags/$($Release.tag_name)" -Method Delete -Headers $Headers
}
