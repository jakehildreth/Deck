function ConvertTo-DeckSanitizedPresentation {
    <#
    .SYNOPSIS
        Creates an audience-safe copy of a parsed presentation.

    .DESCRIPTION
        Copies parsed slides and settings without speaker notes. Resolves the source
        path and attaches it to each slide so the audience can resolve relative assets.

    .PARAMETER Presentation
        Parsed presentation returned by ConvertFrom-DeckMarkdown.

    .EXAMPLE
        $sanitized = ConvertTo-DeckSanitizedPresentation -Presentation $presentation

        Creates an audience-safe presentation while retaining notes in $presentation.

    .EXAMPLE
        $json = $sanitized | ConvertTo-Json -Depth 10

        Serializes the sanitized presentation for transport without speaker notes.

    .EXAMPLE
        $presentation = ConvertFrom-DeckMarkdown -Path './slides.md'
        Set-Location $HOME
        $sanitized = ConvertTo-DeckSanitizedPresentation -Presentation $presentation
        $sanitized.Slides[0].SourceFile

        Shows that the absolute source metadata captured during parsing remains correct
        after the session location changes.

    .OUTPUTS
        PSCustomObject

    .NOTES
        The input presentation is not modified.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [psobject]$Presentation
    )

    process {
        $sourcePath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath(
            [string]$Presentation.SourcePath
        )
        $slides = @(
            foreach ($slide in $Presentation.Slides) {
                $properties = [ordered]@{}
                foreach ($property in $slide.PSObject.Properties) {
                    if ($property.Name -notin @('Notes', 'SourceFile')) {
                        $properties[$property.Name] = $property.Value
                    }
                }
                $properties['SourceFile'] = $sourcePath
                [PSCustomObject]$properties
            }
        )

        [PSCustomObject]@{
            Settings   = $Presentation.Settings.Clone()
            Slides     = $slides
            SourcePath = $sourcePath
        }
    }
}
