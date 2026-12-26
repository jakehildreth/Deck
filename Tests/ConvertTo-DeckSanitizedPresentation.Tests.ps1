BeforeAll {
    . $PSScriptRoot/../Private/ConvertFrom-DeckMarkdown.ps1
    . $PSScriptRoot/../Private/ConvertTo-DeckSanitizedPresentation.ps1

    $script:testDir = Join-Path $TestDrive 'SanitizedPresentationTests'
    New-Item -Path $script:testDir -ItemType Directory -Force | Out-Null
}

Describe 'ConvertTo-DeckSanitizedPresentation' -Tag 'Unit' {
    It 'Should preserve audience data and absolute source metadata without speaker notes' {
        $testFile = Join-Path $script:testDir 'speaker-notes.md'
        $content = @'
---
background: blue
---

# Test Slide

![Diagram](images/diagram.png)

<!-- [NOTES] Presenter secret 7f3c9a. -->

---

# Next Slide
'@
        Set-Content -Path $testFile -Value $content
        $relativePath = [System.IO.Path]::GetRelativePath((Get-Location).Path, $testFile)
        $presentation = ConvertFrom-DeckMarkdown -Path $relativePath

        $sanitized = ConvertTo-DeckSanitizedPresentation -Presentation $presentation

        $sanitized.Settings.background | Should -Be 'blue'
        $sanitized.Slides[0].Content | Should -Match '!\[Diagram\]\(images/diagram\.png\)'
        [System.IO.Path]::IsPathRooted($sanitized.SourcePath) | Should -Be $true
        $sanitized.Slides[0].SourceFile | Should -Be $sanitized.SourcePath
        $sanitized.Slides[0].PSObject.Properties['Notes'] | Should -BeNullOrEmpty
        $presentation.Slides[0].Notes | Should -Be 'Presenter secret 7f3c9a.'
        $json = $sanitized | ConvertTo-Json -Depth 10
        $json | Should -Not -Match 'Presenter secret 7f3c9a'
        $json | Should -Not -Match '"Notes"'
    }

    It 'Should restore double-backtick audience code exactly in content and sanitized JSON' {
        $testFile = Join-Path $script:testDir 'double-backtick-code.md'
        $inlineCode = '``<!-- [NOTES] Audience `code` example. -->``'
        $content = @"
# Test Slide

$inlineCode

<!-- [NOTES] Presenter-only note. -->

---

# Next Slide
"@
        Set-Content -Path $testFile -Value $content

        $result = ConvertFrom-DeckMarkdown -Path $testFile
        $sanitized = ConvertTo-DeckSanitizedPresentation -Presentation $result
        $json = $sanitized | ConvertTo-Json -Depth 10

        ($result.Slides[0].Content -replace "\r\n", "`n") | Should -Be "# Test Slide`n`n$inlineCode"
        $result.Slides[0].Notes | Should -Be 'Presenter-only note.'
        $json | Should -Match ([regex]::Escape($inlineCode))
        $json | Should -Not -Match '___INLINECODE_\d+___'
    }

    It 'Should retain the parse-time source base when the location changes before sanitization' {
        $testFile = Join-Path $script:testDir 'location-change.md'
        @'
# Test Slide

<!-- [NOTES] Presenter-only note. -->
'@ | Set-Content -Path $testFile
        $otherDir = Join-Path $TestDrive 'OtherLocation'
        New-Item -Path $otherDir -ItemType Directory -Force | Out-Null
        $originalLocation = (Get-Location).Path

        try {
            Set-Location $script:testDir
            $presentation = ConvertFrom-DeckMarkdown -Path 'location-change.md' -WarningAction SilentlyContinue
            Set-Location $otherDir
            $sanitized = ConvertTo-DeckSanitizedPresentation -Presentation $presentation

            $presentation.SourcePath | Should -Be $testFile
            $sanitized.SourcePath | Should -Be $testFile
            $sanitized.Slides[0].SourceFile | Should -Be $testFile
            $sanitized.Slides[0].PSObject.Properties['Notes'] | Should -BeNullOrEmpty
        } finally {
            Set-Location $originalLocation
        }
    }
}
