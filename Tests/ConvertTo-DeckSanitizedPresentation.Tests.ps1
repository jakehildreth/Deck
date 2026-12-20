BeforeAll {
    . $PSScriptRoot/../Private/ConvertFrom-DeckMarkdown.ps1
    . $PSScriptRoot/../Private/ConvertTo-DeckSanitizedPresentation.ps1

    $script:testDir = Join-Path $TestDrive 'SanitizedPresentationTests'
    New-Item -Path $script:testDir -ItemType Directory -Force | Out-Null
}

Describe 'ConvertTo-DeckSanitizedPresentation' {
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
}
