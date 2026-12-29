BeforeAll {
    $modulePath = Split-Path -Parent $PSScriptRoot
    Import-Module PwshSpectreConsole -ErrorAction Stop

    . (Join-Path $modulePath 'Private/Get-TerminalDimension.ps1')
    . (Join-Path $modulePath 'Private/Get-SpectreColorFromSetting.ps1')
    . (Join-Path $modulePath 'Private/Resolve-FadeStyle.ps1')
    . (Join-Path $modulePath 'Private/ConvertTo-TruncatedText.ps1')
    . (Join-Path $modulePath 'Private/ConvertTo-CodeBlockSegment.ps1')
    . (Join-Path $modulePath 'Private/ConvertTo-SpectreMarkup.ps1')
    . (Join-Path $modulePath 'Private/Format-ProgressiveBulletLine.ps1')
    . (Join-Path $modulePath 'Private/ConvertTo-DeckSemanticSlide.ps1')
    . (Join-Path $modulePath 'Private/ConvertTo-TableCell.ps1')
    . (Join-Path $modulePath 'Private/New-TableRenderable.ps1')
    . (Join-Path $modulePath 'Private/Show-PresenterScreen.ps1')

    $script:render = {
        param(
            $Renderable,
            [int]$Width,
            [int]$Height,
            [switch]$Ansi
        )

        $writer = [System.IO.StringWriter]::new()
        $settings = [Spectre.Console.AnsiConsoleSettings]::new()
        $settings.Ansi = if ($Ansi.IsPresent) { [Spectre.Console.AnsiSupport]::Yes } else { [Spectre.Console.AnsiSupport]::No }
        $settings.ColorSystem = [Spectre.Console.ColorSystem]::TrueColor
        $settings.Out = [Spectre.Console.AnsiConsoleOutput]::new($writer)
        $console = [Spectre.Console.AnsiConsole]::Create($settings)
        $console.Profile.Width = $Width
        $console.Profile.Height = $Height
        $console.Write($Renderable)
        $writer.ToString()
    }

    Mock Out-SpectreHost { param($Data) $script:rendered = $Data }
}

Describe 'Show-PresenterScreen' -Tag 'Integration' {
    BeforeEach {
        $script:rendered = $null
        $settings = @{
            foreground  = 'white'
            fadeBullets = $false
            fadeColor   = $null
        }
    }

    It 'Renders the Open divider layout at exactly 77x17' {
        $slide = [PSCustomObject]@{
            Number  = 1
            Content = "# Release checklist`n`nShip it."
            Notes   = 'Remember this.'
            IsBlank = $false
        }

        $metrics = Show-PresenterScreen -Slide $slide -Settings $settings -CurrentSlide 1 -TotalSlides 3 -AudienceStatus Synced -PairingCode '0042' -DeckName 'UAT-MustFix.md' -Width 77 -Height 17
        $output = (& $script:render $script:rendered 77 17) -replace "$([char]27)\[[0-9;]*m", ''
        $lines = $output.TrimEnd() -split '\r?\n'

        $lines.Count | Should -Be 16
        $lines[0] | Should -Match 'Release checklist'
        $lines[0] | Should -Match 'NOTES'
        $output | Should -Match '╭'
        $output | Should -Match 'Release checklist'
        $output | Should -Match 'UAT-MustFix\.md \| Slide 1/3 \| Audience synced \| Session Code 0042'
        $output | Should -Not -Match 'SLIDE CONTENT|SPEAKER NOTES'
        $output | Should -Match ' NOTES'
        $output | Should -Match 'Ship it\.'
        $output | Should -Match 'Remember this\.'
        $output | Should -Match '│'
        $output | Should -Match '│\s{2,}UAT-MustFix\.md \| Slide 1/3 \| Audience synced \| Session Code 0042'
        ([Array]::FindIndex($lines, [Predicate[string]]{ param($line) $line -match 'Slide 1/3' })) |
            Should -BeGreaterThan ([Array]::FindIndex($lines, [Predicate[string]]{ param($line) $line -match 'Ship it\.' }))
        $metrics.ContentWidth | Should -Be 36
        $metrics.ContentHeight | Should -Be 12
        $metrics.IsBelowMinimum | Should -BeFalse
    }

    It 'Keeps the connection code visible while the audience is disconnected' {
        $slide = [PSCustomObject]@{
            Number  = 1
            Content = '# Disconnected'
            Notes   = ''
            IsBlank = $false
        }

        $null = Show-PresenterScreen -Slide $slide -Settings $settings -AudienceStatus Disconnected -PairingCode '0042' -DeckName 'UAT-MustFix.md' -Width 77 -Height 17
        $output = & $script:render $script:rendered 77 17

        $output | Should -Match 'UAT-MustFix\.md \| Slide 1/1 \| Audience disconnected \| Session Code 0042'
    }

    It 'Reads host dimensions through Get-TerminalDimension' {
        Mock Get-TerminalDimension { @{ Width = 100; Height = 29 } }
        $slide = [PSCustomObject]@{
            Number  = 1
            Content = '# Dimensions'
            Notes   = ''
            IsBlank = $false
        }

        $metrics = Show-PresenterScreen -Slide $slide -Settings $settings

        $metrics.ContentWidth | Should -Be 47
        $metrics.ContentHeight | Should -Be 25
        Should -Invoke Get-TerminalDimension -Times 1 -Exactly
    }

    It 'Strips supported color markup from the compact title' {
        $slide = [PSCustomObject]@{
            Number  = 1
            Content = '# <red>Release</red> <span style="color:cyan">checklist</span>'
            Notes   = ''
            IsBlank = $false
        }

        $null = Show-PresenterScreen -Slide $slide -Settings $settings -Width 77 -Height 17
        $output = & $script:render $script:rendered 77 17

        $output | Should -Match 'Release checklist'
        $output | Should -Not -Match '<red>|</red>|<span|</span>'
    }

    It 'Uses canonical markup cleanup for compact titles' {
        $slide = [PSCustomObject]@{
            Number  = 1
            Content = '# <span style="color: cyan">Release</span> **checklist**'
            Notes   = ''
            IsBlank = $false
        }

        $null = Show-PresenterScreen -Slide $slide -Settings $settings -Width 77 -Height 17
        $output = & $script:render $script:rendered 77 17

        $output | Should -Match 'Release checklist'
        $output | Should -Not -Match '<span|</span>|\*\*'
    }

    It 'Uses a heading after a leading image as the compact title' {
        $slide = [PSCustomObject]@{
            Number  = 1
            Content = @'
![Logo](logo.png)

### GitHub

This slide demonstrates an image-first title.
'@
            Notes   = ''
            IsBlank = $false
        }

        $null = Show-PresenterScreen -Slide $slide -Settings $settings -Width 100 -Height 20
        $output = & $script:render $script:rendered 100 20

        $output | Should -Match 'GitHub'
        $output | Should -Match 'Image: Logo -- logo\.png'
        $output | Should -Match 'This slide demonstrates an image-first title\.'
        $output | Should -Not -Match '###'
        ([regex]::Matches($output, 'GitHub')).Count | Should -Be 1
    }

    It 'Displays rendered text without mixing it into metrics output' {
        Mock Out-SpectreHost { param($Data) $script:rendered = $Data; 'rendered text' }
        Mock Write-Host { }
        $slide = [PSCustomObject]@{
            Number  = 1
            Content = '# Output'
            Notes   = ''
            IsBlank = $false
        }

        $result = Show-PresenterScreen -Slide $slide -Settings $settings -Width 77 -Height 17

        @($result).Count | Should -Be 1
        $result.ContentWidth | Should -Be 36
        Should -Invoke Write-Host -Times 1 -Exactly
    }

    It 'Shows an untitled title and explicit empty-pane placeholders' {
        $slide = [PSCustomObject]@{
            Number  = 2
            Content = '<!-- intentionally blank -->'
            Notes   = ''
            IsBlank = $true
        }

        $null = Show-PresenterScreen -Slide $slide -Settings $settings -CurrentSlide 2 -TotalSlides 3 -Width 77 -Height 17
        $output = & $script:render $script:rendered 77 17

        $output | Should -Match 'Untitled slide'
        $output | Should -Match 'No non-title content'
        $output | Should -Match 'No speaker notes'
        $output | Should -Not -Match 'intentionally blank'
    }

    It 'Renders bullets code tables images and stacked columns in source order' {
        $slide = [PSCustomObject]@{
            Number  = 1
            Content = @'
# Release checklist

Intro text
* first bullet
* second bullet
* third bullet
|||
Column two text

```powershell
Get-Process
```

| Check | Owner | Evidence |
| ----- | ----- | -------- |
| Render | Jake | PTY capture |

![Process diagram](docs/diagram.png)
'@
            Notes   = 'Notes'
            IsBlank = $false
        }

        $null = Show-PresenterScreen -Slide $slide -Settings $settings -VisibleBullets 2 -Width 100 -Height 30
        $output = & $script:render $script:rendered 100 30

        $output | Should -Match 'Intro text'
        $output | Should -Match '\* first bullet'
        $output | Should -Match '\* second bullet'
        $output | Should -Match 'o Upcoming: third bullet'
        $output | Should -Match 'Column two text'
        $output | Should -Match '\[powershell\]'
        $output | Should -Match 'Get-Process'
        $output | Should -Match 'Check'
        $output | Should -Match 'Owner'
        $output | Should -Match 'Evidence'
        $output | Should -Match 'Image: Process diagram -- docs/diagram\.png'
        $output | Should -Match '(?s)Intro text.*Column two text.*Get-Process.*Process diagram'
        $output | Should -Not -Match '\|\|\|'
    }

    It 'Keeps a fenced column delimiter inside its code block' {
        Mock Test-TextMate { $false }
        $slide = [PSCustomObject]@{
            Number  = 1
            Content = (@('# Code literal', '', '```text', '|||', '```') -join "`n")
            Notes   = ''
            IsBlank = $false
        }

        $null = Show-PresenterScreen -Slide $slide -Settings $settings -Width 100 -Height 20
        $output = & $script:render $script:rendered 100 20

        $output | Should -Match '\[text\]'
        $output | Should -Match '\|\|\|'
    }

    It 'Keeps an inline column delimiter in the text' {
        $slide = [PSCustomObject]@{
            Number  = 1
            Content = '# Inline delimiter' + "`n`n" + 'Use `|||` literally'
            Notes   = ''
            IsBlank = $false
        }

        $null = Show-PresenterScreen -Slide $slide -Settings $settings -Width 100 -Height 20
        $output = (& $script:render $script:rendered 100 20) -replace "$([char]27)\[[0-9;]*m", ''

        $output | Should -Match 'Use \|\|\| literally'
    }

    It 'Routes image bullets through reveal upcoming and fade state' {
        $settings.fadeBullets = $true
        $slide = [PSCustomObject]@{
            Number  = 1
            Content = @'
# Image bullets

* ![diagram](diagram.png)
* following bullet
* final bullet
'@
            Notes   = ''
            IsBlank = $false
        }

        $null = Show-PresenterScreen -Slide $slide -Settings $settings -VisibleBullets 2 -Width 100 -Height 20
        $output = & $script:render $script:rendered 100 20 -Ansi
        $imageLine = ($output -split '\r?\n' | Where-Object { $_ -match 'Image: diagram' }).Split('│')[0]
        $followingLine = ($output -split '\r?\n' | Where-Object { $_ -match '\* following bullet' }).Split('│')[0]

        $output | Should -Match '\* Image: diagram -- diagram\.png'
        $output | Should -Match '\* following bullet'
        $output | Should -Match 'o Upcoming: final bullet'
        $output | Should -Not -Match 'o Upcoming: following bullet'
        $imageLine | Should -Match "^\s*$([char]27)\[2m"
        $followingLine | Should -Not -Match "^\s*$([char]27)\[2m"
    }

    It 'Applies fixed fadeColor to formatted image-bullet text' {
        $settings.fadeBullets = $true
        $settings.fadeColor = 'grey19'
        $slide = [PSCustomObject]@{
            Number  = 1
            Content = @'
# Formatted image bullet

* see <red>alert</red> ![diagram](diagram.png)
* current bullet
'@
            Notes   = ''
            IsBlank = $false
        }

        $null = Show-PresenterScreen -Slide $slide -Settings $settings -VisibleBullets 2 -Width 100 -Height 20
        $output = & $script:render $script:rendered 100 20 -Ansi
        $alertLine = ($output -split '\r?\n' | Where-Object { $_ -match 'alert' }).Split('│')[0]

        $output | Should -Match 'Image: diagram -- diagram\.png'
        $alertLine | Should -Match "$([char]27)\[38;5;236m"
        $alertLine | Should -Not -Match "$([char]27)\[38;5;9m"
    }

    It 'Uses canonical inline markup and TextMate highlighting' {
        Mock Test-TextMate { $true }
        $slide = [PSCustomObject]@{
            Number  = 1
            Content = @'
# Canonical

**bold**

```powershell
Get-Process
```
'@
            Notes   = ''
            IsBlank = $false
        }

        $null = Show-PresenterScreen -Slide $slide -Settings $settings -Width 100 -Height 20
        $output = & $script:render $script:rendered 100 20 -Ansi

        $output | Should -Not -Match '\*\*bold\*\*'
        $output | Should -Match 'bold'
        $output | Should -Match 'Get-Process'
        Should -Invoke Test-TextMate -Times 1 -Exactly -ParameterFilter { $Language -eq 'powershell' }
    }

    It 'Converts TextMate documents through ToSpectre before rendering' {
        Mock Test-TextMate { $true }
        $script:fakeRenderable = [Spectre.Console.Text]::new('Get-Process')
        $script:convertedToSpectre = $false
        $document = [PSCustomObject]@{ Text = 'Get-Process' }
        $document | Add-Member -MemberType ScriptMethod -Name ToSpectre -Value {
            $script:convertedToSpectre = $true
            $script:fakeRenderable
        }
        function Format-TextMate {
            param(
                [Parameter(ValueFromPipeline = $true)][object]$InputObject,
                [string]$Language
            )
            process { $document }
        }
        $slide = [PSCustomObject]@{
            Number  = 1
            Content = "# TextMate API`n`n``````powershell`nGet-Process`n``````"
            Notes   = ''
            IsBlank = $false
        }

        try {
            $null = Show-PresenterScreen -Slide $slide -Settings $settings -Width 100 -Height 20
        } finally {
            Remove-Item Function:Format-TextMate -ErrorAction SilentlyContinue
        }
        $output = & $script:render $script:rendered 100 20

        $script:convertedToSpectre | Should -BeTrue
        $output | Should -Match 'Get-Process'
    }

    It 'Keeps image syntax inside inline code spans as code' {
        $slide = [PSCustomObject]@{
            Number  = 1
            Content = @'
# Inline code

`![alt](image.png)` and ![real](real.png)
'@
            Notes   = ''
            IsBlank = $false
        }

        $null = Show-PresenterScreen -Slide $slide -Settings $settings -Width 100 -Height 20
        $output = & $script:render $script:rendered 100 20

        $output | Should -Match '!\[alt\]\(image\.png\)'
        $output | Should -Match 'Image: real -- real\.png'
        $output | Should -Not -Match 'Image: alt -- image\.png'
    }

    It 'Uses escaped plain code when TextMate highlighting is unavailable' {
        Mock Test-TextMate { $false }
        $slide = [PSCustomObject]@{
            Number  = 1
            Content = @'
# Fallback

```unsupported
<plain> code
```
'@
            Notes   = ''
            IsBlank = $false
        }

        $null = Show-PresenterScreen -Slide $slide -Settings $settings -Width 100 -Height 20
        $output = & $script:render $script:rendered 100 20

        $output | Should -Match '<plain> code'
        Should -Invoke Test-TextMate -Times 1 -Exactly -ParameterFilter { $Language -eq 'unsupported' }
    }

    It 'Fades older revealed bullets but not the current bullet' {
        $settings.fadeBullets = $true
        $slide = [PSCustomObject]@{
            Number  = 1
            Content = "# Bullets`n`n* first`n* second`n* third"
            Notes   = ''
            IsBlank = $false
        }

        $null = Show-PresenterScreen -Slide $slide -Settings $settings -VisibleBullets 2 -Width 100 -Height 17
        $output = & $script:render $script:rendered 100 17 -Ansi
        $firstLine = ($output -split '\r?\n' | Where-Object { $_ -match '\* first' }).Split('│')[0]
        $secondLine = ($output -split '\r?\n' | Where-Object { $_ -match '\* second' }).Split('│')[0]

        $firstLine | Should -Match "^\s*$([char]27)\[2m"
        $secondLine | Should -Not -Match "^\s*$([char]27)\[2m"
    }

    It 'Truncates overflow with counts and preserves every table column' {
        $content = @(
            '# Overflow'
            ''
            'This prose line is deliberately much longer than the thirty-six character presenter pane.'
            '| Alpha | Beta | Gamma | Delta |'
            '| ----- | ---- | ----- | ----- |'
            '| one   | two  | three | four  |'
            1..15 | ForEach-Object { "Line $_" }
        ) -join "`n"
        $slide = [PSCustomObject]@{
            Number  = 1
            Content = $content
            Notes   = ''
            IsBlank = $false
        }

        $null = Show-PresenterScreen -Slide $slide -Settings $settings -Width 77 -Height 17
        $output = & $script:render $script:rendered 77 17

        $output | Should -Match '\.\.\. \+\d+ chars'
        $output | Should -Match '\.\.\. \+10 hidden lines'
        foreach ($column in 'Alpha', 'Beta', 'Gamma', 'Delta') {
            $output | Should -Match $column
        }
        $output | Should -Not -Match 'Line 15'
    }

    It 'Clips an overflowing table by rendered lines at the minimum size' {
        $content = @(
            '# Tall table'
            '| Value |'
            '| ----- |'
            1..11 | ForEach-Object { "| Row $_ |" }
        ) -join "`n"
        $slide = [PSCustomObject]@{
            Number  = 1
            Content = $content
            Notes   = ''
            IsBlank = $false
        }

        $null = Show-PresenterScreen -Slide $slide -Settings $settings -Width 77 -Height 17
        $output = & $script:render $script:rendered 77 17

        $output | Should -Match 'Value'
        $output | Should -Match 'Row 1'
        $output | Should -Match 'Row 8'
        $output | Should -Not -Match 'Row 9'
        $output | Should -Not -Match 'Row 10'
        $output | Should -Not -Match 'Row 11'
        $output | Should -Match '\.\.\. \+4 hidden lines'
    }

    It 'Keeps twelve table columns inside the minimum presenter pane' {
        $headers = @('A', 'B', 'C', 'D', 'E', 'F', 'G', 'H', 'I', 'J', 'K', 'L')
        $content = @(
            '# Wide table'
            '| ' + ($headers -join ' | ') + ' |'
            '| ' + ((1..12 | ForEach-Object { '---' }) -join ' | ') + ' |'
            '| ' + ((1..12 | ForEach-Object { 'x' }) -join ' | ') + ' |'
        ) -join "`n"
        $slide = [PSCustomObject]@{
            Number  = 1
            Content = $content
            Notes   = ''
            IsBlank = $false
        }

        $null = Show-PresenterScreen -Slide $slide -Settings $settings -Width 77 -Height 17
        $output = & $script:render $script:rendered 77 17
        $plainOutput = $output -replace "$([char]27)\[[0-9;]*m", ''
        $tableHeader = $plainOutput -split '\r?\n' | Where-Object { $_ -match '\|A' }

        $plainOutput | Should -Match '\|A'
        $plainOutput | Should -Match '\|L'
        ($tableHeader.ToCharArray() | Where-Object { $_ -eq '|' }).Count | Should -Be 13
        $plainOutput | Should -Not -Match '\.\.\. \+\d+ hidden lines'
    }

    It 'Wraps notes applies rendered-line offsets and clamps after resize' {
        $sentence = 'abcdefghijklmnopqrstuvwxyz 0123456789 ABCDEFGHIJKLMNOPQRSTUVWXYZ abcdefghijklmnopqrstuvwxyz'
        $slide = [PSCustomObject]@{
            Number  = 1
            Content = '# Notes'
            Notes   = (1..10 | ForEach-Object { "Note $_ $sentence END$_" }) -join "`n"
            IsBlank = $false
        }

        $smallMetrics = Show-PresenterScreen -Slide $slide -Settings $settings -NotesOffset 999 -Width 77 -Height 17
        $smallOutput = & $script:render $script:rendered 77 17
        $largeMetrics = Show-PresenterScreen -Slide $slide -Settings $settings -NotesOffset $smallMetrics.EffectiveNotesOffset -Width 100 -Height 17

        $smallMetrics.MaximumNotesOffset | Should -BeGreaterThan 10
        $smallMetrics.EffectiveNotesOffset | Should -Be $smallMetrics.MaximumNotesOffset
        $smallOutput | Should -Match 'END10'
        $smallOutput | Should -Not -Match 'Note 1 '
        $largeMetrics.MaximumNotesOffset | Should -BeLessThan $smallMetrics.MaximumNotesOffset
        $largeMetrics.EffectiveNotesOffset | Should -Be $largeMetrics.MaximumNotesOffset
    }

    It 'Displays only metrics for a below-minimum warning' {
        Mock Out-SpectreHost { param($Data) $script:rendered = $Data; 'warning text' }
        Mock Write-Host { }
        $slide = [PSCustomObject]@{
            Number  = 1
            Content = '# Output'
            Notes   = ''
            IsBlank = $false
        }

        $result = Show-PresenterScreen -Slide $slide -Settings $settings -Width 76 -Height 16

        @($result).Count | Should -Be 1
        $result.IsBelowMinimum | Should -BeTrue
        Should -Invoke Write-Host -Times 1 -Exactly
    }

    It 'Shows only a dimension warning below minimum and recovers with state intact' {
        $slide = [PSCustomObject]@{
            Number  = 1
            Content = '# Size'
            Notes   = (1..20 | ForEach-Object { "Note $_" }) -join "`n"
            IsBlank = $false
        }

        $belowMetrics = Show-PresenterScreen -Slide $slide -Settings $settings -NotesOffset 5 -Width 76 -Height 16
        $belowOutput = & $script:render $script:rendered 76 16
        $recoveredMetrics = Show-PresenterScreen -Slide $slide -Settings $settings -NotesOffset $belowMetrics.EffectiveNotesOffset -Width 77 -Height 17
        $recoveredOutput = & $script:render $script:rendered 77 17
        $plainBelowOutput = $belowOutput -replace "$([char]27)\[[0-9;]*m", ''
        $plainRecoveredOutput = $recoveredOutput -replace "$([char]27)\[[0-9;]*m", ''

        $plainBelowOutput | Should -Match 'Current: 76x16'
        $plainBelowOutput | Should -Match 'Required: 77x17'
        $plainBelowOutput | Should -Match 'Resize to\s+restore the presenter display'
        $plainBelowOutput | Should -Not -Match 'NOTES'
        $plainBelowOutput | Should -Not -Match '\| Size\s'
        $belowMetrics.IsBelowMinimum | Should -BeTrue
        $belowMetrics.EffectiveNotesOffset | Should -Be 5
        $recoveredMetrics.IsBelowMinimum | Should -BeFalse
        $recoveredMetrics.EffectiveNotesOffset | Should -Be 5
        $plainRecoveredOutput | Should -Match 'NOTES'
    }
}

Describe 'Update-PresenterNotesOffset' -Tag 'Integration' {
    It 'Returns <Expected> for <Action> from offset <Offset>' -ForEach @(
        @{ Action = 'NotesDown'; Offset = 3; MaximumOffset = 10; PageSize = 5; Expected = 4 }
        @{ Action = 'NotesUp'; Offset = 3; MaximumOffset = 10; PageSize = 5; Expected = 2 }
        @{ Action = 'NotesPageDown'; Offset = 3; MaximumOffset = 10; PageSize = 5; Expected = 8 }
        @{ Action = 'NotesPageUp'; Offset = 3; MaximumOffset = 10; PageSize = 5; Expected = 0 }
        @{ Action = 'NotesTop'; Offset = 7; MaximumOffset = 10; PageSize = 5; Expected = 0 }
        @{ Action = 'NotesBottom'; Offset = 3; MaximumOffset = 10; PageSize = 5; Expected = 10 }
        @{ Action = 'NotesDown'; Offset = 10; MaximumOffset = 10; PageSize = 5; Expected = 10 }
        @{ Action = 'None'; Offset = 3; MaximumOffset = 10; PageSize = 5; Expected = 3 }
    ) {
        Update-PresenterNotesOffset -Action $Action -Offset $Offset -MaximumOffset $MaximumOffset -PageSize $PageSize |
            Should -Be $Expected
    }

    It 'Handles <Action> with slide change <SlideChanged> and below minimum <BelowMinimum>' -ForEach @(
        @{ Action = 'Next'; Offset = 7; MaximumOffset = 10; PageSize = 5; SlideChanged = $true; BelowMinimum = $false; Expected = 0 }
        @{ Action = 'Next'; Offset = 7; MaximumOffset = 10; PageSize = 5; SlideChanged = $false; BelowMinimum = $false; Expected = 7 }
        @{ Action = 'Help'; Offset = 7; MaximumOffset = 10; PageSize = 5; SlideChanged = $false; BelowMinimum = $false; Expected = 7 }
        @{ Action = 'End'; Offset = 7; MaximumOffset = 10; PageSize = 5; SlideChanged = $false; BelowMinimum = $false; Expected = 7 }
        @{ Action = 'NotesBottom'; Offset = 7; MaximumOffset = 10; PageSize = 5; SlideChanged = $false; BelowMinimum = $true; Expected = 7 }
        @{ Action = 'NotesBottom'; Offset = 7; MaximumOffset = 10; PageSize = 5; SlideChanged = $true; BelowMinimum = $true; Expected = 0 }
        @{ Action = 'None'; Offset = 12; MaximumOffset = 10; PageSize = 5; SlideChanged = $false; BelowMinimum = $false; Expected = 10 }
    ) {
        Update-PresenterNotesOffset -Action $Action -Offset $Offset -MaximumOffset $MaximumOffset -PageSize $PageSize -SlideChanged:$SlideChanged -BelowMinimum:$BelowMinimum |
            Should -Be $Expected
    }
}
