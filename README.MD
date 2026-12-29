![The Deck logo displays the word "Deck" in a chunky pixel/bitmap font with a tan and beige color on a black background, evoking a retro video game version of a deck.](Deck.png)
# Deck

Terminal-based presentations from Markdown files using ~~PowerPoint~~ PowerShell.

![PowerShell 7.4+](https://img.shields.io/badge/PowerShell-7.4%2B-blue)
![Platform](https://img.shields.io/badge/platform-Windows%20%7C%20macOS%20arm64%20%7C%20Linux-lightgrey)
[![PSGallery](https://img.shields.io/powershellgallery/v/Deck)](https://www.powershellgallery.com/packages/Deck)
![License](https://img.shields.io/badge/license-MIT%20w%2FCommons%20Clause-green)

## Quick Start

```powershell
Install-Module Deck -Scope CurrentUser
```

Or clone from GitHub:

```powershell
git clone https://github.com/jakehildreth/Deck.git
Import-Module ./Deck/Deck.psd1
```

Create a Markdown file:

```markdown
---
background: Black
foreground: Cyan1
border: Blue
---

# My Presentation

---

## Section Title

---

### Slide Content

Your content here with **bold** and *italic* text.

* Progressive bullets
* Reveal one at a time
```

Run the presentation:

```powershell
Show-Deck -Path ./presentation.md
```

Or load directly from a web URL:

```powershell
Show-Deck -Path https://exampledeck.jakehildreth.com
```

## Examples

See [Examples/ExampleDeck.md](Examples/ExampleDeck.md) for a comprehensive demo:

```powershell
Show-Deck -Path ./Examples/ExampleDeck.md
```

For speaker notes and two-terminal presenting, see [Examples/PresenterView.md](Examples/PresenterView.md).

## Digging Deeper

### Slide authoring and formatting

- [Slide authoring](docs/slide-authoring.md) — Build slide layouts, bullets, images, tables, code blocks, and blank slides; validate content with Strict mode.
- [Format text, links, colors, headings, and table cells](docs/formatting.md)

### Customization

- [Customize colors, fonts, borders, pagination, timing, and bullets](docs/customization.md)

### PDF export (experimental)

- [Export local or URL-sourced presentations to PDF](docs/pdf-export.md) — **Experimental:** rendering and behavior may change. Choose landscape slides or portrait speaker-notes pages, configure geometry and print colors, and understand browser fallback and errors.

### Navigation and presenter view

- [Presentation navigation](docs/navigation.md) — Operate an ordinary presentation, reveal progressive bullets, and start at a selected slide.
- [Presenter view](docs/presenter-view.md) — Use speaker notes, presenter-only controls, and a second audience terminal.

## Requirements

- PowerShell 7.4 or later
- [TextMate](https://github.com/trackd/TextMate) (auto-installed if missing; transitively loads PwshSpectreConsole)
- Windows, Linux, or macOS (Apple Silicon only — x64 Intel macOS is not supported)

## Built With

- PowerShell
- [TextMate](https://github.com/trackd/TextMate)
- [PwshSpectreConsole](https://github.com/ShaunLawrie/PwshSpectreConsole)
- [Spectre.Console](https://spectreconsole.net)

## License

MIT License w/Commons Clause - see [LICENSE](LICENSE) file for details.

---

Made with 💜 by [Jake Hildreth](https://jakehildreth.com)

