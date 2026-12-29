function Export-Deck {
    <#
    .SYNOPSIS
        Exports a Deck presentation to a document (experimental).

    .DESCRIPTION
        PDF export is experimental. Its rendering and behavior may change as the
        feature matures.

        Converts a local or HTTP(S) Markdown presentation to PDF using Deck's
        semantic slide model. By default, each included slide becomes one landscape
        Letter page. IncludeSpeakerNotes selects portrait pages with speaker notes.

    .PARAMETER Format
        The output format. PDF is the supported format.

    .PARAMETER Path
        The local file path or HTTP(S) URL of the Markdown presentation to export.

    .PARAMETER OutputPath
        A PDF file or a directory in which to create the PDF. By default, the PDF
        uses the source file's base name in the current directory.

    .PARAMETER Force
        Overwrites an existing output file.

    .PARAMETER PageSize
        Selects Letter or A4 paper. The default is Letter.

    .PARAMETER TerminalWidth
        Sets the virtual slide width in terminal columns. The alias is SlideWidth.

    .PARAMETER TerminalHeight
        Sets the virtual slide height in terminal rows. The alias is SlideHeight.

    .PARAMETER Margin
        Sets every physical page margin using in, mm, or pt. The default is 0.5in.

    .PARAMETER PrintFriendly
        Uses white slide backgrounds and readable print colors without altering images.

    .PARAMETER IncludeSpeakerNotes
        Exports portrait pages with the slide above its speaker notes. The alias
        is IncludeNotes. Notes use one document-wide font size.

    .PARAMETER AllowSmallNotes
        Allows notes text from 4 pt through below 8 pt without interactive approval.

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
        Export-Deck -Format Pdf -Path ./presentation.md -IncludeNotes

        Exports portrait pages with speaker notes.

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
        [ValidateNotNullOrEmpty()]
        [ValidateScript({
            if ($_ -match '^[a-zA-Z][a-zA-Z0-9+.-]*://') {
                $uri = $null
                return [System.Uri]::TryCreate($_, [System.UriKind]::Absolute, [ref]$uri) -and
                    $uri.Scheme -in @('http', 'https')
            }
            return $true
        })]
        [string]$Path,

        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string]$OutputPath,

        [Parameter()]
        [switch]$Force,

        [Parameter()]
        [ValidateSet('Letter', 'A4')]
        [string]$PageSize = 'Letter',

        [Parameter()]
        [Alias('SlideWidth')]
        [ValidateRange(1, [int]::MaxValue)]
        [int]$TerminalWidth = 100,

        [Parameter()]
        [Alias('SlideHeight')]
        [ValidateRange(1, [int]::MaxValue)]
        [int]$TerminalHeight = 30,

        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [ValidateScript({ $_ -match '^\s*(?:\d+(?:\.\d+)?|\.\d+)\s*(?:in|mm|pt)\s*$' })]
        [string]$Margin = '0.5in',

        [Parameter()]
        [switch]$PrintFriendly,

        [Parameter()]
        [Alias('IncludeNotes')]
        [switch]$IncludeSpeakerNotes,

        [Parameter()]
        [switch]$AllowSmallNotes,

        [Parameter()]
        [switch]$PassThru
    )

    process {
        Assert-DeckPdfMargin -PageSize $PageSize -Margin $Margin -IncludeSpeakerNotes:$IncludeSpeakerNotes
        $sourceUri = $null
        $isWebSource = [System.Uri]::TryCreate($Path, [System.UriKind]::Absolute, [ref]$sourceUri) -and
            $sourceUri.Scheme -in @('http', 'https')
        if ($isWebSource) {
            $sourcePath = $sourceUri.AbsoluteUri
            $lastSegment = [System.Uri]::UnescapeDataString($sourceUri.Segments[-1]).TrimEnd('/')
            $sourceBaseName = [System.IO.Path]::GetFileNameWithoutExtension($lastSegment)
        } else {
            $sourcePath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
            $sourceBaseName = [System.IO.Path]::GetFileNameWithoutExtension($sourcePath)
        }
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

        $temporarySource = $null
        $temporaryHtml = $null
        $temporaryPdf = $null
        $errorId = 'DeckOutputWriteFailed'
        $errorCategory = [System.Management.Automation.ErrorCategory]::WriteError
        try {
            $outputDirectory = [System.IO.Path]::GetDirectoryName($outputFile)
            $null = [System.IO.Directory]::CreateDirectory($outputDirectory)
            $sourceFile = $sourcePath
            $errorId = 'DeckSourceReadFailed'
            $errorCategory = [System.Management.Automation.ErrorCategory]::ReadError
            if ($isWebSource) {
                Write-Verbose "Downloading Markdown from $sourcePath"
                $errorId = 'DeckSourceDownloadFailed'
                $temporarySource = Join-Path ([System.IO.Path]::GetTempPath()) "deck-$([guid]::NewGuid().ToString('N')).md"
                $webClient = [System.Net.WebClient]::new()
                try {
                    $webClient.DownloadFile($sourcePath, $temporarySource)
                } finally {
                    $webClient.Dispose()
                }
                $sourceFile = $temporarySource
                $errorId = 'DeckSourceReadFailed'
            } elseif (-not [System.IO.File]::Exists($sourcePath)) {
                throw [System.IO.FileNotFoundException]::new("Presentation source '$sourcePath' was not found.", $sourcePath)
            }
            $presentation = ConvertFrom-DeckMarkdown -Path $sourceFile
            $errorId = 'DeckPdfExportFailed'
            $errorCategory = [System.Management.Automation.ErrorCategory]::WriteError
            $semanticSlides = [System.Collections.Generic.List[object]]::new()
            foreach ($slide in $presentation.Slides) {
                if ($slide.IsBlank -and (-not $IncludeSpeakerNotes.IsPresent -or [string]::IsNullOrWhiteSpace($slide.Notes))) { continue }
                $slideSettings = $presentation.Settings.Clone()
                if ($slide.Overrides) {
                    foreach ($key in $slide.Overrides.Keys) { $slideSettings[$key] = $slide.Overrides[$key] }
                }
                if ($slide.IsBlank) {
                    $semantic = [PSCustomObject]@{ Type = 'Blank'; Blocks = [object[]]@() }
                } else {
                    Add-Member -InputObject $slide -NotePropertyName 'SourceFile' -NotePropertyValue $sourcePath -Force
                    $semantic = ConvertTo-DeckSemanticSlide -Slide $slide -VisibleBullets ([int]::MaxValue) -Settings $slideSettings
                }
                Add-Member -InputObject $semantic -NotePropertyName 'Notes' -NotePropertyValue $slide.Notes -Force
                Add-Member -InputObject $semantic -NotePropertyName 'Settings' -NotePropertyValue $slideSettings -Force
                [void]$semanticSlides.Add($semantic)
            }
            if ($semanticSlides.Count -eq 0) {
                throw [System.IO.InvalidDataException]::new('The presentation has no slides to export.')
            }

            $htmlSettings = $presentation.Settings.Clone()
            $htmlSettings.fadeBullets = $false
            $html = ConvertTo-DeckSemanticHtml -SemanticSlides $semanticSlides.ToArray() -Settings $htmlSettings -PageSize $PageSize -TerminalWidth $TerminalWidth -TerminalHeight $TerminalHeight -Margin $Margin -PrintFriendly:$PrintFriendly -IncludeSpeakerNotes:$IncludeSpeakerNotes
            $temporaryHtml = Join-Path ([System.IO.Path]::GetTempPath()) "deck-$([guid]::NewGuid().ToString('N')).html"
            $temporaryPdf = Join-Path $outputDirectory ".deck-$([guid]::NewGuid().ToString('N')).pdf"
            [System.IO.File]::WriteAllText($temporaryHtml, $html, [System.Text.UTF8Encoding]::new($false))
            if ($IncludeSpeakerNotes.IsPresent) {
                $notesFontSize = Measure-DeckPdfNotesFontSize -HtmlPath $temporaryHtml
                Write-Verbose "Document-wide speaker notes size: $notesFontSize pt"
                if ($notesFontSize -lt 4) {
                    throw [System.IO.InvalidDataException]::new("Speaker notes require $notesFontSize pt text; PDF export requires at least 4 pt.")
                }
                if ($notesFontSize -lt 8 -and -not $AllowSmallNotes.IsPresent) {
                    Write-Warning "Speaker notes require $notesFontSize pt text, below the recommended 8 pt minimum."
                    $choices = [System.Management.Automation.Host.ChoiceDescription[]]@(
                        [System.Management.Automation.Host.ChoiceDescription]::new('&Yes', 'Export with small speaker notes.'),
                        [System.Management.Automation.Host.ChoiceDescription]::new('&No', 'Cancel PDF export.')
                    )
                    try {
                        $choice = $Host.UI.PromptForChoice('Small speaker notes', "Export with $notesFontSize pt speaker notes?", $choices, 1)
                    } catch {
                        throw [System.InvalidOperationException]::new("Speaker notes require $notesFontSize pt text. Interactive approval or AllowSmallNotes is required below 8 pt.", $_.Exception)
                    }
                    if ($choice -ne 0) {
                        throw [System.OperationCanceledException]::new('PDF export cancelled because small speaker notes were not approved.')
                    }
                }
            }
            Export-DeckPdfDocument -HtmlPath $temporaryHtml -OutputPath $temporaryPdf
            $errorId = 'DeckOutputWriteFailed'
            [System.IO.File]::Move($temporaryPdf, $outputFile, $Force.IsPresent)
            $temporaryPdf = $null

            if ($PassThru.IsPresent) {
                Get-Item -LiteralPath $outputFile
            }
        } catch {
            $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                $_.Exception,
                $errorId,
                $errorCategory,
                $sourcePath
            )
            $PSCmdlet.WriteError($errorRecord)
        } finally {
            foreach ($temporaryFile in @($temporarySource, $temporaryHtml, $temporaryPdf)) {
                if ($temporaryFile -and [System.IO.File]::Exists($temporaryFile)) {
                    Remove-Item -LiteralPath $temporaryFile -Force -ErrorAction SilentlyContinue
                }
            }
        }
    }
}
