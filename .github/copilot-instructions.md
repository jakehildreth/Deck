# Deck Module Guidelines

Terminal presentations from Markdown using PowerShell 7.4+ and Spectre.Console.

## Code Style

- **OTBS** — opening brace on same line, `} else {`, `} catch {`, etc.
- **4-space indentation**, no tabs
- **CalVer** versioning: `yyyy.M.dHHmm`
- **Conventional commits**: `feat(scope):`, `fix(scope):`, `docs(scope):`, etc.
- **Comment-based help** on all functions with `.SYNOPSIS`, `.DESCRIPTION`, `.PARAMETER`, `.EXAMPLE` (3-5 examples), `.OUTPUTS`, `.NOTES`
- Cross-platform — no Windows-only assumptions

### Markdown Parsing Rules
Always skip parsing markup inside code:
- Replace inline backtick content with `___INLINECODE_N___` placeholders before processing bold/italic/color/strikethrough
- Restore placeholders after all formatting passes
- See [ConvertTo-SpectreMarkup.ps1](../Private/ConvertTo-SpectreMarkup.ps1) for the canonical implementation

## Architecture

### Dependencies
- **TextMate** v0.3.0 — syntax highlighting for fenced code blocks via `Format-TextMate`. Loaded at runtime via [Import-DeckDependency.ps1](../Private/Import-DeckDependency.ps1); falls back to `Install-PSResource`, then sad ASCII art. Declared in `RequiredModules`
- **PwshSpectreConsole** — rendering (tables, panels, aligned content, colors). Loaded transitively by TextMate
- **Microsoft.PowerShell.PSResourceGet** 1.2.0

### Public API
- `Show-Deck` — presents a local or URL-sourced deck. Accepts `-Path`, `-Strict`, `-StartSlide`, `-PresenterMode`, and `-AudienceMode`, plus frontmatter overrides
- `Export-Deck` — experimental PDF export for local or URL-sourced decks, with landscape or speaker-notes layouts

### Slide Types (auto-detected)
| Type | Detection | Renderer |
|------|-----------|----------|
| Title | `#` heading only | [Show-TitleSlide.ps1](../Private/Show-TitleSlide.ps1) |
| Section | `##` heading only | [Show-SectionSlide.ps1](../Private/Show-SectionSlide.ps1) |
| Content | H1/H2/H3 heading + body, or body without a heading | [Show-ContentSlide.ps1](../Private/Show-ContentSlide.ps1) |
| Image | Content + `![alt](path)` | [Show-ImageSlide.ps1](../Private/Show-ImageSlide.ps1) |
| Multi-Column | Content split by `\|\|\|` | [Show-MultiColumnSlide.ps1](../Private/Show-MultiColumnSlide.ps1) |

### Key Private Functions
| Function | Purpose |
|----------|---------|
| [ConvertFrom-DeckMarkdown](../Private/ConvertFrom-DeckMarkdown.ps1) | Parse YAML frontmatter + split slides |
| [ConvertTo-SpectreMarkup](../Private/ConvertTo-SpectreMarkup.ps1) | Bold/italic/code/color → Spectre markup |
| [ConvertTo-CodeBlockSegment](../Private/ConvertTo-CodeBlockSegment.ps1) | Split content into Text/Code/Table segments |
| [New-CodeBlockPanel](../Private/New-CodeBlockPanel.ps1) | Fenced code → syntax-highlighted Spectre Panel via TextMate |
| [New-TableRenderable](../Private/New-TableRenderable.ps1) | Markdown table → Spectre Table via Format-SpectreTable |
| [New-FigletText](../Private/New-FigletText.ps1) | Heading → figlet renderable from bundled .flf fonts |
| [Get-SlideNavigation](../Private/Get-SlideNavigation.ps1) | Keyboard input → navigation commands |
| [Get-TerminalDimension](../Private/Get-TerminalDimension.ps1) | Terminal width/height detection |
| [Get-BorderStyleFromSetting](../Private/Get-BorderStyleFromSetting.ps1) | Resolve border style enum |
| [Get-SpectreColorFromSetting](../Private/Get-SpectreColorFromSetting.ps1) | Resolve color names/hex to Spectre colors |
| [Resolve-FadeStyle](../Private/Resolve-FadeStyle.ps1) | Resolve + validate fadeBullets/fadeColor → fade tone (dim default) |
| [Format-ProgressiveBulletLine](../Private/Format-ProgressiveBulletLine.ps1) | Convert a bullet line to markup and apply the fade tone |
| [Format-PaginationText](../Private/Format-PaginationText.ps1) | Render pagination in configured style |
| [Import-DeckDependency](../Private/Import-DeckDependency.ps1) | TextMate auto-install and import |
| [Show-SadFace](../Private/Show-SadFace.ps1) | Dependency failure ASCII art |
| [Show-Logo](../Private/Show-Logo.ps1) | Module logo display |

### Content Rendering Pipeline
1. `ConvertFrom-DeckMarkdown` parses frontmatter + splits into slides
2. Each slide dispatches to its type renderer
3. Content slides: inline formatting via `ConvertTo-SpectreMarkup`, code blocks via `New-CodeBlockPanel`, tables via `New-TableRenderable`
4. Multi-column slides: `ConvertTo-CodeBlockSegment` splits into Text/Code/Table segments per column
5. All renderables composed into full-height bordered panels with optional pagination

## Build and Test

```powershell
# import locally
Import-Module ./Deck.psd1

# run tests (Pester v6)
Invoke-Pester ./Tests/

# run a presentation
Show-Deck -Path ./Examples/ExampleDeck.md

# validate before presenting
Show-Deck -Path ./presentation.md -Strict
```

## Project Conventions

### New slide renderable pattern
When adding a new content type (like tables or code blocks):
1. Create a `New-*Renderable.ps1` in Private/ that returns `[Spectre.Console.IRenderable]`
2. Add detection regex to `Show-ContentSlide.ps1`, `Show-ImageSlide.ps1`, and `ConvertTo-CodeBlockSegment.ps1`
3. Dispatch in the segment rendering loop alongside existing Code/Table/Text branches
4. Create a Pester test in Tests/ and a feature example in Examples/Features/

### Inline code placeholder pattern
`ConvertTo-SpectreMarkup` replaces backtick content with `___INLINECODE_N___` before bold/italic/color passes, then restores after. This prevents formatting regex from matching inside code spans. Any new inline formatting pass must run between the replace and restore steps.

### Table rendering
Uses `Format-SpectreTable` from PwshSpectreConsole (not raw `[Spectre.Console.Table]` construction). Pipe `[PSCustomObject]` array with `-Border Rounded`. See [New-TableRenderable.ps1](../Private/New-TableRenderable.ps1).

### Syntax highlighting
Uses `Format-TextMate` with `Test-TextMate -Language` for capability check. Falls back to plain monochrome `[Spectre.Console.Markup]` when language grammar unavailable. 60+ languages supported. See [New-CodeBlockPanel.ps1](../Private/New-CodeBlockPanel.ps1).

## Module Structure

- `Public/Show-Deck.ps1` — terminal presentation and its ordinary, presenter, and audience parameter sets
- `Public/Export-Deck.ps1` — general document export, currently supporting experimental PDF export
- `Private/` — parsing, rendering, navigation, presenter/audience transport, and terminal helpers
- `Build/` — module build and GitHub release scripts
- `Tests/` — Pester v6 tests
- `Examples/` — comprehensive and feature-specific decks
- `Fonts/` — bundled figlet fonts

## Roadmap (Unimplemented)

### Watch Mode
`-Watch` parameter on `Show-Deck` using `FileSystemWatcher` to auto-reload on file changes with slide position preservation.

### Export Functionality
The general `Export-Deck` command provides experimental PDF export. Future formats can include standalone `.ps1` scripts with embedded dependencies.
