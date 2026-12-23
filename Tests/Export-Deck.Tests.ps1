BeforeAll {
    $env:DECK_SHOW_LOGO = 'false'
    $moduleRoot = Join-Path $PSScriptRoot '..'
    $engineOutput = Join-Path $moduleRoot 'Lib' 'Core'
    & dotnet publish (Join-Path $moduleRoot 'Build' 'PdfEngine' 'Deck.PdfEngine.csproj') --configuration Release --output $engineOutput --nologo --verbosity quiet
    if ($LASTEXITCODE -ne 0) { throw 'Unable to build the Playwright dependency.' }

    $script:inspectorOutput = Join-Path $moduleRoot 'Artefacts' 'PdfInspector'
    & dotnet publish (Join-Path $PSScriptRoot 'PdfInspector' 'PdfInspector.csproj') --configuration Release --output $script:inspectorOutput --nologo --verbosity quiet
    if ($LASTEXITCODE -ne 0) { throw 'Unable to build the PDF inspector.' }
    $script:inspectorDll = Join-Path $script:inspectorOutput 'PdfInspector.dll'

    Import-Module (Join-Path $moduleRoot 'Deck.psd1') -Force

    function Get-PdfStructure {
        param([Parameter(Mandatory = $true)][string]$Path)

        $json = & dotnet exec --roll-forward Major $script:inspectorDll $Path
        if ($LASTEXITCODE -ne 0) { throw "Unable to inspect PDF '$Path'." }
        $json | ConvertFrom-Json
    }
}

Describe 'Export-Deck public contract' {
    It 'Exposes mandatory PDF format and positional local Path without pipeline input' {
        $command = Get-Command Export-Deck
        $format = $command.Parameters['Format']
        $path = $command.Parameters['Path']

        $format.Attributes.Mandatory | Should -Contain $true
        $format.Attributes.ValidValues | Should -Contain 'Pdf'
        $path.Attributes.Mandatory | Should -Contain $true
        $path.Attributes.Position | Should -Contain 0
        @($path.Attributes | Where-Object { $_ -is [System.Management.Automation.ParameterAttribute] })[0].ValueFromPipeline | Should -BeFalse
        @($path.Attributes | Where-Object { $_ -is [System.Management.Automation.ParameterAttribute] })[0].ValueFromPipelineByPropertyName | Should -BeFalse
    }

    It 'Renders title section and basic content slides as landscape Letter pages with final text' {
        $source = Join-Path $TestDrive 'simple.md'
        $output = Join-Path $TestDrive 'simple.pdf'
        Set-Content -Path $source -Value @'
# Deck Title

---

## Section Two

---

### Basic Content

First **bold** line.
- static bullet
* progressive one
* progressive two
'@

        Export-Deck -Format Pdf -Path $source -OutputPath $output -Confirm:$false

        $pdf = Get-PdfStructure -Path $output
        $pdf.NumberOfPages | Should -Be 3
        foreach ($page in $pdf.Pages) {
            $page.Width | Should -BeGreaterThan 791
            $page.Width | Should -BeLessThan 793
            $page.Height | Should -BeGreaterThan 611
            $page.Height | Should -BeLessThan 613
            $page.Width | Should -BeGreaterThan $page.Height
        }
        $pdf.Pages[0].Text | Should -Match 'Deck Title'
        $pdf.Pages[1].Text | Should -Match 'Section Two'
        $pdf.Pages[2].Text | Should -Match 'Basic Content'
        $pdf.Pages[2].Text | Should -Match 'First bold line\.'
        $pdf.Pages[2].Text | Should -Match 'static bullet'
        $pdf.Pages[2].Text | Should -Match 'progressive one'
        $pdf.Pages[2].Text | Should -Match 'progressive two'
    }

    It 'Exports a comprehensive landscape deck with every slide type and rich content' {
        $source = Join-Path $TestDrive 'comprehensive.md'
        $output = Join-Path $TestDrive 'comprehensive.pdf'
        $png = [Convert]::FromBase64String('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=')
        [IO.File]::WriteAllBytes((Join-Path $TestDrive 'landscape.png'), $png)
        Set-Content -Path $source -Value @'
# Comprehensive Title

---

## Comprehensive Section

---

### Rich Content

**bold** *italic* ~~strike~~ <red>color</red> `literal` [link](https://example.com/landscape).

| Name | Value |
| :--- | ---: |
| **Alpha** | `42` |
| - Beta | 43 |

```powershell
Get-Process
```

---

### Landscape Image

Image caption.

![Landscape pixel](landscape.png)

---

### Landscape Columns

Left column with **bold**.
* final left

|||

Right column with `code`.
* final right
'@

        Export-Deck -Format Pdf -Path $source -OutputPath $output -Confirm:$false

        $pdf = Get-PdfStructure -Path $output
        $pdf.NumberOfPages | Should -Be 5
        foreach ($page in $pdf.Pages) {
            $page.Width | Should -BeGreaterThan $page.Height
        }
        $pdf.Pages[0].Text | Should -Match 'Comprehensive Title'
        $pdf.Pages[1].Text | Should -Match 'Comprehensive Section'
        $pdf.Pages[2].Text | Should -Match 'bold italic strike color literal link\.'
        $pdf.Pages[2].Text | Should -Match 'Alpha'
        $pdf.Pages[2].Text | Should -Match '42'
        $pdf.Pages[2].Text | Should -Match '• Beta'
        $valueHeader = $pdf.Pages[2].TextRuns | Where-Object { $_.Text -eq 'Value' } | Select-Object -First 1
        $valueCell = $pdf.Pages[2].TextRuns | Where-Object { $_.Text -eq '42' } | Select-Object -First 1
        $valueHeader.EndX | Should -Not -BeNullOrEmpty
        [Math]::Abs($valueHeader.EndX - $valueCell.EndX) | Should -BeLessThan 1
        $pdf.Pages[2].Text | Should -Match 'Get-Process'
        $bold = $pdf.Pages[2].TextRuns | Where-Object Text -Match 'bold' | Select-Object -First 1
        $italic = $pdf.Pages[2].TextRuns | Where-Object Text -Match 'italic' | Select-Object -First 1
        $color = $pdf.Pages[2].TextRuns | Where-Object Text -Match 'color' | Select-Object -First 1
        $bold.FontName | Should -Match 'Bold'
        $italic.FontName | Should -Match 'Italic|Oblique'
        ($color.FillColor -join ',') | Should -Be '1,0,0'
        $pdf.Pages[2].Links[0].Uri | Should -Be 'https://example.com/landscape'
        $pdf.Pages[3].Text | Should -Match 'Image caption\.'
        @($pdf.Pages[3].Images).Count | Should -Be 1
        $pdf.Pages[3].AltTexts | Should -Contain 'Landscape pixel'
        $left = $pdf.Pages[4].TextRuns | Where-Object Text -Match 'Left column' | Select-Object -First 1
        $right = $pdf.Pages[4].TextRuns | Where-Object Text -Match 'Right column' | Select-Object -First 1
        $left.X | Should -BeLessThan $right.X
        $pdf.Pages[4].Text | Should -Match 'final left'
        $pdf.Pages[4].Text | Should -Match 'final right'
    }

    It 'Reveals every progressive bullet at full prominence and omits blank slides' {
        $source = Join-Path $TestDrive 'final-state.md'
        $output = Join-Path $TestDrive 'final-state.pdf'
        Set-Content -Path $source -Value @'
---
fadeBullets: true
fadeColor: red
autoAdvance: 1
---
### Final State

<!-- autoAdvance: 1 -->
* first progressive
* second progressive

---

<!-- intentionally blank -->

---

### After Blank

Still present.
'@

        Export-Deck -Format Pdf -Path $source -OutputPath $output -Confirm:$false

        $pdf = Get-PdfStructure -Path $output
        $pdf.NumberOfPages | Should -Be 2
        $pdf.Pages[0].Text | Should -Match 'first progressive'
        $pdf.Pages[0].Text | Should -Match 'second progressive'
        $pdf.Pages[1].Text | Should -Match 'Still present\.'
        $first = $pdf.Pages[0].TextRuns | Where-Object Text -Match 'first progressive' | Select-Object -First 1
        $second = $pdf.Pages[0].TextRuns | Where-Object Text -Match 'second progressive' | Select-Object -First 1
        $first | Should -Not -BeNullOrEmpty
        $second | Should -Not -BeNullOrEmpty
        @($first.FillColor).Count | Should -Be 3
        ($first.FillColor -join ',') | Should -Be ($second.FillColor -join ',')
        ($first.FillColor -join ',') | Should -Not -Be '1,0,0'
    }

    It 'Exports image and multi-column slides with their complete content' {
        $sourceDirectory = Join-Path $TestDrive 'deck'
        $imageDirectory = Join-Path $sourceDirectory 'images'
        $null = New-Item -Path $imageDirectory -ItemType Directory -Force
        $source = Join-Path $sourceDirectory 'mixed.md'
        $output = Join-Path $TestDrive 'mixed.pdf'
        $png = [Convert]::FromBase64String('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=')
        [IO.File]::WriteAllBytes((Join-Path $imageDirectory 'pixel.png'), $png)
        Set-Content -Path $source -Value @'
### Image Slide

Image caption.

![Pixel](images/pixel.png)

---

### Columns

Left **bold**.
* final left

|||

Right `code`.
* final right
'@

        Export-Deck -Format Pdf -Path $source -OutputPath $output -Confirm:$false

        $pdf = Get-PdfStructure -Path $output
        $pdf.NumberOfPages | Should -Be 2
        $pdf.Pages[0].Text | Should -Match 'Image caption\.'
        @($pdf.Pages[0].Images).Count | Should -Be 1
        $pdf.Pages[0].AltTexts | Should -Contain 'Pixel'
        $pdf.Pages[1].Text | Should -Match 'Left bold\.'
        $pdf.Pages[1].Text | Should -Match 'Right code\.'
        $pdf.Pages[1].Text | Should -Match 'final left'
        $pdf.Pages[1].Text | Should -Match 'final right'
    }

    It 'Treats an image with empty alt text as decorative' {
        $source = Join-Path $TestDrive 'decorative.md'
        $output = Join-Path $TestDrive 'decorative.pdf'
        $png = [Convert]::FromBase64String('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=')
        [IO.File]::WriteAllBytes((Join-Path $TestDrive 'decorative.png'), $png)
        Set-Content -Path $source -Value '![](decorative.png)'

        Export-Deck -Format Pdf -Path $source -OutputPath $output -Confirm:$false

        $pdf = Get-PdfStructure -Path $output
        @($pdf.Pages[0].Images).Count | Should -Be 1
        @($pdf.Pages[0].AltTexts).Count | Should -Be 0
    }

    It 'Exports only the first frame of an animated GIF' {
        $source = Join-Path $TestDrive 'animated.md'
        $output = Join-Path $TestDrive 'animated.pdf'
        $gif = [Convert]::FromBase64String('R0lGODlhAQABAIAAAP8AAAAA/yH/C05FVFNDQVBFMi4wAwEAAAAh+QQEZAAAACwAAAAAAQABAAACAkQBACH5BARkAAAALAAAAAABAAEAAAICTAEAOw==')
        [IO.File]::WriteAllBytes((Join-Path $TestDrive 'animated.gif'), $gif)
        Set-Content -Path $source -Value '![Animated pixel](animated.gif)'

        Export-Deck -Format Pdf -Path $source -OutputPath $output -Confirm:$false

        $pdf = Get-PdfStructure -Path $output
        @($pdf.Pages[0].Images).Count | Should -Be 1
        $pdf.Pages[0].Images[0].FirstPixel | Should -Be '#ff0000'
    }

    It 'Uses alt placeholders and slide asset warnings for bad images while continuing' {
        $source = Join-Path $TestDrive 'bad-images.md'
        $output = Join-Path $TestDrive 'bad-images.pdf'
        $null = New-Item -Path (Join-Path $TestDrive 'unreadable.png') -ItemType Directory
        Set-Content -Path (Join-Path $TestDrive 'unsupported.png') -Value 'not an image'
        Set-Content -Path $source -Value @'
### Missing

![Missing diagram](missing.png)

---

### Unreadable

![Unreadable diagram](unreadable.png)

---

### Unsupported

![Unsupported diagram](unsupported.png)

---

### Continues

Final content survives.
'@

        Export-Deck -Format Pdf -Path $source -OutputPath $output -Confirm:$false -WarningAction SilentlyContinue -WarningVariable exportWarnings

        $pdf = Get-PdfStructure -Path $output
        $pdf.NumberOfPages | Should -Be 4
        $pdf.Pages[0].Text | Should -Match 'Missing diagram'
        $pdf.Pages[1].Text | Should -Match 'Unreadable diagram'
        $pdf.Pages[2].Text | Should -Match 'Unsupported diagram'
        $pdf.Pages[3].Text | Should -Match 'Final content survives\.'
        @($exportWarnings).Count | Should -Be 3
        $exportWarnings[0] | Should -Match 'Slide 1.*missing\.png'
        $exportWarnings[1] | Should -Match 'Slide 2.*unreadable\.png'
        $exportWarnings[2] | Should -Match 'Slide 3.*unsupported\.png'
    }

    It 'Creates inline HTTP link annotations without linkifying bare URLs' {
        $source = Join-Path $TestDrive 'links.md'
        $output = Join-Path $TestDrive 'links.pdf'
        Set-Content -Path $source -Value @'
### Links

Read [the Deck documentation](https://example.com/docs).
Bare https://bare.example.com stays text.
Unsupported [local asset](files/local.txt) stays literal.
'@

        Export-Deck -Format Pdf -Path $source -OutputPath $output -Confirm:$false

        $pdf = Get-PdfStructure -Path $output
        $pdf.Pages[0].Text | Should -Match 'Read the Deck documentation\.'
        $pdf.Pages[0].Text | Should -Match 'Bare https://bare\.example\.com stays text\.'
        $pdf.Pages[0].Text | Should -Match 'Unsupported \[local asset\]\(files/local\.txt\) stays literal\.'
        @($pdf.Pages[0].Links).Count | Should -Be 1
        $pdf.Pages[0].Links[0].Uri | Should -Be 'https://example.com/docs'
    }

    It 'Rejects pipeline input instead of exporting an implicit batch' {
        $source = Join-Path $TestDrive 'pipeline.md'
        Set-Content -Path $source -Value '# Pipeline'

        { 'unexpected' | Export-Deck -Format Pdf -Path $source -WhatIf -ErrorAction Stop } | Should -Throw
    }

    It 'Renders highlighted code tokens and preserves unsupported language fallback text' {
        $source = Join-Path $TestDrive 'code.md'
        $output = Join-Path $TestDrive 'code.pdf'
        Set-Content -Path $source -Value @'
### Code

```powershell
Get-Process
```

```unsupported
**literal**
```
'@

        Export-Deck -Format Pdf -Path $source -OutputPath $output -Confirm:$false

        $pdf = Get-PdfStructure -Path $output
        $pdf.Pages[0].Text | Should -Match 'Get-Process'
        $pdf.Pages[0].Text | Should -Match '\*\*literal\*\*'
        $highlighted = $pdf.Pages[0].TextRuns | Where-Object Text -Match 'Get' | Select-Object -First 1
        $fallback = $pdf.Pages[0].TextRuns | Where-Object Text -Match '\*\*literal\*\*' | Select-Object -First 1
        $highlighted | Should -Not -BeNullOrEmpty
        ($highlighted.FillColor -join ',') | Should -Not -Be '1,1,1'
        $fallback | Should -Not -BeNullOrEmpty
        ($fallback.FillColor -join ',') | Should -Be '1,1,1'
    }

    It 'Reports non-image rendering failures as non-terminating errors without a completed PDF' {
        InModuleScope Deck {
            $source = Join-Path $TestDrive 'failure.md'
            $output = Join-Path $TestDrive 'failure.pdf'
            Set-Content -Path $source -Value '# Failure'
            Mock Export-DeckPdfDocument { throw 'Browser rendering failed.' }

            Export-Deck -Format Pdf -Path $source -OutputPath $output -Confirm:$false -ErrorAction SilentlyContinue -ErrorVariable exportError
            'continued' | Should -Be 'continued'

            $output | Should -Not -Exist
            $exportError.FullyQualifiedErrorId | Should -Contain 'DeckPdfExportFailed,Export-Deck'
            $exportError.Exception.Message | Should -Match 'Browser rendering failed\.'
        }
    }

    Context 'Output behavior' {
        It 'Uses the source base name in the current directory and is silent by default' {
            InModuleScope Deck {
                $outputSource = Join-Path $TestDrive 'output.md'
                Set-Content -Path $outputSource -Value '# Output'
                Mock Export-DeckPdfDocument { [System.IO.File]::WriteAllText($OutputPath, 'pdf') }
                Push-Location $TestDrive
                try {
                    $result = Export-Deck -Format Pdf -Path $outputSource -Confirm:$false
                } finally {
                    Pop-Location
                }

                $result | Should -BeNullOrEmpty
                Join-Path $TestDrive 'output.pdf' | Should -Exist
            }
        }

        It 'Creates a missing output directory and returns one FileInfo with PassThru' {
            InModuleScope Deck {
                $outputSource = Join-Path $TestDrive 'output.md'
                Set-Content -Path $outputSource -Value '# Output'
                Mock Export-DeckPdfDocument { [System.IO.File]::WriteAllText($OutputPath, 'pdf') }
                $directory = Join-Path $TestDrive 'nested' 'exports'

                $result = Export-Deck -Format Pdf -Path $outputSource -OutputPath $directory -PassThru -Confirm:$false

                @($result).Count | Should -Be 1
                $result | Should -BeOfType [System.IO.FileInfo]
                $result.FullName | Should -Be (Join-Path $directory 'output.pdf')
                $result.FullName | Should -Exist
            }
        }

        It 'Protects an existing output unless Force is supplied' {
            InModuleScope Deck {
                $outputSource = Join-Path $TestDrive 'output.md'
                Set-Content -Path $outputSource -Value '# Output'
                Mock Export-DeckPdfDocument { [System.IO.File]::WriteAllText($OutputPath, 'replacement') }
                $output = Join-Path $TestDrive 'existing.pdf'
                Set-Content -Path $output -Value 'original' -NoNewline

                Export-Deck -Format Pdf -Path $outputSource -OutputPath $output -ErrorAction SilentlyContinue -ErrorVariable exportError -Confirm:$false
                Get-Content -Path $output -Raw | Should -Be 'original'
                $exportError.FullyQualifiedErrorId | Should -Contain 'DeckOutputExists,Export-Deck'
                Should -Invoke Export-DeckPdfDocument -Times 0 -Exactly

                Export-Deck -Format Pdf -Path $outputSource -OutputPath $output -Force -Confirm:$false
                Get-Content -Path $output -Raw | Should -Be 'replacement'
                Should -Invoke Export-DeckPdfDocument -Times 1 -Exactly
            }
        }

        It 'Does not create output or launch a renderer with WhatIf' {
            InModuleScope Deck {
                $outputSource = Join-Path $TestDrive 'output.md'
                Set-Content -Path $outputSource -Value '# Output'
                Mock Export-DeckPdfDocument { }
                $output = Join-Path $TestDrive 'whatif' 'output.pdf'

                Export-Deck -Format Pdf -Path $outputSource -OutputPath $output -WhatIf

                $output | Should -Not -Exist
                Split-Path $output -Parent | Should -Not -Exist
                Should -Invoke Export-DeckPdfDocument -Times 0 -Exactly
            }
        }
    }

    It 'Falls back to matching pinned Chromium only after Chrome and Edge fail launch validation' {
        InModuleScope Deck {
            $source = Join-Path $TestDrive 'fallback.md'
            $output = Join-Path $TestDrive 'fallback.pdf'
            Set-Content -Path $source -Value '# Fallback'
            Mock New-DeckPlaywright { [pscustomobject]@{} }
            Mock Launch-DeckPdfBrowser {
                if ($Channel) { throw 'Branded browser is unavailable.' }
                [pscustomobject]@{ Version = '161.0.8219.4' }
            }
            Mock Install-DeckPlaywrightChromium { }
            Mock New-DeckPdfPage { [pscustomobject]@{} }
            Mock Write-DeckPdfPage { [System.IO.File]::WriteAllText($OutputPath, 'pdf') }
            Mock Close-DeckPdfResources { }

            Export-Deck -Format Pdf -Path $source -OutputPath $output -Confirm:$false

            Should -Invoke Launch-DeckPdfBrowser -Times 1 -Exactly -ParameterFilter { $Channel -eq 'chrome' }
            Should -Invoke Launch-DeckPdfBrowser -Times 1 -Exactly -ParameterFilter { $Channel -eq 'msedge' }
            Should -Invoke Install-DeckPlaywrightChromium -Times 1 -Exactly
            Should -Invoke Launch-DeckPdfBrowser -Times 1 -Exactly -ParameterFilter { -not $Channel }
            Should -Invoke Close-DeckPdfResources -Times 1 -Exactly
            $output | Should -Exist
        }
    }
}
