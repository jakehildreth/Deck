function Get-DeckProtocolDefinition {
    <#
    .SYNOPSIS
        Gets the Deck protocol message and frame definitions.
    .DESCRIPTION
        Defines the protocol version, valid message names, and per-message frame limits for protocol readers
        and writers.
    .EXAMPLE
        $definition = Get-DeckProtocolDefinition
        $definition.MessageTypes
        Lists every valid protocol message name.
    .EXAMPLE
        $definition = Get-DeckProtocolDefinition
        $definition.FrameLimits['presentation']
        Gets the sanitized-presentation frame limit.
    .EXAMPLE
        $definition = Get-DeckProtocolDefinition
        $definition.ProtocolVersion
        Gets the protocol version used in new envelopes.
    .OUTPUTS
        System.Management.Automation.PSCustomObject
        The protocol version, message names, and frame limits.
    .NOTES
        This is the single source for protocol message names and presentation/control size limits.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    $presentationLimit = 16MB
    $controlLimit = 64KB
    $frameLimits = [ordered]@{
        audienceHello = $controlLimit
        connectionAccepted = $controlLimit
        connectionRejected = $controlLimit
        presentation = $presentationLimit
        navigationSnapshot = $controlLimit
        renderComplete = $controlLimit
        renderError = $controlLimit
    }

    [pscustomobject]@{
        ProtocolVersion = 1
        MessageTypes = @($frameLimits.Keys)
        FrameLimits = $frameLimits
    }
}
