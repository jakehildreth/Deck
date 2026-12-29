BeforeAll {
    $modulePath = Split-Path -Parent $PSScriptRoot
    Import-Module (Join-Path $modulePath 'Deck.psd1') -Force
    $script:command = Get-Command Show-Deck
}

Describe 'Show-Deck presenter parameter sets' -Tag 'Integration' {
    It 'Defines ordinary, presenter, and audience parameter sets' {
        $sets = @($script:command.ParameterSets)
        $sets.Name | Should -Contain 'Ordinary'
        $sets.Name | Should -Contain 'Presenter'
        $sets.Name | Should -Contain 'Audience'
        $script:command.DefaultParameterSet | Should -Be 'Ordinary'
    }

    It 'Requires Path in ordinary and presenter modes only' {
        $sets = @($script:command.ParameterSets)
        foreach ($name in 'Ordinary', 'Presenter') {
            $path = $sets.Where({ $_.Name -eq $name }).Parameters.Where({ $_.Name -eq 'Path' })
            $path.IsMandatory | Should -BeTrue
        }
        $audience = $sets.Where({ $_.Name -eq 'Audience' })
        $audience.Parameters.Name | Should -Not -Contain 'Path'
    }

    It 'Requires PresenterMode and permits Strict and StartSlide in presenter mode' {
        $set = $script:command.ParameterSets.Where({ $_.Name -eq 'Presenter' })
        $set.Parameters.Where({ $_.Name -eq 'PresenterMode' }).IsMandatory | Should -BeTrue
        $set.Parameters.Name | Should -Contain 'Strict'
        $set.Parameters.Name | Should -Contain 'StartSlide'
        $set.Parameters.Name | Should -Not -Contain 'AudienceMode'
    }

    It 'Allows audience discovery while retaining optional explicit connection data' {
        $set = $script:command.ParameterSets.Where({ $_.Name -eq 'Audience' })
        $set.Parameters.Where({ $_.Name -eq 'AudienceMode' }).IsMandatory | Should -BeTrue
        foreach ($name in 'SessionId', 'Endpoint') {
            $set.Parameters.Where({ $_.Name -eq $name }).IsMandatory | Should -BeFalse
        }
        $set.Parameters.Name | Should -Not -Contain 'Strict'
        $set.Parameters.Name | Should -Not -Contain 'StartSlide'
        $set.Parameters.Name | Should -Not -Contain 'PresenterMode'
    }

    It 'Rejects Strict in audience mode during parameter binding' {
        { Show-Deck -AudienceMode -SessionId 'session' -Endpoint 'endpoint' -Strict } |
            Should -Throw -ExceptionType ([System.Management.Automation.ParameterBindingException])
    }

    It 'Rejects Path in audience mode during parameter binding' {
        { Show-Deck -AudienceMode -SessionId 'session' -Endpoint 'endpoint' -Path 'deck.md' } |
            Should -Throw -ExceptionType ([System.Management.Automation.ParameterBindingException])
    }
}
