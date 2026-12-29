function Import-DeckDependency {
    <#
    .SYNOPSIS
        Imports TextMate and PwshSpectreConsole with automatic installation fallback.

    .DESCRIPTION
        Attempts to import the modules required for syntax highlighting and terminal rendering.
        TextMate 0.4+ does not declare PwshSpectreConsole as a required module, so Deck loads both explicitly.
        Implements a three-tier loading strategy:

        1. Try Import-Module (module already installed)
        2. Try Install-PSResource + Import-Module (auto-install from PSGallery)
        3. Show-SadFace + Terminate (installation failed, show help)

        This function ensures Deck presentations work out of the box by automatically
        handling the TextMate dependency without user intervention in most cases.

        On failure, displays friendly ASCII art and manual installation instructions before
        terminating the script with a proper error record.

    .EXAMPLE
        Import-DeckDependency
        # Module already installed: Loads successfully
        # Module missing: Attempts install, then loads
        # Install fails: Shows help and exits

        Standard usage at the beginning of Show-Deck function.

    .EXAMPLE
        Import-DeckDependency -Verbose
        # VERBOSE: Checking Deck rendering dependencies
        # VERBOSE: Loaded Deck dependencies: TextMate, PwshSpectreConsole

        Verbose output shows loading progress.

    .OUTPUTS
        None. Loads module into session or terminates script on failure.

    .NOTES
        Dependency Requirements:
        - Modules: TextMate and PwshSpectreConsole
        - Repository: PSGallery (default PowerShell repository)
        - Required for: Syntax-highlighted code block rendering + all terminal rendering in Deck

        Installation Methods:
        - Primary: Install-PSResource (PSResourceGet module, PowerShell 7.6+)
        - Fallback: Users can manually install with Install-Module (older systems)
        - TrustRepository: Uses -TrustRepository to avoid confirmation prompts

        Error Handling:
        - Import failure: Caught, proceeds to auto-install
        - Install failure: Caught, displays help, terminates
        - Termination: Uses $PSCmdlet.ThrowTerminatingError() for proper error record

        Error Record Details:
        - ErrorId: 'DependencyLoadFailure'
        - Category: NotInstalled
        - TargetObject: 'TextMate'
        - Exception: Generic exception with message

        User Experience:
        - Success: Silent operation (unless -Verbose)
        - First run: Brief delay during auto-install
        - Failure: Friendly ASCII art + manual installation instructions

        Verbose Messages:
        - "Checking Deck rendering dependencies"
        - "Deck dependencies not found: <modules>. Attempting to install..."
        - "Loaded Deck dependencies: TextMate, PwshSpectreConsole"
        - "Dependency check complete"

        Warning Messages:
        - "Deck dependencies not found: <modules>. Attempting to install..."

        Related Functions:
        - Show-SadFace: Called on installation failure
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([void])]
    param()

    begin {
        Write-Verbose 'Checking Deck rendering dependencies'
    }

    process {
        $dependencyNames = @('TextMate', 'PwshSpectreConsole')
        $loadedModuleNames = @(Get-Module -Name $dependencyNames | Select-Object -ExpandProperty Name)

        if ($dependencyNames.Count -eq $loadedModuleNames.Count) {
            Write-Verbose 'Deck rendering dependencies are already loaded'
            return
        }

        $modulesToInstall = @(
            foreach ($dependencyName in $dependencyNames) {
                if ($dependencyName -notin $loadedModuleNames -and
                    -not (Get-Module -ListAvailable -Name $dependencyName | Select-Object -First 1)) {
                    $dependencyName
                }
            }
        )

        if ($modulesToInstall.Count -gt 0) {
            $moduleList = $modulesToInstall -join ', '
            Write-Warning "Deck dependencies not found: $moduleList. Attempting to install..."

            try {
                if ($PSCmdlet.ShouldProcess($moduleList, 'Install modules from PSGallery')) {
                    Install-PSResource -Name $modulesToInstall -Repository PSGallery -TrustRepository -ErrorAction Stop
                    Write-Verbose "Installed Deck dependencies: $moduleList"
                }
            } catch {
                Show-SadFace

                $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                    [System.Exception]::new("Failed to install Deck dependencies: $moduleList"),
                    'DependencyInstallFailure',
                    [System.Management.Automation.ErrorCategory]::NotInstalled,
                    $moduleList
                )
                $PSCmdlet.ThrowTerminatingError($errorRecord)
            }
        }

        $moduleList = $dependencyNames -join ', '
        try {
            if ($PSCmdlet.ShouldProcess($moduleList, 'Import modules')) {
                Import-Module -Name $dependencyNames -ErrorAction Stop
                Write-Verbose "Loaded Deck dependencies: $moduleList"
            }
        } catch {
            Show-SadFace

            $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                [System.Exception]::new("Failed to import installed Deck dependencies: $moduleList"),
                'DependencyImportFailure',
                [System.Management.Automation.ErrorCategory]::InvalidOperation,
                $moduleList
            )
            $PSCmdlet.ThrowTerminatingError($errorRecord)
        }
    }

    end {
        Write-Verbose 'Dependency check complete'
    }
}
