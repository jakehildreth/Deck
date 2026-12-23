function ConvertTo-DeckSemanticInline {
    <#
    .SYNOPSIS
        Converts authored inline Markdown into format-neutral inline semantics.

    .DESCRIPTION
        Represents text, inline code, emphasis, strikethrough, colors, and HTTP(S)
        links without constructing terminal markup. Inline code is terminal content,
        not Markdown input, so its contents are never recursively parsed.

    .PARAMETER Text
        The authored inline text to convert.

    .EXAMPLE
        ConvertTo-DeckSemanticInline -Text '**bold** and *italic*'

        Returns Bold and Italic inlines separated by literal text.

    .EXAMPLE
        ConvertTo-DeckSemanticInline -Text '`**literal**`'

        Returns one Code inline whose text retains the asterisks.

    .EXAMPLE
        ConvertTo-DeckSemanticInline -Text '[Deck](https://example.com)'

        Returns one Link inline with the display text and destination URL.

    .OUTPUTS
        PSCustomObject[].

    .NOTES
        Source retains the authored representation for established literal fallbacks.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Text
    )

    $inlinePattern = '`[^`]+`|<span\s+style=[''"]color:\s*[a-zA-Z][a-zA-Z0-9]*[''"]>.*?</span>|<(?<tag>[a-zA-Z][a-zA-Z0-9]*)>.*?</\k<tag>>|\*\*[^*]+\*\*|__[^_]+__|~~[^~]+~~|(?<!\*)\*(?!\*)[^*]+(?<!\*)\*(?!\*)|(?<!_)_(?!_)[^_]+(?<!_)_(?!_)|(?<!!)\[[^\]]+\]\(https?://[^)]+\)'
    $inlines = [System.Collections.Generic.List[object]]::new()
    $position = 0

    foreach ($match in [regex]::Matches($Text, $inlinePattern)) {
        if ($match.Index -gt $position) {
            $literal = $Text.Substring($position, $match.Index - $position)
            [void]$inlines.Add([PSCustomObject]@{
                Type = 'Text'
                Text = $literal
                Source = $literal
                Color = $null
                Url = $null
                Inlines = [object[]]@()
            })
        }

        $source = $match.Value
        $type = 'Text'
        $innerText = $source
        $color = $null
        $url = $null
        $children = [object[]]@()

        if ($source -match '^`([^`]+)`$') {
            $type = 'Code'
            $innerText = $Matches[1]
        } elseif ($source -match '^<span\s+style=[''"]color:\s*([a-zA-Z][a-zA-Z0-9]*)[''"]>(.*?)</span>$') {
            $type = 'Color'
            $color = $Matches[1]
            $innerText = $Matches[2]
            $children = [object[]]@(ConvertTo-DeckSemanticInline -Text $innerText)
        } elseif ($source -match '^<([a-zA-Z][a-zA-Z0-9]*)>(.*?)</\1>$') {
            $type = 'Color'
            $color = $Matches[1]
            $innerText = $Matches[2]
            $children = [object[]]@(ConvertTo-DeckSemanticInline -Text $innerText)
        } elseif ($source -match '^\[([^\]]+)\]\((https?://[^)]+)\)$') {
            $type = 'Link'
            $innerText = $Matches[1]
            $url = $Matches[2]
            $children = [object[]]@(ConvertTo-DeckSemanticInline -Text $innerText)
        } elseif ($source -match '^\*\*[^*]+\*\*$|^__[^_]+__$') {
            $type = 'Bold'
            $innerText = $source.Substring(2, $source.Length - 4)
            $children = [object[]]@(ConvertTo-DeckSemanticInline -Text $innerText)
        } elseif ($source -match '^~~[^~]+~~$') {
            $type = 'Strikethrough'
            $innerText = $source.Substring(2, $source.Length - 4)
            $children = [object[]]@(ConvertTo-DeckSemanticInline -Text $innerText)
        } else {
            $type = 'Italic'
            $innerText = $source.Substring(1, $source.Length - 2)
            $children = [object[]]@(ConvertTo-DeckSemanticInline -Text $innerText)
        }

        $displayText = if ($children.Count -gt 0) {
            ($children | ForEach-Object Text) -join ''
        } else {
            $innerText
        }
        [void]$inlines.Add([PSCustomObject]@{
            Type = $type
            Text = $displayText
            Source = $source
            Color = $color
            Url = $url
            Inlines = $children
        })
        $position = $match.Index + $match.Length
    }

    if ($position -lt $Text.Length) {
        $literal = $Text.Substring($position)
        [void]$inlines.Add([PSCustomObject]@{
            Type = 'Text'
            Text = $literal
            Source = $literal
            Color = $null
            Url = $null
            Inlines = [object[]]@()
        })
    }

    $inlines.ToArray()
}

function ConvertTo-DeckSemanticSlide {
    <#
    .SYNOPSIS
        Converts parsed slide content into a format-neutral semantic model.

    .DESCRIPTION
        Recognizes title, section, content, image, and multi-column slides and
        represents their headings, logical columns, text, inline formatting, links,
        content blocks, image assets, and progressive-bullet state without terminal
        or PDF concerns.

    .PARAMETER Slide
        The parsed slide containing Markdown content.

    .PARAMETER VisibleBullets
        The absolute number of progressive bullets revealed for terminal rendering.

    .PARAMETER Settings
        Effective slide settings used to classify fade semantics.

    .EXAMPLE
        ConvertTo-DeckSemanticSlide -Slide ([PSCustomObject]@{ Content = '# Deck' })

        Returns a title slide containing one level-one heading block.

    .EXAMPLE
        ConvertTo-DeckSemanticSlide -Slide ([PSCustomObject]@{ Content = "### Details`n`nBody" })

        Returns a content slide with heading and text blocks.

    .EXAMPLE
        ConvertTo-DeckSemanticSlide -Slide ([PSCustomObject]@{ Content = "* one`n* two" }) -VisibleBullets 1

        Returns the first progressive bullet as visible and the second as upcoming.

    .EXAMPLE
        ConvertTo-DeckSemanticSlide -Slide ([PSCustomObject]@{ Content = "Caption`n`n![Diagram](images/diagram.png)"; SourceFile = '/repo/deck.md' })

        Returns an image slide with its surrounding content, asset reference, alt
        text, authored source, and source-file metadata.

    .EXAMPLE
        ConvertTo-DeckSemanticSlide -Slide ([PSCustomObject]@{ Content = 'Left|||Right' })

        Returns a multi-column slide with two logical columns of semantic blocks.

    .OUTPUTS
        PSCustomObject.

    .NOTES
        Inline and image Source values retain authored Markdown so adapters can
        preserve established literal fallbacks. Empty image alt text sets
        IsDecorative. Markdown inside inline and fenced code is represented as
        literal code and is never recursively parsed.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [PSCustomObject]$Slide,

        [Parameter()]
        [ValidateRange(0, [int]::MaxValue)]
        [int]$VisibleBullets = 0,

        [Parameter()]
        [hashtable]$Settings = @{}
    )

    $slideType = if ($Slide.Content -match '^\s*#\s+.+$' -and $Slide.Content -notmatch '\n[^#]') {
        'Title'
    } elseif ($Slide.Content -match '^\s*##\s+.+$' -and $Slide.Content -notmatch '\n[^#]') {
        'Section'
    } else {
        $null
    }

    if ($slideType) {
        $headingLevel = if ($slideType -eq 'Title') { 1 } else { 2 }
        if ($Slide.Content -notmatch "^#{$headingLevel}\s+(.+)$") {
            $exception = [System.IO.InvalidDataException]::new("$slideType slide does not contain a valid $('#' * $headingLevel) heading")
            $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                $exception,
                'DeckSemanticHeadingInvalid',
                [System.Management.Automation.ErrorCategory]::InvalidData,
                $Slide
            )
            $PSCmdlet.ThrowTerminatingError($errorRecord)
        }

        $headingText = $Matches[1].Trim()
        return [PSCustomObject]@{
            Type = $slideType
            Blocks = [object[]]@([PSCustomObject]@{
                Type = 'Heading'
                Level = $headingLevel
                Inlines = [object[]]@(ConvertTo-DeckSemanticInline -Text $headingText)
            })
            BodySource = ''
            RevealState = [PSCustomObject]@{
                VisibleProgressiveBullets = 0
                TotalProgressiveBullets = 0
                IsFinal = $true
            }
        }
    }

    $convertBlocks = {
        param(
            [string]$Content,
            [switch]$IncludeImages,
            [int]$RevealOffset
        )

        $segments = if ($Content) {
            @(ConvertTo-CodeBlockSegments -Content $Content -IncludeImages:$IncludeImages)
        } else {
            @()
        }
        $blocks = [System.Collections.Generic.List[object]]::new()
        $progressiveBulletCount = 0
        foreach ($segment in $segments) {
            if ($segment.Type -eq 'Text') {
                foreach ($line in ($segment.Content -split "`r?`n")) {
                    if ($line -match '^\s*\*\s+') {
                        $progressiveBulletCount++
                    }
                }
            }
        }

        $revealIndex = $RevealOffset
        foreach ($segment in $segments) {
            if ($segment.Type -eq 'Text') {
                $lines = [System.Collections.Generic.List[object]]::new()
                foreach ($line in ($segment.Content -split "`r?`n")) {
                    $bullet = $null
                    $indentation = ''
                    $lineText = $line
                    $isProgressive = $false
                    $isVisible = $true
                    $isNewest = $false
                    $isFaded = $false

                    if ($line -match '^(\s*)([-*])\s+(.*)$') {
                        $indentation = $Matches[1]
                        $bullet = if ($Matches[2] -eq '*') { 'Progressive' } else { 'Static' }
                        $lineText = $Matches[3]
                        $isProgressive = $bullet -eq 'Progressive'
                    }

                    if ($isProgressive) {
                        $isVisible = $revealIndex -lt $VisibleBullets
                        $isNewest = $isVisible -and $revealIndex -eq ($VisibleBullets - 1)
                        $isFaded = $isVisible -and -not $isNewest -and $Settings.fadeBullets -eq $true
                        $revealIndex++
                    }

                    [void]$lines.Add([PSCustomObject]@{
                        Type = 'Text'
                        Source = $line
                        Bullet = $bullet
                        Indentation = $indentation
                        Inlines = [object[]]@(ConvertTo-DeckSemanticInline -Text $lineText)
                        IsVisible = $isVisible
                        IsNewest = $isNewest
                        IsFaded = $isFaded
                        FadeColor = if ($isFaded -and -not [string]::IsNullOrWhiteSpace($Settings.fadeColor)) { $Settings.fadeColor } else { $null }
                    })
                }
                [void]$blocks.Add([PSCustomObject]@{
                    Type = 'Text'
                    Lines = [object[]]$lines.ToArray()
                })
            } elseif ($segment.Type -eq 'Code') {
                $useHighlighting = $false
                if ($segment.Language) {
                    try {
                        $useHighlighting = Test-TextMate -Language $segment.Language
                    } catch {
                        Write-Verbose "Test-TextMate failed for language '$($segment.Language)': $_"
                        $useHighlighting = $false
                    }
                }

                $codeLines = [object[]]@()
                if ($useHighlighting) {
                    $formatParams = @{ Language = $segment.Language }
                    if ($segment.Language -eq 'markdown') {
                        $formatParams['Alternate'] = $true
                    }
                    $document = $segment.Content | Format-TextMate @formatParams
                    if ($document.PSObject.Properties['Document']) {
                        $document = $document.Document
                    }
                    if ($document.PSObject.Properties['Lines'] -and $document.PSObject.Properties['Ranges']) {
                        $ranges = $document.Ranges.ToArray()
                        $lineModels = [System.Collections.Generic.List[object]]::new()
                        foreach ($codeLine in $document.Lines.ToArray()) {
                            $tokens = [System.Collections.Generic.List[object]]::new()
                            for ($rangeIndex = 0; $rangeIndex -lt $codeLine.RangeCount; $rangeIndex++) {
                                $range = $ranges[$codeLine.FirstRange + $rangeIndex]
                                [void]$tokens.Add([PSCustomObject]@{
                                    Text = $document.Text.Substring($range.Start, $range.Length)
                                    Foreground = if ($range.Style.Foreground -ge 0) { $range.Style.ForegroundColor } else { $null }
                                    Background = if ($range.Style.Background -ge 0) { $range.Style.BackgroundColor } else { $null }
                                    Decoration = if ($range.Style.Decoration.ToString() -ne 'None') { $range.Style.Decoration.ToString().ToLower() } else { $null }
                                    Url = if ($range.Style.Hyperlink) { $range.Style.Hyperlink.ToString() } else { $null }
                                })
                            }
                            [void]$lineModels.Add([PSCustomObject]@{
                                Tokens = [object[]]$tokens.ToArray()
                            })
                        }
                        $codeLines = [object[]]$lineModels.ToArray()
                    } else {
                        $useHighlighting = $false
                    }
                }

                [void]$blocks.Add([PSCustomObject]@{
                    Type = 'Code'
                    Language = $segment.Language
                    Content = $segment.Content
                    IsHighlighted = $useHighlighting
                    Lines = $codeLines
                })
            } elseif ($segment.Type -eq 'Table') {
                [void]$blocks.Add((ConvertTo-DeckSemanticTable -RawTable $segment.RawTable))
            } elseif ($segment.Type -eq 'Image') {
                [void]$blocks.Add([PSCustomObject]@{
                    Type = 'Image'
                    AltText = $segment.AltText
                    IsDecorative = [string]::IsNullOrEmpty($segment.AltText)
                    Path = $segment.Path
                    Source = $segment.Source
                    SourceFile = $Slide.SourceFile
                    SlideNumber = $Slide.Number
                })
            }
        }

        [PSCustomObject]@{
            Blocks = [object[]]$blocks.ToArray()
            ProgressiveBulletCount = $progressiveBulletCount
        }
    }

    if (@(Split-DeckColumnContent -Content $Slide.Content).Count -gt 1) {
        $blocks = [System.Collections.Generic.List[object]]::new()
        $bodyContent = $Slide.Content.Trim()
        if ($Slide.Content -match '^(#{1,3})\s+(.+?)(?:\r?\n|$)') {
            $headingLevel = $Matches[1].Length
            $headingText = $Matches[2].Trim()
            $bodyContent = ($Slide.Content -replace '^#{1,3}\s+.+?(\r?\n|$)', '').Trim()
            [void]$blocks.Add([PSCustomObject]@{
                Type = 'Heading'
                Level = $headingLevel
                Inlines = [object[]]@(ConvertTo-DeckSemanticInline -Text $headingText)
            })
        }

        $columns = [System.Collections.Generic.List[object]]::new()
        $totalProgressiveBullets = 0
        foreach ($columnContent in @(Split-DeckColumnContent -Content $bodyContent)) {
            $columnSource = $columnContent.Trim()
            $converted = & $convertBlocks -Content $columnSource -IncludeImages -RevealOffset $totalProgressiveBullets
            $totalProgressiveBullets += $converted.ProgressiveBulletCount
            [void]$columns.Add([PSCustomObject]@{
                Type = 'Column'
                Source = $columnSource
                Blocks = $converted.Blocks
            })
        }

        $visibleProgressiveBullets = [Math]::Min($VisibleBullets, $totalProgressiveBullets)
        return [PSCustomObject]@{
            Type = 'MultiColumn'
            Blocks = [object[]]$blocks.ToArray()
            Columns = [object[]]$columns.ToArray()
            BodySource = $bodyContent
            RevealState = [PSCustomObject]@{
                VisibleProgressiveBullets = $visibleProgressiveBullets
                TotalProgressiveBullets = $totalProgressiveBullets
                IsFinal = $visibleProgressiveBullets -eq $totalProgressiveBullets
            }
        }
    }

    $segments = @(ConvertTo-CodeBlockSegments -Content $Slide.Content -IncludeImages)
    $imageSegment = $segments | Where-Object Type -eq 'Image' | Select-Object -First 1
    $isImageSlide = $Slide.Content -match '!\[[^\]]*\]\([^)]+\)' -and
        ($Slide.Content -replace '!\[[^\]]*\]\([^)]+\)', '').Trim().Length -gt 0 -and
        $null -ne $imageSegment
    $sourceContent = if ($isImageSlide) {
        $Slide.Content.Remove($imageSegment.Index, $imageSegment.Length).Trim()
    } else {
        $Slide.Content
    }

    $blocks = [System.Collections.Generic.List[object]]::new()
    $bodyContent = $sourceContent.Trim()
    if ($sourceContent -match '^(#{1,3})\s+(.+?)(?:\r?\n|$)' -and
        (-not $isImageSlide -or $Matches[1].Length -eq 3)) {
        $headingLevel = $Matches[1].Length
        $headingText = $Matches[2].Trim()
        $bodyContent = ($sourceContent -replace '^#{1,3}\s+.+?(\r?\n|$)', '').Trim()
        [void]$blocks.Add([PSCustomObject]@{
            Type = 'Heading'
            Level = $headingLevel
            Inlines = [object[]]@(ConvertTo-DeckSemanticInline -Text $headingText)
        })
    }

    $converted = & $convertBlocks -Content $bodyContent -IncludeImages:(-not $isImageSlide) -RevealOffset 0
    foreach ($block in $converted.Blocks) {
        [void]$blocks.Add($block)
    }
    $totalProgressiveBullets = $converted.ProgressiveBulletCount
    $visibleProgressiveBullets = [Math]::Min($VisibleBullets, $totalProgressiveBullets)

    if ($isImageSlide) {
        [void]$blocks.Add([PSCustomObject]@{
            Type = 'Image'
            AltText = $imageSegment.AltText
            IsDecorative = [string]::IsNullOrEmpty($imageSegment.AltText)
            Path = $imageSegment.Path
            Source = $imageSegment.Source
            SourceFile = $Slide.SourceFile
            SlideNumber = $Slide.Number
        })
    }

    [PSCustomObject]@{
        Type = if ($isImageSlide) { 'Image' } else { 'Content' }
        Blocks = [object[]]$blocks.ToArray()
        BodySource = $bodyContent
        RevealState = [PSCustomObject]@{
            VisibleProgressiveBullets = $visibleProgressiveBullets
            TotalProgressiveBullets = $totalProgressiveBullets
            IsFinal = $visibleProgressiveBullets -eq $totalProgressiveBullets
        }
    }
}
