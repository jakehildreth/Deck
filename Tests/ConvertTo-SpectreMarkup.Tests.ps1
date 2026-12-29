BeforeAll {
    # Load Spectre.Console assembly (the function uses [Spectre.Console.Markup]::Escape)
    Import-Module TextMate -ErrorAction Stop
    Import-Module PwshSpectreConsole -ErrorAction Stop

    # Dot-source the private function for testing
    . "$PSScriptRoot/../Private/ConvertTo-SpectreMarkup.ps1"
}

Describe 'ConvertTo-SpectreMarkup' -Tag 'Unit' {
    Context 'Bold formatting' {
        It 'Converts **bold** syntax' {
            $result = ConvertTo-SpectreMarkup -Text 'This is **bold** text'
            $result | Should -Be 'This is [bold]bold[/] text'
        }

        It 'Converts __bold__ syntax' {
            $result = ConvertTo-SpectreMarkup -Text 'This is __bold__ text'
            $result | Should -Be 'This is [bold]bold[/] text'
        }

        It 'Handles multiple bold sections' {
            $result = ConvertTo-SpectreMarkup -Text '**First** and **second** bold'
            $result | Should -Be '[bold]First[/] and [bold]second[/] bold'
        }
    }

    Context 'Italic formatting' {
        It 'Converts *italic* syntax' {
            $result = ConvertTo-SpectreMarkup -Text 'This is *italic* text'
            $result | Should -Be 'This is [italic]italic[/] text'
        }

        It 'Converts _italic_ syntax' {
            $result = ConvertTo-SpectreMarkup -Text 'This is _italic_ text'
            $result | Should -Be 'This is [italic]italic[/] text'
        }

        It 'Handles multiple italic sections' {
            $result = ConvertTo-SpectreMarkup -Text '*First* and *second* italic'
            $result | Should -Be '[italic]First[/] and [italic]second[/] italic'
        }
    }

    Context 'Inline code formatting' {
        It 'Converts `code` syntax' {
            $result = ConvertTo-SpectreMarkup -Text 'This is `inline code` text'
            $result | Should -Be 'This is [grey on grey15]inline code[/] text'
        }

        It 'Handles multiple code sections' {
            $result = ConvertTo-SpectreMarkup -Text 'Use `Get-Process` or `Get-Service` cmdlets'
            $result | Should -Be 'Use [grey on grey15]Get-Process[/] or [grey on grey15]Get-Service[/] cmdlets'
        }

        It 'Leaves angle brackets untouched in code (Spectre markup only treats [ ] as special)' {
            $text = 'Use `<red>text</red>` for colors'
            $result = ConvertTo-SpectreMarkup -Text $text
            $result | Should -Be 'Use [grey on grey15]<red>text</red>[/] for colors'
        }

        It 'Escapes square brackets in code by doubling' {
            $text = 'Use `[bold]text[/]` for bold'
            $result = ConvertTo-SpectreMarkup -Text $text
            $result | Should -Be 'Use [grey on grey15][[bold]]text[[/]][/] for bold'
        }
    }

    Context 'Strikethrough formatting' {
        It 'Converts ~~strikethrough~~ syntax' {
            $result = ConvertTo-SpectreMarkup -Text 'This is ~~strikethrough~~ text'
            $result | Should -Be 'This is [strikethrough]strikethrough[/] text'
        }

        It 'Handles multiple strikethrough sections' {
            $result = ConvertTo-SpectreMarkup -Text '~~First~~ and ~~second~~ strikethrough'
            $result | Should -Be '[strikethrough]First[/] and [strikethrough]second[/] strikethrough'
        }
    }

    Context 'Mixed formatting' {
        It 'Handles bold and italic together' {
            $result = ConvertTo-SpectreMarkup -Text 'Text with **bold** and *italic* formatting'
            $result | Should -Be 'Text with [bold]bold[/] and [italic]italic[/] formatting'
        }

        It 'Handles bold and code together' {
            $result = ConvertTo-SpectreMarkup -Text 'Use **PowerShell** with `Get-Process` cmdlet'
            $result | Should -Be 'Use [bold]PowerShell[/] with [grey on grey15]Get-Process[/] cmdlet'
        }

        It 'Handles all formatting types' {
            $result = ConvertTo-SpectreMarkup -Text '**bold** *italic* `code` ~~strike~~'
            $result | Should -Be '[bold]bold[/] [italic]italic[/] [grey on grey15]code[/] [strikethrough]strike[/]'
        }
    }

    Context 'Edge cases' {
        It 'Returns unchanged text with no markdown' {
            $result = ConvertTo-SpectreMarkup -Text 'Plain text with no formatting'
            $result | Should -Be 'Plain text with no formatting'
        }

        It 'Handles empty string' {
            $result = ConvertTo-SpectreMarkup -Text ''
            $result | Should -Be ''
        }

        It 'Handles text with existing Spectre markup' {
            $result = ConvertTo-SpectreMarkup -Text '[red]Already marked up[/]'
            $result | Should -Be '[red]Already marked up[/]'
        }
    }

    Context 'Pipeline support' {
        It 'Accepts input from pipeline' {
            $result = 'This is **bold**' | ConvertTo-SpectreMarkup
            $result | Should -Be 'This is [bold]bold[/]'
        }

        It 'Processes multiple pipeline items' {
            $results = 'First **bold**', 'Second *italic*' | ConvertTo-SpectreMarkup
            $results[0] | Should -Be 'First [bold]bold[/]'
            $results[1] | Should -Be 'Second [italic]italic[/]'
        }
    }

    Context 'Color formatting' {
        It 'Converts simple color tag syntax' {
            $result = ConvertTo-SpectreMarkup -Text 'This is <red>red text</red>'
            $result | Should -Be 'This is [red]red text[/]'
        }

        It 'Converts span style color syntax' {
            $text = 'This is <span style="color:blue">blue text</span>'
            $result = ConvertTo-SpectreMarkup -Text $text
            $result | Should -Be 'This is [blue]blue text[/]'
        }

        It 'Handles multiple color sections' {
            $text = 'Text with <red>red</red> and <blue>blue</blue>'
            $result = ConvertTo-SpectreMarkup -Text $text
            $result | Should -Be 'Text with [red]red[/] and [blue]blue[/]'
        }

        It 'Handles color with bold' {
            $text = '**<red>bold red text</red>**'
            $result = ConvertTo-SpectreMarkup -Text $text
            $result | Should -Be '[bold][red]bold red text[/][/]'
        }

        It 'Handles color with italic' {
            $text = '*<blue>italic blue text</blue>*'
            $result = ConvertTo-SpectreMarkup -Text $text
            $result | Should -Be '[italic][blue]italic blue text[/][/]'
        }
    }

    Context 'Bullet rendering' {
        It 'Replaces dash bullet with unicode bullet' {
            $result = ConvertTo-SpectreMarkup -Text '- item text'
            $result | Should -Be '• item text'
        }

        It 'Replaces asterisk bullet with unicode bullet' {
            $result = ConvertTo-SpectreMarkup -Text '* item text'
            $result | Should -Be '• item text'
        }

        It 'Preserves leading indentation on dash bullet' {
            $result = ConvertTo-SpectreMarkup -Text '  - indented item'
            $result | Should -Be '  • indented item'
        }

        It 'Preserves leading indentation on asterisk bullet' {
            $result = ConvertTo-SpectreMarkup -Text '  * indented item'
            $result | Should -Be '  • indented item'
        }

        It 'Does not replace dash mid-line' {
            $result = ConvertTo-SpectreMarkup -Text 'foo - bar'
            $result | Should -Be 'foo - bar'
        }

        It 'Does not replace asterisk mid-line' {
            $result = ConvertTo-SpectreMarkup -Text 'foo * bar'
            $result | Should -Be 'foo * bar'
        }

        It 'Applies inline formatting after bullet replacement' {
            $result = ConvertTo-SpectreMarkup -Text '- **bold** item'
            $result | Should -Be '• [bold]bold[/] item'
        }

        It 'Applies inline code after bullet replacement' {
            $result = ConvertTo-SpectreMarkup -Text '- use `Get-Process` here'
            $result | Should -Be '• use [grey on grey15]Get-Process[/] here'
        }
    }

    Context 'Literal square brackets' {
        It 'Escapes literal brackets in <Text>' -ForEach @(
            @{ Text = 'Array $x[0]' }
            @{ Text = 'Use [draft] status' }
            @{ Text = 'PowerShell [CmdletBinding()]' }
            @{ Text = 'Use [/] status' }
        ) {
            $result = ConvertTo-SpectreMarkup -Text $Text

            { [Spectre.Console.Markup]::new($result) } | Should -Not -Throw
        }

        It 'Preserves generated Markdown and existing Spectre markup' {
            $result = ConvertTo-SpectreMarkup -Text '**Bold** [link](https://example.com) and [red]red[/]'

            $result | Should -Be '[bold]Bold[/] [link=https://example.com]link[/] and [red]red[/]'
            { [Spectre.Console.Markup]::new($result) } | Should -Not -Throw
        }
    }

    Context 'Semantic inlines' {
        It 'Converts nested formatting without reparsing inline code' {
            $code = [PSCustomObject]@{
                Type = 'Code'; Text = '**literal**'; Source = '`**literal**`'; Color = $null; Url = $null; Inlines = @()
            }
            $bold = [PSCustomObject]@{
                Type = 'Bold'; Text = '**literal**'; Source = '**`**literal**`**'; Color = $null; Url = $null; Inlines = @($code)
            }

            ConvertTo-SpectreMarkup -Inlines @($bold) | Should -Be '[bold][grey on grey15]**literal**[/][/]'
        }
    }

    Context 'Image syntax inside inline code' {
        It 'Escapes inline-code image syntax exactly once' {
            $result = ConvertTo-SpectreMarkup -Text '`![alt](image.png)`'
            $result | Should -Be '[grey on grey15]![[alt]](image.png)[/]'
        }

        It 'Preserves existing image escaping outside inline code' {
            $result = ConvertTo-SpectreMarkup -Text '![alt](image.png)'
            $result | Should -Be '![[alt]](image.png)'
        }
    }
}

