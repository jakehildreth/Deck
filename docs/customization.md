[Back to README Digging Deeper](../README.MD#digging-deeper)

# Customization

Configure a deck globally in YAML frontmatter, then override supported settings for individual slides. For slide structure and inline markup, see [slide authoring](slide-authoring.md) and [inline formatting](formatting.md).

## Set global and per-slide configuration

Put global settings between `---` delimiters at the start of the file. Put per-slide overrides in HTML comments in the slide body. A slide override wins over the global value and applies only to that slide; later slides return to the global setting.

```markdown
---
background: black
foreground: white
pagination: true
paginationStyle: minimal
---

### Global settings

---

### Local settings

<!-- paginationStyle: dots -->
<!-- border: cyan -->
<!-- autoAdvance: 0 -->

This slide uses dots, a cyan border, and no timer.
```

Override comments outside fenced or inline code are removed from audience content. Comments inside code remain content. Unknown frontmatter keys produce a warning.

| Key | Aliases | Accepted values | Default | Per-slide override |
|-----|---------|-----------------|---------|--------------------|
| `background` | None | Spectre.Console color name | `black` | No |
| `foreground` | None | Spectre.Console color name | `white` | No |
| `border` | None | Spectre.Console color name | `magenta` | Yes |
| `borderStyle` | None | `rounded`, `square`, `double`, `heavy`, `none` | `rounded` | Yes |
| `pagination` | None | `true`, `false` | `false` | Yes |
| `paginationStyle` | None | `minimal`, `fraction`, `text`, `progress`, `dots` | `minimal` | Yes |
| `h1` | `titleFont`, `h1Font` | `default` or a bundled font | `default` | Yes |
| `h2` | `sectionFont`, `h2Font` | `default` or a bundled font | `default` | Yes |
| `h3` | `headerFont`, `h3Font` | `default` or a bundled font | `default` | Yes |
| `h1Color` | `titleColor`, `h1FontColor` | Spectre.Console color name or `null` | `null` | Yes |
| `h2Color` | `sectionColor`, `h2FontColor` | Spectre.Console color name or `null` | `null` | Yes |
| `h3Color` | `headerColor`, `h3FontColor` | Spectre.Console color name or `null` | `null` | Yes |
| `autoAdvance` | None | Non-negative integer milliseconds; `0` disables | `0` | Yes |
| `fadeBullets` | None | `true`, `false` | `false` | Yes |
| `fadeColor` | None | Spectre.Console color name or `null` | `null` (uses `dim`) | Yes |
| `header` | None | Text; accepted but not currently rendered | `null` | No |
| `footer` | None | Text; accepted but not currently rendered | `null` | No |

Run the [per-slide override example](../Examples/Features/OverrideTest.md) to compare global and local settings.

## Choose presentation colors

Set the slide background and default text color globally. These two settings have no per-slide overrides. Heading and inline colors can replace the foreground color for specific text.

```yaml
---
background: black
foreground: Cyan1
---
```

| Key | Aliases | Accepted values | Default | Per-slide override |
|-----|---------|-----------------|---------|--------------------|
| `background` | None | Spectre.Console color name | `black` | No |
| `foreground` | None | Spectre.Console color name | `white` | No |

Color names are case-insensitive. `cyan` maps to `Cyan1`, and `magenta` maps to `Magenta1`. See the [Spectre.Console color list](https://spectreconsole.net/appendix/colors) and run the [inline color example](../Examples/Features/ColorTest.md).

## Style borders

Set the border color and line style together. Use `none` to remove the border. Either setting can change for one slide.

```markdown
---
border: magenta
borderStyle: rounded
---

### Double border

<!-- border: cyan -->
<!-- borderStyle: double -->
```

| Key | Aliases | Accepted values | Default | Per-slide override |
|-----|---------|-----------------|---------|--------------------|
| `border` | None | Spectre.Console color name | `magenta` | Yes |
| `borderStyle` | None | `rounded`, `square`, `double`, `heavy`, `none` | `rounded` | Yes |

| Border style | Appearance |
|--------------|------------|
| `rounded` | Rounded corners: `╭───╮` |
| `square` | Square corners: `┌───┐` |
| `double` | Double lines: `╔═══╗` |
| `heavy` | Heavy lines: `┏━━━┓` |
| `none` | No border |

Run the [border and override example](../Examples/Features/OverrideTest.md).

## Configure pagination

Enable pagination globally or for selected slides, then choose its format.

```markdown
---
pagination: true
paginationStyle: fraction
---

### Dots on this slide

<!-- paginationStyle: dots -->

---

### No number on this slide

<!-- pagination: false -->
```

| Key | Aliases | Accepted values | Default | Per-slide override |
|-----|---------|-----------------|---------|--------------------|
| `pagination` | None | `true`, `false` | `false` | Yes |
| `paginationStyle` | None | `minimal`, `fraction`, `text`, `progress`, `dots` | `minimal` | Yes |

| Style | Example at slide 5 of 10 |
|-------|--------------------------|
| `minimal` | `5` |
| `fraction` | `5/10` |
| `text` | `Slide 5 of 10` |
| `progress` | `█████░░░░░` |
| `dots` | `○ ○ ○ ○ ● ○ ○ ○ ○ ○` |

The first slide shows `[press ? for help]` instead of pagination. Intentionally blank slides have no pagination. `progress` always uses 10 blocks; `dots` uses one dot per slide and becomes wide in long decks.

Run the [pagination example](../Examples/Features/PaginationTest.md).

## Choose heading fonts

Configure figlet fonts for `#`, `##`, and `###` headings. Canonical keys and aliases work in both frontmatter and override comments.

```markdown
---
h1: PressStart2P
sectionFont: small
h3: mini
---

<!-- h1Font: Silkscreen -->
# Local Font
```

| Key | Aliases | Accepted values | Default | Per-slide override |
|-----|---------|-----------------|---------|--------------------|
| `h1` | `titleFont`, `h1Font` | `default` or one bundled font | `default` | Yes |
| `h2` | `sectionFont`, `h2Font` | `default` or one bundled font | `default` | Yes |
| `h3` | `headerFont`, `h3Font` | `default` or one bundled font | `default` | Yes |

`default` uses Spectre.Console's built-in font for H1, `small` for H2, and `mini` for H3. Other font values must exactly match one of these 25 bundled fonts; external font files are not part of the supported configuration:

| | | | | |
|---|---|---|---|---|
| `04B_03__` | `04B_03B_` | `04B_08__` | `04B_09__` | `04B_11__` |
| `04B_19__` | `04B_20__` | `04B_21__` | `04B_24__` | `04B_25__` |
| `5by5` | `blocco` | `Bytesized-Regular` | `JacquardaBastarda9-Regular` | `lisp-system-tools` |
| `Micro5-Regular` | `mini` | `negative-quinpix` | `PressStart2P` | `Silkscreen` |
| `Sixtyfour-Regular-VariableFont_BLED,SCAN` | `small` | `super-mario-brothers-3-all-stars` | `Tiny5` | `TinyUnicode` |

Run the [font showcase](../Examples/Features/FontShowcase.md) for visual previews and the [font alias example](../Examples/Features/FontAliasTest.md) for aliases.

## Heading colors

Set a configured heading color for each level, or override it for one slide. Deck applies this precedence:

1. Inline color markup in the heading.
2. The configured heading color for that level.
3. The global `foreground` color.

```markdown
---
foreground: white
h1Color: cyan
---

# <red>Inline Color Wins</red>

---

<!-- sectionColor: yellow -->
## Configured Section Color
```

Do not set both a canonical key and its alias to different values; use one key for each setting.

| Key | Aliases | Accepted values | Default | Per-slide override |
|-----|---------|-----------------|---------|--------------------|
| `h1Color` | `titleColor`, `h1FontColor` | Spectre.Console color name or `null` | `null` | Yes |
| `h2Color` | `sectionColor`, `h2FontColor` | Spectre.Console color name or `null` | `null` | Yes |
| `h3Color` | `headerColor`, `h3FontColor` | Spectre.Console color name or `null` | `null` | Yes |
| `foreground` | None | Spectre.Console color name; fallback when no heading color applies | `white` | No |

Both `<red>text</red>` and `<span style="color:red">text</span>` supply inline colors. See [inline heading markup](formatting.md#headings) and run the [heading color example](../Examples/Features/HeadingColorsTest.md).

## Auto-advance slides and bullets

Set `autoAdvance` to a non-negative number of milliseconds. Each timer tick reveals the next hidden progressive bullet, or advances to the next slide when no bullets remain hidden. The timer resets after every state change. Manual navigation always works while the timer is enabled.

```markdown
---
autoAdvance: 3000
---

### Faster sequence

<!-- autoAdvance: 400 -->

* First state
* Second state

---

### Pause here

<!-- autoAdvance: 0 -->

Manual input is required.
```

| Key | Aliases | Accepted values | Default | Per-slide override |
|-----|---------|-----------------|---------|--------------------|
| `autoAdvance` | None | Non-negative integer milliseconds; `0` disables the timer | `0` | Yes |

Use `0` on a slide to disable a global timer for that slide only. Run the [auto-advance example](../Examples/Features/AutoAdvanceTest.md).

## Fade progressive bullets

Enable `fadeBullets` to fade revealed-but-older progressive (`*`) bullets. The newest revealed bullet stays at full strength. Static (`-`) bullets do not fade.

```markdown
---
fadeBullets: true
---

### Adaptive dim

* **Bold first point**
* <red>Colored second point</red>
* [Linked third point](https://github.com/jakehildreth/Deck)

---

### Fixed fade color

<!-- fadeColor: grey19 -->

* First point
* Second point
```

| Key | Aliases | Accepted values | Default | Per-slide override |
|-----|---------|-----------------|---------|--------------------|
| `fadeBullets` | None | `true`, `false` | `false` | Yes |
| `fadeColor` | None | Spectre.Console color name or `null` | `null` (uses `dim`) | Yes |

With no `fadeColor`, Deck uses `dim`, which preserves each bullet's color hue at lower luminosity. A fixed `fadeColor` replaces inline foreground colors on faded bullets. Bold, italic, strikethrough, underline, backgrounds, and links survive either mode. An invalid `fadeColor` produces a warning and falls back to `dim`.

Fading works on content, image, and multi-column slides. Run the [bullet fading example](../Examples/Features/FadeTest.md) to compare `dim`, `grey19`, `grey35`, and `grey50`.
