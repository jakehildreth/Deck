function Export-Deck {
    <#
    .SYNOPSIS
        Exports a Deck presentation to a document.

    .DESCRIPTION
        Converts a local Markdown presentation to PDF using Deck's semantic slide
        model. Each included slide becomes one landscape Letter page.

    .PARAMETER Format
        The output format. PDF is the supported format.

    .PARAMETER Path
        The local Markdown presentation to export.

    .PARAMETER OutputPath
        A PDF file or a directory in which to create the PDF. By default, the PDF
        uses the source file's base name in the current directory.

    .PARAMETER Force
        Overwrites an existing output file.

    .PARAMETER PassThru
        Returns a FileInfo for the created PDF.

    .EXAMPLE
        Export-Deck -Format Pdf -Path ./presentation.md

        Exports presentation.pdf in the current directory.

    .EXAMPLE
        Export-Deck -Format Pdf ./presentation.md -OutputPath ./exports

        Exports the presentation into the exports directory.

    .EXAMPLE
        Export-Deck -Format Pdf -Path ./presentation.md -OutputPath ./slides.pdf -Force

        Exports to slides.pdf, replacing an existing file.

    .EXAMPLE
        Export-Deck -Format Pdf -Path ./presentation.md -PassThru

        Exports the presentation and returns the output FileInfo.

    .OUTPUTS
        None by default. System.IO.FileInfo when PassThru is specified.

    .NOTES
        Requires PowerShell 7.4 or later and Microsoft.Playwright. Chrome or Edge
        is preferred; matching pinned Chromium is installed when neither launches.
    #>
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateSet('Pdf')]
        [string]$Format,

        [Parameter(Mandatory = $true, Position = 0)]
        [ValidateScript({ Test-Path $_ -PathType Leaf })]
        [string]$Path,

        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string]$OutputPath,

        [Parameter()]
        [switch]$Force,

        [Parameter()]
        [switch]$PassThru
    )

    process {
        $sourcePath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
        $sourceBaseName = [System.IO.Path]::GetFileNameWithoutExtension($sourcePath)
        if ([string]::IsNullOrWhiteSpace($sourceBaseName)) { $sourceBaseName = 'deck' }

        if ($PSBoundParameters.ContainsKey('OutputPath')) {
            $resolvedOutputPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputPath)
            $isDirectory = (Test-Path -LiteralPath $resolvedOutputPath -PathType Container) -or
                $OutputPath.EndsWith([System.IO.Path]::DirectorySeparatorChar) -or
                $OutputPath.EndsWith([System.IO.Path]::AltDirectorySeparatorChar) -or
                [System.IO.Path]::GetExtension($resolvedOutputPath) -ne '.pdf'
            $outputFile = if ($isDirectory) {
                Join-Path $resolvedOutputPath "$sourceBaseName.pdf"
            } else {
                $resolvedOutputPath
            }
        } else {
            $outputFile = Join-Path (Get-Location).ProviderPath "$sourceBaseName.pdf"
        }

        if ([System.IO.File]::Exists($outputFile) -and -not $Force.IsPresent) {
            $exception = [System.IO.IOException]::new("Output file '$outputFile' already exists. Use Force to overwrite it.")
            $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                $exception,
                'DeckOutputExists',
                [System.Management.Automation.ErrorCategory]::ResourceExists,
                $outputFile
            )
            $PSCmdlet.WriteError($errorRecord)
            return
        }
        if (-not $PSCmdlet.ShouldProcess($outputFile, 'Export Deck presentation to PDF')) { return }

        $temporaryHtml = $null
        $temporaryPdf = $null
        try {
            $outputDirectory = [System.IO.Path]::GetDirectoryName($outputFile)
            $null = [System.IO.Directory]::CreateDirectory($outputDirectory)
            $presentation = ConvertFrom-DeckMarkdown -Path $sourcePath
            $semanticSlides = [System.Collections.Generic.List[object]]::new()
            foreach ($slide in $presentation.Slides) {
                if ($slide.IsBlank) { continue }
                $semantic = ConvertTo-DeckSemanticSlide -Slide $slide -VisibleBullets ([int]::MaxValue) -Settings $presentation.Settings
                if ($semantic.Type -notin @('Title', 'Section', 'Content')) {
                    throw [System.NotSupportedException]::new("Slide $($slide.Number) uses $($semantic.Type), which PDF export does not support yet.")
                }
                [void]$semanticSlides.Add($semantic)
            }
            if ($semanticSlides.Count -eq 0) {
                throw [System.InvalidDataException]::new('The presentation has no slides to export.')
            }

            $htmlSettings = $presentation.Settings.Clone()
            $htmlSettings.fadeBullets = $false
            $html = ConvertTo-DeckSemanticHtml -SemanticSlides $semanticSlides.ToArray() -Settings $htmlSettings -TerminalWidth 100 -TerminalHeight 30
            $temporaryHtml = Join-Path ([System.IO.Path]::GetTempPath()) "deck-$([guid]::NewGuid().ToString('N')).html"
            $temporaryPdf = Join-Path $outputDirectory ".deck-$([guid]::NewGuid().ToString('N')).pdf"
            [System.IO.File]::WriteAllText($temporaryHtml, $html, [System.Text.UTF8Encoding]::new($false))
            Export-DeckPdfDocument -HtmlPath $temporaryHtml -OutputPath $temporaryPdf
            [System.IO.File]::Move($temporaryPdf, $outputFile, $Force.IsPresent)
            $temporaryPdf = $null

            if ($PassThru.IsPresent) {
                Get-Item -LiteralPath $outputFile
            }
        } catch {
            $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                $_.Exception,
                'DeckPdfExportFailed',
                [System.Management.Automation.ErrorCategory]::WriteError,
                $sourcePath
            )
            $PSCmdlet.WriteError($errorRecord)
        } finally {
            foreach ($temporaryFile in @($temporaryHtml, $temporaryPdf)) {
                if ($temporaryFile -and [System.IO.File]::Exists($temporaryFile)) {
                    Remove-Item -LiteralPath $temporaryFile -Force -ErrorAction SilentlyContinue
                }
            }
        }
    }
}
