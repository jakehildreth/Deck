BeforeAll {
    . $PSScriptRoot/../Private/ConvertFrom-DeckMarkdown.ps1
    
    # Create test markdown files
    $script:testDir = Join-Path $TestDrive 'SlideTests'
    New-Item -Path $script:testDir -ItemType Directory -Force | Out-Null
}

Describe 'ConvertFrom-DeckMarkdown' -Tag 'Unit' {
    Context 'When parsing markdown with YAML frontmatter' {
        BeforeAll {
            $testFile = Join-Path $script:testDir 'test-with-yaml.md'
            $content = @'
---
background: blue
foreground: yellow
border: red
pagination: true
---

# Test Slide

Content here
'@
            Set-Content -Path $testFile -Value $content
        }

        It 'Should parse YAML frontmatter correctly' {
            $result = ConvertFrom-DeckMarkdown -Path $testFile -WarningAction SilentlyContinue
            $result.Settings.background | Should -Be 'blue'
            $result.Settings.foreground | Should -Be 'yellow'
            $result.Settings.border | Should -Be 'red'
            $result.Settings.pagination | Should -Be $true
        }

        It 'Should extract markdown content without frontmatter' {
            $result = ConvertFrom-DeckMarkdown -Path $testFile -WarningAction SilentlyContinue
            $result.Slides[0].Content | Should -Not -Match '^---'
            $result.Slides[0].Content | Should -Match '# Test Slide'
        }

        It 'Should preserve default values for unspecified settings' {
            $result = ConvertFrom-DeckMarkdown -Path $testFile -WarningAction SilentlyContinue
            $result.Settings.paginationStyle | Should -Be 'minimal'
            $result.Settings.borderStyle | Should -Be 'rounded'
        }

        It 'Should return slide objects with properties' {
            $result = ConvertFrom-DeckMarkdown -Path $testFile -WarningAction SilentlyContinue
            $result.Slides | Should -HaveCount 1
            $result.Slides[0].Number | Should -Be 1
            $result.Slides[0].Content | Should -Not -BeNullOrEmpty
            $result.Slides[0].IsBlank | Should -Be $false
        }
    }

    Context 'When parsing markdown without YAML frontmatter' {
        BeforeAll {
            $testFile = Join-Path $script:testDir 'test-without-yaml.md'
            $content = @'
# Test Slide

Content here
'@
            Set-Content -Path $testFile -Value $content
        }

        It 'Should use default settings' {
            $result = ConvertFrom-DeckMarkdown -Path $testFile
            $result.Settings.background | Should -Be 'black'
            $result.Settings.foreground | Should -Be 'white'
            $result.Settings.pagination | Should -Be $false
        }

        It 'Should return all markdown as single slide' {
            $result = ConvertFrom-DeckMarkdown -Path $testFile -WarningAction SilentlyContinue
            $result.Slides | Should -HaveCount 1
            $result.Slides[0].Content | Should -Match '# Test Slide'
        }

        It 'Should warn about no slide delimiters' {
            $warnings = @()
            ConvertFrom-DeckMarkdown -Path $testFile -WarningVariable warnings -WarningAction SilentlyContinue | Out-Null
            $warnings | Should -Not -BeNullOrEmpty
            $warnings[0] | Should -Match 'No slide delimiters found'
        }
    }

    Context 'When parsing YAML with different value types' {
        BeforeAll {
            $testFile = Join-Path $script:testDir 'test-value-types.md'
            $content = @'
---
background: "#FF0000"
header: "My Presentation"
pagination: false
paginationStyle: fraction
---

# Content
'@
            Set-Content -Path $testFile -Value $content
        }

        It 'Should handle hex color values' {
            $result = ConvertFrom-DeckMarkdown -Path $testFile -WarningAction SilentlyContinue
            $result.Settings.background | Should -Be '#FF0000'
        }

        It 'Should handle quoted strings' {
            $result = ConvertFrom-DeckMarkdown -Path $testFile -WarningAction SilentlyContinue
            $result.Settings.header | Should -Be 'My Presentation'
        }

        It 'Should handle boolean false' {
            $result = ConvertFrom-DeckMarkdown -Path $testFile -WarningAction SilentlyContinue
            $result.Settings.pagination | Should -Be $false
        }
    }

    Context 'When file path is invalid' {
        It 'Should throw a validation error' {
            { ConvertFrom-DeckMarkdown -Path 'nonexistent.md' } | Should -Throw
        }
    }

    Context 'When YAML contains unknown keys' {
        BeforeAll {
            $testFile = Join-Path $script:testDir 'test-unknown-keys.md'
            $content = @'
---
background: blue
unknownSetting: value
---

# Content
'@
            Set-Content -Path $testFile -Value $content
        }

        It 'Should warn about unknown settings' {
            $result = ConvertFrom-DeckMarkdown -Path $testFile -WarningVariable warnings -WarningAction SilentlyContinue
            $warnings | Should -Not -BeNullOrEmpty
        }

        It 'Should still parse known settings' {
            $result = ConvertFrom-DeckMarkdown -Path $testFile -WarningAction SilentlyContinue
            $result.Settings.background | Should -Be 'blue'
        }
    }

    Context 'When splitting slides by horizontal rules' {
        BeforeAll {
            $testFile = Join-Path $script:testDir 'test-multiple-slides.md'
            $content = @'
---
background: black
---

# First Slide

---

## Second Slide

---

### Third Slide

Content here
'@
            Set-Content -Path $testFile -Value $content
        }

        It 'Should split by --- delimiter' {
            $result = ConvertFrom-DeckMarkdown -Path $testFile
            $result.Slides | Should -HaveCount 3
        }

        It 'Should number slides correctly' {
            $result = ConvertFrom-DeckMarkdown -Path $testFile
            $result.Slides[0].Number | Should -Be 1
            $result.Slides[1].Number | Should -Be 2
            $result.Slides[2].Number | Should -Be 3
        }

        It 'Should preserve slide content' {
            $result = ConvertFrom-DeckMarkdown -Path $testFile
            $result.Slides[0].Content | Should -Match '# First Slide'
            $result.Slides[1].Content | Should -Match '## Second Slide'
            $result.Slides[2].Content | Should -Match '### Third Slide'
        }

        It 'Should mark slides as not blank' {
            $result = ConvertFrom-DeckMarkdown -Path $testFile
            $result.Slides[0].IsBlank | Should -Be $false
            $result.Slides[1].IsBlank | Should -Be $false
            $result.Slides[2].IsBlank | Should -Be $false
        }
    }

    Context 'When splitting by different delimiter types' {
        BeforeAll {
            $testFile = Join-Path $script:testDir 'test-delimiters.md'
            $content = @'
# Slide 1

---

# Slide 2

***

# Slide 3

___

# Slide 4
'@
            Set-Content -Path $testFile -Value $content
        }

        It 'Should split by ---, ***, and ___ delimiters' {
            $result = ConvertFrom-DeckMarkdown -Path $testFile
            $result.Slides | Should -HaveCount 4
        }
    }

    Context 'When handling empty slides' {
        BeforeAll {
            $testFile = Join-Path $script:testDir 'test-empty-slides.md'
            $content = @'
# Slide 1

---

---

# Slide 2
'@
            Set-Content -Path $testFile -Value $content
        }

        It 'Should skip empty slides' {
            $result = ConvertFrom-DeckMarkdown -Path $testFile
            $result.Slides | Should -HaveCount 2
            $result.Slides[0].Content | Should -Match '# Slide 1'
            $result.Slides[1].Content | Should -Match '# Slide 2'
        }
    }

    Context 'When handling intentionally blank slides' {
        BeforeAll {
            $testFile = Join-Path $script:testDir 'test-blank-slides.md'
            $content = @'
# Slide 1

---

<!-- intentionally blank -->

---

# Slide 2
'@
            Set-Content -Path $testFile -Value $content
        }

        It 'Should include intentionally blank slides' {
            $result = ConvertFrom-DeckMarkdown -Path $testFile
            $result.Slides | Should -HaveCount 3
        }

        It 'Should mark intentionally blank slides correctly' {
            $result = ConvertFrom-DeckMarkdown -Path $testFile
            $result.Slides[1].IsBlank | Should -Be $true
        }
    }

    Context 'When autoAdvance is configured' {
        BeforeAll {
            $script:autoAdvanceDir = Join-Path $TestDrive 'AutoAdvanceTests'
            New-Item -Path $script:autoAdvanceDir -ItemType Directory -Force | Out-Null
        }

        It 'Should parse autoAdvance as int (ms) from frontmatter' {
            # Arrange
            $testFile = Join-Path $script:autoAdvanceDir 'auto-advance-global.md'
            $content = @'
---
autoAdvance: 500
---

### Slide Title

Content here
'@
            Set-Content -Path $testFile -Value $content

            # Act
            $result = ConvertFrom-DeckMarkdown -Path $testFile -WarningAction SilentlyContinue

            # Assert
            $result.Settings.autoAdvance | Should -Be 500
            $result.Settings.autoAdvance | Should -BeOfType [int]
        }

        It 'Should default autoAdvance to 0 when absent from frontmatter' {
            # Arrange
            $testFile = Join-Path $script:autoAdvanceDir 'auto-advance-absent.md'
            $content = @'
### Slide Title

Content here
'@
            Set-Content -Path $testFile -Value $content

            # Act
            $result = ConvertFrom-DeckMarkdown -Path $testFile

            # Assert
            $result.Settings.autoAdvance | Should -Be 0
        }

        It 'Should parse autoAdvance from per-slide override comment' {
            # Arrange
            $testFile = Join-Path $script:autoAdvanceDir 'auto-advance-override.md'
            $content = @'
### Slide Title

<!-- autoAdvance: 100 -->
Content here
'@
            Set-Content -Path $testFile -Value $content

            # Act
            $result = ConvertFrom-DeckMarkdown -Path $testFile -WarningAction SilentlyContinue

            # Assert
            $result.Slides[0].Overrides.autoAdvance | Should -Be 100
            $result.Slides[0].Overrides.autoAdvance | Should -BeOfType [int]
        }

        It 'Should preserve an autoAdvance comment inside fenced code without applying it' {
            $testFile = Join-Path $script:autoAdvanceDir 'auto-advance-fenced-code.md'
            $content = @'
```markdown
<!-- autoAdvance: 100 -->
```
'@
            Set-Content -Path $testFile -Value $content

            $result = ConvertFrom-DeckMarkdown -Path $testFile -WarningAction SilentlyContinue

            $result.Slides[0].Overrides.ContainsKey('autoAdvance') | Should -Be $false
            $result.Slides[0].Content | Should -Be $content.Trim()
        }

        It 'Should preserve an autoAdvance comment inside inline code without applying it' {
            $testFile = Join-Path $script:autoAdvanceDir 'auto-advance-inline-code.md'
            $content = '`<!-- autoAdvance: 100 -->`'
            Set-Content -Path $testFile -Value $content

            $result = ConvertFrom-DeckMarkdown -Path $testFile -WarningAction SilentlyContinue

            $result.Slides[0].Overrides.ContainsKey('autoAdvance') | Should -Be $false
            $result.Slides[0].Content | Should -Be $content
        }

        It 'Should allow per-slide override of 0 to disable global timer' {
            # Arrange
            $testFile = Join-Path $script:autoAdvanceDir 'auto-advance-disable.md'
            $content = @'
---
autoAdvance: 500
---

### Slide One

Normal auto-advance slide

---

### Slide Two

<!-- autoAdvance: 0 -->
This slide requires manual advance
'@
            Set-Content -Path $testFile -Value $content

            # Act
            $result = ConvertFrom-DeckMarkdown -Path $testFile -WarningAction SilentlyContinue

            # Assert — global setting unchanged
            $result.Settings.autoAdvance | Should -Be 500
            # Per-slide override explicitly sets 0 to disable
            $result.Slides[1].Overrides.autoAdvance | Should -Be 0
        }
    }
    Context 'When fade settings are configured' {
        It 'Should default fadeBullets to false and fadeColor to null when absent' {
            # Arrange
            $testFile = Join-Path $script:testDir 'fade-absent.md'
            $content = @'
### Slide Title

Content here
'@
            Set-Content -Path $testFile -Value $content

            # Act
            $result = ConvertFrom-DeckMarkdown -Path $testFile

            # Assert
            $result.Settings.fadeBullets | Should -Be $false
            $result.Settings.fadeColor | Should -BeNullOrEmpty
        }

        It 'Should parse fadeBullets bool and fadeColor from frontmatter' {
            # Arrange
            $testFile = Join-Path $script:testDir 'fade-global.md'
            $content = @'
---
fadeBullets: true
fadeColor: grey35
---

### Slide Title

Content here
'@
            Set-Content -Path $testFile -Value $content

            # Act
            $result = ConvertFrom-DeckMarkdown -Path $testFile -WarningAction SilentlyContinue

            # Assert
            $result.Settings.fadeBullets | Should -Be $true
            $result.Settings.fadeColor | Should -Be 'grey35'
        }

        It 'Should parse fadeBullets and fadeColor from per-slide override comments' {
            # Arrange
            $testFile = Join-Path $script:testDir 'fade-override.md'
            $content = @'
### Slide Title

<!-- fadeBullets: true -->
<!-- fadeColor: grey19 -->
Content here
'@
            Set-Content -Path $testFile -Value $content

            # Act
            $result = ConvertFrom-DeckMarkdown -Path $testFile -WarningAction SilentlyContinue

            # Assert
            $result.Slides[0].Overrides.fadeBullets | Should -Be $true
            $result.Slides[0].Overrides.fadeColor | Should -Be 'grey19'
            # Override comments must be stripped from display content
            $result.Slides[0].Content | Should -Not -Match 'fadeBullets'
            $result.Slides[0].Content | Should -Not -Match 'fadeColor'
        }
    }

    Context 'When parsing fenced code blocks' {
        It 'Rejects an unclosed fence with its source line number' {
            $testFile = Join-Path $script:testDir 'unclosed-code-fence.md'
            $content = @'
# First

---

# Second

```powershell
Get-Process
'@
            Set-Content -Path $testFile -Value $content

            { ConvertFrom-DeckMarkdown -Path $testFile } |
                Should -Throw -ExpectedMessage 'Unclosed code fence at line 7' -ErrorId 'UnclosedCodeFence,ConvertFrom-DeckMarkdown'
        }

        It 'Includes removed YAML frontmatter in the unclosed fence source line' {
            $testFile = Join-Path $script:testDir 'unclosed-code-fence-with-frontmatter.md'
            $content = @'
---
background: black
foreground: white
---
# Deck

```powershell
Get-Process
'@
            Set-Content -Path $testFile -Value $content

            $throwParameters = @{
                ExpectedMessage = 'Unclosed code fence at line 7'
                ErrorId = 'UnclosedCodeFence,ConvertFrom-DeckMarkdown'
            }
            { ConvertFrom-DeckMarkdown -Path $testFile } |
                Should -Throw @throwParameters
        }

        It 'Counts a blank line consumed after YAML frontmatter in the unclosed fence source line' {
            $testFile = Join-Path $script:testDir 'unclosed-code-fence-after-frontmatter-blank-line.md'
            $content = @'
---
background: black
---

# Deck

```powershell
Get-Process
'@
            Set-Content -Path $testFile -Value $content

            $throwParameters = @{
                ExpectedMessage = 'Unclosed code fence at line 7'
                ErrorId = 'UnclosedCodeFence,ConvertFrom-DeckMarkdown'
            }
            { ConvertFrom-DeckMarkdown -Path $testFile } |
                Should -Throw @throwParameters
        }

        It 'Requires a closing fence with the same number of backticks' {
            $testFile = Join-Path $script:testDir 'matched-length-code-fence.md'
            $content = @'
# Fenced example

````markdown
```
---
```
````
'@
            Set-Content -Path $testFile -Value $content

            $result = ConvertFrom-DeckMarkdown -Path $testFile -WarningAction SilentlyContinue

            $result.Slides | Should -HaveCount 1
            $result.Slides[0].Content | Should -Match '````markdown'
            $result.Slides[0].Content | Should -Match '---'
        }
    }

    Context 'When parsing speaker notes' {
        It 'Should reject an unclosed notes block instead of exposing it as slide content' {
            $testFile = Join-Path $script:testDir 'speaker-notes-unclosed.md'
            $content = @'
# Test Slide

Visible content.
<!-- [NOTES] Presenter-only note without a closing delimiter.
'@
            Set-Content -Path $testFile -Value $content

            { ConvertFrom-DeckMarkdown -Path $testFile } |
                Should -Throw -ExpectedMessage '*Unclosed speaker notes block*' -ErrorId 'UnclosedSpeakerNotes,ConvertFrom-DeckMarkdown'
        }

        It 'Should extract case-insensitive multiline notes with flexible delimiter whitespace' {
            $testFile = Join-Path $script:testDir 'speaker-notes-multiline.md'
            $content = @'
# Test Slide

<!--   [nOtEs]
First line.
  Second line indented.
-->
Visible content.

---

# Next Slide
'@
            Set-Content -Path $testFile -Value $content

            $result = ConvertFrom-DeckMarkdown -Path $testFile

            ($result.Slides[0].Notes -replace "\r\n", "`n") | Should -Be "First line.`n  Second line indented."
            $result.Slides[0].Content | Should -Not -Match '(?i)\[notes\]|First line|Second line indented'
            $result.Slides[0].Content | Should -Match 'Visible content\.'
        }

        It 'Should combine non-empty blocks in source order with one blank line' {
            $testFile = Join-Path $script:testDir 'speaker-notes-multiple.md'
            $content = @'
# Test Slide

<!-- [NOTES]
  First block.
    Keep this indentation.
-->

<!-- [notes]   Second block.   -->

<!-- [NOTES]    -->

---

# Next Slide
'@
            Set-Content -Path $testFile -Value $content

            $result = ConvertFrom-DeckMarkdown -Path $testFile

            ($result.Slides[0].Notes -replace "\r\n", "`n") | Should -Be "First block.`n    Keep this indentation.`n`nSecond block."
        }

        It 'Should terminate each notes block at the first closing delimiter' {
            $testFile = Join-Path $script:testDir 'speaker-notes-first-close.md'
            $content = @'
# Test Slide

<!-- [NOTES] First note. --> Audience text. -->

---

# Next Slide
'@
            Set-Content -Path $testFile -Value $content

            $result = ConvertFrom-DeckMarkdown -Path $testFile

            $result.Slides[0].Notes | Should -Be 'First note.'
            $result.Slides[0].Content | Should -Match 'Audience text\. -->'
        }

        It 'Should keep <Delimiter> lines inside notes in one slide' -ForEach @(
            @{ Name = 'hyphens'; Delimiter = '---' }
            @{ Name = 'asterisks'; Delimiter = '***' }
            @{ Name = 'underscores'; Delimiter = '___' }
        ) {
            $testFile = Join-Path $script:testDir "speaker-notes-delimiter-$Name.md"
            $content = @"
# Test Slide

<!-- [NOTES] Before delimiter. -->
<!-- [NOTES]
Delimiter follows.
$Delimiter
Delimiter complete.
-->
Visible content.

---

# Next Slide
"@
            Set-Content -Path $testFile -Value $content

            $result = ConvertFrom-DeckMarkdown -Path $testFile

            $result.Slides | Should -HaveCount 2
            ($result.Slides[0].Notes -replace "\r\n", "`n") | Should -Be "Before delimiter.`n`nDelimiter follows.`n$Delimiter`nDelimiter complete."
            $result.Slides[0].Content | Should -Match 'Visible content\.'
            $result.Slides[0].Content | Should -Not -Match 'Before delimiter|Delimiter follows|Delimiter complete'
        }

        It 'Should leave notes-looking comments inside triple-backtick fences untouched' {
            $testFile = Join-Path $script:testDir 'speaker-notes-fences.md'
            $content = @'
# Test Slide

```markdown
<!-- [NOTES] Audience code example. -->
```

<!-- [NOTES] Presenter-only note. -->

---

# Next Slide
'@
            Set-Content -Path $testFile -Value $content

            $result = ConvertFrom-DeckMarkdown -Path $testFile

            $result.Slides[0].Notes | Should -Be 'Presenter-only note.'
            $result.Slides[0].Content | Should -Match '<!-- \[NOTES\] Audience code example\. -->'
            $result.Slides[0].Content | Should -Not -Match 'Presenter-only note\.'
        }

        It 'Should leave notes-looking comments inside inline code spans untouched' {
            $testFile = Join-Path $script:testDir 'speaker-notes-inline-code.md'
            $content = @'
# Test Slide

`<!-- [NOTES] Inline audience example. -->`

<!-- [NOTES] Presenter-only note. -->

---

# Next Slide
'@
            Set-Content -Path $testFile -Value $content

            $result = ConvertFrom-DeckMarkdown -Path $testFile

            $result.Slides[0].Notes | Should -Be 'Presenter-only note.'
            $result.Slides[0].Content | Should -Match '`<!-- \[NOTES\] Inline audience example\. -->`'
            $result.Slides[0].Content | Should -Not -Match 'Presenter-only note\.'
        }

        It 'Should terminate notes at the first original closing delimiter inside backticks' {
            $testFile = Join-Path $script:testDir 'speaker-notes-original-terminator.md'
            $content = @'
# Test Slide

<!-- [NOTES] Before ` --> ` after -->

---

# Next Slide
'@
            Set-Content -Path $testFile -Value $content

            $result = ConvertFrom-DeckMarkdown -Path $testFile

            $result.Slides[0].Notes | Should -Be 'Before `'
            ($result.Slides[0].Content -replace "\r\n", "`n") | Should -Be "# Test Slide`n`n `` after -->"
            $result.Slides[0].Notes | Should -Not -Match '___INLINECODE_\d+___'
            $result.Slides[0].Content | Should -Not -Match '___INLINECODE_\d+___'
        }

        It 'Should treat empty notes blocks as absent notes without warnings' {
            $testFile = Join-Path $script:testDir 'speaker-notes-empty.md'
            $content = @'
# Test Slide

<!-- [NOTES] -->

<!-- [notes]
   
-->

---

# Next Slide
'@
            Set-Content -Path $testFile -Value $content
            $warnings = @()

            $result = ConvertFrom-DeckMarkdown -Path $testFile -WarningVariable warnings -WarningAction SilentlyContinue

            $result.Slides[0].Notes | Should -BeNullOrEmpty
            $warnings | Should -BeNullOrEmpty
        }

        It 'Should skip notes-only sections unless intentionally blank and preserve blank-slide notes' {
            $testFile = Join-Path $script:testDir 'speaker-notes-only.md'
            $content = @'
# First Slide

---

<!-- [NOTES] Skip this section. -->

---

<!-- intentionally blank -->
<!-- [NOTES] Speak while the audience sees a blank slide. -->

---

# Last Slide
'@
            Set-Content -Path $testFile -Value $content

            $result = ConvertFrom-DeckMarkdown -Path $testFile

            $result.Slides | Should -HaveCount 3
            $result.Slides[1].IsBlank | Should -Be $true
            $result.Slides[1].Notes | Should -Be 'Speak while the audience sees a blank slide.'
            $result.Slides[1].Content | Should -Not -Match 'Speak while'
        }

        It 'Should remove notes before override handling and heading-only classification' {
            $testFile = Join-Path $script:testDir 'speaker-notes-overrides.md'
            $content = @'
# Test Slide
<!-- pagination: true -->
<!-- [NOTES] Presenter-only note. -->
<!-- autoAdvance: 250 -->

---

# Next Slide
'@
            Set-Content -Path $testFile -Value $content

            $result = ConvertFrom-DeckMarkdown -Path $testFile

            $result.Slides[0].Overrides.pagination | Should -Be $true
            $result.Slides[0].Overrides.autoAdvance | Should -Be 250
            $result.Slides[0].Content | Should -Be '# Test Slide'
            $result.Slides[0].Notes | Should -Be 'Presenter-only note.'
        }
    }

    Context 'When preserving ordinary slide splitting' {
        It 'Should keep <Delimiter> between backticks as a slide delimiter without notes' -ForEach @(
            @{ Name = 'hyphens'; Delimiter = '---' }
            @{ Name = 'asterisks'; Delimiter = '***' }
            @{ Name = 'underscores'; Delimiter = '___' }
        ) {
            $testFile = Join-Path $script:testDir "ordinary-backtick-delimiter-$Name.md"
            $content = @'
# First Slide

`code start
DELIMITER
code end`

# Second Slide
'@.Replace('DELIMITER', $Delimiter)
            Set-Content -Path $testFile -Value $content

            $result = ConvertFrom-DeckMarkdown -Path $testFile -WarningAction SilentlyContinue

            $result.Slides | Should -HaveCount 2
            $result.Slides[0].Content | Should -Match '`code start'
            $result.Slides[1].Content | Should -Match 'code end`'
            $result.Slides[1].Content | Should -Match '# Second Slide'
            $result.Slides[0].Notes | Should -BeNullOrEmpty
            $result.Slides[1].Notes | Should -BeNullOrEmpty
        }
    }
}
