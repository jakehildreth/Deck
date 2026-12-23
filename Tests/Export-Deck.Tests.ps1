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

    It 'Rejects pipeline input instead of exporting an implicit batch' {
        $source = Join-Path $TestDrive 'pipeline.md'
        Set-Content -Path $source -Value '# Pipeline'

        { 'unexpected' | Export-Deck -Format Pdf -Path $source -WhatIf -ErrorAction Stop } | Should -Throw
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
