# PDF generation options for Deck

_Reviewed 2026-12-23. This is technology research for [#129](https://github.com/jakehildreth/Deck/issues/129), not a product or architecture decision. Sources are official documentation, specifications, and first-party repositories._

## Findings

- **The input pipeline matters more than the PDF library.** Deck has title, section, content, image, and multi-column slides; formatted text and tables; TextMate-highlighted code; local and web raster images; figlet headings; borders; pagination; and speaker notes. A raw-Markdown conversion cannot preserve all of that structure. The export needs a format-neutral slide representation, or a carefully controlled per-slide transformation that reuses Deck's parser. ([Deck slide model](https://github.com/jakehildreth/Deck/blob/f259a7094a7b05ea0fbccb9819d4ac5aff45a062/docs/slide-authoring.md), [inline formatting](https://github.com/jakehildreth/Deck/blob/f259a7094a7b05ea0fbccb9819d4ac5aff45a062/docs/formatting.md), [notes](https://github.com/jakehildreth/Deck/blob/f259a7094a7b05ea0fbccb9819d4ac5aff45a062/docs/presenter-view.md#add-speaker-notes))
- **Semantic HTML followed by headless Chromium is the most direct high-fidelity candidate.** HTML/CSS can represent every current content category, and Playwright's Chromium-only PDF API exposes page size, landscape orientation, margins, CSS page size, backgrounds, and tagged output. Its costs are a browser download, OS dependencies, and continuing browser updates. ([Playwright PDF API](https://playwright.dev/dotnet/docs/api/class-page#page-pdf), [browser installation](https://playwright.dev/dotnet/docs/browsers))
- **Pandoc is an optional document transformer, not a complete answer.** Pandoc needs a separate PDF engine. It can produce styled HTML and invoke WeasyPrint or another engine, but Deck must still handle slide boundaries, columns, notes, colors, and export semantics. Pandoc's KDE/Skylighting highlighter is not Deck's TextMate highlighter. ([Pandoc PDF creation](https://pandoc.org/MANUAL.html#creating-a-pdf), [PDF engines](https://pandoc.org/MANUAL.html#option--pdf-engine), [highlighting](https://pandoc.org/MANUAL.html#syntax-highlighting))
- **WeasyPrint is the strongest non-browser HTML/CSS candidate.** It supports the page and fragmentation rules needed for both layouts and has a simple CLI. It avoids a browser but adds Python, Pango, and native-library installation concerns. Its own documentation warns that major releases change rendering. ([WeasyPrint installation](https://doc.courtbouillon.org/weasyprint/stable/first_steps.html#installation), [CSS support and versioning](https://doc.courtbouillon.org/weasyprint/stable/api_reference.html))
- **Code-first .NET generation is viable but is a second renderer, not an HTML shortcut.** QuestPDF has the necessary layout primitives. PDFsharp/MigraDoc also has them. iText pdfHTML can consume HTML but is not a browser-compatible CSS engine. QuestPDF has a revenue- and use-based license; current PDFsharp/MigraDoc and iText licenses are AGPL or commercial. These terms require an explicit compatibility review with Deck's MIT + Commons Clause license. ([QuestPDF licensing](https://www.questpdf.com/license/guide.html), [PDFsharp licensing](https://docs.pdfsharp.net/General/License/License.html), [iText licensing](https://kb.itextpdf.com/itext/what-is-the-difference-between-agpl-and-commercial), [Deck license](https://github.com/jakehildreth/Deck/blob/f259a7094a7b05ea0fbccb9819d4ac5aff45a062/LICENSE))
- **No candidate has been validated against Deck output.** Page count, overflow, font glyphs, syntax colors, links, remote images, GIF frame selection, and deterministic output need a three-OS proof of concept before selection.

## Required content and its effect on technology choice

| Deck content | Export requirement | Technology implication |
| --- | --- | --- |
| Five slide types and `|||` columns | One landscape page per slide; explicit multi-column layout | HTML/CSS grid or flex is direct. Code-first libraries need explicit row/column composition. |
| Bold, italic, strikethrough, inline code, Spectre colors, and links | Preserve nested inline styles and clickable links in body, headings, and table cells | HTML spans and anchors map directly. Pandoc or .NET spans require a semantic inline model; regex replacement is unsafe. |
| Tables, including formatted cells | Fit within the slide and retain cell markup | All shortlisted engines have tables. Width and overflow behavior still need tests. |
| Fenced code with TextMate token colors and language header | Preserve code text, monospace layout, token colors, and fallback behavior | Direct HTML can reuse token segments. Pandoc uses a different grammar/theme system. Code-first libraries need a token-to-span renderer. |
| Local and remote PNG, JPEG, GIF, and BMP images | Resolve assets, preserve aspect ratio, and choose a static GIF frame | Chromium accepts Deck's web formats. QuestPDF lists JPEG/PNG/BMP/WebP, so GIF needs conversion. PDFsharp Core lists JPEG/PNG/BMP, so GIF also needs conversion. iText lists all four Deck formats. ([QuestPDF images](https://www.questpdf.com/api-reference/image/basics.html), [PDFsharp images](https://docs.pdfsharp.net/PDFsharp/Overview/Specifications.html#capabilities-by-build-flavor), [iText images](https://kb.itextpdf.com/itext/which-image-types-are-supported-by-itext)) |
| Figlet headings and bundled fonts | Preserve either the figlet appearance or a deliberately different print heading style | No PDF engine reads Spectre figlet output automatically. Preformatted monospace text is the direct representation; raster/vector conversion is another option. |
| Borders and pagination | Reproduce configured visual elements where print semantics require them | CSS or code-first drawing can represent them. Terminal box-drawing fidelity depends on font glyphs. |
| Speaker notes | Put the slide and its combined notes on one portrait page | Notes must remain associated with the parsed slide. Raw Markdown export cannot reliably do this. |
| Progressive bullets, fades, auto-advance, intentionally blank slides | Define a static export state and blank-page behavior | This is an export-semantics decision, not something a PDF engine can infer from terminal navigation. |

Deck currently supports raster web images but not SVG. PDF export therefore does not need SVG support for feature parity. ([Deck image support](https://github.com/jakehildreth/Deck/blob/f259a7094a7b05ea0fbccb9819d4ac5aff45a062/docs/slide-authoring.md#add-images))

## Concise comparison

| Candidate | Installation and platform fit | License | Rendering and automation fit | Main constraint |
| --- | --- | --- | --- | --- |
| **Deck semantic HTML + Playwright Chromium** | NuGet package plus a matching Chromium download. Playwright .NET targets .NET Standard 2.0 and recommends .NET 8. Documented support: Windows 11+/Server 2019+, macOS 14+, and listed Debian/Ubuntu releases on x64 or arm64. Linux may need `install-deps`. ([requirements](https://playwright.dev/dotnet/docs/intro#system-requirements), [library setup](https://playwright.dev/dotnet/docs/library)) | Playwright .NET is MIT. Downloaded browser components have their own notices. ([license](https://github.com/microsoft/playwright-dotnet/blob/main/LICENSE)) | Best browser HTML/CSS fidelity. `Page.PdfAsync` is automatable and headless by default. Supports both page orientations and explicit dimensions. | Browser/runtime footprint, Linux dependencies, browser security updates, and render changes after upgrades. |
| **Pandoc + HTML + WeasyPrint** | Two native CLI dependencies. Pandoc has Windows, Linux, and macOS installers; release 3.15 includes native `arm64-macOS` packages. WeasyPrint needs Python and Pango, with Homebrew on macOS, an executable or MSYS2 setup on Windows, and distro/native packages on Linux. ([Pandoc install](https://pandoc.org/installing.html), [Pandoc 3.15 release](https://github.com/jgm/pandoc/releases/tag/3.15), [WeasyPrint install](https://doc.courtbouillon.org/weasyprint/stable/first_steps.html#installation)) | Pandoc GPLv2; WeasyPrint BSD-3-Clause. Redistribution needs separate license review and notices. ([Pandoc license](https://github.com/jgm/pandoc/blob/main/COPYING.md), [WeasyPrint license](https://github.com/Kozea/WeasyPrint/blob/main/LICENSE)) | Straightforward native-command automation. Good paged-media support without a browser. | Two toolchains, Pandoc transformation loss, non-TextMate highlighting, and WeasyPrint's non-browser CSS/layout behavior. |
| **Deck semantic HTML + WeasyPrint, without Pandoc** | Same WeasyPrint requirements; removes the Pandoc dependency. | WeasyPrint BSD-3-Clause. | Deck controls slide HTML and CSS directly. CLI accepts an HTML input and PDF output, with base-URL, protocol, timeout, and HTTP-failure controls. ([CLI](https://doc.courtbouillon.org/weasyprint/stable/api_reference.html#command-line-api)) | Deck must implement the HTML conversion that Pandoc would otherwise provide. Native installation remains. |
| **QuestPDF** | NuGet package; .NET 6+; documented Windows, Linux, Alpine, and macOS support. Native Skia/qpdf/HarfBuzz-related components are packaged. ([runtime](https://www.questpdf.com/), [dependencies](https://www.questpdf.com/acknowledgements.html#components-included-in-the-library)) | Source-available Community/Professional/Enterprise terms. Community eligibility includes OSI-approved open-source projects and organizations below the stated revenue threshold; other production users need paid terms. ([license guide](https://www.questpdf.com/license/guide.html)) | Strong explicit page, row, column, table, text, image, hyperlink, and pagination APIs. No browser or external process. | A complete C# semantic renderer is required. GIF needs conversion. Deck's Commons Clause means the OSI-project eligibility cannot be assumed. Apple-Silicon native assets need a smoke test. |
| **PDFsharp + MigraDoc Core** | NuGet; Core supports Windows, Linux, and macOS. MigraDoc targets .NET Standard 2.0, .NET 6, and .NET 8. ([platforms](https://docs.pdfsharp.net/PDFsharp/Overview/Specifications.html), [MigraDoc features](https://docs.pdfsharp.net/MigraDoc/Overview/Features.html)) | Current 6.5+ documentation says AGPLv3 or commercial, not MIT. ([license](https://docs.pdfsharp.net/General/License/License.html)) | Document object model supports page setup, paragraphs, formatted text, links, images, tables, headers/footers, and manual breaks. | Another full renderer; custom cross-platform font resolver; GIF conversion; AGPL/commercial review. |
| **iText Core + pdfHTML for .NET** | NuGet `itext`, its Bouncy Castle adapter, and `itext.pdfhtml`; commercial use also needs the licensing package. ([Core install](https://kb.itextpdf.com/itext/installing-itext-for-net), [pdfHTML install](https://kb.itextpdf.com/itext/installing-itext-pdfhtml-for-net-developers)) | AGPLv3 or commercial. ([license explanation](https://kb.itextpdf.com/itext/what-is-the-difference-between-agpl-and-commercial)) | Reuses static HTML/CSS and supports Deck's four raster formats. | Not a browser: its support matrix excludes scripts and modern `break-before`/`break-after`, although legacy `page-break-after` and `@page` are supported. CSS must target its matrix. Official OS/architecture guidance was not found; three-OS validation is required. ([support matrix](https://kb.itextpdf.com/itext/what-features-are-supported-or-unsupported-in-pdfh)) |

## Assessment by approach

### 1. Jeff Hicks's Pandoc/HTML direction

Jeff's discussion proposed converting Spectre colors to HTML styles and then exporting through VS Code Markdown tooling. His prototype later identified code-block and table corruption, unsupported HTML-style color tags, and manual cleanup. His final architectural suggestion was to process slides as `Show-Deck` does and transform each slide. That later suggestion is the useful direction; the raw regex pipeline is not a viable base for full Deck support. ([discussion and prototype history](https://github.com/jakehildreth/Deck/discussions/53))

There are three distinct implementations of that direction:

1. **Raw Markdown -> regex replacements -> Pandoc/VS Code -> PDF.** Reject for this requirement. It reparses Deck-specific syntax without code-aware context and loses slide/notes structure.
2. **Deck parser -> transformed per-slide Markdown -> Pandoc -> HTML -> PDF engine.** Viable. Pandoc supplies Markdown parsing, fenced-code highlighting, tables, templates, and HTML writing. Deck still supplies slide wrappers, columns, notes, color conversion, image handling, and CSS.
3. **Deck parser/semantic model -> direct HTML -> PDF engine.** Also viable and gives Deck more control. Pandoc is unnecessary if Deck already emits the required semantic HTML.

Pandoc itself warns that conversions can be lossy because its intermediate representation is less expressive than some source/target formats. Its internal highlighter uses Skylighting and KDE syntax definitions, while Deck uses TextMate. Therefore, exact code-token parity requires passing Deck's token segments into HTML rather than accepting Pandoc's highlighting. ([Pandoc architecture and conversion limits](https://pandoc.org/MANUAL.html#description), [highlighting](https://pandoc.org/MANUAL.html#syntax-highlighting))

Pandoc does not create the HTML-to-PDF rendering itself. For HTML output its current default engine is WeasyPrint; other documented HTML engines include Prince, wkhtmltopdf, and pagedjs-cli. Deck can invoke Pandoc and then an engine as native commands from PowerShell 7.4+, but it must check executable discovery, exit codes, stderr, and versions. ([PDF engine option](https://pandoc.org/MANUAL.html#option--pdf-engine))

### 2. Browser-based: Playwright .NET + Chromium

**Rendering.** Playwright's `Page.PdfAsync` prints with CSS `print` media by default. Relevant options include `Landscape`, `Width`, `Height`, `Format`, `Margin`, `PreferCSSPageSize`, `PrintBackground`, `Tagged`, and `Outline`. Background graphics are off by default, and tagged PDF is off by default; Deck would need to enable them deliberately. CSS `@page` and page-break rules can express one section per page, while two HTML templates or two print runs can express landscape slides and portrait slide-plus-notes. ([PDF API](https://playwright.dev/dotnet/docs/api/class-page#page-pdf), [CSS Paged Media specification](https://www.w3.org/TR/css-page-3/))

**Automation.** The official library flow is a .NET console project, `Microsoft.Playwright` from NuGet, a PowerShell browser-install script, and headless browser launch by default. A small helper executable would isolate Playwright's driver and asynchronous lifetime from Deck's existing module dependencies. Direct in-process use from PowerShell is not validated by this research. ([library guide](https://playwright.dev/dotnet/docs/library))

**Platforms.** The current .NET requirements are Windows 11+/Server 2019+, macOS 14+, and specified Debian/Ubuntu versions; Linux x64 and arm64 are listed. Playwright can bundle drivers for selected publish targets, including `osx`, `linux`, and `win`. Apple-Silicon macOS should be tested as an `osx-arm64` publish plus browser-install cell rather than inferred only from the general macOS line. ([system requirements](https://playwright.dev/dotnet/docs/intro#system-requirements), [driver packaging](https://playwright.dev/dotnet/docs/library#bundle-drivers-for-different-platforms))

**Maintenance.** Each Playwright release requires specific browser builds, and updating Playwright can require another browser install. Pin the Playwright/browser pair, cache the browser in CI, run Linux `install-deps`, and keep visual/PDF regression fixtures. Do not depend on an arbitrary user-installed Chrome when reproducibility matters; branded browsers and enterprise policies can differ. ([browser versioning](https://playwright.dev/dotnet/docs/browsers), [branded browser caveats](https://playwright.dev/dotnet/docs/browsers#google-chrome--microsoft-edge))

A raw `chrome --headless --print-to-pdf` command is a possible prototype shortcut, but Playwright provides the controlled .NET API, browser-version management, load/wait automation, and error handling needed for a maintained feature. Chrome officially supports unattended headless operation and documents the PDF flag. ([Chrome headless documentation](https://developer.chrome.com/docs/chromium/headless), [headless CLI reference](https://developer.chrome.com/docs/automation-and-testing/headless-cli#--print-to-pdf))

### 3. HTML/CSS library: WeasyPrint

**Rendering.** WeasyPrint supports `@page`, named pages, page selectors, page `size`, and page `break-before`/`break-after`/`break-inside`. These cover fixed landscape slide pages and portrait notes pages without JavaScript-dependent layout. Its CSS support is not identical to Chromium: for example, the documentation describes flexbox as suitable for simple use cases and not deeply tested. Deck should use a conservative print stylesheet and test columns rather than assume browser equivalence. ([Paged Media support](https://doc.courtbouillon.org/weasyprint/stable/api_reference.html#css-paged-media-module-level-3), [fragmentation](https://doc.courtbouillon.org/weasyprint/stable/api_reference.html#css-fragmentation-module-level-3-4), [flexbox limitation](https://doc.courtbouillon.org/weasyprint/stable/api_reference.html#css-flexible-box-layout-module-level-1))

**Automation and assets.** The CLI takes HTML input and PDF output. Options set the base URL, HTTP timeout, allowed protocols, redirect policy, and failure on HTTP errors. These hooks fit Deck's local/remote image requirements and let export fail rather than silently omit an asset. ([CLI and URL fetching](https://doc.courtbouillon.org/weasyprint/stable/api_reference.html#command-line-api))

**Platforms and installation.** Linux uses distro packages or Python plus Pango/HarfBuzz native libraries. macOS uses Homebrew. Windows has an official release executable; Python-library installation requires extra Pango/MSYS2 setup. The Homebrew formula provides WeasyPrint 70.0 and its Python/Pango dependency chain. Apple-Silicon support should be verified in the actual Homebrew/arm64 environment because native libraries are involved. ([installation](https://doc.courtbouillon.org/weasyprint/stable/first_steps.html#installation), [Homebrew formula](https://formulae.brew.sh/formula/weasyprint))

**Maintenance.** WeasyPrint explicitly says each major version can change document rendering and recommends reading the changelog and checking rendered pages. Pin the version and keep golden fixtures. Its BSD-3-Clause license is permissive, but redistributed Python/Pango/font components retain their own licenses. ([versioning](https://doc.courtbouillon.org/weasyprint/stable/api_reference.html#versioning), [license](https://github.com/Kozea/WeasyPrint/blob/main/LICENSE))

### 4. Code-first .NET: QuestPDF

QuestPDF's page descriptor supports size, margins, content, headers, and footers. Rows, columns, tables, styled text spans, hyperlinks, images, and explicit page breaks can build both required layouts. It runs in-process and does not contain an HTML/CSS/JavaScript engine. ([page API](https://www.questpdf.com/api-reference/page/basics.html), [feature overview](https://www.questpdf.com/features-overview.html), [runtime model](https://www.questpdf.com/))

This gives precise layout control but requires Deck to implement every inline, table, code, image, figlet, border, and notes transformation in C#. It does not reuse an HTML stylesheet. Its documented image formats omit GIF, so Deck must convert GIF to a supported static raster format. ([image API](https://www.questpdf.com/api-reference/image/basics.html))

QuestPDF includes Lato and supports deployment-directory font registration. It disables system fonts by default and recommends deploying fonts because host fonts differ. Deck should bundle a monospace font with box-drawing and required glyph coverage if figlet or terminal-style borders must survive. ([font management](https://www.questpdf.com/api-reference/text/font-management.html))

The license is a product constraint, not just a notice requirement. The Community tier's open-source category requires an OSI-approved license; Deck adds Commons Clause to MIT. Another category may apply to a given user or organization, but Deck should not claim that all users receive Community rights. Paid-license obligations and redistribution terms need review before selection. ([license eligibility](https://www.questpdf.com/license/guide.html#community-license-eligibility))

### 5. Code-first .NET: PDFsharp + MigraDoc

MigraDoc supplies a higher-level document object model than drawing PDF operations directly: page setup, paragraphs, formatted text, hyperlinks, images, tables, headers/footers, and manual page breaks. The Core flavor is the cross-platform choice. ([MigraDoc features](https://docs.pdfsharp.net/MigraDoc/Overview/Features.html), [Core platforms](https://docs.pdfsharp.net/PDFsharp/Overview/Specifications.html#capabilities-by-build-flavor))

The implementation burden is similar to QuestPDF: a complete semantic renderer, static GIF conversion, and explicit code highlighting. Current Core font documentation says the platform resolver throws by default and a portable application must provide a custom `IFontResolver`; this makes bundled fonts and resolver code mandatory for reliable Windows/Linux/macOS output. ([font resolving](https://docs.pdfsharp.net/PDFsharp/Topics/Fonts/Font-Resolving.html))

The current license page for 6.5.0 and later states AGPL/commercial dual licensing. Older MIT descriptions must not drive a new design decision. ([current license](https://docs.pdfsharp.net/General/License/License.html))

### 6. .NET HTML conversion: iText pdfHTML

pdfHTML offers a middle path: keep an HTML emitter but perform conversion in a .NET process. It supports `@page`, `size`, legacy `page-break-after`, flexbox, and grid, but its current matrix says scripts and modern `break-before`/`break-after` are unsupported. Deck would have to target the documented subset and use legacy page-break properties or separate conversions. ([support matrix](https://kb.itextpdf.com/itext/what-features-are-supported-or-unsupported-in-pdfh))

iText supports JPEG, GIF, PNG, and BMP, which matches Deck's raster formats. Installation is more than one package: Core, a Bouncy Castle adapter, pdfHTML, and licensing components for commercial use. AGPL/commercial terms and the lack of a clear official Apple-Silicon support statement require review and a native smoke test before this option is considered portable for Deck. ([images](https://kb.itextpdf.com/itext/which-image-types-are-supported-by-itext), [installation](https://kb.itextpdf.com/itext/installing-itext-for-net), [licensing](https://kb.itextpdf.com/itext/what-is-the-difference-between-agpl-and-commercial))

## Options not carried forward

- **wkhtmltopdf:** Pandoc still lists it as an engine, but the first-party repository was archived on 2023-01-02 and is read-only. It uses Qt WebKit and is not a maintained base for a new cross-platform feature. ([repository/status](https://github.com/wkhtmltopdf/wkhtmltopdf), [archive notice](https://github.com/wkhtmltopdf/wkhtmltopdf/issues/5160))
- **Pandoc's default LaTeX path:** It requires a separate TeX installation and many packages. That is a larger and different typesetting toolchain than the HTML direction, and it does not remove Deck's semantic transformation work. ([Pandoc PDF requirements](https://pandoc.org/MANUAL.html#creating-a-pdf))
- **Manual VS Code Markdown export:** Jeff's prototype required manual adjustments. It does not provide the unattended PowerShell automation or complete content contract required here. ([discussion](https://github.com/jakehildreth/Deck/discussions/53))
- **Terminal screenshots:** These would couple PDF output to viewport, terminal image support, and raster text. They do not provide a maintainable semantic export for notes, links, selectable code, or consistent page layouts.

## PowerShell 7.4+ and packaging consequences

PowerShell 7.4 is built on .NET 8. Playwright recommends .NET 8, QuestPDF supports .NET 6+, and MigraDoc documents .NET 8 support, so their target frameworks are compatible on paper. Actual in-module assembly loading, native runtime selection, and async behavior remain unverified. A small .NET console helper is the lowest-risk integration to prototype for Playwright or a code-first library; Pandoc and WeasyPrint already expose native CLIs. ([PowerShell 7.4 runtime](https://learn.microsoft.com/en-us/powershell/scripting/whats-new/what-s-new-in-powershell-74?view=powershell-7.4))

Every candidate needs explicit handling for:

- executable/package discovery and a useful missing-dependency error;
- pinned versions and license notices for redistributed components;
- Windows x64, Linux x64, and macOS arm64 runtime selection;
- bundled fonts and glyph coverage rather than host-font assumptions;
- local path resolution relative to the source deck, remote-image timeouts, HTTP errors, and allowed protocols;
- cancellation, process cleanup, stderr/exit-code propagation, and no partial PDF presented as success;
- deterministic fixtures that check page count, orientation, text, links, and rendered output.

These are engineering inferences from the documented installation and automation interfaces, not verified Deck behavior.

## Evidence needed for the later decision

Use one feature deck containing every current slide type and content construct. Test both layouts on Windows x64, Linux x64, and Apple-Silicon macOS with PowerShell 7.4 and the current stable PowerShell release.

1. **Semantic HTML -> Playwright Chromium.** Measure installation size/steps, browser setup, page fidelity, remote assets, and upgrade repeatability.
2. **Semantic HTML -> WeasyPrint, with and without Pandoc.** Compare whether Pandoc reduces transformation code enough to justify its second toolchain and different highlighting.
3. **QuestPDF only if a C# renderer and its license remain acceptable.** Include GIF conversion, bundled fonts, native `osx-arm64` assets, and layout effort in the comparison.
4. Keep PDFsharp/MigraDoc and iText/pdfHTML as licensing-dependent fallbacks, not assumed drop-in replacements.

For each prototype, assert exactly one page per slide in both modes; no unintended blank or overflow pages; notes on the correct portrait page; nested inline styles in headings/body/tables; code token colors and fallback; all four raster formats; local and remote asset failures; clickable links; figlet/border glyphs; progressive-bullet export state; and intentionally blank slides. Record PDF engine and font versions with the results. No technology selection should be inferred from this research alone.
