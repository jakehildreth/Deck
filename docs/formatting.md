[Back to README Digging Deeper](../README.MD#digging-deeper)

# Inline formatting

Use Markdown and HTML-style color markup to format text in slide bodies, headings, and table cells.

## Bold, italic, and inline code

| Format | Markdown | Rendered result |
|--------|----------|-----------------|
| Bold | `**bold**` or `__bold__` | **bold** |
| Italic | `*italic*` or `_italic_` | *italic* |
| Inline code | `` `code` `` | `code` |
| Strikethrough | `~~strikethrough~~` | ~~strikethrough~~ |

Formatting can be combined, for example `***bold italic***` or `~~<red>removed</red>~~`.

### Strikethrough support

Spectre.Console exposes no strikethrough capability flag. Deck detects support heuristically from `WT_SESSION`, `TERM_PROGRAM`, and `TERM`. When `~~text~~` is used in a terminal not known to support it, Deck warns once per session.

Override detection by setting the `DECK_STRIKETHROUGH` environment variable to `true` or `false`.

Run the [link and strikethrough example](../Examples/Features/LinkTest.md) to check these behaviors in your terminal.

## Links

Use standard Markdown link syntax:

```markdown
[Deck repository](https://github.com/jakehildreth/Deck)
```

Markdown links become clickable hyperlinks in terminals that support OSC 8, including Windows Terminal, iTerm2, Ghostty, and WezTerm. In other terminals, links degrade to plain display text. Links work in body text and table cells.

Run the [focused link example](../Examples/Features/LinkTest.md) for body-text and table-cell links.

## Colors

Deck supports both simple color tags and HTML span syntax:

```markdown
This text has <red>red</red>, <blue>blue</blue>, and <green>green</green> colors.

You can use standard HTML: <span style="color:yellow">yellow text</span>
```

Use any [Spectre.Console color name](https://spectreconsole.net/appendix/colors).

Colors combine with other inline formatting:

```markdown
**<red>bold red text</red>**
*<blue>italic blue</blue>*
~~<yellow>yellow strikethrough</yellow>~~
```

Inline code uses fixed grey styling. Color tags inside inline code remain literal.

Run the [inline color example](../Examples/Features/ColorTest.md) for both color syntaxes and mixed formatting.

## Markup in headings and table cells

### Headings

Inline color markup works in H1, H2, and H3 headings with either color syntax:

```markdown
# <red>Red Title</red>
## <cyan>Cyan Section</cyan>
### <span style="color:green">Green Header</span>
```

Inline heading colors take priority over configured heading colors. See the [customization guide](customization.md#heading-colors) for heading-color settings, configuration precedence, and foreground fallback.

Run the [heading color example](../Examples/Features/HeadingColorsTest.md) to compare inline and configured heading colors.

### Table cells

Table cells support bold, italic, inline code, strikethrough, colors, and [links](#links):

```markdown
| Status | Command | Notes |
|--------|---------|-------|
| <green>Healthy</green> | `Get-Process` | **Ready** |
| ~~Deprecated~~ | `Get-OldProcess` | See the [runbook](https://example.com/runbook) |
```

A leading `- ` or `* ` (marker + space) in a cell renders as a `•` bullet. Data such as `-5%` (no space) stays literal.

Run the [table-cell markup example](../Examples/Features/TableCellMarkupTest.md) for combined formatting and leading-marker behavior.
