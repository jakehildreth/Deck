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

    .OUTPUTS
        PSCustomObject

    .NOTES
        The input presentation is not modified.
    #>
    [CmdletBinding()]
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
