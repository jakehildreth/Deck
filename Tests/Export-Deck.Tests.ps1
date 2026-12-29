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
    Import-Module Microsoft.PowerShell.ThreadJob -ErrorAction Stop

    $script:pdfArtifactPath = $env:DECK_PDF_ARTIFACT_PATH
    if ($script:pdfArtifactPath) {
        $null = New-Item -Path $script:pdfArtifactPath -ItemType Directory -Force
    }
    $script:png = [IO.File]::ReadAllBytes((Join-Path $PSScriptRoot 'Fixtures' 'Pdf' 'pixel.png'))

    function Get-PdfStructure {
        param([Parameter(Mandatory = $true)][string]$Path)

        $json = & dotnet exec --roll-forward Major $script:inspectorDll $Path
        if ($LASTEXITCODE -ne 0) { throw "Unable to inspect PDF '$Path'." }
        $json | ConvertFrom-Json
    }

    function Start-TestDeckWebServer {
        param(
            [Parameter(Mandatory = $true)][string]$Content,
            [Parameter()][byte[]]$Image,
            [Parameter()][string]$ImagePath,
            [Parameter()][int]$ImageStatusCode = 200,
            [Parameter()][string]$ImageContentType = 'image/png'
        )

        $tcpListener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
        $tcpListener.Start()
        $port = $tcpListener.LocalEndpoint.Port
        $tcpListener.Stop()
        $listener = [System.Net.HttpListener]::new()
        $listener.Prefixes.Add("http://127.0.0.1:$port/")
        $listener.Start()
        $job = Start-ThreadJob -ArgumentList $listener, $Content, $Image, $ImagePath, $ImageStatusCode, $ImageContentType -ScriptBlock {
            param($Listener, $Markdown, $ImageBytes, $RelativeImagePath, $StatusCode, $MediaType)
            $requestCount = if ($ImageBytes) { 2 } else { 1 }
            for ($requestIndex = 0; $requestIndex -lt $requestCount; $requestIndex++) {
                $context = $Listener.GetContext()
                $isImageRequest = $ImageBytes -and $context.Request.Url.AbsolutePath -eq $RelativeImagePath
                $buffer = if ($isImageRequest) {
                    $ImageBytes
                } else {
                    [System.Text.Encoding]::UTF8.GetBytes($Markdown)
                }
                $context.Response.ContentType = if ($isImageRequest) { $MediaType } else { 'text/markdown; charset=utf-8' }
                if ($isImageRequest) { $context.Response.StatusCode = $StatusCode }
                $context.Response.ContentLength64 = $buffer.Length
                $context.Response.OutputStream.Write($buffer, 0, $buffer.Length)
                $context.Response.OutputStream.Close()
            }
            $Listener.Stop()
        }
        [pscustomobject]@{
            Url = "http://127.0.0.1:$port/deck.md"
            Listener = $listener
            Job = $job
        }
    }

    function Invoke-NotesExportWithAnswer {
        param(
            [Parameter(Mandatory = $true)][string]$ModulePath,
            [Parameter(Mandatory = $true)][string]$SourcePath,
            [Parameter(Mandatory = $true)][string]$OutputPath,
            [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Answer
        )

        $command = @'
$env:DECK_SHOW_LOGO = 'false'
Import-Module $env:DECK_TEST_MODULE_PATH -Force
Export-Deck -Format Pdf -Path $env:DECK_TEST_SOURCE_PATH -OutputPath $env:DECK_TEST_OUTPUT_PATH -IncludeSpeakerNotes -Confirm:$false -ErrorAction SilentlyContinue -ErrorVariable exportError
[PSCustomObject]@{
    Exists = Test-Path -LiteralPath $env:DECK_TEST_OUTPUT_PATH
    Message = @($exportError | Where-Object FullyQualifiedErrorId -Match 'DeckPdfExportFailed')[-1].Exception.Message
} | ConvertTo-Json -Compress
'@
        $startInfo = [System.Diagnostics.ProcessStartInfo]::new()
        $startInfo.FileName = 'pwsh'
        $startInfo.UseShellExecute = $false
        $startInfo.RedirectStandardInput = $true
        $startInfo.RedirectStandardOutput = $true
        $startInfo.RedirectStandardError = $true
        foreach ($argument in @('-NoProfile', '-OutputFormat', 'Text', '-Command', $command)) {
            [void]$startInfo.ArgumentList.Add($argument)
        }
        $startInfo.Environment['DECK_TEST_MODULE_PATH'] = $ModulePath
        $startInfo.Environment['DECK_TEST_SOURCE_PATH'] = $SourcePath
        $startInfo.Environment['DECK_TEST_OUTPUT_PATH'] = $OutputPath
        $process = [System.Diagnostics.Process]::new()
        try {
            $process.StartInfo = $startInfo
            [void]$process.Start()
            $process.StandardInput.WriteLine($Answer)
            $process.StandardInput.Close()
            $stdout = $process.StandardOutput.ReadToEnd()
            $stderr = $process.StandardError.ReadToEnd()
            $process.WaitForExit()
            $json = $stdout -split '\r?\n' | Where-Object { $_.StartsWith('{') } | Select-Object -Last 1
            if (-not $json) { throw "Interactive export returned no result. stdout: $stdout stderr: $stderr" }
            $json | ConvertFrom-Json
        } finally {
            $process.Dispose()
        }
    }

    function Get-ContrastRatio {
        param(
            [Parameter(Mandatory = $true)][double[]]$Foreground,
            [Parameter(Mandatory = $true)][double[]]$Background
        )

        $luminance = {
            param([double[]]$Color)
            $channels = foreach ($component in $Color[0..2]) {
                if ($component -le 0.04045) { $component / 12.92 } else { [Math]::Pow(($component + 0.055) / 1.055, 2.4) }
            }
            0.2126 * $channels[0] + 0.7152 * $channels[1] + 0.0722 * $channels[2]
        }
        $foregroundLuminance = & $luminance $Foreground
        $backgroundLuminance = & $luminance $Background
        ([Math]::Max($foregroundLuminance, $backgroundLuminance) + 0.05) / ([Math]::Min($foregroundLuminance, $backgroundLuminance) + 0.05)
    }

    function Assert-PdfFigletTitle {
        param(
            [Parameter(Mandatory = $true)]$Page,
            [Parameter(Mandatory = $true)][string]$ExpectedRow,
            [Parameter(Mandatory = $true)][int]$MinimumRows
        )

        $rows = @($Page.TextRuns | Where-Object Text -Match '[\\/_|]')
        @($rows.Y | Select-Object -Unique).Count | Should -BeGreaterOrEqual $MinimumRows
        $Page.Text | Should -Match ([regex]::Escape($ExpectedRow))
    }

    function Assert-PdfVisibleImage {
        param([Parameter(Mandatory = $true)]$Page)

        @($Page.Images).Count | Should -Be 1
        $image = $Page.Images[0]
        $image.DisplayWidth | Should -BeGreaterOrEqual 8
        $image.DisplayHeight | Should -BeGreaterOrEqual 8
        $hex = $image.FirstPixel.TrimStart('#')
        [double[]]$foreground = for ($offset = 0; $offset -lt 6; $offset += 2) {
            [Convert]::ToInt32($hex.Substring($offset, 2), 16) / 255
        }
        $background = $Page.Paths | Where-Object Operation -eq '2' | Select-Object -Last 1
        Get-ContrastRatio -Foreground $foreground -Background $background.FillColor | Should -BeGreaterThan 1
    }

    function Set-NotesDeck {
        param(
            [Parameter(Mandatory = $true)][string]$Path,
            [Parameter(Mandatory = $true)][int]$LineCount
        )

        $notes = 1..$LineCount | ForEach-Object { "Speaker note line $_" }
        Set-Content -Path $Path -Value @"
### Notes Threshold

<!-- [NOTES]
$($notes -join "`n")
-->
"@
    }
}

Describe 'Export-Deck public contract' {
    AfterEach {
        if ($script:pdfArtifactPath) {
            $testArtifactDirectory = Join-Path $script:pdfArtifactPath ($____Pester.CurrentTest.Name -replace '[^a-zA-Z0-9._-]', '_')
            foreach ($pdf in @(Get-ChildItem -Path $TestDrive -Filter '*.pdf' -File -Recurse -ErrorAction SilentlyContinue)) {
                $null = New-Item -Path $testArtifactDirectory -ItemType Directory -Force
                Copy-Item -LiteralPath $pdf.FullName -Destination (Join-Path $testArtifactDirectory $pdf.Name) -Force
                Remove-Item -LiteralPath $pdf.FullName -Force
            }
        }
    }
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

    It 'Exposes speaker notes layout and readability switches' {
        $command = Get-Command Export-Deck

        $command.Parameters['IncludeSpeakerNotes'].Aliases | Should -Contain 'IncludeNotes'
        $command.Parameters['IncludeSpeakerNotes'].SwitchParameter | Should -BeTrue
        $command.Parameters['AllowSmallNotes'].SwitchParameter | Should -BeTrue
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
        $pdf.Pages[0].Text | Should -Match ([regex]::Escape('|  _ \'))
        $pdf.Pages[1].Text | Should -Match ([regex]::Escape('\__ \ / -_) / _|'))
        $pdf.Pages[2].Text | Should -Match ([regex]::Escape('|_)   _.   _  o'))
        $pdf.Pages[2].Text | Should -Match 'First bold line\.'
        $pdf.Pages[2].Text | Should -Match 'static bullet'
        $pdf.Pages[2].Text | Should -Match 'progressive one'
        $pdf.Pages[2].Text | Should -Match 'progressive two'
    }

    It 'Shares background and border geometry and centers a left-aligned content group' {
        $source = Join-Path $TestDrive 'centered-content.md'
        $output = Join-Path $TestDrive 'centered-content.pdf'
        Set-Content -Path $source -Value @'
---
background: Black
foreground: Cyan1
border: Blue
---
Short
A much longer line that establishes the content group width.
'@

        Export-Deck -Format Pdf -Path $source -OutputPath $output -TerminalWidth 100 -TerminalHeight 40 -Confirm:$false

        $page = (Get-PdfStructure -Path $output).Pages[0]
        $background = $page.Paths | Where-Object {
            $_.Operation -eq '2' -and ($_.FillColor -join ',') -eq '0,0,0'
        } | Select-Object -Last 1
        $border = $page.Paths | Where-Object {
            $_.Operation -eq '1' -and ($_.StrokeColor -join ',') -eq '0,0,1'
        } | Select-Object -Last 1
        $background.Height | Should -Be ($page.Height - 72)
        [Math]::Abs($background.Width / $background.Height - 100 / (40 * 2)) | Should -BeLessThan 0.01
        [Math]::Abs(($background.X + $background.Width / 2) - $page.Width / 2) | Should -BeLessThan 1
        [Math]::Abs(($background.Y + $background.Height / 2) - $page.Height / 2) | Should -BeLessThan 1
        [Math]::Abs(($background.X + $background.Width / 2) - ($border.X + $border.Width / 2)) | Should -BeLessThan 1
        [Math]::Abs(($background.Y + $background.Height / 2) - ($border.Y + $border.Height / 2)) | Should -BeLessThan 1
        [Math]::Abs($background.Width - $border.Width) | Should -BeLessThan 2
        [Math]::Abs($background.Height - $border.Height) | Should -BeLessThan 2

        $short = $page.TextRuns | Where-Object Text -eq 'Short' | Select-Object -First 1
        $long = $page.TextRuns | Where-Object Text -Match '^A much longer line' | Select-Object -First 1
        $short.X | Should -Be $long.X
        [Math]::Abs(($long.X + $long.EndX) - $page.Width) | Should -BeLessThan 1
        [Math]::Abs((($short.Y + $long.Y) / 2) - ($border.Y + $border.Height / 2)) | Should -BeLessThan $long.FontSize
    }

    It 'Exports terminal help and configured pagination inside the slide frame' {
        $source = Join-Path $TestDrive 'pagination.md'
        $output = Join-Path $TestDrive 'pagination.pdf'
        Set-Content -Path $source -Value @'
---
pagination: true
paginationStyle: minimal
---
First slide

---

Second slide

---

<!-- paginationStyle: fraction -->
Third slide

---

<!-- paginationStyle: progress -->
Fourth slide

---

<!-- paginationStyle: dots -->
Fifth slide
'@

        Export-Deck -Format Pdf -Path $source -OutputPath $output -TerminalWidth 100 -TerminalHeight 40 -Confirm:$false

        $pdf = Get-PdfStructure -Path $output
        $pdf.NumberOfPages | Should -Be 5
        $help = $pdf.Pages[0].TextRuns | Where-Object Text -eq 'press ? for help' | Select-Object -First 1
        $help | Should -Not -BeNullOrEmpty
        @($pdf.Pages[0].TextRuns | Where-Object Text -eq '1').Count | Should -Be 0
        @($pdf.Pages[1].TextRuns | Where-Object Text -eq '2').Count | Should -Be 1
        $fraction = $pdf.Pages[2].TextRuns | Where-Object Text -eq '3/5' | Select-Object -First 1
        $fraction | Should -Not -BeNullOrEmpty
        $pdf.Pages[3].Text | Should -Match '████████░░'
        $pdf.Pages[4].Text | Should -Match '○ ○ ○ ○ ●'

        $border = $pdf.Pages[0].Paths | Where-Object Operation -eq '1' | Select-Object -Last 1
        $help.X | Should -BeGreaterThan $border.X
        $help.X | Should -BeLessThan ($pdf.Pages[0].Width / 2)
        $help.Y | Should -BeGreaterThan ($border.Y + $border.Height - 2 * $help.FontSize)
        $fraction.EndX | Should -BeGreaterThan ($pdf.Pages[2].Width / 2)
        $fraction.EndX | Should -BeLessThan ($border.X + $border.Width)
        $fraction.Y | Should -BeGreaterThan ($border.Y + $border.Height - 2 * $fraction.FontSize)
    }

    It 'Draws a terminal-style border around exported code panels' {
        $source = Join-Path $TestDrive 'code-panel.md'
        $output = Join-Path $TestDrive 'code-panel.pdf'
        Set-Content -Path $source -Value @'
### Code Panel

Before code.

```powershell
Get-Process | Select-Object -First 1
```
'@

        Export-Deck -Format Pdf -Path $source -OutputPath $output -TerminalWidth 100 -TerminalHeight 40 -Confirm:$false

        $page = (Get-PdfStructure -Path $output).Pages[0]
        $slideBorder = $page.Paths | Where-Object Operation -eq '1' | Sort-Object Width -Descending | Select-Object -First 1
        $codeBorder = $page.Paths | Where-Object {
            $_.Operation -eq '1' -and $_.Width -lt $slideBorder.Width - 10 -and $_.Height -lt $slideBorder.Height - 10
        } | Select-Object -First 1
        $codeBorder | Should -Not -BeNullOrEmpty
        $code = $page.TextRuns | Where-Object Text -Match 'Get-Process' | Select-Object -First 1
        $code.X | Should -BeGreaterThan $codeBorder.X
        $code.EndX | Should -BeLessThan ($codeBorder.X + $codeBorder.Width)
        $code.Y | Should -BeGreaterThan $codeBorder.Y
        $code.Y | Should -BeLessThan ($codeBorder.Y + $codeBorder.Height)
        $language = $page.TextRuns | Where-Object Text -eq 'powershell' | Select-Object -First 1
        $language | Should -Not -BeNullOrEmpty
        $language.X | Should -BeGreaterThan ($codeBorder.X - 1)
        $language.X | Should -BeLessThan ($codeBorder.X + $codeBorder.Width / 2)
        $language.Y | Should -BeGreaterThan $code.Y
        $language.Y | Should -BeLessThan ($codeBorder.Y + $codeBorder.Height + $language.FontSize)
        $before = $page.TextRuns | Where-Object Text -eq 'Before code.' | Select-Object -First 1
        $before.Y | Should -BeGreaterThan ($language.Y + 1)
    }

    It 'Exports a comprehensive landscape deck with every slide type and rich content' {
        $source = Join-Path $PSScriptRoot 'Fixtures' 'Pdf' 'Comprehensive.md'
        $output = if ($script:pdfArtifactPath) {
            Join-Path $script:pdfArtifactPath 'comprehensive-landscape.pdf'
        } else {
            Join-Path $TestDrive 'comprehensive-landscape.pdf'
        }

        Export-Deck -Format Pdf -Path $source -OutputPath $output -Confirm:$false

        $pdf = Get-PdfStructure -Path $output
        $pdf.NumberOfPages | Should -Be 5
        foreach ($page in $pdf.Pages) {
            $page.Width | Should -BeGreaterThan $page.Height
        }
        $pdf.Pages[0].Text | Should -Match ([regex]::Escape('/ ___|   ___'))
        $pdf.Pages[1].Text | Should -Match ([regex]::Escape('/ __|  ___   _ __'))
        $pdf.Pages[2].Text | Should -Match 'bold italic strike color literal slide link\.'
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
        $pdf.Pages[2].Links[0].Uri | Should -Be 'https://example.com/slide'
        $pdf.Pages[3].Text | Should -Match 'Image caption\.'
        @($pdf.Pages[3].Images).Count | Should -Be 1
        $pdf.Pages[3].AltTexts | Should -Contain 'Notes diagram'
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
        $png = $script:png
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
        $pdf.Pages[0].Images[0].DisplayHeight | Should -BeGreaterThan 180
        $imageBorders = @($pdf.Pages[0].Paths | Where-Object Operation -eq '1')
        $imageBorders.Count | Should -Be 3
        $slideBorder = $imageBorders | Sort-Object Width -Descending | Select-Object -First 1
        $panelBorders = @($imageBorders | Where-Object Width -lt ($slideBorder.Width - 10))
        ($panelBorders.Height | Measure-Object -Minimum).Minimum | Should -BeGreaterThan 100
        $pdf.Pages[0].AltTexts | Should -Contain 'Pixel'
        $pdf.Pages[1].Text | Should -Match 'Left bold\.'
        $pdf.Pages[1].Text | Should -Match 'Right code\.'
        $pdf.Pages[1].Text | Should -Match 'final left'
        $pdf.Pages[1].Text | Should -Match 'final right'
    }

    It 'Treats an image with empty alt text as decorative' {
        $source = Join-Path $TestDrive 'decorative.md'
        $output = Join-Path $TestDrive 'decorative.pdf'
        $png = $script:png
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

    It 'Warns with slide and asset identity when a remote image cannot be downloaded' {
        $server = Start-TestDeckWebServer -Content '![Remote missing](images/missing.png)' -Image $script:png -ImagePath '/images/missing.png' -ImageStatusCode 404
        $output = Join-Path $TestDrive 'remote-missing.pdf'
        try {
            Export-Deck -Format Pdf -Path $server.Url -OutputPath $output -Confirm:$false -WarningAction SilentlyContinue -WarningVariable exportWarnings

            $pdf = Get-PdfStructure -Path $output
            $pdf.Pages[0].Text | Should -Match 'Remote missing'
            $imageWarnings = @($exportWarnings | Where-Object { "$_" -match 'Slide 1 image' })
            $imageWarnings.Count | Should -Be 1
            $imageWarnings[0] | Should -Match 'Slide 1.*images/missing\.png'
        } finally {
            if ($server.Listener.IsListening) { $server.Listener.Stop() }
            $server.Job | Wait-Job | Remove-Job
        }
    }

    It 'Warns with slide and asset identity when remote image data cannot be decoded' {
        $invalidImage = [System.Text.Encoding]::UTF8.GetBytes('not an image')
        $server = Start-TestDeckWebServer -Content '![Remote invalid](images/invalid.png)' -Image $invalidImage -ImagePath '/images/invalid.png'
        $output = Join-Path $TestDrive 'remote-invalid.pdf'
        try {
            Export-Deck -Format Pdf -Path $server.Url -OutputPath $output -Confirm:$false -WarningAction SilentlyContinue -WarningVariable exportWarnings

            $pdf = Get-PdfStructure -Path $output
            $pdf.Pages[0].Text | Should -Match 'Remote invalid'
            $imageWarnings = @($exportWarnings | Where-Object { "$_" -match 'Slide 1 image' })
            $imageWarnings.Count | Should -Be 1
            $imageWarnings[0] | Should -Match 'Slide 1.*images/invalid\.png'
        } finally {
            if ($server.Listener.IsListening) { $server.Listener.Stop() }
            $server.Job | Wait-Job | Remove-Job
        }
    }

    It 'Warns and renders a placeholder when a valid local signature contains undecodable data' {
        $source = Join-Path $TestDrive 'corrupt-image.md'
        $output = Join-Path $TestDrive 'corrupt-image.pdf'
        $corruptPng = [byte[]]@(0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a) + [System.Text.Encoding]::UTF8.GetBytes('not decodable image data')
        [IO.File]::WriteAllBytes((Join-Path $TestDrive 'corrupt.png'), $corruptPng)
        Set-Content -Path $source -Value '![Corrupt diagram](corrupt.png)'

        Export-Deck -Format Pdf -Path $source -OutputPath $output -Confirm:$false -WarningAction SilentlyContinue -WarningVariable exportWarnings

        $pdf = Get-PdfStructure -Path $output
        $pdf.Pages[0].Text | Should -Match 'Corrupt diagram'
        $imageWarnings = @($exportWarnings | Where-Object { "$_" -match 'Slide 1 image' })
        $imageWarnings.Count | Should -Be 1
        $imageWarnings[0] | Should -Match 'Slide 1.*corrupt\.png'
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

    It 'Exports portrait notes pages with ordered plain-text notes links and retained blank slides' {
        $source = Join-Path $TestDrive 'notes.md'
        $output = Join-Path $TestDrive 'notes.pdf'
        Set-Content -Path $source -Value @'
### Notes Slide

Audience content.
<!-- [NOTES]
First **literal** block with [reference](https://example.com/notes).
-->
<!-- [NOTES]
Second block and bare https://bare.example.com.
-->

---

### No Notes

Only audience text.

---

<!-- intentionally blank -->
<!-- [NOTES]
Guidance for a blank slide.
-->

---

<!-- intentionally blank -->
'@

        Export-Deck -Format Pdf -Path $source -OutputPath $output -IncludeNotes -Confirm:$false

        $pdf = Get-PdfStructure -Path $output
        $pdf.NumberOfPages | Should -Be 3
        foreach ($page in $pdf.Pages) {
            $page.Width | Should -BeGreaterThan 611
            $page.Width | Should -BeLessThan 613
            $page.Height | Should -BeGreaterThan 791
            $page.Height | Should -BeLessThan 793
            $page.Height | Should -BeGreaterThan $page.Width
        }
        $pdf.Pages[0].Text | Should -Match 'Audience content\.'
        $pdf.Pages[0].Text | Should -Match 'First \*\*literal\*\* block with reference\.'
        $pdf.Pages[0].Text | Should -Match 'Second block and bare https://bare\.example\.com\.'
        @($pdf.Pages[0].Links).Count | Should -Be 1
        $pdf.Pages[0].Links[0].Uri | Should -Be 'https://example.com/notes'
        $slideText = $pdf.Pages[0].TextRuns | Where-Object Text -Match 'Audience content' | Select-Object -First 1
        $notesText = $pdf.Pages[0].TextRuns | Where-Object Text -Match 'First' | Select-Object -First 1
        $secondNotesText = $pdf.Pages[0].TextRuns | Where-Object Text -Match 'Second block' | Select-Object -First 1
        $slideText.Y | Should -BeGreaterThan 400
        $notesText.Y | Should -BeLessThan 435
        ($notesText.Y - $secondNotesText.Y) | Should -BeGreaterThan 20
        $pdf.Pages[1].Text | Should -Match 'Only audience text\.'
        $pdf.Pages[1].Text | Should -Not -Match 'First|Second|Guidance'
        $pdf.Pages[2].Text | Should -Match 'Guidance for a blank slide\.'
        $pdf.Pages[2].Text | Should -Not -Match 'intentionally blank'
    }

    It 'Uses one document-wide notes size that shrinks only for the longest notes' {
        $source = Join-Path $TestDrive 'shared-notes-size.md'
        $output = Join-Path $TestDrive 'shared-notes-size.pdf'
        $longNotes = 1..30 | ForEach-Object { "Long note line $_" }
        Set-Content -Path $source -Value @"
### Short Notes

<!-- [NOTES]
Short note.
-->

---

### Long Notes

<!-- [NOTES]
$($longNotes -join "`n")
-->
"@

        Export-Deck -Format Pdf -Path $source -OutputPath $output -IncludeSpeakerNotes -Confirm:$false

        $pdf = Get-PdfStructure -Path $output
        $shortNote = $pdf.Pages[0].TextRuns | Where-Object Text -Match 'Short note\.' | Select-Object -First 1
        $longNote = $pdf.Pages[1].TextRuns | Where-Object Text -Match 'Long note line 1' | Select-Object -First 1
        $shortNote.FontSize | Should -BeGreaterThan 8
        $shortNote.FontSize | Should -BeLessThan 11
        $shortNote.FontSize | Should -Be $longNote.FontSize
        $pdf.Pages[1].Text | Should -Match 'Long note line 30'
    }

    It 'Exports a comprehensive notes deck with every slide type and presenter guidance' {
        $source = Join-Path $PSScriptRoot 'Fixtures' 'Pdf' 'Comprehensive.md'
        $output = if ($script:pdfArtifactPath) {
            Join-Path $script:pdfArtifactPath 'comprehensive-notes.pdf'
        } else {
            Join-Path $TestDrive 'comprehensive-notes.pdf'
        }

        Export-Deck -Format Pdf -Path $source -OutputPath $output -IncludeSpeakerNotes -Confirm:$false

        $pdf = Get-PdfStructure -Path $output
        $pdf.NumberOfPages | Should -Be 5
        foreach ($page in $pdf.Pages) {
            $page.Height | Should -BeGreaterThan $page.Width
        }
        $pdf.Pages[0].Text | Should -Match ([regex]::Escape('/ ___|   ___'))
        $pdf.Pages[0].Text | Should -Match 'Title guidance\.'
        $pdf.Pages[1].Text | Should -Match ([regex]::Escape('/ __|  ___   _ __'))
        $pdf.Pages[1].Text | Should -Match 'Section guidance\.'
        $pdf.Pages[2].Text | Should -Match 'bold italic strike color literal slide link\.'
        $pdf.Pages[2].Text | Should -Match 'Get-Process'
        $pdf.Pages[2].Text | Should -Match 'Keep \*\*Markdown literal\*\* and follow notes link\.'
        @($pdf.Pages[2].Links).Count | Should -Be 2
        $pdf.Pages[2].Links.Uri | Should -Contain 'https://example.com/slide'
        $pdf.Pages[2].Links.Uri | Should -Contain 'https://example.com/presenter'
        $pdf.Pages[3].Text | Should -Match 'Image guidance\.'
        @($pdf.Pages[3].Images).Count | Should -Be 1
        $pdf.Pages[3].AltTexts | Should -Contain 'Notes diagram'
        $pdf.Pages[4].Text | Should -Match 'final left'
        $pdf.Pages[4].Text | Should -Match 'final right'
        $pdf.Pages[4].Text | Should -Match 'Column guidance\.'
    }

    It 'Keeps short notes at 11 pt and accepts exactly 8 pt without approval' {
        $shortSource = Join-Path $TestDrive 'eleven-point.md'
        $shortOutput = Join-Path $TestDrive 'eleven-point.pdf'
        $thresholdSource = Join-Path $TestDrive 'eight-point.md'
        $thresholdOutput = Join-Path $TestDrive 'eight-point.pdf'
        Set-NotesDeck -Path $shortSource -LineCount 1
        Set-NotesDeck -Path $thresholdSource -LineCount 39
        $thresholdContent = (Get-Content -Path $thresholdSource -Raw).Replace('-->', "$('x' * 112)`n-->")
        Set-Content -Path $thresholdSource -Value $thresholdContent

        Export-Deck -Format Pdf -Path $shortSource -OutputPath $shortOutput -IncludeSpeakerNotes -Confirm:$false
        Export-Deck -Format Pdf -Path $thresholdSource -OutputPath $thresholdOutput -IncludeSpeakerNotes -Confirm:$false

        $shortPdf = Get-PdfStructure -Path $shortOutput
        $thresholdPdf = Get-PdfStructure -Path $thresholdOutput
        $shortNote = $shortPdf.Pages[0].TextRuns | Where-Object Text -Match 'Speaker note line 1$' | Select-Object -First 1
        $thresholdNote = $thresholdPdf.Pages[0].TextRuns | Where-Object Text -Match 'Speaker note line 1$' | Select-Object -First 1
        [Math]::Abs($shortNote.FontSize - 11) | Should -BeLessThan 0.01
        [Math]::Abs($thresholdNote.FontSize - 8) | Should -BeLessThan 0.01
    }

    It 'Fails noninteractive export below 8 pt unless AllowSmallNotes is supplied' {
        $source = Join-Path $TestDrive 'noninteractive-small-notes.md'
        $output = Join-Path $TestDrive 'noninteractive-small-notes.pdf'
        Set-NotesDeck -Path $source -LineCount 41
        $modulePath = Join-Path $moduleRoot 'Deck.psd1'

        $json = & pwsh -NonInteractive -NoProfile -Command {
            param($ModulePath, $SourcePath, $OutputPath)
            $env:DECK_SHOW_LOGO = 'false'
            Import-Module $ModulePath -Force
            Export-Deck -Format Pdf -Path $SourcePath -OutputPath $OutputPath -IncludeSpeakerNotes -Confirm:$false -ErrorAction SilentlyContinue -ErrorVariable exportError
            [PSCustomObject]@{
                Exists = Test-Path -LiteralPath $OutputPath
                Message = @($exportError | Where-Object FullyQualifiedErrorId -Match 'DeckPdfExportFailed')[-1].Exception.Message
            } | ConvertTo-Json -Compress
        } -args $modulePath, $source, $output
        $result = $json | ConvertFrom-Json

        $result.Exists | Should -BeFalse
        $result.Message | Should -Match 'AllowSmallNotes'
        $output | Should -Not -Exist
    }

    It 'Allows small notes down to exactly 4 pt without prompting when AllowSmallNotes is supplied' {
        $smallSource = Join-Path $TestDrive 'small-notes.md'
        $smallOutput = Join-Path $TestDrive 'small-notes.pdf'
        $minimumSource = Join-Path $TestDrive 'minimum-notes.md'
        $minimumOutput = Join-Path $TestDrive 'minimum-notes.pdf'
        Set-NotesDeck -Path $smallSource -LineCount 41
        Set-NotesDeck -Path $minimumSource -LineCount 81

        Export-Deck -Format Pdf -Path $smallSource -OutputPath $smallOutput -IncludeSpeakerNotes -AllowSmallNotes -Confirm:$false
        Export-Deck -Format Pdf -Path $minimumSource -OutputPath $minimumOutput -IncludeSpeakerNotes -AllowSmallNotes -Confirm:$false

        $smallPdf = Get-PdfStructure -Path $smallOutput
        $minimumPdf = Get-PdfStructure -Path $minimumOutput
        $smallNote = $smallPdf.Pages[0].TextRuns | Where-Object Text -Match 'Speaker note line 1$' | Select-Object -First 1
        $minimumNote = $minimumPdf.Pages[0].TextRuns | Where-Object Text -Match 'Speaker note line 1$' | Select-Object -First 1
        $smallNote.FontSize | Should -BeGreaterOrEqual 4
        $smallNote.FontSize | Should -BeLessThan 8
        [Math]::Abs($minimumNote.FontSize - 4) | Should -BeLessThan 0.01
        $minimumPdf.Pages[0].Text | Should -Match 'Speaker note line 81'
    }

    It 'Prompts interactively with default No and exports only after explicit Yes' {
        $modulePath = Join-Path $moduleRoot 'Deck.psd1'
        $defaultSource = Join-Path $TestDrive 'default-no-notes.md'
        $defaultOutput = Join-Path $TestDrive 'default-no-notes.pdf'
        $approvedSource = Join-Path $TestDrive 'approved-notes.md'
        $approvedOutput = Join-Path $TestDrive 'approved-notes.pdf'
        Set-NotesDeck -Path $defaultSource -LineCount 41
        Set-NotesDeck -Path $approvedSource -LineCount 41

        $defaultResult = Invoke-NotesExportWithAnswer -ModulePath $modulePath -SourcePath $defaultSource -OutputPath $defaultOutput -Answer ''
        $approvedResult = Invoke-NotesExportWithAnswer -ModulePath $modulePath -SourcePath $approvedSource -OutputPath $approvedOutput -Answer 'y'

        $defaultResult.Exists | Should -BeFalse
        $defaultResult.Message | Should -Match 'cancelled'
        $defaultOutput | Should -Not -Exist
        $approvedResult.Exists | Should -BeTrue
        $approvedOutput | Should -Exist
        $pdf = Get-PdfStructure -Path $approvedOutput
        $note = $pdf.Pages[0].TextRuns | Where-Object Text -Match 'Speaker note line 1$' | Select-Object -First 1
        $note.FontSize | Should -BeGreaterOrEqual 4
        $note.FontSize | Should -BeLessThan 8
    }

    It 'Fails below 4 pt without leaving a completed PDF' {
        $source = Join-Path $TestDrive 'unreadable-notes.md'
        $output = Join-Path $TestDrive 'unreadable-notes.pdf'
        Set-NotesDeck -Path $source -LineCount 82

        Export-Deck -Format Pdf -Path $source -OutputPath $output -IncludeSpeakerNotes -AllowSmallNotes -Confirm:$false -ErrorAction SilentlyContinue -ErrorVariable exportError

        $output | Should -Not -Exist
        $exportError.Exception.Message | Should -Match 'at least 4 pt'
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
            Mock Export-DeckPdfDocument {
                [System.IO.File]::WriteAllText($OutputPath, 'partial pdf')
                throw 'Browser rendering failed.'
            }

            Export-Deck -Format Pdf -Path $source -OutputPath $output -Confirm:$false -ErrorAction SilentlyContinue -ErrorVariable exportError
            'continued' | Should -Be 'continued'

            $output | Should -Not -Exist
            @(Get-ChildItem -Path $TestDrive -Filter '.deck-*.pdf' -File) | Should -BeNullOrEmpty
            $exportError.FullyQualifiedErrorId | Should -Contain 'DeckPdfExportFailed,Export-Deck'
            $exportError.CategoryInfo.Category | Should -Contain 'WriteError'
            $exportError.Exception.Message | Should -Match 'Browser rendering failed\.'
        }
    }

    Context 'Failure behavior' {
        It 'Rejects unsupported source schemes as terminating parameter errors' {
            $caught = try {
                Export-Deck -Format Pdf -Path 'ftp://example.com/deck.md' -WhatIf -ErrorAction Stop
                $null
            } catch {
                $_
            }

            $caught.Exception | Should -BeOfType [System.Management.Automation.ParameterBindingException]
        }

        It 'Reports missing local sources as non-terminating read errors' {
            $source = Join-Path $TestDrive 'missing-source.md'
            $output = Join-Path $TestDrive 'missing-source.pdf'

            Export-Deck -Format Pdf -Path $source -OutputPath $output -Confirm:$false -ErrorAction SilentlyContinue -ErrorVariable exportError
            'continued' | Should -Be 'continued'

            $output | Should -Not -Exist
            $exportError.FullyQualifiedErrorId | Should -Contain 'DeckSourceReadFailed,Export-Deck'
            $exportError.CategoryInfo.Category | Should -Contain 'ReadError'
        }

        It 'Reports download failures as non-terminating read errors and removes temporary sources' {
            $output = Join-Path $TestDrive 'failed-download.pdf'
            $temporaryFilesBefore = @(Get-ChildItem -Path ([System.IO.Path]::GetTempPath()) -Filter 'deck-*.md' -File | Select-Object -ExpandProperty FullName)

            Export-Deck -Format Pdf -Path 'http://127.0.0.1:1/deck.md' -OutputPath $output -Confirm:$false -ErrorAction SilentlyContinue -ErrorVariable exportError
            'continued' | Should -Be 'continued'

            $output | Should -Not -Exist
            $exportError.FullyQualifiedErrorId | Should -Contain 'DeckSourceDownloadFailed,Export-Deck'
            $exportError.CategoryInfo.Category | Should -Contain 'ReadError'
            $temporaryFilesAfter = @(Get-ChildItem -Path ([System.IO.Path]::GetTempPath()) -Filter 'deck-*.md' -File | Select-Object -ExpandProperty FullName)
            @($temporaryFilesAfter | Where-Object { $_ -notin $temporaryFilesBefore }) | Should -BeNullOrEmpty
        }

        It 'Reports output directory failures as non-terminating write errors' {
            $source = Join-Path $TestDrive 'output-failure.md'
            $blockedDirectory = Join-Path $TestDrive 'blocked-output'
            $output = Join-Path $blockedDirectory 'output-failure.pdf'
            Set-Content -Path $source -Value '# Output failure'
            Set-Content -Path $blockedDirectory -Value 'not a directory'

            Export-Deck -Format Pdf -Path $source -OutputPath $output -Confirm:$false -ErrorAction SilentlyContinue -ErrorVariable exportError
            'continued' | Should -Be 'continued'

            $output | Should -Not -Exist
            $exportError.FullyQualifiedErrorId | Should -Contain 'DeckOutputWriteFailed,Export-Deck'
            $exportError.CategoryInfo.Category | Should -Contain 'WriteError'
        }

        It 'Cleans URL sources HTML and output after rendering failures' {
            $content = @'
Fits.

---

One.
Two.
Three.
Four.
Five.
'@
            $server = Start-TestDeckWebServer -Content $content
            $output = Join-Path $TestDrive 'failed-url-render.pdf'
            $temporaryFilesBefore = @(Get-ChildItem -Path ([System.IO.Path]::GetTempPath()) -Filter 'deck-*' -File | Select-Object -ExpandProperty FullName)
            try {
                Export-Deck -Format Pdf -Path $server.Url -OutputPath $output -TerminalWidth 12 -TerminalHeight 3 -Confirm:$false -ErrorAction SilentlyContinue -ErrorVariable exportError
                'continued' | Should -Be 'continued'

                $output | Should -Not -Exist
                @(Get-ChildItem -Path $TestDrive -Filter '.deck-*.pdf' -File) | Should -BeNullOrEmpty
                $exportError.FullyQualifiedErrorId | Should -Contain 'DeckPdfExportFailed,Export-Deck'
                $exportError.CategoryInfo.Category | Should -Contain 'WriteError'
                $temporaryFilesAfter = @(Get-ChildItem -Path ([System.IO.Path]::GetTempPath()) -Filter 'deck-*' -File | Select-Object -ExpandProperty FullName)
                @($temporaryFilesAfter | Where-Object { $_ -notin $temporaryFilesBefore }) | Should -BeNullOrEmpty
            } finally {
                if ($server.Listener.IsListening) { $server.Listener.Stop() }
                $server.Job | Wait-Job | Remove-Job
            }
        }
    }

    Context 'URL sources' {
        It 'Exports an HTTP presentation through the public command' {
            $server = Start-TestDeckWebServer -Content '# URL Deck'
            $output = Join-Path $TestDrive 'url-deck.pdf'
            try {
                Export-Deck -Format Pdf -Path $server.Url -OutputPath $output -Confirm:$false

                $pdf = Get-PdfStructure -Path $output
                $pdf.NumberOfPages | Should -Be 1
                $pdf.Pages[0].Text | Should -Match ([regex]::Escape('| | | | |  _ \'))
            } finally {
                if ($server.Listener.IsListening) { $server.Listener.Stop() }
                $server.Job | Wait-Job | Remove-Job
            }
        }

        It 'Resolves relative images against the source Markdown URL' {
            $png = $script:png
            $server = Start-TestDeckWebServer -Content '![Remote pixel](images/pixel.png)' -Image $png -ImagePath '/decks/images/pixel.png'
            $output = Join-Path $TestDrive 'relative-url-image.pdf'
            try {
                $url = $server.Url.Replace('deck.md', 'decks/remote.md')
                Export-Deck -Format Pdf -Path $url -OutputPath $output -Confirm:$false

                $pdf = Get-PdfStructure -Path $output
                @($pdf.Pages[0].Images).Count | Should -Be 1
                $pdf.Pages[0].AltTexts | Should -Contain 'Remote pixel'
            } finally {
                if ($server.Listener.IsListening) { $server.Listener.Stop() }
                $server.Job | Wait-Job | Remove-Job
            }
        }

        It 'Uses the URL last path segment for the default output name' {
            $server = Start-TestDeckWebServer -Content '# Named URL Deck'
            Push-Location $TestDrive
            try {
                $url = $server.Url.Replace('deck.md', 'guides/remote%20deck.md?download=1')
                Export-Deck -Format Pdf -Path $url -Confirm:$false

                Join-Path $TestDrive 'remote deck.pdf' | Should -Exist
            } finally {
                Pop-Location
                if ($server.Listener.IsListening) { $server.Listener.Stop() }
                $server.Job | Wait-Job | Remove-Job
            }
        }

        It 'Uses deck.pdf when a URL has no usable file name' {
            $server = Start-TestDeckWebServer -Content '# Root URL Deck'
            Push-Location $TestDrive
            try {
                $url = $server.Url.Replace('deck.md', '')
                Export-Deck -Format Pdf -Path $url -Confirm:$false

                Join-Path $TestDrive 'deck.pdf' | Should -Exist
            } finally {
                Pop-Location
                if ($server.Listener.IsListening) { $server.Listener.Stop() }
                $server.Job | Wait-Job | Remove-Job
            }
        }
    }

    Context 'Layout controls' {
        It 'Exposes page geometry aliases defaults and print-friendly switch' {
            $command = Get-Command Export-Deck

            $command.Parameters['PageSize'].Attributes.ValidValues | Should -Contain 'Letter'
            $command.Parameters['PageSize'].Attributes.ValidValues | Should -Contain 'A4'
            $command.Parameters['TerminalWidth'].Aliases | Should -Contain 'SlideWidth'
            $command.Parameters['TerminalHeight'].Aliases | Should -Contain 'SlideHeight'
            $command.Parameters['TerminalWidth'].Attributes.MinRange | Should -Contain 1
            $command.Parameters['TerminalHeight'].Attributes.MinRange | Should -Contain 1
            $command.Parameters['Margin'].ParameterType | Should -Be ([string])
            $command.Parameters['PrintFriendly'].SwitchParameter | Should -BeTrue
        }

        It 'Fits actual font geometry uniformly and centers it within default Letter margins' {
            $source = Join-Path $TestDrive 'font-geometry.md'
            $wideOutput = Join-Path $TestDrive 'font-geometry-wide.pdf'
            $narrowOutput = Join-Path $TestDrive 'font-geometry-narrow.pdf'
            Set-Content -Path $source -Value 'Geometry'

            Export-Deck -Format Pdf -Path $source -OutputPath $wideOutput -Confirm:$false
            Export-Deck -Format Pdf -Path $source -OutputPath $narrowOutput -TerminalWidth 50 -TerminalHeight 30 -Confirm:$false

            $wide = Get-PdfStructure -Path $wideOutput
            $narrow = Get-PdfStructure -Path $narrowOutput
            $wideBackground = $wide.Pages[0].Paths | Where-Object Operation -eq '2' | Select-Object -Last 1
            $narrowBackground = $narrow.Pages[0].Paths | Where-Object Operation -eq '2' | Select-Object -Last 1
            [Math]::Abs(($wideBackground.X + $wideBackground.Width / 2) - 396) | Should -BeLessThan 1
            [Math]::Abs(($wideBackground.Y + $wideBackground.Height / 2) - 306) | Should -BeLessThan 1
            $wideBackground.Width | Should -BeLessThan 721
            $wideBackground.Height | Should -BeLessThan 541
            ($wideBackground.Width / $wideBackground.Height) / ($narrowBackground.Width / $narrowBackground.Height) | Should -BeGreaterThan 1.99
            ($wideBackground.Width / $wideBackground.Height) / ($narrowBackground.Width / $narrowBackground.Height) | Should -BeLessThan 2.01
        }

        It 'Applies A4 millimeter margins without changing portrait notes orientation' {
            $source = Join-Path $TestDrive 'a4-notes.md'
            $output = Join-Path $TestDrive 'a4-notes.pdf'
            Set-Content -Path $source -Value @'
### A4 Notes

Slide text.
<!-- [NOTES]
Near-black notes.
-->
'@

            Export-Deck -Format Pdf -Path $source -OutputPath $output -PageSize A4 -Margin 20mm -IncludeNotes -Confirm:$false

            $pdf = Get-PdfStructure -Path $output
            [Math]::Abs($pdf.Pages[0].Width - 595.276) | Should -BeLessThan 0.5
            [Math]::Abs($pdf.Pages[0].Height - 841.89) | Should -BeLessThan 0.5
            $pdf.Pages[0].Height | Should -BeGreaterThan $pdf.Pages[0].Width
            $background = $pdf.Pages[0].Paths | Where-Object Operation -eq '2' | Select-Object -Last 1
            $background.X | Should -BeGreaterOrEqual 56.69
            $background.Y | Should -BeGreaterThan 400
            $notes = $pdf.Pages[0].TextRuns | Where-Object Text -Match 'Near-black notes' | Select-Object -First 1
            foreach ($component in $notes.FillColor) {
                [Math]::Abs($component - 17 / 255) | Should -BeLessThan 0.0001
            }
        }

        It 'Binds slide geometry aliases and point margins end to end' {
            $source = Join-Path $TestDrive 'aliases.md'
            $aliasOutput = Join-Path $TestDrive 'aliases.pdf'
            $canonicalOutput = Join-Path $TestDrive 'canonical.pdf'
            Set-Content -Path $source -Value 'Alias geometry'

            Export-Deck -Format Pdf -Path $source -OutputPath $aliasOutput -SlideWidth 40 -SlideHeight 20 -Margin 36pt -Confirm:$false
            Export-Deck -Format Pdf -Path $source -OutputPath $canonicalOutput -TerminalWidth 40 -TerminalHeight 20 -Margin 0.5in -Confirm:$false

            $alias = Get-PdfStructure -Path $aliasOutput
            $canonical = Get-PdfStructure -Path $canonicalOutput
            $aliasBackground = $alias.Pages[0].Paths | Where-Object Operation -eq '2' | Select-Object -Last 1
            $canonicalBackground = $canonical.Pages[0].Paths | Where-Object Operation -eq '2' | Select-Object -Last 1
            [Math]::Abs($aliasBackground.X - $canonicalBackground.X) | Should -BeLessThan 0.01
            [Math]::Abs($aliasBackground.Y - $canonicalBackground.Y) | Should -BeLessThan 0.01
            [Math]::Abs($aliasBackground.Width - $canonicalBackground.Width) | Should -BeLessThan 0.01
            [Math]::Abs($aliasBackground.Height - $canonicalBackground.Height) | Should -BeLessThan 0.01
        }

        It 'Applies print-friendly contrast in notes layout without changing image pixels' {
            $source = Join-Path $TestDrive 'print-friendly.md'
            $colorOutput = Join-Path $TestDrive 'full-color.pdf'
            $printOutput = Join-Path $TestDrive 'print-friendly.pdf'
            $png = $script:png
            [IO.File]::WriteAllBytes((Join-Path $TestDrive 'print-pixel.png'), $png)
            Set-Content -Path $source -Value @'
---
background: '#102030'
foreground: '#f0f0f0'
---
### Print Colors

Ordinary text and <yellow>accent text</yellow>.

```powershell
Get-Process
```

![Primary pixel](print-pixel.png)

<!-- [NOTES]
Readable presenter notes.
-->
'@

            Export-Deck -Format Pdf -Path $source -OutputPath $colorOutput -Confirm:$false
            Export-Deck -Format Pdf -Path $source -OutputPath $printOutput -PrintFriendly -IncludeNotes -Confirm:$false

            $color = Get-PdfStructure -Path $colorOutput
            $print = Get-PdfStructure -Path $printOutput
            $colorBackground = $color.Pages[0].Paths | Where-Object Operation -eq '2' | Select-Object -Last 1
            $printBackground = $print.Pages[0].Paths | Where-Object Operation -eq '2' | Select-Object -Last 1
            ($colorBackground.FillColor -join ',') | Should -Not -Be '1,1,1'
            ($printBackground.FillColor -join ',') | Should -Be '1,1,1'
            $print.Pages[0].Height | Should -BeGreaterThan $print.Pages[0].Width
            $ordinary = $print.Pages[0].TextRuns | Where-Object Text -Match 'Ordinary text' | Select-Object -First 1
            $accent = $print.Pages[0].TextRuns | Where-Object Text -Match 'accent text' | Select-Object -First 1
            $syntax = $print.Pages[0].TextRuns | Where-Object Text -Match 'Get' | Select-Object -First 1
            $notes = $print.Pages[0].TextRuns | Where-Object Text -Match 'Readable presenter' | Select-Object -First 1
            Get-ContrastRatio -Foreground $ordinary.FillColor -Background @(1, 1, 1) | Should -BeGreaterOrEqual 4.5
            Get-ContrastRatio -Foreground $accent.FillColor -Background @(1, 1, 1) | Should -BeGreaterOrEqual 4.5
            Get-ContrastRatio -Foreground $syntax.FillColor -Background @(1, 1, 1) | Should -BeGreaterOrEqual 4.5
            Get-ContrastRatio -Foreground $notes.FillColor -Background @(1, 1, 1) | Should -BeGreaterOrEqual 4.5
            [Math]::Abs($accent.FillColor[0] - $accent.FillColor[1]) | Should -BeLessThan 0.01
            $accent.FillColor[2] | Should -BeLessThan $accent.FillColor[0]
            $color.Pages[0].Images[0].FirstPixel | Should -Be '#000000'
            $print.Pages[0].Images[0].FirstPixel | Should -Be $color.Pages[0].Images[0].FirstPixel
        }

        It 'Retains numbered Spectre RGB colors in full-color and print-friendly output' {
            $source = Join-Path $TestDrive 'numbered-colors.md'
            $colorOutput = Join-Path $TestDrive 'numbered-colors-full.pdf'
            $printOutput = Join-Path $TestDrive 'numbered-colors-print.pdf'
            Set-Content -Path $source -Value @'
### Numbered Colors

<Cyan1>cyan accent</Cyan1> and <Blue1>blue accent</Blue1>.
'@

            Export-Deck -Format Pdf -Path $source -OutputPath $colorOutput -Confirm:$false
            Export-Deck -Format Pdf -Path $source -OutputPath $printOutput -PrintFriendly -Confirm:$false

            $color = Get-PdfStructure -Path $colorOutput
            $print = Get-PdfStructure -Path $printOutput
            $fullCyan = $color.Pages[0].TextRuns | Where-Object Text -Match 'cyan accent' | Select-Object -First 1
            $fullBlue = $color.Pages[0].TextRuns | Where-Object Text -Match 'blue accent' | Select-Object -First 1
            ($fullCyan.FillColor -join ',') | Should -Be '0,1,1'
            ($fullBlue.FillColor -join ',') | Should -Be '0,0,1'
            $printCyan = $print.Pages[0].TextRuns | Where-Object Text -Match 'cyan accent' | Select-Object -First 1
            $printBlue = $print.Pages[0].TextRuns | Where-Object Text -Match 'blue accent' | Select-Object -First 1
            Get-ContrastRatio -Foreground $printCyan.FillColor -Background @(1, 1, 1) | Should -BeGreaterOrEqual 4.5
            Get-ContrastRatio -Foreground $printBlue.FillColor -Background @(1, 1, 1) | Should -BeGreaterOrEqual 4.5
            [Math]::Abs($printCyan.FillColor[1] - $printCyan.FillColor[2]) | Should -BeLessThan 0.01
            $printCyan.FillColor[0] | Should -BeLessThan $printCyan.FillColor[1]
            [Math]::Abs($printBlue.FillColor[0] - $printBlue.FillColor[1]) | Should -BeLessThan 0.01
            $printBlue.FillColor[2] | Should -BeGreaterThan $printBlue.FillColor[0]
        }

        It 'Applies global and per-slide heading colors with inline precedence' {
            $source = Join-Path $TestDrive 'heading-colors.md'
            $output = Join-Path $TestDrive 'heading-colors.pdf'
            Set-Content -Path $source -Value @'
---
h1Color: Red
h2Color: Green
h3Color: Blue1
---
# Global Title

---

## Global Section

---

### Global Heading

---

<!-- h3Color: Cyan1 -->
### <Yellow>Inline</Yellow> Override
'@

            Export-Deck -Format Pdf -Path $source -OutputPath $output -Confirm:$false

            $pdf = Get-PdfStructure -Path $output
            $title = $pdf.Pages[0].TextRuns | Where-Object Text -Match ([regex]::Escape('/ ___| | |   ___')) | Select-Object -First 1
            $section = $pdf.Pages[1].TextRuns | Where-Object Text -Match ([regex]::Escape('/ __| | |  ___  | |__')) | Select-Object -First 1
            $heading = $pdf.Pages[2].TextRuns | Where-Object Text -Match ([regex]::Escape('/__  |   _   |_')) | Select-Object -First 1
            $inline = $pdf.Pages[3].TextRuns | Where-Object Text -Match ([regex]::Escape('_|_  | |  |  |  | |')) | Select-Object -First 1
            ($title.FillColor -join ',') | Should -Be '1,0,0'
            ($section.FillColor[0]) | Should -Be 0
            [Math]::Abs($section.FillColor[1] - 128 / 255) | Should -BeLessThan 0.0001
            ($section.FillColor[2]) | Should -Be 0
            ($heading.FillColor -join ',') | Should -Be '0,0,1'
            ($inline.FillColor -join ',') | Should -Be '1,1,0'
        }

        It 'Rejects margins that eliminate the printable area for every page and layout boundary' -ForEach @(
            @{ PageSize = 'Letter'; Margin = '4.25in'; IncludeNotes = $false }
            @{ PageSize = 'Letter'; Margin = '5.5in'; IncludeNotes = $true }
            @{ PageSize = 'A4'; Margin = '105mm'; IncludeNotes = $false }
            @{ PageSize = 'A4'; Margin = '148.5mm'; IncludeNotes = $true }
        ) {
            $source = Join-Path $TestDrive 'invalid-printable-area.md'
            Set-Content -Path $source -Value '# Invalid printable area'

            { Export-Deck -Format Pdf -Path $source -PageSize $PageSize -Margin $Margin -IncludeSpeakerNotes:$IncludeNotes -WhatIf -ErrorAction Stop } |
                Should -Throw -ExpectedMessage '*Margin leaves no printable page area*' -ErrorId 'DeckInvalidMargin,Assert-DeckPdfMargin'
        }

        It 'Fails atomically when any slide overflows its virtual canvas' {
            $source = Join-Path $TestDrive 'slide-overflow.md'
            $output = Join-Path $TestDrive 'slide-overflow.pdf'
            Set-Content -Path $source -Value @'
Fits.

---

One.
Two.
Three.
Four.
Five.
'@

            Export-Deck -Format Pdf -Path $source -OutputPath $output -TerminalWidth 12 -TerminalHeight 3 -Confirm:$false -ErrorAction SilentlyContinue -ErrorVariable exportError

            $output | Should -Not -Exist
            $exportError.Exception.Message | Should -Match 'Slide 2 overflows'
        }

        It 'Rejects invalid page geometry and margin values before rendering' -ForEach @(
            @{ Parameters = @{ PageSize = 'Legal' } }
            @{ Parameters = @{ TerminalWidth = 0 } }
            @{ Parameters = @{ TerminalHeight = -1 } }
            @{ Parameters = @{ Margin = '0.5' } }
            @{ Parameters = @{ Margin = '-1pt' } }
            @{ Parameters = @{ Margin = '1cm' } }
        ) {
            $source = Join-Path $TestDrive 'invalid-geometry.md'
            Set-Content -Path $source -Value '# Invalid geometry'

            { Export-Deck -Format Pdf -Path $source -WhatIf -ErrorAction Stop @Parameters } | Should -Throw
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
                $exportError.CategoryInfo.Category | Should -Contain 'ResourceExists'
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

    It 'Uses pinned Chromium when DECK_PDF_BROWSER requires it' {
        $source = Join-Path $TestDrive 'forced-chromium.md'
        $output = Join-Path $TestDrive 'forced-chromium.pdf'
        Set-Content -Path $source -Value '# Forced Chromium'
        $previousBrowserPolicy = $env:DECK_PDF_BROWSER

        try {
            $env:DECK_PDF_BROWSER = 'Chromium'
            $verboseOutput = Export-Deck -Format Pdf -Path $source -OutputPath $output -Confirm:$false -Verbose 4>&1 | Out-String

            $verboseOutput | Should -Match 'Using pinned Playwright Chromium'
            $verboseOutput | Should -Not -Match 'Using installed (Chrome|Edge)'
            $output | Should -Exist
        } finally {
            $env:DECK_PDF_BROWSER = $previousBrowserPolicy
        }
    }

    It 'Uses a real installed Chrome or Edge browser for the smoke gate' -Skip:($env:DECK_TEST_INSTALLED_BROWSER -ne 'true') {
        $source = Join-Path $TestDrive 'installed-browser.md'
        $output = Join-Path $TestDrive 'installed-browser.pdf'
        Set-Content -Path $source -Value '# Installed Browser'

        $verboseOutput = Export-Deck -Format Pdf -Path $source -OutputPath $output -Confirm:$false -Verbose 4>&1 | Out-String

        $verboseOutput | Should -Match 'Using installed (Chrome|Edge)'
        $verboseOutput | Should -Not -Match 'Using pinned Playwright Chromium'
        $output | Should -Exist
    }

    It 'Falls back to matching pinned Chromium only after Chrome and Edge fail launch validation' {
        InModuleScope Deck {
            $previousBrowserPolicy = $env:DECK_PDF_BROWSER
            $env:DECK_PDF_BROWSER = $null
            try {
                $source = Join-Path $TestDrive 'fallback.md'
                $output = Join-Path $TestDrive 'fallback.pdf'
                Set-Content -Path $source -Value '# Fallback'
                Mock New-DeckPlaywright { [pscustomobject]@{} }
                Mock Start-DeckPdfBrowserCandidate {
                    if ($Channel) { throw 'Branded browser is unavailable.' }
                    [pscustomobject]@{ Version = '161.0.8219.4' }
                }
                Mock Install-DeckPlaywrightChromium { }
                Mock New-DeckPdfPage { [pscustomobject]@{} }
                Mock Write-DeckPdfPage { [System.IO.File]::WriteAllText($OutputPath, 'pdf') }
                Mock Close-DeckPdfResource { }

                Export-Deck -Format Pdf -Path $source -OutputPath $output -Confirm:$false

                Should -Invoke Start-DeckPdfBrowserCandidate -Times 1 -Exactly -ParameterFilter { $Channel -eq 'chrome' }
                Should -Invoke Start-DeckPdfBrowserCandidate -Times 1 -Exactly -ParameterFilter { $Channel -eq 'msedge' }
                Should -Invoke Install-DeckPlaywrightChromium -Times 1 -Exactly
                Should -Invoke Start-DeckPdfBrowserCandidate -Times 1 -Exactly -ParameterFilter { -not $Channel }
                Should -Invoke Close-DeckPdfResource -Times 1 -Exactly
                $output | Should -Exist
            } finally {
                $env:DECK_PDF_BROWSER = $previousBrowserPolicy
            }
        }
    }
}

Describe 'Export-Deck visual regressions' {
    Context 'Comprehensive fixture' {
        BeforeAll {
            $source = Join-Path $PSScriptRoot 'Fixtures' 'Pdf' 'Comprehensive.md'
            $output = Join-Path $TestDrive 'comprehensive-visuals.pdf'
            Export-Deck -Format Pdf -Path $source -OutputPath $output -Confirm:$false
            $script:comprehensiveVisuals = Get-PdfStructure -Path $output
        }

        It 'Renders the comprehensive title as visible multi-line figlet artwork' {
            Assert-PdfFigletTitle -Page $script:comprehensiveVisuals.Pages[0] -ExpectedRow '/ ___|' -MinimumRows 6
        }

        It 'Centers each wrapped figlet title group without independently centering its rows' {
            $page = $script:comprehensiveVisuals.Pages[0]
            $rows = @($page.TextRuns | Where-Object Text -Match '[\\/_|]' | Sort-Object -Property Y -Descending)
            @($rows.Y | Select-Object -Unique).Count | Should -BeGreaterOrEqual 11

            $secondGroupIndex = -1
            for ($index = 0; $index -lt $rows.Count; $index++) {
                if ($rows[$index].Text -match '_____\s+_\s+_\s+_') {
                    $secondGroupIndex = $index
                    break
                }
            }
            $secondGroupIndex | Should -BeGreaterThan 0
            $groups = @(
                ,@($rows[0..($secondGroupIndex - 1)])
                ,@($rows[$secondGroupIndex..($rows.Count - 1)])
            )
            $groups.Count | Should -Be 2
            foreach ($group in $groups) {
                $groupRows = @($group)
                $leadingEdges = @($groupRows | ForEach-Object X)
                [Math]::Round((($leadingEdges | Measure-Object -Maximum).Maximum - ($leadingEdges | Measure-Object -Minimum).Minimum), 2) |
                    Should -BeLessOrEqual 1.0 -Because 'rows within one figlet group must share a leading edge'

                $groupCenter = (($groupRows | Measure-Object -Property X -Minimum).Minimum + ($groupRows | Measure-Object -Property EndX -Maximum).Maximum) / 2
                [Math]::Abs($groupCenter - ($page.Width / 2)) |
                    Should -BeLessOrEqual 2.0 -Because 'each wrapped figlet group must be centered like the terminal'
            }
        }

        It 'Renders the comprehensive image with visible geometry and contrast against the slide' {
            Assert-PdfVisibleImage -Page $script:comprehensiveVisuals.Pages[3]
        }
    }

    It 'Renders a one-letter title as visible multi-line figlet artwork' {
        $source = Join-Path $TestDrive 'minimal-figlet.md'
        $output = Join-Path $TestDrive 'minimal-figlet.pdf'
        Set-Content -Path $source -Value '# A'

        Export-Deck -Format Pdf -Path $source -OutputPath $output -Confirm:$false

        $pdf = Get-PdfStructure -Path $output
        Assert-PdfFigletTitle -Page $pdf.Pages[0] -ExpectedRow '/_/   \_\' -MinimumRows 4
    }

    It 'Keeps figlet rows left-aligned as a centered block in the exported PDF' {
        $source = Join-Path $TestDrive 'aligned-figlet.md'
        $output = Join-Path $TestDrive 'aligned-figlet.pdf'
        Set-Content -Path $source -Value '# A'

        Export-Deck -Format Pdf -Path $source -OutputPath $output -Confirm:$false

        $page = (Get-PdfStructure -Path $output).Pages[0]
        $rows = @($page.TextRuns | Where-Object Text -Match '[\\/_|]')
        @($rows.Y | Select-Object -Unique).Count | Should -BeGreaterOrEqual 4

        # Every row shares one leading edge: rows must not center independently.
        $leadingEdges = @($rows | ForEach-Object X)
        [Math]::Round((($leadingEdges | Measure-Object -Maximum).Maximum - ($leadingEdges | Measure-Object -Minimum).Minimum), 2) | Should -BeLessOrEqual 1.0

        # The figlet block as a whole stays centered on the slide.
        $blockCenter = (($rows | Measure-Object -Property X -Minimum).Minimum + ($rows | Measure-Object -Property EndX -Maximum).Maximum) / 2
        [Math]::Abs($blockCenter - ($page.Width / 2)) | Should -BeLessOrEqual 2.0
    }

    It 'Renders a representative image with visible geometry and contrast against the slide' {
        $source = Join-Path $TestDrive 'representative-image.md'
        $output = Join-Path $TestDrive 'representative-image.pdf'
        $diagram = [IO.File]::ReadAllBytes((Join-Path $PSScriptRoot 'Fixtures' 'Pdf' 'diagram.png'))
        [IO.File]::WriteAllBytes((Join-Path $TestDrive 'diagram.png'), $diagram)
        Set-Content -Path $source -Value '![Diagram](diagram.png)'

        Export-Deck -Format Pdf -Path $source -OutputPath $output -Confirm:$false

        $pdf = Get-PdfStructure -Path $output
        Assert-PdfVisibleImage -Page $pdf.Pages[0]
    }
}

Describe 'Export-Deck slide chrome regressions' {
    BeforeAll {
        function Get-DeckSlideBorder {
            param([Parameter(Mandatory = $true)]$Page)

            # The Deck border is the single stroked rectangle Chrome draws over the slide.
            @($Page.Paths | Where-Object Operation -eq '1') | Select-Object -First 1
        }

        function Get-DeckSlideContentBox {
            param([Parameter(Mandatory = $true)]$Page)

            $runs = @($Page.TextRuns | Where-Object Text -ne 'press ? for help')
            [pscustomobject]@{
                Left = ($runs.X | Measure-Object -Minimum).Minimum
                Right = ($runs.EndX | Measure-Object -Maximum).Maximum
            }
        }

        $script:chromeDeckSource = Join-Path $TestDrive 'chrome-deck.md'
        [IO.File]::WriteAllBytes((Join-Path $TestDrive 'chrome-pixel.png'), $script:png)
        Set-Content -Path $script:chromeDeckSource -Value @'
# Chrome Title

---

## Chrome Section

---

### Chrome Content

Body line for the content slide.
- first bullet

---

### Chrome Image

Image caption.

![Chrome pixel](chrome-pixel.png)

---

### Chrome Columns

Left column body.

|||

Right column body.
'@
    }

    It 'Draws a visible Deck border on every slide in the landscape layout' {
        $output = Join-Path $TestDrive 'chrome-landscape.pdf'
        Export-Deck -Format Pdf -Path $script:chromeDeckSource -OutputPath $output -Confirm:$false

        $pdf = Get-PdfStructure -Path $output
        $pdf.NumberOfPages | Should -Be 5
        for ($index = 0; $index -lt $pdf.NumberOfPages; $index++) {
            $page = $pdf.Pages[$index]
            $border = Get-DeckSlideBorder -Page $page
            $border | Should -Not -BeNullOrEmpty -Because "slide $($index + 1) must carry the Deck border"
            $border.Width | Should -BeGreaterThan 100
            $border.Height | Should -BeGreaterThan 100
            # Default Deck border color is magenta; the stroke must not be the slide background.
            ($border.StrokeColor -join ',') | Should -Be '1,0,1'
            # The border spans the slide region inside the printable page.
            $border.X | Should -BeGreaterOrEqual 30
            $border.Y | Should -BeGreaterOrEqual 30
            ($border.X + $border.Width) | Should -BeLessThan ($page.Width - 30)
            ($border.Y + $border.Height) | Should -BeLessThan ($page.Height - 30)
        }
    }

    It 'Draws a visible Deck border on every slide in the notes layout' {
        $output = Join-Path $TestDrive 'chrome-notes.pdf'
        Export-Deck -Format Pdf -Path $script:chromeDeckSource -OutputPath $output -IncludeSpeakerNotes -Confirm:$false

        $pdf = Get-PdfStructure -Path $output
        $pdf.NumberOfPages | Should -Be 5
        foreach ($page in $pdf.Pages) {
            $page.Height | Should -BeGreaterThan $page.Width
            $border = Get-DeckSlideBorder -Page $page
            $border | Should -Not -BeNullOrEmpty
            ($border.StrokeColor -join ',') | Should -Be '1,0,1'
            $border.Width | Should -BeGreaterThan 100
            $border.Height | Should -BeGreaterThan 100
        }
    }

    It 'Centers content groups across slide types and both layouts' {
        $landscapeOutput = Join-Path $TestDrive 'chrome-inset-landscape.pdf'
        $notesOutput = Join-Path $TestDrive 'chrome-inset-notes.pdf'
        Export-Deck -Format Pdf -Path $script:chromeDeckSource -OutputPath $landscapeOutput -Confirm:$false
        Export-Deck -Format Pdf -Path $script:chromeDeckSource -OutputPath $notesOutput -IncludeSpeakerNotes -Confirm:$false

        foreach ($pdf in @((Get-PdfStructure -Path $landscapeOutput), (Get-PdfStructure -Path $notesOutput))) {
            # The image layout fills the content area, so its visible ink is not the group bounds.
            foreach ($index in @(0, 1, 2, 4)) {
                $page = $pdf.Pages[$index]
                $border = Get-DeckSlideBorder -Page $page
                $border | Should -Not -BeNullOrEmpty -Because "slide $($index + 1) must carry the Deck border"
                $content = Get-DeckSlideContentBox -Page $page
                $contentCenter = ($content.Left + $content.Right) / 2
                $borderCenter = $border.X + $border.Width / 2
                ([Math]::Abs($contentCenter - $borderCenter) / $border.Width) | Should -BeLessThan 0.01 -Because "slide $($index + 1) content must be centered"
            }
        }
    }
}
