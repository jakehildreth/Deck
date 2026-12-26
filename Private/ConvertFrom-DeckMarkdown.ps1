function ConvertFrom-DeckMarkdown {
    <#
    .SYNOPSIS
        Parses markdown file for slide presentation data.

    .DESCRIPTION
        Extracts YAML frontmatter settings and splits markdown content into individual
        slides for presentation rendering. This is the core parsing engine that converts
        raw markdown into a structured presentation object.

        The parser performs several operations:
        1. Extracts YAML frontmatter (--- delimited) for global settings
        2. Normalizes font and color property aliases to canonical names
        3. Splits content by horizontal rules (---, ***, ___) while preserving code blocks
        4. Parses per-slide override comments (pagination, paginationStyle, autoAdvance, etc.)
        5. Filters out empty slides and handles intentionally blank slides
        6. Tracks line numbers for error reporting

        Horizontal rules inside code fences are protected and not treated as slide
        delimiters. Code blocks are temporarily replaced with placeholders during
        parsing to ensure they remain intact.

    .PARAMETER Path
        Path to the markdown file to parse. Must be a valid file path that exists.
        Both relative and absolute paths are supported.

    .EXAMPLE
        $presentation = ConvertFrom-DeckMarkdown -Path ".\presentation.md"
        $presentation.Settings.foreground
        $presentation.Slides.Count

        Parses a markdown file and returns the presentation object with settings
        and slide array.

    .EXAMPLE
        $presentation = ConvertFrom-DeckMarkdown -Path ".\slides.md"
        foreach ($slide in $presentation.Slides) {
            Write-Host "Slide $($slide.Number): $($slide.Content.Substring(0, 50))"
        }

        Parses markdown and iterates through all slides to display a summary.

    .EXAMPLE
        $presentation = ConvertFrom-DeckMarkdown -Path ".\demo.md" -Verbose

        Parses markdown with verbose output showing frontmatter parsing, font alias
        normalization, and slide detection details.

    .OUTPUTS
        PSCustomObject

        Returns an object with three properties:
        - Settings: Hashtable containing all presentation settings (colors, fonts, borders, pagination)
        - Slides: Array of slide objects, each containing Number, Content, IsBlank, LineNumber, Overrides,
          and Notes
        - SourcePath: Original file path for reference

    .NOTES
        Supported Frontmatter Keys:
        - background, foreground, border: Color names (e.g., 'Black', 'Cyan1')
        - header, footer: Optional text for header/footer areas
        - pagination: Boolean to enable/disable slide numbers
        - paginationStyle: Style of pagination (minimal, fraction, text, progress, dots)
        - borderStyle: Border style (rounded, square, double, heavy, none)
        - h1, h2, h3: Font names for title, section, and content headings
        - h1Color, h2Color, h3Color: Colors for each heading level
        - autoAdvance: Milliseconds before auto-advancing to next state (0 = disabled)

        Font Property Aliases (all normalized to h1/h2/h3):
        - titleFont, h1Font → h1
        - sectionFont, h2Font → h2
        - headerFont, h3Font → h3

        Color Property Aliases (all normalized to h1Color/h2Color/h3Color):
        - titleColor, h1FontColor → h1Color
        - sectionColor, h2FontColor → h2Color
        - headerColor, h3FontColor → h3Color

        Per-Slide Overrides (HTML comments):
        - <!-- pagination: true/false -->
        - <!-- paginationStyle: minimal/fraction/text/progress/dots -->
        - <!-- border: colorname -->
        - <!-- borderStyle: rounded/square/double/heavy/none -->
        - <!-- h1/h2/h3: fontname -->
        - <!-- h1Color/h2Color/h3Color: colorname -->
        - <!-- autoAdvance: milliseconds --> (0 disables global timer for this slide)

        Special Slide Handling:
        - Empty slides are automatically skipped
        - Speaker notes use case-insensitive <!-- [NOTES] ... --> blocks outside code fences
        - Notes-only slides are skipped unless marked <!-- intentionally blank -->
        - Slides with <!-- intentionally blank --> comment are preserved as blank
        - No delimiters: Entire file treated as single slide with warning
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateScript({ Test-Path $_ -PathType Leaf })]
        [string]$Path
    )

    begin {
        Write-Verbose "Starting markdown parsing for: $Path"

        # Default settings
        $defaultSettings = @{
            background      = 'black'
            foreground      = 'white'
            border          = 'magenta'
            header          = $null
            footer          = $null
            pagination      = $false
            paginationStyle = 'minimal'
            borderStyle     = 'rounded'
            'h1'            = 'default'
            'h2'            = 'default'
            'h3'            = 'default'
            'h1Color'       = $null
            'h2Color'       = $null
            'h3Color'       = $null
            autoAdvance     = 0
            fadeBullets     = $false
            fadeColor       = $null
        }
    }

    process {
        try {
            # Capture the resolution base before any caller can change session location.
            $sourcePath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)

            # Read the entire file
            $content = Get-Content -Path $sourcePath -Raw

            # Extract YAML frontmatter
            $settings = $defaultSettings.Clone()
            $markdownContent = $content
            $contentStartLine = 1

            if ($content -match '(?s)^---\s*\r?\n(.*?)\r?\n---\s*\r?\n(.*)$') {
                $yamlContent = $Matches[1]
                $markdownContent = $Matches[2]

                # Calculate how many lines the frontmatter takes
                $frontmatterLines = ($yamlContent -split '\r?\n').Count + 2  # +2 for the --- delimiters
                $contentStartLine = $frontmatterLines + 1

                Write-Verbose "Found YAML frontmatter, parsing settings"

                # Parse YAML (simple key: value format)
                foreach ($line in ($yamlContent -split '\r?\n')) {
                    if ($line -match '^\s*([^:]+):\s*(.+?)\s*$') {
                        $key = $Matches[1].Trim()
                        $value = $Matches[2].Trim()

                        # Remove quotes if present
                        $value = $value -replace '^["'']|["'']$', ''

                        # Convert boolean strings
                        if ($value -eq 'true') {
                            $value = $true
                        } elseif ($value -eq 'false') {
                            $value = $false
                        }

                        # Cast numeric settings to the correct type
                        if ($key -eq 'autoAdvance') {
                            $value = [int]$value
                        }

                        # Normalize font property aliases to canonical names
                        # titleFont/h1Font/h1 → h1, sectionFont/h2Font/h2 → h2, headerFont/h3Font/h3 → h3
                        if ($key -in @('titleFont', 'h1Font')) {
                            $key = 'h1'
                            Write-Verbose "  Normalized font alias to: h1"
                        } elseif ($key -in @('sectionFont', 'h2Font')) {
                            $key = 'h2'
                            Write-Verbose "  Normalized font alias to: h2"
                        } elseif ($key -in @('headerFont', 'h3Font')) {
                            $key = 'h3'
                            Write-Verbose "  Normalized font alias to: h3"
                        }

                        # Normalize color property aliases
                        # titleColor/h1FontColor/h1Color → h1Color, etc.
                        if ($key -in @('titleColor', 'h1FontColor')) {
                            $key = 'h1Color'
                            Write-Verbose "  Normalized color alias to: h1Color"
                        } elseif ($key -in @('sectionColor', 'h2FontColor')) {
                            $key = 'h2Color'
                            Write-Verbose "  Normalized color alias to: h2Color"
                        } elseif ($key -in @('headerColor', 'h3FontColor')) {
                            $key = 'h3Color'
                            Write-Verbose "  Normalized color alias to: h3Color"
                        }

                        # Store in settings
                        if ($settings.ContainsKey($key)) {
                            $settings[$key] = $value
                            Write-Verbose "  Setting: $key = $value"
                        } else {
                            Write-Warning "Unknown setting in frontmatter: $key"
                        }
                    }
                }
            } else {
                Write-Verbose "No YAML frontmatter found, using defaults"
            }

            # Split markdown into slides by horizontal rules (---, ***, ___)
            # BUT exclude horizontal rules inside code fences
            Write-Verbose "Splitting markdown into slides"

            $codeBlockPattern = '(?s)(?<!`)(?<open>`{3,})(?!`).*?(?<!`)\k<open>(?!`)'
            $inlineCodePattern = '(?s)(?<!`)(?<open>`+)(.*?)(?<!`)\k<open>(?!`)'
            $notesOpenPattern = '(?is)<!--\s*\[NOTES\]'
            $protectedContent = $markdownContent

            $closedCodeBlocks = @([regex]::Matches($markdownContent, $codeBlockPattern))
            foreach ($fenceMatch in [regex]::Matches($markdownContent, '(?<!`)`{3,}(?!`)')) {
                $isClosedFence = $false
                foreach ($codeMatch in $closedCodeBlocks) {
                    if ($fenceMatch.Index -ge $codeMatch.Index -and
                        $fenceMatch.Index -lt ($codeMatch.Index + $codeMatch.Length)) {
                        $isClosedFence = $true
                        break
                    }
                }
                if (-not $isClosedFence) {
                    $lineNumber = [regex]::Matches(
                        $markdownContent.Substring(0, $fenceMatch.Index), '\r?\n').Count + 1 +
                        ($contentStartLine - 1)
                    $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                        [System.Management.Automation.RuntimeException]::new(
                            "Unclosed code fence at line $lineNumber"),
                        'UnclosedCodeFence',
                        [System.Management.Automation.ErrorCategory]::ParserError,
                        $Path
                    )
                    $PSCmdlet.ThrowTerminatingError($errorRecord)
                }
            }

            # Use code spans only to reject notes openers inside code. Audience inline
            # code stays unmasked for splitting, and the first original --> ends each note.
            $notesBlocks = [ordered]@{}
            $notesIndex = 0
            while ($true) {
                $codeSpans = @([regex]::Matches($protectedContent, $codeBlockPattern)) +
                    @([regex]::Matches($protectedContent, $inlineCodePattern))
                $notesMatch = $null
                foreach ($match in [regex]::Matches($protectedContent, $notesOpenPattern)) {
                    $insideCode = $false
                    foreach ($codeSpan in $codeSpans) {
                        if ($match.Index -ge $codeSpan.Index -and
                            $match.Index -lt ($codeSpan.Index + $codeSpan.Length)) {
                            $insideCode = $true
                            break
                        }
                    }
                    if (-not $insideCode) {
                        $notesMatch = $match
                        break
                    }
                }
                if ($null -eq $notesMatch) {
                    break
                }

                $notesStart = $notesMatch.Index + $notesMatch.Length
                $notesEnd = $protectedContent.IndexOf('-->', $notesStart, [System.StringComparison]::Ordinal)
                if ($notesEnd -lt 0) {
                    $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                        [System.Management.Automation.RuntimeException]::new(
                            "Unclosed speaker notes block: expected '-->' before end of file."),
                        'UnclosedSpeakerNotes',
                        [System.Management.Automation.ErrorCategory]::ParserError,
                        $Path
                    )
                    $PSCmdlet.ThrowTerminatingError($errorRecord)
                }

                $placeholder = "___SPEAKERNOTES_${notesIndex}___"
                $notesBlocks[$placeholder] = $protectedContent.Substring(
                    $notesStart, $notesEnd - $notesStart).Trim()
                $protectedContent = $protectedContent.Remove(
                    $notesMatch.Index, $notesEnd + 3 - $notesMatch.Index)
                $protectedContent = $protectedContent.Insert($notesMatch.Index, $placeholder)
                $notesIndex++
            }

            # Protect fenced code before splitting; notes placeholders already protect their contents.
            $codeBlocks = @{}
            $codeBlockIndex = 0
            foreach ($match in [regex]::Matches($protectedContent, $codeBlockPattern)) {
                $placeholder = "___CODEBLOCK_${codeBlockIndex}___"
                $codeBlocks[$placeholder] = $match.Value
                $protectedContent = $protectedContent.Replace($match.Value, $placeholder)
                $codeBlockIndex++
            }

            # Now split by horizontal rules (which won't match rules inside code blocks or notes)
            $slidePattern = '(?m)^(?:---|___|\*\*\*)[ \t]*\r?$'
            $slideContents = $protectedContent -split $slidePattern

            # Check if any delimiters were found
            $noDelimiters = ($slideContents.Count -eq 1)
            if ($noDelimiters) {
                Write-Warning "No slide delimiters found. Treating entire content as single slide."
            }

            # Filter out empty slides and trim whitespace
            $slides = [System.Collections.Generic.List[object]]::new()
            $slideNumber = 1
            $currentLineInContent = $contentStartLine

            foreach ($slideContent in $slideContents) {
                $slideNotes = [System.Collections.Generic.List[string]]::new()
                $contentWithoutNotes = $slideContent
                foreach ($match in [regex]::Matches($slideContent, '___SPEAKERNOTES_\d+___')) {
                    $notes = $notesBlocks[$match.Value]
                    if (-not [string]::IsNullOrWhiteSpace($notes)) {
                        $slideNotes.Add($notes)
                    }
                    $contentWithoutNotes = $contentWithoutNotes.Replace($match.Value, '')
                }
                $combinedNotes = if ($slideNotes.Count -gt 0) { $slideNotes -join "`n`n" } else { $null }

                # Restore protected fenced code in audience content.
                foreach ($placeholder in $codeBlocks.Keys) {
                    $contentWithoutNotes = $contentWithoutNotes.Replace($placeholder, $codeBlocks[$placeholder])
                }
                $trimmed = $contentWithoutNotes.Trim()

                # Calculate line number in original file for this slide
                $slideStartLine = $currentLineInContent
                $slideLineCount = ($slideContent -split '\r?\n').Count
                $currentLineInContent += $slideLineCount + 1  # +1 for the delimiter line

                if ([string]::IsNullOrWhiteSpace($trimmed)) {
                    Write-Verbose "  Skipping empty slide section"
                    continue
                }

                # Check for intentionally blank slides
                if ($trimmed -match '<!--\s*intentionally\s+blank\s*-->') {
                    Write-Verbose "  Slide $slideNumber : Intentionally blank"
                    $slides.Add([PSCustomObject]@{
                        Number          = $slideNumber
                        Content         = $trimmed
                        IsBlank         = $true
                        LineNumber      = $slideStartLine
                        Notes           = $combinedNotes
                    })
                    $slideNumber++
                    continue
                }

                $firstLine = ($trimmed -split '\r?\n')[0]
                $preview = $firstLine.Substring(0, [Math]::Min(50, $firstLine.Length))
                Write-Verbose "  Slide $slideNumber : $preview..."

                # Parse pagination overrides from HTML comments (but not inside code blocks)
                # First, temporarily replace code blocks with placeholders
                $tempContent = $trimmed
                $codeBlockMatches = [regex]::Matches($tempContent, '(?s)```.*?```')
                $codeBlockPlaceholders = @{}
                $placeholderIndex = 0
                foreach ($match in $codeBlockMatches) {
                    $placeholder = "___CODEBLOCK_PLACEHOLDER_${placeholderIndex}___"
                    $codeBlockPlaceholders[$placeholder] = $match.Value
                    $tempContent = $tempContent.Replace($match.Value, $placeholder)
                    $placeholderIndex++
                }
                foreach ($match in [regex]::Matches($tempContent, $inlineCodePattern)) {
                    $placeholder = "___CODEBLOCK_PLACEHOLDER_${placeholderIndex}___"
                    $codeBlockPlaceholders[$placeholder] = $match.Value
                    $tempContent = $tempContent.Replace($match.Value, $placeholder)
                    $placeholderIndex++
                }

                # Now parse overrides from content without code blocks
                $overrides = @{}
                if ($tempContent -match '<!--\s*pagination:\s*(true|false)\s*-->') {
                    $overrides['pagination'] = $Matches[1] -eq 'true'
                    Write-Verbose "    Override: pagination = $($overrides['pagination'])"
                }
                if ($tempContent -match '<!--\s*paginationStyle:\s*(\w+)\s*-->') {
                    $overrides['paginationStyle'] = $Matches[1]
                    Write-Verbose "    Override: paginationStyle = $($overrides['paginationStyle'])"
                }

                # Parse font overrides with alias normalization
                if ($tempContent -match '<!--\s*(?:titleFont|h1Font|h1):\s*([\w\-,.]+)\s*-->') {
                    $overrides['h1'] = $Matches[1]
                    Write-Verbose "    Override: h1 = $($overrides['h1'])"
                }
                if ($tempContent -match '<!--\s*(?:sectionFont|h2Font|h2):\s*([\w\-,.]+)\s*-->') {
                    $overrides['h2'] = $Matches[1]
                    Write-Verbose "    Override: h2 = $($overrides['h2'])"
                }
                if ($tempContent -match '<!--\s*(?:headerFont|h3Font|h3):\s*([\w\-,.]+)\s*-->') {
                    $overrides['h3'] = $Matches[1]
                    Write-Verbose "    Override: h3 = $($overrides['h3'])"
                }

                # Parse color overrides with alias normalization
                if ($tempContent -match '<!--\s*(?:titleColor|h1FontColor|h1Color):\s*(\w+)\s*-->') {
                    $overrides['h1Color'] = $Matches[1]
                    Write-Verbose "    Override: h1Color = $($overrides['h1Color'])"
                }
                if ($tempContent -match '<!--\s*(?:sectionColor|h2FontColor|h2Color):\s*(\w+)\s*-->') {
                    $overrides['h2Color'] = $Matches[1]
                    Write-Verbose "    Override: h2Color = $($overrides['h2Color'])"
                }
                if ($tempContent -match '<!--\s*(?:headerColor|h3FontColor|h3Color):\s*(\w+)\s*-->') {
                    $overrides['h3Color'] = $Matches[1]
                    Write-Verbose "    Override: h3Color = $($overrides['h3Color'])"
                }

                # Parse border overrides
                if ($tempContent -match '<!--\s*border:\s*(\w+)\s*-->') {
                    $overrides['border'] = $Matches[1]
                    Write-Verbose "    Override: border = $($overrides['border'])"
                }
                if ($tempContent -match '<!--\s*borderStyle:\s*(\w+)\s*-->') {
                    $overrides['borderStyle'] = $Matches[1]
                    Write-Verbose "    Override: borderStyle = $($overrides['borderStyle'])"
                }
                if ($tempContent -match '<!--\s*autoAdvance:\s*(\d+)\s*-->') {
                    $overrides['autoAdvance'] = [int]$Matches[1]
                    Write-Verbose "    Override: autoAdvance = $($overrides['autoAdvance'])"
                }
                if ($tempContent -match '<!--\s*fadeBullets:\s*(true|false)\s*-->') {
                    $overrides['fadeBullets'] = $Matches[1] -eq 'true'
                    Write-Verbose "    Override: fadeBullets = $($overrides['fadeBullets'])"
                }
                if ($tempContent -match '<!--\s*fadeColor:\s*(\w+)\s*-->') {
                    $overrides['fadeColor'] = $Matches[1]
                    Write-Verbose "    Override: fadeColor = $($overrides['fadeColor'])"
                }

                # Remove HTML comments from display content
                $contentWithoutComments = $tempContent -replace '<!--\s*pagination:\s*(true|false)\s*-->\r?\n?', ''
                $contentWithoutComments = $contentWithoutComments -replace
                    '<!--\s*paginationStyle:\s*(\w+)\s*-->\r?\n?', ''
                $contentWithoutComments = $contentWithoutComments -replace
                    '<!--\s*(?:titleFont|h1Font|h1):\s*[\w\-,.]+\s*-->\r?\n?', ''
                $contentWithoutComments = $contentWithoutComments -replace
                    '<!--\s*(?:sectionFont|h2Font|h2):\s*[\w\-,.]+\s*-->\r?\n?', ''
                $contentWithoutComments = $contentWithoutComments -replace
                    '<!--\s*(?:headerFont|h3Font|h3):\s*[\w\-,.]+\s*-->\r?\n?', ''
                $contentWithoutComments = $contentWithoutComments -replace
                    '<!--\s*(?:titleColor|h1FontColor|h1Color):\s*\w+\s*-->\r?\n?', ''
                $contentWithoutComments = $contentWithoutComments -replace
                    '<!--\s*(?:sectionColor|h2FontColor|h2Color):\s*\w+\s*-->\r?\n?', ''
                $contentWithoutComments = $contentWithoutComments -replace
                    '<!--\s*(?:headerColor|h3FontColor|h3Color):\s*\w+\s*-->\r?\n?', ''
                $contentWithoutComments = $contentWithoutComments -replace '<!--\s*border:\s*\w+\s*-->\r?\n?', ''
                $contentWithoutComments = $contentWithoutComments -replace
                    '<!--\s*borderStyle:\s*\w+\s*-->\r?\n?', ''
                $contentWithoutComments = $contentWithoutComments -replace
                    '<!--\s*autoAdvance:\s*\d+\s*-->\r?\n?', ''
                $contentWithoutComments = $contentWithoutComments -replace
                    '<!--\s*fadeBullets:\s*(true|false)\s*-->\r?\n?', ''
                $contentWithoutComments = $contentWithoutComments -replace
                    '<!--\s*fadeColor:\s*\w+\s*-->\r?\n?', ''

                foreach ($placeholder in $codeBlockPlaceholders.Keys) {
                    $contentWithoutComments = $contentWithoutComments.Replace(
                        $placeholder, $codeBlockPlaceholders[$placeholder])
                }

                # Trim content after removing comments to eliminate blank lines
                $contentWithoutComments = $contentWithoutComments.Trim()

                $slides.Add([PSCustomObject]@{
                    Number          = $slideNumber
                    Content         = $contentWithoutComments
                    IsBlank         = $false
                    LineNumber      = $slideStartLine
                    Overrides       = $overrides
                    Notes           = $combinedNotes
                })
                $slideNumber++
            }

            Write-Verbose "Found $($slides.Count) slides"

            # Return parsed data
            [PSCustomObject]@{
                Settings   = $settings
                Slides     = $slides.ToArray()
                SourcePath = $sourcePath
            }
        } catch {
            $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                $_.Exception,
                'MarkdownParsingFailed',
                [System.Management.Automation.ErrorCategory]::ParserError,
                $Path
            )
            $PSCmdlet.ThrowTerminatingError($errorRecord)
        }
    }

    end {
        Write-Verbose 'Markdown parsing complete'
    }
}
