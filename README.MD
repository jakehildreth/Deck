![The Deck logo displays the word "Deck" in a chunky pixel/bitmap font with a tan and beige color on a black background, evoking a retro video game version of a deck.](Deck.png)
# Deck

Terminal-based presentations from Markdown files using PowerShell.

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

Start from a specific slide:

```powershell
Show-Deck -Path ./presentation.md -StartSlide 5
```

## Digging Deeper

### Slide authoring and formatting

- [Slide authoring](docs/slide-authoring.md) — Build slide layouts, bullets, images, tables, code blocks, and blank slides; validate content with Strict mode.
- [Format text, links, colors, headings, and table cells](docs/formatting.md)

### Customization

- [Customize colors, fonts, borders, pagination, timing, and bullets](docs/customization.md)

## Features



### Navigation

* Forward: Right, Down, Space, Enter, `n`, Page Down
* Backward: Left, Up, Backspace, `p`, Page Up
* Exit: Esc, Ctrl+C, `q`
* Help: `?`

The first slide shows a `[press ? for help]` hint in place of pagination. After the last slide an "End of Deck" screen is shown — press any backward key to return to the last slide, or Esc / `q` / Ctrl+C to exit.

### Presenter View

Add speaker notes with one or more `<!-- [NOTES] ... -->` comments. Multiline blocks are combined in source order and removed from audience content. Notes-looking comments inside fenced or inline code remain audience content.

```markdown
### Release checklist

* Confirm the build
* Publish the package

<!-- [NOTES]
Start with the build result.
Mention the rollback plan before publishing.
-->
```

A notes-only section is skipped unless it includes `<!-- intentionally blank -->`, which keeps an audience-blank slide with presenter notes.

Start the presenter:

```powershell
Show-Deck -Path ./Examples/PresenterView.md -PresenterMode
```

Deck prints an exact audience command. Run it unchanged in a second terminal:

```powershell
Show-Deck -AudienceMode -SessionId 'abc123' -Endpoint '/tmp/deck-abc123/p.sock'
```

Use the same OS user for both processes. On Windows, presenter and audience elevation must match; matching non-elevated processes do not require elevation. Session IDs and endpoints are opaque and a presenter restart creates new values.

Presenter navigation uses the ordinary forward, backward, help, and exit keys. Only notes scroll: `j`/`k` by line, `J`/`K` by page, and `g`/`G` for top/bottom. Audience navigation, help, and scrolling input are ignored; only local audience exit is accepted.

If the audience disconnects, rerun the same printed command while the presenter remains active. Reconnect receives the current slide and bullet state. A second simultaneous audience is rejected without disrupting the first.

The presenter requires an interactive **77x17** terminal with ANSI cursor control and clearing, UTF-8 and box drawing, and Spectre.Console-compatible rendering. Exactly 77x17 is valid. Below-minimum sessions stay alive and recover after a viable resize. Mode 2026 is optional, and audience dimensions are independent.

Presenter exit disconnects the audience and removes only Deck-owned endpoints and temporary sources. The audience never deletes presenter endpoints or sources. Forced termination can leave stale paths; later Deck processes do not reclaim them.

On macOS, Ctrl+C during audience startup in a `pwsh -Command` host has an accepted host edge-case failure. Use `q` or Escape for startup cancellation. Deck does not force process exit.

Ordinary `Show-Deck -Path ./presentation.md` behavior is unchanged when neither mode is selected. See the [presenter view guide](docs/presenter-view.md) and [runnable example](Examples/PresenterView.md) for the complete commands and lifecycle.

## Examples

See [Examples/ExampleDeck.md](Examples/ExampleDeck.md) for a comprehensive demo:

```powershell
Show-Deck -Path ./Examples/ExampleDeck.md
```

For speaker notes and two-terminal presenting, see [Examples/PresenterView.md](Examples/PresenterView.md).

## Requirements

- PowerShell 7.4 or later
- [TextMate](https://github.com/trackd/TextMate) (auto-installed if missing; transitively loads PwshSpectreConsole)
- Windows, Linux, or macOS (Apple Silicon only — x64 Intel macOS is not supported)

## License

MIT License w/Commons Clause - see [LICENSE](LICENSE) file for details.

## Built With

- PowerShell
- [TextMate](https://github.com/trackd/TextMate)
- [PwshSpectreConsole](https://github.com/ShaunLawrie/PwshSpectreConsole)
- [Spectre.Console](https://spectreconsole.net)

Made with 💜 by [Jake Hildreth](https://jakehildreth.com)

