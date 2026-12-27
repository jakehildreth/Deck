function Complete-DeckProtocolRead {
    <#
    .SYNOPSIS
        Advances a pending protocol read without blocking.
    .DESCRIPTION
        Returns null while IO is pending, starts the payload read after a valid header, and returns a validated
        envelope when complete.
    .PARAMETER Read
        Pending state returned by Start-DeckProtocolRead.
    .EXAMPLE
        $message = Complete-DeckProtocolRead -Read $read
        Polls one pending read.
    .EXAMPLE
        if ($null -ne (Complete-DeckProtocolRead -Read $read)) { 'Ready' }
        Checks whether a frame is available.
    .EXAMPLE
        $message = Complete-DeckProtocolRead -Read $read
        $message.revision
        Reads a completed envelope revision.
    .OUTPUTS
        System.Management.Automation.PSCustomObject or null.
    .NOTES
        End-of-stream, invalid frames, and protocol failures are terminating errors for the owning connection loop.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][psobject]$Read
    )

    if ($Read.Stage -in @('Done', 'Failed') -or -not $Read.Task.IsCompleted) {
        return $null
    }
    try {
        if ($Read.Stage -eq 'Header') {
            $null = $Read.Task.GetAwaiter().GetResult()
            $length = [System.BitConverter]::ToInt32($Read.Header, 0)
            if ($length -le 0 -or $length -gt $Read.MaximumLength) {
                $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                    [System.IO.InvalidDataException]::new(
                        "Invalid protocol payload length $length. The limit is $($Read.MaximumLength) bytes."),
                    'DeckProtocolInvalidFrameLength',
                    [System.Management.Automation.ErrorCategory]::InvalidData,
                    $length
                )
                $PSCmdlet.ThrowTerminatingError($errorRecord)
            }
            $Read.Payload = [byte[]]::new($length)
            $Read.Stage = 'Payload'
            $Read.Task = $Read.Stream.ReadExactlyAsync($Read.Payload, 0, $length).AsTask()
            if (-not $Read.Task.IsCompleted) {
                return $null
            }
        }
        $null = $Read.Task.GetAwaiter().GetResult()
        $Read.Stage = 'Done'
        $messageParameters = @{
            Bytes = $Read.Payload
            SessionId = $Read.SessionId
            ExpectedMessageType = $Read.ExpectedMessageType
        }
        ConvertFrom-DeckProtocolMessage @messageParameters
    } catch {
        $Read.Stage = 'Failed'
        $PSCmdlet.ThrowTerminatingError($_)
    }
}
