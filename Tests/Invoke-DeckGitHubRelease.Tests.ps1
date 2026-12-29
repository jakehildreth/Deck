BeforeAll {
    . "$PSScriptRoot\..\Build\Invoke-DeckGitHubRelease.ps1"

    function New-FakeArtefactRoot {
        param([string]$Root)
        $null = New-Item -ItemType Directory -Path $Root -Force
        Set-Content -Path (Join-Path $Root 'Deck.psd1') -Value "@{ ModuleVersion = '2026.12.41234' }"
    }
}

Describe 'Invoke-DeckGitHubRelease' -Tag 'Unit' {

    Context 'When creating a true release' {
        BeforeAll {
            $artefactRoot = 'TestDrive:\root-true-release'
            New-FakeArtefactRoot -Root $artefactRoot
            Mock Compress-Archive {}
            Mock Invoke-WebRequest {
                [PSCustomObject]@{ Content = '[]'; Headers = @{} }
            }
            Mock Invoke-RestMethod {
                [PSCustomObject]@{
                    upload_url = 'https://uploads.github.com/repos/jakehildreth/Deck/releases/1/assets{?name,label}'
                }
            }
        }

        It 'Should create a release via POST to the GitHub API' {
            Invoke-DeckGitHubRelease -ArtefactRoot $artefactRoot -GitHubAPIKey 'ghp_fake' -GitHubSha 'abc123'
            Should -Invoke Invoke-RestMethod -ParameterFilter {
                $Method -eq 'Post' -and $Uri -eq 'https://api.github.com/repos/jakehildreth/Deck/releases'
            } -Exactly 1
        }
    }
    Context 'When creating a prerelease' {
        BeforeAll {
            $artefactRoot = 'TestDrive:\root-prerelease'
            New-FakeArtefactRoot -Root $artefactRoot
            Mock Compress-Archive {}
            Mock Invoke-RestMethod {
                [PSCustomObject]@{
                    upload_url = 'https://uploads.github.com/repos/jakehildreth/Deck/releases/1/assets{?name,label}'
                }
            }
        }

        It 'Should mark the release as prerelease' {
            Invoke-DeckGitHubRelease -ArtefactRoot $artefactRoot -GitHubAPIKey 'ghp_fake' -Prerelease 'pre' -GitHubSha 'abc123'
            Should -Invoke Invoke-RestMethod -ParameterFilter {
                $Method -eq 'Post' -and $null -ne $Body -and ($Body | ConvertFrom-Json).prerelease -eq $true
            } -Exactly 1 -Scope It
        }

        It 'Should not cast the string false to a true prerelease flag' {
            Invoke-DeckGitHubRelease -ArtefactRoot $artefactRoot -GitHubAPIKey 'ghp_fake' -Prerelease 'false' -GitHubSha 'abc123'
            Should -Invoke Invoke-RestMethod -ParameterFilter {
                $Method -eq 'Post' -and $null -ne $Body -and ($Body | ConvertFrom-Json).prerelease -eq $false
            } -Exactly 1 -Scope It
        }

        It 'Should append the prerelease tag to the version' {
            Invoke-DeckGitHubRelease -ArtefactRoot $artefactRoot -GitHubAPIKey 'ghp_fake' -Prerelease 'pre' -GitHubSha 'abc123'
            Should -Invoke Invoke-RestMethod -ParameterFilter {
                $Method -eq 'Post' -and $null -ne $Body -and ($Body | ConvertFrom-Json).tag_name -eq '2026.12.41234-pre'
            } -Exactly 1 -Scope It
        }

        It 'Should not issue any GET or DELETE (no cleanup on prereleases)' {
            Invoke-DeckGitHubRelease -ArtefactRoot $artefactRoot -GitHubAPIKey 'ghp_fake' -Prerelease 'pre' -GitHubSha 'abc123'
            Should -Invoke Invoke-RestMethod -ParameterFilter { $Method -eq 'Get' } -Exactly 0 -Scope It
            Should -Invoke Invoke-RestMethod -ParameterFilter { $Method -eq 'Delete' } -Exactly 0 -Scope It
        }
    }

    Context 'When a true release deletes accumulated prereleases' {
        BeforeAll {
            $artefactRoot = 'TestDrive:\root-cleanup'
            New-FakeArtefactRoot -Root $artefactRoot
            Mock Compress-Archive {}
            Mock Invoke-WebRequest {
                [PSCustomObject]@{
                    Content = '[
                        {"id":11,"tag_name":"2026.12.11000-pre","prerelease":true},
                        {"id":10,"tag_name":"2026.11.301200","prerelease":false},
                        {"id":9,"tag_name":"2026.11.290900-pre","prerelease":true}
                    ]'
                    Headers = @{}
                }
            }
            Mock Invoke-RestMethod {
                [PSCustomObject]@{
                    upload_url = 'https://uploads.github.com/repos/jakehildreth/Deck/releases/1/assets{?name,label}'
                }
            }
        }

        It 'Should delete each prerelease and its git tag' {
            Invoke-DeckGitHubRelease -ArtefactRoot $artefactRoot -GitHubAPIKey 'ghp_fake' -GitHubSha 'abc123'
            Should -Invoke Invoke-RestMethod -ParameterFilter {
                $Method -eq 'Delete' -and $Uri -eq 'https://api.github.com/repos/jakehildreth/Deck/releases/11'
            } -Exactly 1 -Scope It
            Should -Invoke Invoke-RestMethod -ParameterFilter {
                $Method -eq 'Delete' -and $Uri -eq 'https://api.github.com/repos/jakehildreth/Deck/git/refs/tags/2026.12.11000-pre'
            } -Exactly 1 -Scope It
            Should -Invoke Invoke-RestMethod -ParameterFilter {
                $Method -eq 'Delete' -and $Uri -eq 'https://api.github.com/repos/jakehildreth/Deck/releases/9'
            } -Exactly 1 -Scope It
            Should -Invoke Invoke-RestMethod -ParameterFilter {
                $Method -eq 'Delete' -and $Uri -eq 'https://api.github.com/repos/jakehildreth/Deck/git/refs/tags/2026.11.290900-pre'
            } -Exactly 1 -Scope It
        }

        It 'Should not delete the non-prerelease' {
            Invoke-DeckGitHubRelease -ArtefactRoot $artefactRoot -GitHubAPIKey 'ghp_fake' -GitHubSha 'abc123'
            Should -Invoke Invoke-RestMethod -ParameterFilter {
                $Method -eq 'Delete' -and $Uri -like '*releases/10*'
            } -Exactly 0 -Scope It
            Should -Invoke Invoke-RestMethod -ParameterFilter {
                $Method -eq 'Delete' -and $Uri -like '*tags/2026.11.301200*'
            } -Exactly 0 -Scope It
        }
    }

    Context 'When the releases list spans multiple pages' {
        BeforeAll {
            $artefactRoot = 'TestDrive:\root-paged'
            New-FakeArtefactRoot -Root $artefactRoot
            Mock Compress-Archive {}
            $script:pageTwoUri = 'https://api.github.com/repos/jakehildreth/Deck/releases?per_page=100&page=2'
            Mock Invoke-WebRequest {
                if ($Uri -notlike '*page=2*') {
                    [PSCustomObject]@{
                        Content = '[{"id":11,"tag_name":"t1-pre","prerelease":true}]'
                        Headers = @{ Link = "<$script:pageTwoUri>; rel=`"next`"" }
                    }
                } else {
                    [PSCustomObject]@{
                        Content = '[{"id":12,"tag_name":"t2-pre","prerelease":true}]'
                        Headers = @{}
                    }
                }
            }
            Mock Invoke-RestMethod {
                [PSCustomObject]@{
                    upload_url = 'https://uploads.github.com/repos/jakehildreth/Deck/releases/1/assets{?name,label}'
                }
            }
        }

        It 'Should follow the Link header and delete prereleases from both pages' {
            Invoke-DeckGitHubRelease -ArtefactRoot $artefactRoot -GitHubAPIKey 'ghp_fake' -GitHubSha 'abc123'
            Should -Invoke Invoke-WebRequest -ParameterFilter {
                $Uri -eq $script:pageTwoUri
            } -Exactly 1 -Scope It
            Should -Invoke Invoke-RestMethod -ParameterFilter {
                $Method -eq 'Delete' -and $Uri -like '*releases/12'
            } -Exactly 1 -Scope It
        }
    }

    Context 'When publishing a true release safely' {
        BeforeAll {
            $artefactRoot = 'TestDrive:\root-release-safety'
            New-FakeArtefactRoot -Root $artefactRoot
            Mock Compress-Archive {}
            Mock Invoke-WebRequest {
                $script:operations += 'list-prereleases'
                [PSCustomObject]@{
                    Content = '[{"id":11,"tag_name":"2026.12.11000-pre","prerelease":true}]'
                    Headers = @{}
                }
            }
            Mock Invoke-RestMethod {
                if ($Method -eq 'Post' -and $Uri -eq 'https://api.github.com/repos/jakehildreth/Deck/releases') {
                    $script:operations += 'create-draft'
                    [PSCustomObject]@{
                        id = 12
                        upload_url = 'https://uploads.github.com/repos/jakehildreth/Deck/releases/12/assets{?name,label}'
                    }
                } elseif ($Method -eq 'Post' -and $Uri -like 'https://uploads.github.com/*') {
                    $script:operations += 'upload-asset'
                } elseif ($Method -eq 'Patch') {
                    $script:operations += 'publish-release'
                } elseif ($Method -eq 'Delete') {
                    $script:operations += "delete:$Uri"
                }
            }
        }

        BeforeEach {
            $script:operations = @()
        }

        It 'Should publish the replacement and asset before deleting prereleases' {
            Invoke-DeckGitHubRelease -ArtefactRoot $artefactRoot -GitHubAPIKey 'ghp_fake' -GitHubSha 'abc123'

            $script:operations | Should -Be @(
                'create-draft',
                'upload-asset',
                'publish-release',
                'list-prereleases',
                'delete:https://api.github.com/repos/jakehildreth/Deck/releases/11',
                'delete:https://api.github.com/repos/jakehildreth/Deck/git/refs/tags/2026.12.11000-pre'
            )
            Should -Invoke Invoke-RestMethod -ParameterFilter {
                $Method -eq 'Post' -and
                $Uri -eq 'https://api.github.com/repos/jakehildreth/Deck/releases' -and
                ($Body | ConvertFrom-Json).draft -eq $true
            } -Exactly 1 -Scope It
            Should -Invoke Invoke-RestMethod -ParameterFilter {
                $Method -eq 'Patch' -and
                $Uri -eq 'https://api.github.com/repos/jakehildreth/Deck/releases/12' -and
                ($Body | ConvertFrom-Json).draft -eq $false
            } -Exactly 1 -Scope It
        }
    }

    Context 'When uploading a true release asset fails' {
        BeforeAll {
            $artefactRoot = 'TestDrive:\root-upload-failure'
            New-FakeArtefactRoot -Root $artefactRoot
            Mock Compress-Archive {}
            Mock Invoke-WebRequest {
                [PSCustomObject]@{
                    Content = '[{"id":11,"tag_name":"2026.12.11000-pre","prerelease":true}]'
                    Headers = @{}
                }
            }
            Mock Invoke-RestMethod {
                if ($Method -eq 'Post' -and $Uri -eq 'https://api.github.com/repos/jakehildreth/Deck/releases') {
                    [PSCustomObject]@{
                        id = 12
                        upload_url = 'https://uploads.github.com/repos/jakehildreth/Deck/releases/12/assets{?name,label}'
                    }
                } elseif ($Method -eq 'Post' -and $Uri -like 'https://uploads.github.com/*') {
                    throw 'Asset upload failed'
                }
            }
            Mock Write-Host {}
        }

        It 'Should keep old prereleases and leave the replacement unpublished' {
            { Invoke-DeckGitHubRelease -ArtefactRoot $artefactRoot -GitHubAPIKey 'ghp_fake' -GitHubSha 'abc123' -ErrorAction Stop } |
                Should -Throw '*Asset upload failed*'
            Should -Invoke Invoke-RestMethod -ParameterFilter { $Method -eq 'Patch' } -Exactly 0 -Scope It
            Should -Invoke Invoke-RestMethod -ParameterFilter { $Method -eq 'Delete' } -Exactly 0 -Scope It
            Should -Invoke Invoke-WebRequest -Exactly 0 -Scope It
        }
    }

    Context 'When no token is provided' {
        BeforeAll {
            $artefactRoot = 'TestDrive:\root-no-token'
            New-FakeArtefactRoot -Root $artefactRoot
            Mock Compress-Archive {}
            Mock Invoke-RestMethod {}
        }

        It 'Should write an error and make no REST calls' {
            { Invoke-DeckGitHubRelease -ArtefactRoot $artefactRoot -GitHubSha 'abc123' -ErrorAction Stop } |
                Should -Throw '*Neither -GitHubAPIKey nor -GitHubAPIPath was provided.*'
            Should -Invoke Invoke-RestMethod -Exactly 0 -Scope It
        }
    }

    Context 'When no commit SHA is available' {
        BeforeAll {
            $artefactRoot = 'TestDrive:\root-no-sha'
            New-FakeArtefactRoot -Root $artefactRoot
            Mock Compress-Archive {}
            Mock Invoke-RestMethod {}
        }

        It 'Should write an error and make no REST calls' {
            { Invoke-DeckGitHubRelease -ArtefactRoot $artefactRoot -GitHubAPIKey 'ghp_fake' -GitHubSha '' -ErrorAction Stop } |
                Should -Throw '*GitHub releases must be created from GitHub Actions.*'
            Should -Invoke Invoke-RestMethod -Exactly 0 -Scope It
        }
    }

    Context 'When the GitHub API call fails' {
        BeforeAll {
            $artefactRoot = 'TestDrive:\root-api-fail'
            New-FakeArtefactRoot -Root $artefactRoot
            Mock Compress-Archive {}
            Mock Invoke-WebRequest {
                [PSCustomObject]@{ Content = '[]'; Headers = @{} }
            }
            Mock Invoke-RestMethod {
                throw 'API rate limit exceeded'
            }
            Mock Write-Host {}
        }

        It 'Should surface the failure as an error' {
            { Invoke-DeckGitHubRelease -ArtefactRoot $artefactRoot -GitHubAPIKey 'ghp_fake' -GitHubSha 'abc123' -ErrorAction Stop } |
                Should -Throw '*API rate limit exceeded*'
        }
    }
}
