function Show-Deck {
    <#
    .SYNOPSIS
        Displays a Markdown file as an interactive terminal presentation.

    .DESCRIPTION
        Converts a Markdown file into a live terminal-based presentation with rich
        formatting, colors, and ASCII art powered by TextMate, PwshSpectreConsole,
        and Spectre.Console.

        Supports multiple slide types including title slides (# heading), section slides
        (## heading), content slides (### heading with body), multi-column layouts (|||
        delimiter), and image slides (text + image side-by-side).

        Presentations are customized with an optional YAML frontmatter block at the top
        of the Markdown file, setting colors, fonts, border style, pagination, and
        auto-advance timing. Any slide can override global settings with HTML comments
        in the slide body:

            <!-- paginationStyle: dots -->
            <!-- border: cyan -->
            <!-- h1: PressStart2P -->
            <!-- autoAdvance: 500 -->

        Navigate through slides using arrow keys, space, enter, or vim-style keys.
        Progressive bullets (*) are revealed one at a time with each forward keypress
        and un-revealed one at a time when navigating backward. Static bullets (-)
        appear all at once.

        Presentations can be loaded from local files or directly from web URLs for
        instant sharing and viewing.

        Add presenter-only speaker notes with one or more case-insensitive
        <!-- [NOTES] ... --> comments. Multiline blocks are combined in source order
        and removed from audience content. Notes-looking comments inside fenced or
        inline code remain audience content. A notes-only section is skipped unless
        <!-- intentionally blank --> keeps an audience-blank slide with notes.

    .PARAMETER Path
        Path or URL to the Markdown file containing the presentation.
        Supports both local file paths and web URLs (http/https).

        Local paths can be relative or absolute. Web URLs are downloaded to a
        temporary file before rendering.

    .PARAMETER Strict
        Enable strict validation mode. Before starting the presentation, validates:
        - Content height doesn't exceed terminal viewport
        - All referenced local image files exist
        - Figlet text renders within available space

        Reports all validation errors and prevents presentation from starting if
        issues are found. Useful for testing presentations before delivering them.

        Note: web image URLs (http/https) are not validated. Only local file paths
        are checked for existence.
    .PARAMETER StartSlide
        Slide number to start the presentation from. Valid range is 1 to the total
        number of slides in the presentation. Defaults to 1 (the first slide).

        Values of 0 reset to slide 1. Values greater than the total slide count produce
        a terminating validation error before presenter endpoint creation.

    .PARAMETER PresenterMode
        Starts presenter view with speaker notes and prints the exact audience command.
        Requires Path and accepts Strict and StartSlide. Requires an interactive 77x17
        terminal with ANSI cursor control and clearing, UTF-8 and box drawing, and
        Spectre.Console-compatible rendering. Exactly 77x17 is valid.

    .PARAMETER AudienceMode
        Connects a read-only audience to an existing presenter. Requires SessionId and
        Endpoint and rejects Path, Strict, and StartSlide. Navigation, help, and
        scrolling input are ignored; only local exit is accepted. Rerun the original
        printed command to reconnect after a disconnect while the presenter remains active.

    .PARAMETER SessionId
        Opaque presenter session identifier used only with AudienceMode.

    .PARAMETER Endpoint
        Opaque presenter named-pipe endpoint used only with AudienceMode.
    .EXAMPLE
        Show-Deck -Path ./presentation.md -PresenterMode

        Starts presenter view and prints the command for a second audience terminal.

    .EXAMPLE
        Show-Deck -AudienceMode -SessionId 'abc123' -Endpoint '/tmp/deck-abc/p.sock'

        Connects a read-only audience using the exact values printed by the presenter.

    .EXAMPLE
        Show-Deck -Path ./presentation.md

        Displays the presentation from the specified Markdown file with default settings.

    .EXAMPLE
        Show-Deck -Path ./presentation.md -Strict

        Validates the presentation before starting. Checks that all content fits
        within the terminal viewport and all image files exist.

    .EXAMPLE
        Show-Deck -Path ./presentation.md -StartSlide 3

        Starts the presentation from the specified slide number.

    .OUTPUTS
        None. Displays an interactive presentation directly in the terminal.

    .NOTES
        Navigation:
        - Forward:  Right, Down, Space, Enter, n, Page Down
        - Backward: Left, Up, Backspace, p, Page Up
        - Exit:     Escape, q, Ctrl+C
        - Help:     ?

        On the first slide a "[press ? for help]" hint is shown in place of pagination.
        After the last slide an "End of Deck" screen is displayed. Press any backward
        key to return to the last slide; press Escape, q, or Ctrl+C to exit.

        Presenter View:
        Start with Show-Deck -Path ./presentation.md -PresenterMode, then run the exact
        printed Show-Deck -AudienceMode command in a second terminal and enter the
        displayed four-digit code. Session and endpoint values are resolved locally. A presenter restart
        creates new values.

        Both processes must use the same OS user. On Windows, their elevation must match.
        Matching non-elevated processes do not require elevation. Communication is local
        only and does not protect against malicious processes running as the same user.

        Presenter navigation uses the ordinary forward, backward, help, and exit keys.
        Only speaker notes scroll: j/k by line, J/K by page, and g/G for top/bottom.
        Notes reset on slide changes and survive bullet-only changes, help, and End of Deck.
        Help and End of Deck are presenter-only; the audience retains its current slide.

        If the audience disconnects, rerun the same command while the presenter remains
        active. Reconnect receives the sanitized deck and current absolute state. A second
        simultaneous audience is rejected without disrupting the active audience.

        Below 77x17, the presenter warns but keeps navigation, auto-advance, the listener,
        and the audience connection alive. A viable resize restores the current view.
        Synchronized output mode 2026 is optional. Audience dimensions are independent
        and have no presenter minimum.

        Presenter exit disconnects the audience and removes only Deck-owned endpoints and
        temporary sources. The audience never deletes presenter endpoints or sources.
        Forced termination can leave stale paths that later Deck processes do not reclaim.

        On macOS, Ctrl+C during audience startup in a pwsh -Command host has an accepted
        host edge-case failure. Use q or Escape for startup cancellation. Deck does not
        force process exit or add a Deck-specific exit-code workaround.

        Ordinary Show-Deck behavior is unchanged when neither presenter nor audience mode
        is selected. See docs/presenter-view.md for the complete guide and release status.

        Bullet Behavior:
        - Progressive (*): each forward keypress reveals one bullet; each backward
          keypress un-reveals one. Supported in content, image, and multi-column slides.
        - Static (-): all bullets visible immediately on slide entry.

        Intentionally Blank Slides:
        A slide containing only <!-- intentionally blank --> renders with no content,
        heading, or pagination.

        Requirements:
        - PowerShell 7.4 or later
        - TextMate module (auto-installed if missing; transitively loads PwshSpectreConsole)

        Frontmatter Settings (YAML block at top of file, all keys optional):

          background      color name or hex
          foreground      color name or hex
          border          color name or hex
          borderStyle     rounded | square | double | heavy | none
          pagination      true | false
          paginationStyle minimal | fraction | text | progress | dots
          h1              figlet font name (aliases: titleFont, h1Font)
          h2              figlet font name (aliases: sectionFont, h2Font)
          h3              figlet font name (aliases: headerFont, h3Font)
          h1Color         color name or hex (aliases: titleColor, h1FontColor)
          h2Color         color name or hex (aliases: sectionColor, h2FontColor)
          h3Color         color name or hex (aliases: headerColor, h3FontColor)
          autoAdvance     milliseconds before auto-advancing to next state (0 = disabled)

        Auto-Advance:
        Set autoAdvance in frontmatter for a global timer (in milliseconds). Each tick
        fires a 'Next' action: reveals one progressive bullet, or advances the slide if
        all bullets are already visible. The timer resets after every state change.
        Set to 0 (default) to disable. Useful for kiosk displays and fade simulations.

        Per-Slide Overrides:
        HTML comments in a slide body override global frontmatter for that slide only.
        Supported keys: pagination, paginationStyle, h1, h2, h3, h1Color, h2Color,
        h3Color, border, borderStyle, autoAdvance.

        Slide Types:
        - Title:        Single # heading, no body (large centered figlet text)
        - Section:      Single ## heading, no body (medium centered figlet text)
        - Content:      #, ##, or ### heading with body content, or body only
        - Multi-column: Content split with ||| delimiter (delimiter must be on own line)
        - Image:        Text content with ![alt](path) image reference

    .LINK
        https://github.com/jakehildreth/Deck

    .LINK
        https://github.com/trackd/TextMate

    .LINK
        https://spectreconsole.net

    .LINK
        https://github.com/ShaunLawrie/PwshSpectreConsole
    #>
    [CmdletBinding(DefaultParameterSetName = 'Ordinary', SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
    [OutputType([void], ParameterSetName = 'Ordinary')]
    [OutputType([void], ParameterSetName = 'Presenter')]
    [OutputType([void], ParameterSetName = 'Audience')]
    param(
        [Parameter(
            Mandatory = $true, Position = 0, ParameterSetName = 'Ordinary',
            HelpMessage = 'Local path or web URL to the Markdown file for the presentation')]
        [Parameter(Mandatory = $true, Position = 0, ParameterSetName = 'Presenter')]
        [ValidateScript({
            if ($_ -match '^https?://') {
                # Web URL - just validate format
                $true
            } else {
                # Local path - validate file exists
                Test-Path $_ -PathType Leaf
            }
        })]
        [string]$Path,

        [Parameter(
            Mandatory = $true, ParameterSetName = 'Presenter',
            HelpMessage = 'Start a presenter session and print the audience connection command')]
        [switch]$PresenterMode,

        [Parameter(
            Mandatory = $true, ParameterSetName = 'Audience',
            HelpMessage = 'Connect to a presenter as a read-only audience')]
        [switch]$AudienceMode,

        [Parameter(ParameterSetName = 'Audience', HelpMessage="Opaque presenter session identifier")]
        [ValidateNotNullOrEmpty()]
        [string]$SessionId,

        [Parameter(ParameterSetName = 'Audience', HelpMessage="Opaque presenter named-pipe endpoint")]
        [ValidateNotNullOrEmpty()]
        [string]$Endpoint,

        [Parameter(
            ParameterSetName = 'Ordinary',
            HelpMessage = 'Enable strict validation mode to check slide content fits viewport and ' +
                'all images exist before starting')]
        [Parameter(ParameterSetName = 'Presenter')]
        [switch]$Strict,

        [Parameter(
            ParameterSetName = 'Ordinary',
            HelpMessage = 'Specify a slide number to jump to that slide on startup')]
        [Parameter(ParameterSetName = 'Presenter')]
        [ValidateScript({ $_ -ge 0 })]
        [int]$StartSlide = 1
    )

    begin {
        Write-Verbose "Starting presentation from: $Path at slide $StartSlide with strict mode: $Strict"
    }

    process {
        Import-DeckDependency

        try {
            if ($AudienceMode.IsPresent) {
                $hasSessionId = $PSBoundParameters.ContainsKey('SessionId')
                $hasEndpoint = $PSBoundParameters.ContainsKey('Endpoint')
                if ($hasSessionId -ne $hasEndpoint) {
                    $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                        [System.ArgumentException]::new('SessionId and Endpoint must be supplied together.'),
                        'DeckAudienceConnectionParametersIncomplete',
                        [System.Management.Automation.ErrorCategory]::InvalidArgument,
                        $PSBoundParameters
                    )
                    $PSCmdlet.ThrowTerminatingError($errorRecord)
                }
                if (-not $hasSessionId) {
                    $pairingCode = Read-DeckPairingCode
                    if ($pairingCode -notmatch '^\d{4}$') {
                        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                            [System.ArgumentException]::new(
                                'The presenter code must contain exactly four digits.'),
                            'DeckPairingCodeInvalid',
                            [System.Management.Automation.ErrorCategory]::InvalidArgument,
                            $pairingCode
                        )
                        $PSCmdlet.ThrowTerminatingError($errorRecord)
                    }
                    $discovery = Resolve-DeckDiscovery -PairingCode $pairingCode
                    $SessionId = $discovery.SessionId
                    $Endpoint = $discovery.Endpoint
                }
                if ($PSCmdlet.ShouldProcess($Endpoint, 'Connect to the Deck presenter as a read-only audience')) {
                    Start-DeckAudience -SessionId $SessionId -Endpoint $Endpoint
                }
                return
            }

            # Handle web URLs by downloading to temp file
            $pathToLoad = $Path
            $tempFile = $null
            $originalTempFile = $null
            $cleanupTemporarySources = {
                if ($PresenterMode.IsPresent) {
                    foreach ($temporarySource in @($tempFile, $originalTempFile)) {
                        if ([string]::IsNullOrEmpty($temporarySource) -or
                            -not [System.IO.File]::Exists($temporarySource)) {
                            continue
                        }
                        try {
                            Write-Verbose "Cleaning up temporary file: $temporarySource"
                            Remove-Item -LiteralPath $temporarySource -Force -ErrorAction Stop
                        } catch {
                            $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                                [System.InvalidOperationException]::new(
                                    ("Failed to clean up Deck temporary source ${temporarySource}: " +
                                        $_.Exception.Message),
                                    $_.Exception),
                                'DeckTemporarySourceCleanupFailed',
                                [System.Management.Automation.ErrorCategory]::InvalidOperation,
                                $temporarySource
                            )
                            $PSCmdlet.WriteError($errorRecord)
                        }
                    }
                } elseif ($tempFile -and (Test-Path $tempFile)) {
                    Write-Verbose "Cleaning up temporary file: $tempFile"
                    Remove-Item -LiteralPath $tempFile -Force -ErrorAction SilentlyContinue
                }
            }

            if ($Path -match '^https?://') {
                if ($WhatIfPreference) {
                    $operation = if ($PresenterMode.IsPresent) {
                        'Create Deck presenter session and wait for an audience'
                    } else {
                        'Present Deck in the current terminal'
                    }
                    $null = $PSCmdlet.ShouldProcess($Path, $operation)
                    return
                }

                Write-Verbose "Downloading markdown from web URL: $Path"
                try {
                    $originalTempFile = [System.IO.Path]::GetTempFileName()
                    $tempFile = [System.IO.Path]::ChangeExtension($originalTempFile, '.md')

                    $webClient = [System.Net.WebClient]::new()
                    try {
                        $webClient.DownloadFile($Path, $tempFile)
                    } finally {
                        $webClient.Dispose()
                    }

                    $pathToLoad = $tempFile
                    Write-Verbose "Downloaded to temporary file: $tempFile"
                } catch {
                    & $cleanupTemporarySources
                    $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                        [System.InvalidOperationException]::new(
                            "Failed to download markdown from URL: $_", $_.Exception),
                        'DeckMarkdownDownloadFailed',
                        [System.Management.Automation.ErrorCategory]::InvalidOperation,
                        $Path
                    )
                    $PSCmdlet.ThrowTerminatingError($errorRecord)
                }
            }

            $presentation = ConvertFrom-DeckMarkdown -Path $pathToLoad
            Write-Verbose "Loaded $($presentation.Slides.Count) slides"

            # Fail fast if StartSlide is out of range now that the slide count is known
            if ($StartSlide -gt $presentation.Slides.Count) {
                $exception = [System.ArgumentOutOfRangeException]::new(
                    'StartSlide',
                    $StartSlide,
                    ("StartSlide $StartSlide is out of range. The presentation has " +
                        "$($presentation.Slides.Count) slide(s). " +
                        "Valid range is 1 to $($presentation.Slides.Count).")
                )
                $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                    $exception,
                    'StartSlideOutOfRange',
                    [System.Management.Automation.ErrorCategory]::InvalidArgument,
                    $Path
                )
                $PSCmdlet.ThrowTerminatingError($errorRecord)
            }

            if ($PresenterMode.IsPresent) {
                Test-DeckPresenterCapability
            }

            # Pre-validate image slide content heights (only in Strict mode)
            if ($Strict.IsPresent) {
                $windowWidth = $Host.UI.RawUI.WindowSize.Width
                $windowHeight = $Host.UI.RawUI.WindowSize.Height - 1
                $contentWidth = [math]::Floor($windowWidth * 0.6)
                $validationErrors = [System.Collections.Generic.List[string]]::new()
                $newStrictFiglet = {
                    param([string]$Text, [int]$HeadingLevel, [hashtable]$Settings, [switch]$Section)

                    $fontParameters = @{
                        HeadingLevel = $HeadingLevel
                        Settings = $Settings
                        Section = $Section
                    }
                    $fontPath = Resolve-DeckHeadingFont @fontParameters
                    $figletParameters = @{ Text = $Text; Justification = 'Center' }
                    if ($fontPath) {
                        $figletParameters['FontPath'] = $fontPath
                    }
                    New-FigletText @figletParameters
                }

                for ($i = 0; $i -lt $presentation.Slides.Count; $i++) {
                    $slide = $presentation.Slides[$i]
                    $slideNum = $i + 1
                    $slideSettings = $presentation.Settings.Clone()
                    if ($slide.PSObject.Properties['Overrides'] -and $slide.Overrides) {
                        foreach ($key in $slide.Overrides.Keys) {
                            $slideSettings[$key] = $slide.Overrides[$key]
                            Write-Verbose "  Applied override: $key = $($slide.Overrides[$key])"
                        }
                    }

                    # Detect slide type and validate
                    if ($slide.Content -match '^\s*#\s+.+$' -and $slide.Content -notmatch '\n[^#]') {
                        # Title slide - validate figlet height
                        $titleMatch = [regex]::Match(
                            $slide.Content, '^\s*#\s+(.+?)$',
                            [System.Text.RegularExpressions.RegexOptions]::Multiline)
                        if ($titleMatch.Success) {
                            $titleText = $titleMatch.Groups[1].Value.Trim()
                            $figlet = & $newStrictFiglet -Text $titleText -HeadingLevel 1 -Settings $slideSettings

                            $testSize = Get-SpectreRenderableSize -Renderable $figlet -ContainerWidth $windowWidth
                            if ($testSize.Height -gt $windowHeight - 4) {
                                $validationErrors.Add(
                                    "Slide #${slideNum} (Title): Content height ($($testSize.Height)) " +
                                    "exceeds viewport height ($windowHeight)")
                            }
                        }
                    } elseif ($slide.Content -match '^\s*##\s+.+$' -and $slide.Content -notmatch '\n[^#]') {
                        # Section slide - validate figlet height
                        $sectionMatch = [regex]::Match(
                            $slide.Content, '^\s*##\s+(.+?)$',
                            [System.Text.RegularExpressions.RegexOptions]::Multiline)
                        if ($sectionMatch.Success) {
                            $sectionText = $sectionMatch.Groups[1].Value.Trim()
                            $figletParameters = @{
                                Text = $sectionText
                                HeadingLevel = 2
                                Settings = $slideSettings
                                Section = $true
                            }
                            $figlet = & $newStrictFiglet @figletParameters

                            $testSize = Get-SpectreRenderableSize -Renderable $figlet -ContainerWidth $windowWidth
                            if ($testSize.Height -gt $windowHeight - 4) {
                                $validationErrors.Add(
                                    "Slide #${slideNum} (Section): Content height ($($testSize.Height)) " +
                                    "exceeds viewport height ($windowHeight)")
                            }
                        }
                    } elseif ($slide.Content -match '\|\|\|') {
                        # Multi-column slide - basic check (harder to validate precisely)
                        $columns = $slide.Content -split '\|\|\|'
                        foreach ($col in $columns) {
                            $convertedLines = ($col.Trim() -split "`r?`n") |
                                ForEach-Object { ConvertTo-SpectreMarkup -Text $_ }
                            $testText = [Spectre.Console.Markup]::new(($convertedLines -join "`n"))
                            $columnWidth = [math]::Floor($windowWidth / $columns.Count)
                            $sizeParameters = @{
                                Renderable = $testText
                                ContainerWidth = $columnWidth
                            }
                            $testSize = Get-SpectreRenderableSize @sizeParameters
                            if ($testSize.Height -gt $windowHeight - 4) {
                                $validationErrors.Add(
                                    "Slide #${slideNum} (Multi-column): Column content exceeds viewport " +
                                    "height ($windowHeight)")
                                break
                            }
                        }
                    } elseif ($slide.Content -match '!\[[^\]]*\]\([^)]+\)' -and
                        ($slide.Content -replace '!\[[^\]]*\]\([^)]+\)', '').Trim().Length -gt 0) {
                        # Image slide validation
                        $imagePattern = '!\[([^\]]*)\]\(([^)]+)\)'
                        $imageMatch = [regex]::Match($slide.Content, $imagePattern)
                        $imagePath = $imageMatch.Groups[2].Value

                        # Check if the image is inside a code fence (skip validation for example code)
                        $codeBlockPattern = '(?s)```(\w+)?\r?\n(.*?)\r?\n```'
                        $isInCodeBlock = $false
                        foreach ($codeMatch in [regex]::Matches($slide.Content, $codeBlockPattern)) {
                            if ($imageMatch.Index -ge $codeMatch.Index -and
                                $imageMatch.Index -lt ($codeMatch.Index + $codeMatch.Length)) {
                                $isInCodeBlock = $true
                                break
                            }
                        }

                        # Check if image file exists (skip for web URLs and code examples)
                        if (-not $isInCodeBlock) {
                            $isWebUrl = $imagePath -match '^https?://'
                            if (-not $isWebUrl) {
                                $imagePathResolved = $imagePath
                                if (-not [System.IO.Path]::IsPathRooted($imagePath)) {
                                    $markdownDir = Split-Path -Parent $Path
                                    $imagePathResolved = Join-Path -Path $markdownDir -ChildPath $imagePath
                                }

                                if (-not (Test-Path $imagePathResolved)) {
                                    $validationErrors.Add(
                                        "Slide #${slideNum} (Image): Image file not found: $imagePath")
                                }
                            }
                        }

                        $textContent = $slide.Content.Remove($imageMatch.Index, $imageMatch.Length).Trim()

                        $hasHeader = $textContent -match '^###\s+(.+?)(?:\r?\n|$)'
                        $headerText = if ($hasHeader) { $Matches[1].Trim() } else { $null }
                        $bodyContent = if ($hasHeader) {
                            $textContent -replace '^###\s+.+?(\r?\n|$)', ''
                        } else {
                            $textContent
                        }
                        $bodyContent = $bodyContent.Trim()

                        if ($hasHeader -or $bodyContent) {
                            $testRenderables = [System.Collections.Generic.List[object]]::new()

                            if ($hasHeader) {
                                $miniFontPath = Join-Path -Path $PSScriptRoot -ChildPath '../Fonts/mini.flf'
                                if (Test-Path $miniFontPath) {
                                    $font = [Spectre.Console.FigletFont]::Load($miniFontPath)
                                    $testFiglet = [Spectre.Console.FigletText]::new($font, $headerText)
                                } else {
                                    $testFiglet = [Spectre.Console.FigletText]::new($headerText)
                                }
                                $testFiglet.Justification = [Spectre.Console.Justify]::Left
                                $testRenderables.Add($testFiglet)
                            }

                            if ($bodyContent) {
                                $convertedLines = ($bodyContent -split "`r?`n") |
                                    ForEach-Object { ConvertTo-SpectreMarkup -Text $_ }
                                $testMarkup = [Spectre.Console.Markup]::new(($convertedLines -join "`n"))
                                $testRenderables.Add($testMarkup)
                            }

                            $testRows = [Spectre.Console.Rows]::new([object[]]$testRenderables.ToArray())
                            $testPanel = [Spectre.Console.Panel]::new($testRows)
                            $testPanel.Padding = [Spectre.Console.Padding]::new(4, 1, 4, 1)

                            $sizeParameters = @{
                                Renderable = $testPanel
                                ContainerWidth = $contentWidth
                            }
                            $testSize = Get-SpectreRenderableSize @sizeParameters

                            if ($testSize.Height -gt $windowHeight) {
                                $validationErrors.Add(
                                    "Slide #${slideNum} (Image): Content height ($($testSize.Height)) " +
                                    "exceeds viewport height ($windowHeight)")
                            }
                        }
                    } else {
                        # Content slide validation
                        $testRenderables = [System.Collections.Generic.List[object]]::new()

                        # Check for header
                        if ($slide.Content -match '^(#{1,3})\s+(.+?)(?:\r?\n|$)') {
                            $headingLevel = $Matches[1].Length
                            $headerText = $Matches[2].Trim()
                            $figletParameters = @{
                                Text = $headerText
                                HeadingLevel = $headingLevel
                                Settings = $slideSettings
                            }
                            $testFiglet = & $newStrictFiglet @figletParameters
                            $testRenderables.Add($testFiglet)

                            $bodyContent = $slide.Content -replace '^#{1,3}\s+.+?(\r?\n|$)', ''
                        } else {
                            $bodyContent = $slide.Content
                        }

                        if ($bodyContent.Trim()) {
                            $convertedLines = ($bodyContent.Trim() -split "`r?`n") |
                                ForEach-Object { ConvertTo-SpectreMarkup -Text $_ }
                            $testMarkup = [Spectre.Console.Markup]::new(($convertedLines -join "`n"))
                            $testRenderables.Add($testMarkup)
                        }

                        if ($testRenderables.Count -gt 0) {
                            $testRows = [Spectre.Console.Rows]::new([object[]]$testRenderables.ToArray())
                            $testPanel = [Spectre.Console.Panel]::new($testRows)
                            $testPanel.Padding = [Spectre.Console.Padding]::new(4, 1, 4, 1)

                            $sizeParameters = @{
                                Renderable = $testPanel
                                ContainerWidth = $windowWidth - 8
                            }
                            $testSize = Get-SpectreRenderableSize @sizeParameters

                            if ($testSize.Height -gt $windowHeight) {
                                $validationErrors.Add(
                                    "Slide #${slideNum} (Content): Content height ($($testSize.Height)) " +
                                    "exceeds viewport height ($windowHeight)")
                            }
                        }
                    }
                }

                # If there are validation errors, fail with a detailed report
                if ($validationErrors.Count -gt 0) {
                    $errorReport = "Strict mode validation failed with $($validationErrors.Count) error(s):`n"
                    foreach ($err in $validationErrors) {
                        $errorReport += "  - $err`n"
                    }
                    $exception = [System.InvalidOperationException]::new($errorReport)
                    $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                        $exception,
                        'StrictModeValidationFailed',
                        [System.Management.Automation.ErrorCategory]::InvalidData,
                        $Path
                    )
                    $PSCmdlet.ThrowTerminatingError($errorRecord)
                }
            }

            if ($PresenterMode.IsPresent) {
                if ($PSCmdlet.ShouldProcess(
                    $presentation.SourcePath, 'Create Deck presenter session and wait for an audience')) {
                    Start-DeckPresenter -Presentation $presentation -StartSlide $StartSlide
                }
                return
            }

            if (-not $PSCmdlet.ShouldProcess($presentation.SourcePath, 'Present Deck in the current terminal')) {
                return
            }

            Write-Host "`e[?25l" -NoNewline

            $currentSlide   = if ($StartSlide -gt 0 -and $StartSlide -le $presentation.Slides.Count) {
                $StartSlide - 1
            } else {
                0
            }
            $totalSlides    = $presentation.Slides.Count
            $shouldExit     = $false
            $visibleBullets = @{}
            $visibleBullets[$currentSlide] = 0
            $windowWidth    = $Host.UI.RawUI.WindowSize.Width
            $windowHeight   = $Host.UI.RawUI.WindowSize.Height - 1
            $useSyncOutput  = Get-TerminalSyncSupport

                while ($true) {
                    # On sync-capable terminals wrap the entire clear+render in synchronized
                    # output mode so the blank pass and new slide are flushed atomically.
                    # The blank-loop itself is preserved unchanged since it reliably clears
                    # every cell and prevents leftover artifacts on all terminal emulators.
                    if ($useSyncOutput) { Write-Host "`e[?2026h" -NoNewline }
                    Write-Host "`e[H" -NoNewline
                    for ($i = 0; $i -lt $windowHeight; $i++) {
                        Write-Host (' ' * $windowWidth)
                    }
                    Write-Host "`e[H" -NoNewline

                $slide = $presentation.Slides[$currentSlide]

                # Merge slide-specific overrides with presentation settings
                $slideSettings = $presentation.Settings.Clone()
                if ($slide.PSObject.Properties['Overrides'] -and $slide.Overrides) {
                    foreach ($key in $slide.Overrides.Keys) {
                        $slideSettings[$key] = $slide.Overrides[$key]
                        Write-Verbose "  Applied override: $key = $($slide.Overrides[$key])"
                    }
                }

                $slideParameters = @{
                    Slide = $slide
                    Settings = $slideSettings
                    VisibleBullets = $visibleBullets[$currentSlide]
                    CurrentSlide = $currentSlide + 1
                    TotalSlides = $totalSlides
                    IsFirstSlide = $currentSlide -eq 0
                    SourceFile = $presentation.SourcePath
                }
                Show-DeckSlide @slideParameters

                if ($useSyncOutput) { Write-Host "`e[?2026l" -NoNewline }

                # Get user input — poll so auto-advance timer can fire
                $autoAdvanceMs = [int]$slideSettings.autoAdvance
                $slideInput = Wait-DeckSlideAction -AutoAdvanceMilliseconds $autoAdvanceMs
                $key = $slideInput.Key
                $action = $slideInput.Action

                # Handle help key
                if ($null -ne $key -and $key.Character -eq '?') {
                    Write-Host "$([char]27)[H" -NoNewline

                    # Get terminal dimensions
                    $windowHeight = $Host.UI.RawUI.WindowSize.Height
                    $windowWidth = $Host.UI.RawUI.WindowSize.Width

                    # Create help table with keys as cells
                    $helpData = @(
                        [PSCustomObject]@{ Forward = "Right"; Backward = "Left"; Exit = "Esc"; Help = "?" }
                        [PSCustomObject]@{ Forward = "Down"; Backward = "Up"; Exit = "q"; Help = "" }
                        [PSCustomObject]@{ Forward = "Space"; Backward = "Backspace"; Exit = "Ctrl+C"; Help = "" }
                        [PSCustomObject]@{ Forward = "Enter"; Backward = "p"; Exit = ""; Help = "" }
                        [PSCustomObject]@{ Forward = "n"; Backward = "PgUp"; Exit = ""; Help = "" }
                        [PSCustomObject]@{ Forward = "PgDn"; Backward = ""; Exit = ""; Help = "" }
                    )

                    $properties = @(
                        @{ Name = "Forward"; Expression = { $_.Forward }; Alignment = "Center" }
                        @{ Name = "Backward"; Expression = { $_.Backward }; Alignment = "Center" }
                        @{ Name = "Exit"; Expression = { $_.Exit }; Alignment = "Center" }
                        @{ Name = "Help"; Expression = { $_.Help }; Alignment = "Center" }
                    )

                    # Render table and prompt to strings to measure height
                    $tableRenderable = $helpData |
                        Format-SpectreTable -Property $properties -Border Rounded -Title "Navigation Controls" |
                        Format-SpectreAligned -HorizontalAlignment Center
                    $promptRenderable = "`n[dim]Press any key to return to Deck...[/]" |
                        Format-SpectreAligned -HorizontalAlignment Center
                    $combinedRenderable = @($tableRenderable, $promptRenderable) |
                        Format-SpectreRows

                    # Get the rendered size
                    $sizeParameters = @{
                        Renderable = $combinedRenderable
                        ContainerWidth = $windowWidth
                    }
                    $renderSize = Get-SpectreRenderableSize @sizeParameters
                    $contentHeight = $renderSize.Height

                    # Calculate vertical padding for centering
                    $topPadding = [math]::Max(0, [math]::Floor(($windowHeight - $contentHeight) / 2))

                    if ($useSyncOutput) { Write-Host "`e[?2026h" -NoNewline }
                    for ($i = 0; $i -lt $windowHeight; $i++) {
                        Write-Host (" " * $windowWidth)
                    }

                    # Move cursor back to top and render centered content
                    Write-Host "`e[H" -NoNewline

                    # Add blank lines for vertical centering
                    Write-Host ("`n" * $topPadding) -NoNewline

                    # Output the help content
                    $combinedRenderable |
                        Out-SpectreHost
                    if ($useSyncOutput) { Write-Host "`e[?2026l" -NoNewline }

                    $null = $Host.UI.RawUI.ReadKey('NoEcho,IncludeKeyDown')
                    continue
                }

                # Handle navigation
                switch ($action) {
                    'Next' {
                        # Check if current slide has hidden bullets
                        if ($slide.PSObject.Properties['TotalProgressiveBullets'] -and
                            $visibleBullets[$currentSlide] -lt $slide.TotalProgressiveBullets) {
                            # Reveal next bullet
                            $visibleBullets[$currentSlide]++
                            Write-Verbose ("Revealed bullet $($visibleBullets[$currentSlide])/" +
                                $slide.TotalProgressiveBullets)
                        } elseif ($currentSlide -lt $totalSlides - 1) {
                            # Move to next slide and reset bullets to 0
                            $currentSlide++
                            $visibleBullets[$currentSlide] = 0
                            Write-Verbose "Advanced to slide $($currentSlide + 1)"
                        } else {
                            # On last slide, trying to go forward shows end screen

                            # Center text vertically and horizontally
                            $windowHeight = $Host.UI.RawUI.WindowSize.Height
                            $windowWidth = $Host.UI.RawUI.WindowSize.Width

                            $line1 = "End of Deck"
                            $line2 = "Press ESC or q to Exit"

                            # Calculate vertical position (center)
                            $verticalPadding = [math]::Floor($windowHeight / 2) - 1

                            if ($useSyncOutput) { Write-Host "`e[?2026h" -NoNewline }
                            for ($i = 0; $i -lt $windowHeight; $i++) {
                                Write-Host (" " * $windowWidth)
                            }

                            # Move cursor back to top and render centered text
                            Write-Host "`e[H" -NoNewline

                            # Print vertical padding
                            Write-Host ("`n" * $verticalPadding) -NoNewline

                            # Print first line centered
                            $padding1 = [math]::Max(0, [math]::Floor(($windowWidth - $line1.Length) / 2))
                            Write-Host (" " * $padding1) -NoNewline
                            Write-Host $line1 -ForegroundColor White

                            # Blank line between
                            Write-Host ""

                            # Print second line centered
                            $padding2 = [math]::Max(0, [math]::Floor(($windowWidth - $line2.Length) / 2))
                            Write-Host (" " * $padding2) -NoNewline
                            Write-Host $line2 -ForegroundColor Gray
                            if ($useSyncOutput) { Write-Host "`e[?2026l" -NoNewline }

                            # Wait for ESC, q, or backward navigation
                            do {
                                $exitKey = $Host.UI.RawUI.ReadKey('NoEcho,IncludeKeyDown')
                                $exitAction = Get-SlideNavigation -KeyInfo $exitKey

                                if ($exitAction -eq 'Previous') {
                                    # Go back to last slide
                                    Write-Verbose "Returning to last slide from end screen"
                                    break
                                } elseif ($exitAction -eq 'Exit') {
                                    # Exit was pressed (Esc, q, or Ctrl+C)
                                    Write-Verbose "User exited from end screen"
                                    $shouldExit = $true
                                    break
                                }
                            } while ($true)

                            # Break out of main navigation loop if exit was requested
                            if ($shouldExit) {
                                break
                            }
                        }
                    }
                    'Previous' {
                        # Check if current slide has revealed bullets that can be hidden
                        if ($slide.PSObject.Properties['TotalProgressiveBullets'] -and
                            $visibleBullets[$currentSlide] -gt 0) {
                            # Hide last bullet
                            $visibleBullets[$currentSlide]--
                            Write-Verbose ("Hid bullet, now showing $($visibleBullets[$currentSlide])/" +
                                $slide.TotalProgressiveBullets)
                        } elseif ($currentSlide -gt 0) {
                            # Move to previous slide and show all bullets
                            $currentSlide--
                            $prevSlide = $presentation.Slides[$currentSlide]
                            if ($prevSlide.PSObject.Properties['TotalProgressiveBullets']) {
                                $visibleBullets[$currentSlide] = $prevSlide.TotalProgressiveBullets
                            } else {
                                $visibleBullets[$currentSlide] = 0
                            }
                            Write-Verbose "Moved back to slide $($currentSlide + 1)"
                        }
                    }
                    'Exit' {
                        Write-Verbose "User requested exit"
                        $shouldExit = $true
                        break
                    }
                    'None' {
                        # Unhandled key, ignore
                        Write-Verbose "Unhandled key: $(if ($null -ne $key) { $key.Key } else { 'timer' })"
                    }
                }

                # Check if we should exit
                if ($shouldExit) {
                    break
                }
            }

            Write-Verbose "Presentation ended"

            # Show goodbye message
            Write-Host "$([char]27)[H" -NoNewline
            $windowHeight = $Host.UI.RawUI.WindowSize.Height
            $windowWidth = $Host.UI.RawUI.WindowSize.Width

            # Split message to apply different colors
            $goodbyeText = "Goodbye! "
            $heart = "<3"
            $fullMessageLength = $goodbyeText.Length + $heart.Length

            # Fill screen with blank lines, then center message
            $verticalPadding = [math]::Floor($windowHeight / 2)
            $horizontalPadding = [math]::Max(0, [math]::Floor(($windowWidth - $fullMessageLength) / 2))

            # Write full-width blank lines to cover the entire screen
            for ($i = 0; $i -lt $windowHeight; $i++) {
                if ($i -eq $verticalPadding) {
                    Write-Host (" " * $horizontalPadding) -NoNewline
                    Write-Host $goodbyeText -NoNewline
                    Write-Host $heart -ForegroundColor Magenta -NoNewline
                    Write-Host (" " * [math]::Max(0, $windowWidth - $horizontalPadding - $fullMessageLength))
                } else {
                    Write-Host (" " * $windowWidth)
                }
            }

            Start-Sleep -Milliseconds 800
            Clear-Host
        } catch {
            $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                $_.Exception,
                'PresentationFailed',
                [System.Management.Automation.ErrorCategory]::InvalidOperation,
                $Path
            )
            $PSCmdlet.ThrowTerminatingError($errorRecord)
        } finally {
            # Clean up every temporary source created for the downloaded Markdown.
            if ($null -ne $cleanupTemporarySources) {
                & $cleanupTemporarySources
            }

            # Show cursor again
            Write-Host "`e[?25h" -NoNewline  # Show cursor
        }
    }

    end {
        Write-Verbose "Show-Deck complete"
    }
}
