function Test-DeckConsoleKeyAvailable {
    <#
    .SYNOPSIS
        Tests whether a console key is available without blocking.
    .OUTPUTS
        Boolean indicating whether a key can be read.
    #>
    [OutputType([bool])]
    param()

    return [Console]::KeyAvailable
}
