function Save-DeckWebSource {
    <#
    .SYNOPSIS
        Downloads a Markdown source to a presenter-owned temporary file.
    .DESCRIPTION
        Uses the existing WebClient source acquisition behavior and disposes the client after the download.
    .PARAMETER Url
        HTTP or HTTPS Markdown source URL.
    .PARAMETER DestinationPath
        Local temporary Markdown path.
    .EXAMPLE
        Save-DeckWebSource -Url 'https://example.com/deck.md' -DestinationPath '/tmp/deck.md'
        Downloads the source to the specified temporary path.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Url,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$DestinationPath
    )

    $webClient = [System.Net.WebClient]::new()
    try {
        $webClient.DownloadFile($Url, $DestinationPath)
    } finally {
        $webClient.Dispose()
    }
}
