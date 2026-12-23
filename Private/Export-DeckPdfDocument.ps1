function Import-DeckPdfEngine {
    <#
    .SYNOPSIS
        Loads Deck's Microsoft.Playwright dependency.
    .DESCRIPTION
        Loads Playwright from Deck's bundled Core library directory when the module
        loader has not already loaded it.
    .EXAMPLE
        Import-DeckPdfEngine
        Loads Playwright for PDF export.
    .EXAMPLE
        Import-DeckPdfEngine -Verbose
        Loads Playwright and reports the assembly path when loading is needed.
    .EXAMPLE
        Import-DeckPdfEngine; [Microsoft.Playwright.Playwright]
        Loads Playwright and makes its API available to the caller.
    .OUTPUTS
        None.
    .NOTES
        The matching browser driver is bundled beside Microsoft.Playwright.dll.
    #>
    [CmdletBinding()]
    param()

    if ('Microsoft.Playwright.Playwright' -as [type]) { return }
    $assemblyPath = Join-Path $PSScriptRoot '..' 'Lib' 'Core' 'Microsoft.Playwright.dll'
    if (-not [System.IO.File]::Exists($assemblyPath)) {
        $exception = [System.IO.FileNotFoundException]::new("Microsoft.Playwright is missing from Deck's Lib/Core directory. Build or reinstall Deck.", $assemblyPath)
        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
            $exception,
            'DeckPdfEngineMissing',
            [System.Management.Automation.ErrorCategory]::ObjectNotFound,
            $assemblyPath
        )
        $PSCmdlet.ThrowTerminatingError($errorRecord)
    }
    Write-Verbose "Loading Playwright from $assemblyPath"
    Add-Type -Path $assemblyPath -ErrorAction Stop
}

function New-DeckPlaywright {
    <#
    .SYNOPSIS
        Creates a Playwright runtime.
    .DESCRIPTION
        Creates the runtime that owns browser discovery, launching, and cleanup.
    .EXAMPLE
        New-DeckPlaywright
        Creates a Playwright runtime.
    .EXAMPLE
        $playwright = New-DeckPlaywright
        Stores a runtime for a PDF rendering operation.
    .EXAMPLE
        New-DeckPlaywright | ForEach-Object { $_.Chromium }
        Creates a runtime and accesses its Chromium browser type.
    .OUTPUTS
        Microsoft.Playwright.IPlaywright.
    .NOTES
        Callers must dispose the returned runtime.
    #>
    [CmdletBinding()]
    param()

    [Microsoft.Playwright.Playwright]::CreateAsync().GetAwaiter().GetResult()
}

function Start-DeckPdfBrowserCandidate {
    <#
    .SYNOPSIS
        Launches and validates one Chromium browser candidate.
    .DESCRIPTION
        Launches a branded Chrome or Edge channel, or pinned Chromium when Channel
        is omitted. A successful return validates that the candidate is usable.
    .PARAMETER Playwright
        The Playwright runtime used for launching.
    .PARAMETER Channel
        The optional chrome or msedge browser channel.
    .EXAMPLE
        Start-DeckPdfBrowserCandidate -Playwright $playwright -Channel chrome
        Launches installed Chrome.
    .EXAMPLE
        Start-DeckPdfBrowserCandidate -Playwright $playwright -Channel msedge
        Launches installed Edge.
    .EXAMPLE
        Start-DeckPdfBrowserCandidate -Playwright $playwright
        Launches matching pinned Chromium.
    .OUTPUTS
        Microsoft.Playwright.IBrowser.
    .NOTES
        Launch failures are allowed to propagate so discovery can try the next candidate.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object]$Playwright,

        [Parameter()]
        [ValidateSet('chrome', 'msedge')]
        [string]$Channel
    )

    $options = [Microsoft.Playwright.BrowserTypeLaunchOptions]::new()
    $options.Headless = $true
    if ($Channel) { $options.Channel = $Channel }
    $Playwright.Chromium.LaunchAsync($options).GetAwaiter().GetResult()
}

function Install-DeckPlaywrightChromium {
    <#
    .SYNOPSIS
        Installs Playwright's matching pinned Chromium.
    .DESCRIPTION
        Runs Playwright's own installer so browser revisions always match the
        Microsoft.Playwright version bundled with Deck.
    .EXAMPLE
        Install-DeckPlaywrightChromium
        Installs Chromium when no branded browser is usable.
    .EXAMPLE
        Install-DeckPlaywrightChromium -Verbose
        Installs Chromium with Playwright's installation diagnostics.
    .EXAMPLE
        Install-DeckPlaywrightChromium; Start-DeckPdfBrowserCandidate -Playwright $playwright
        Installs and launches matching Chromium.
    .OUTPUTS
        None.
    .NOTES
        Playwright downloads Chromium and its headless shell only on fallback.
    #>
    [CmdletBinding()]
    param()

    $exitCode = [Microsoft.Playwright.Program]::Main([string[]]@('install', 'chromium'))
    if ($exitCode -ne 0) {
        $exception = [System.InvalidOperationException]::new("Playwright Chromium installation failed with exit code $exitCode.")
        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
            $exception,
            'DeckChromiumInstallFailed',
            [System.Management.Automation.ErrorCategory]::InvalidOperation,
            $exitCode
        )
        $PSCmdlet.ThrowTerminatingError($errorRecord)
    }
}

function Start-DeckPdfBrowser {
    <#
    .SYNOPSIS
        Selects and launch-validates a PDF browser.
    .DESCRIPTION
        Tries installed Chrome and Edge in order. If neither launches, installs
        and launches the matching pinned Playwright Chromium.
    .PARAMETER Playwright
        The Playwright runtime used for discovery and launching.
    .EXAMPLE
        Start-DeckPdfBrowser -Playwright $playwright
        Returns the first usable browser session.
    .EXAMPLE
        $session = Start-DeckPdfBrowser -Playwright $playwright; $session.Name
        Reports whether Chrome, Edge, or Chromium was selected.
    .EXAMPLE
        Start-DeckPdfBrowser -Playwright $playwright -Verbose
        Reports launch failures before fallback installation.
    .OUTPUTS
        PSCustomObject containing Browser and Name.
    .NOTES
        The caller owns and must dispose the returned browser.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object]$Playwright
    )

    if ($env:DECK_PDF_BROWSER -ne 'Chromium') {
        foreach ($candidate in @(
            @{ Channel = 'chrome'; Name = 'Chrome' }
            @{ Channel = 'msedge'; Name = 'Edge' }
        )) {
            try {
                $browser = Start-DeckPdfBrowserCandidate -Playwright $Playwright -Channel $candidate.Channel
                Write-Verbose "Using installed $($candidate.Name) $($browser.Version) for PDF export."
                return [pscustomobject]@{ Browser = $browser; Name = $candidate.Name }
            } catch {
                Write-Verbose "Installed $($candidate.Name) could not be launched: $($_.Exception.Message)"
            }
        }
    }

    Install-DeckPlaywrightChromium
    $browser = Start-DeckPdfBrowserCandidate -Playwright $Playwright
    Write-Verbose "Using pinned Playwright Chromium $($browser.Version) for PDF export."
    [pscustomobject]@{ Browser = $browser; Name = 'Chromium' }
}

function New-DeckPdfPage {
    <#
    .SYNOPSIS
        Creates a browser page for PDF rendering.
    .DESCRIPTION
        Creates an isolated page in a launch-validated browser.
    .PARAMETER Browser
        The browser that owns the page.
    .EXAMPLE
        New-DeckPdfPage -Browser $browser
        Creates a rendering page.
    .EXAMPLE
        $page = New-DeckPdfPage -Browser $browser
        Stores a page for navigation and PDF writing.
    .EXAMPLE
        New-DeckPdfPage -Browser $browser | ForEach-Object { $_.CloseAsync() }
        Creates and closes a rendering page.
    .OUTPUTS
        Microsoft.Playwright.IPage.
    .NOTES
        The caller owns and must close the returned page.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object]$Browser
    )

    $Browser.NewPageAsync().GetAwaiter().GetResult()
}

function Write-DeckPdfPage {
    <#
    .SYNOPSIS
        Renders semantic HTML to a PDF file.
    .DESCRIPTION
        Navigates to a local HTML document and writes its CSS-defined pages with
        backgrounds and accessibility tags.
    .PARAMETER Page
        The browser page used for rendering.
    .PARAMETER HtmlPath
        The local semantic HTML document.
    .PARAMETER OutputPath
        The temporary PDF file to create.
    .EXAMPLE
        Write-DeckPdfPage -Page $page -HtmlPath ./deck.html -OutputPath ./deck.pdf
        Renders one PDF from semantic HTML.
    .EXAMPLE
        Write-DeckPdfPage -Page $page -HtmlPath $html -OutputPath $temporaryPdf
        Renders to a temporary path for atomic completion.
    .EXAMPLE
        Write-DeckPdfPage -Page $page -HtmlPath ./deck.html -OutputPath ./deck.pdf -Verbose
        Renders a PDF with command diagnostics.
    .OUTPUTS
        None.
    .NOTES
        Page size and margins come from the engine-independent HTML print CSS.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object]$Page,

        [Parameter(Mandatory = $true)]
        [string]$HtmlPath,

        [Parameter(Mandatory = $true)]
        [string]$OutputPath
    )

    $uri = [System.Uri]::new([System.IO.Path]::GetFullPath($HtmlPath)).AbsoluteUri
    $null = $Page.GotoAsync($uri).GetAwaiter().GetResult()
    $failureJson = $Page.EvaluateAsync[string]('(async () => { await window.deckLayout; return document.documentElement.dataset.imageFailures || "[]"; })()').GetAwaiter().GetResult()
    foreach ($imageFailure in @($failureJson | ConvertFrom-Json)) {
        Write-Warning "Slide $($imageFailure.slideNumber) image '$($imageFailure.assetPath)' could not be downloaded or decoded; using its alt-text placeholder."
    }
    $overflow = $Page.EvaluateAsync[string]('document.documentElement.dataset.slideOverflow || ""').GetAwaiter().GetResult()
    if (-not [string]::IsNullOrWhiteSpace($overflow)) {
        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
            [System.IO.InvalidDataException]::new($overflow),
            'DeckSlideOverflow',
            [System.Management.Automation.ErrorCategory]::InvalidData,
            $OutputPath
        )
        $PSCmdlet.ThrowTerminatingError($errorRecord)
    }
    $layoutReady = $Page.EvaluateAsync[string]('document.documentElement.dataset.layoutReady || ""').GetAwaiter().GetResult()
    if ($layoutReady -ne 'true') {
        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
            [System.IO.InvalidDataException]::new('Browser slide layout did not complete; PDF export was cancelled.'),
            'DeckPdfLayoutFailed',
            [System.Management.Automation.ErrorCategory]::InvalidData,
            $OutputPath
        )
        $PSCmdlet.ThrowTerminatingError($errorRecord)
    }
    $options = [Microsoft.Playwright.PagePdfOptions]::new()
    $options.Path = $OutputPath
    $options.PrintBackground = $true
    $options.PreferCSSPageSize = $true
    $options.Tagged = $true
    $null = $Page.PdfAsync($options).GetAwaiter().GetResult()
}

function Close-DeckPdfResource {
    <#
    .SYNOPSIS
        Releases Deck-owned Playwright resources.
    .DESCRIPTION
        Closes the page and browser and disposes the Playwright runtime without
        masking an earlier rendering failure.
    .PARAMETER Page
        The optional page to close.
    .PARAMETER Browser
        The optional browser to dispose.
    .PARAMETER Playwright
        The optional Playwright runtime to dispose.
    .EXAMPLE
        Close-DeckPdfResource -Page $page -Browser $browser -Playwright $playwright
        Releases all PDF rendering resources.
    .EXAMPLE
        Close-DeckPdfResource -Browser $browser -Playwright $playwright
        Releases resources when page creation failed.
    .EXAMPLE
        Close-DeckPdfResource -Playwright $playwright
        Disposes the runtime when browser discovery failed.
    .OUTPUTS
        None.
    .NOTES
        Cleanup is best effort after the primary operation has completed or failed.
    #>
    [CmdletBinding()]
    param(
        [Parameter()]
        [object]$Page,

        [Parameter()]
        [object]$Browser,

        [Parameter()]
        [object]$Playwright
    )

    if ($Page) {
        try { $null = $Page.CloseAsync().GetAwaiter().GetResult() } catch { Write-Verbose "Page cleanup failed: $_" }
    }
    if ($Browser) {
        try { $null = $Browser.DisposeAsync().GetAwaiter().GetResult() } catch { Write-Verbose "Browser cleanup failed: $_" }
    }
    if ($Playwright) {
        try { $Playwright.Dispose() } catch { Write-Verbose "Playwright cleanup failed: $_" }
    }
}

function Invoke-DeckPdfPageOperation {
    <#
    .SYNOPSIS
        Runs one operation with Deck-owned browser page lifetime management.
    .DESCRIPTION
        Imports Playwright, selects a launch-validated browser, creates a page,
        invokes the supplied operation, and reliably releases every resource.
    .PARAMETER Operation
        A scriptblock that accepts the rendering page as its first argument.
    .EXAMPLE
        Invoke-DeckPdfPageOperation -Operation { param($page) $page.TitleAsync().GetAwaiter().GetResult() }
        Runs a page operation and returns its result.
    .EXAMPLE
        Invoke-DeckPdfPageOperation -Operation { param($page) Write-DeckPdfPage -Page $page -HtmlPath $html -OutputPath $pdf }
        Writes a PDF without duplicating browser setup and cleanup.
    .EXAMPLE
        Invoke-DeckPdfPageOperation -Operation { param($page) $page.EvaluateAsync[string]('document.title').GetAwaiter().GetResult() }
        Evaluates browser document state with managed resources.
    .OUTPUTS
        Any output produced by Operation.
    .NOTES
        Cleanup is best effort and does not mask the operation's primary error.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [scriptblock]$Operation
    )

    Import-DeckPdfEngine
    $playwright = $null
    $browser = $null
    $page = $null
    try {
        $playwright = New-DeckPlaywright
        $session = Start-DeckPdfBrowser -Playwright $playwright
        $browser = $session.Browser
        $page = New-DeckPdfPage -Browser $browser
        & $Operation $page
    } finally {
        Close-DeckPdfResource -Page $page -Browser $browser -Playwright $playwright
    }
}

function Measure-DeckPdfNotesFontSize {
    <#
    .SYNOPSIS
        Measures the shared notes font size required by semantic HTML.
    .DESCRIPTION
        Uses the browser's actual text layout to evaluate the document-wide size
        selected by the engine-independent HTML adapter.
    .PARAMETER HtmlPath
        The local semantic HTML document to measure.
    .EXAMPLE
        Measure-DeckPdfNotesFontSize -HtmlPath ./deck.html
        Returns the required notes size in points.
    .EXAMPLE
        Measure-DeckPdfNotesFontSize -HtmlPath ./presenter.html -Verbose
        Measures notes and reports browser discovery diagnostics.
    .EXAMPLE
        $size = Measure-DeckPdfNotesFontSize -HtmlPath $temporaryHtml
        Stores the document-wide notes size for threshold validation.
    .OUTPUTS
        System.Double.
    .NOTES
        Browser discovery and cleanup match PDF rendering.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$HtmlPath
    )

    Invoke-DeckPdfPageOperation -Operation {
        param($page)
        $uri = [System.Uri]::new([System.IO.Path]::GetFullPath($HtmlPath)).AbsoluteUri
        $null = $page.GotoAsync($uri).GetAwaiter().GetResult()
        $size = $page.EvaluateAsync[string]('document.documentElement.dataset.notesFontSize').GetAwaiter().GetResult()
        [double]::Parse($size, [System.Globalization.CultureInfo]::InvariantCulture)
    }
}

function Export-DeckPdfDocument {
    <#
    .SYNOPSIS
        Writes semantic HTML through Microsoft.Playwright.
    .DESCRIPTION
        Owns Playwright creation, installed-browser discovery, pinned Chromium
        fallback, page rendering, and all browser cleanup for one PDF document.
    .PARAMETER HtmlPath
        The engine-independent semantic HTML document.
    .PARAMETER OutputPath
        The PDF file to create.
    .EXAMPLE
        Export-DeckPdfDocument -HtmlPath ./deck.html -OutputPath ./deck.pdf
        Writes a PDF using an installed browser or pinned Chromium.
    .EXAMPLE
        Export-DeckPdfDocument -HtmlPath $html -OutputPath $temporaryPdf
        Writes a temporary PDF for atomic completion.
    .EXAMPLE
        Export-DeckPdfDocument -HtmlPath ./deck.html -OutputPath ./deck.pdf -Verbose
        Reports the selected browser and version.
    .OUTPUTS
        None.
    .NOTES
        Chrome and Edge are launch-validated before any browser download occurs.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$HtmlPath,

        [Parameter(Mandatory = $true)]
        [string]$OutputPath
    )

    Invoke-DeckPdfPageOperation -Operation {
        param($page)
        Write-DeckPdfPage -Page $page -HtmlPath $HtmlPath -OutputPath $OutputPath
    }
}
