BeforeAll {
    . "$PSScriptRoot/../Private/ConvertTo-CodeBlockSegments.ps1"
}

Describe 'ConvertTo-CodeBlockSegments' {
    It 'Keeps a fenced Markdown table as code without duplicating trailing text' {
        $content = @'
Before

```markdown
| Name | Value |
| ---- | ----- |
| one  | 1     |
```

After
'@

        $segments = @(ConvertTo-CodeBlockSegments -Content $content)

        $segments.Type | Should -Be @('Text', 'Code', 'Text')
        $segments[1].Content | Should -Match '^\| Name \| Value \|'
        @($segments | Where-Object Type -eq 'Table').Count | Should -Be 0
        $segments[2].Content | Should -Be 'After'
        ([regex]::Matches(($segments.Content -join "`n"), 'After')).Count | Should -Be 1
    }

    It 'Keeps a fenced image as literal code when images are enabled' {
        $content = @'
```markdown
![example](example.png)
```
'@

        $segments = @(ConvertTo-CodeBlockSegments -Content $content -IncludeImages)

        $segments.Count | Should -Be 1
        $segments[0].Type | Should -Be 'Code'
        $segments[0].Content | Should -Be '![example](example.png)'
    }

    It 'Keeps inline image syntax as text' {
        $segments = @(ConvertTo-CodeBlockSegments -Content 'Use `![alt](image.png)` literally' -IncludeImages)

        $segments.Count | Should -Be 1
        $segments[0].Type | Should -Be 'Text'
        $segments[0].Content | Should -Be 'Use `![alt](image.png)` literally'
    }

    It 'Leaves images as text unless image segments are requested' {
        $segments = @(ConvertTo-CodeBlockSegments -Content 'Before ![alt](image.png) after')

        $segments.Count | Should -Be 1
        $segments[0].Type | Should -Be 'Text'
        $segments[0].Content | Should -Be 'Before ![alt](image.png) after'
    }

    It 'Does not split column delimiters inside inline or fenced code' {
        $inline = 'Use `|||` literally'
        $fenced = @'
```text
|||
```
'@

        @(Split-DeckColumnContent -Content $inline).Count | Should -Be 1
        Split-DeckColumnContent -Content $inline | Should -Be $inline
        @(Split-DeckColumnContent -Content $fenced).Count | Should -Be 1
        Split-DeckColumnContent -Content $fenced | Should -Be $fenced
    }

    It 'Splits real column delimiters outside code' {
        $columns = @(Split-DeckColumnContent -Content 'Left|||Middle|||Right')

        $columns | Should -Be @('Left', 'Middle', 'Right')
    }

    It 'Returns real tables and images outside code in source order' {
        $content = @'
| Name | Value |
| ---- | ----- |
| one  | 1     |

![diagram](diagram.png)
'@

        $segments = @(ConvertTo-CodeBlockSegments -Content $content -IncludeImages)

        $segments.Type | Should -Be @('Table', 'Image')
        $segments[0].RawTable | Should -Match '\| one\s+\| 1'
        $segments[1].AltText | Should -Be 'diagram'
        $segments[1].Path | Should -Be 'diagram.png'
    }
}
