[Back to README Digging Deeper](../README.MD#digging-deeper)

# Slide authoring

Separate slides with `---` on its own line. For bold, italic, inline code, strikethrough, links, and colors, see the [formatting guide](formatting.md).

## Choose a slide type

| Slide type | Markdown structure | Rendering |
|------------|--------------------|-----------|
| Title slide | A single `#` heading with no body | Large, centered figlet text |
| Section slide | A single `##` heading with no body | Medium, centered figlet text |
| Content slide | A `#`, `##`, or `###` heading with body content, or body content with no heading | Body content with an optional heading |
| Image slide | Content and a Markdown image | Content left (60%), image right (40%) |
| Multi-column slide | Columns separated by `\|\|\|` on its own line | Separate columns with progressive-bullet support per column |

Tables and code blocks can appear within content, image, or multi-column slides. Images can appear within content and image slides.

Run [TitleTest.md](../Examples/Features/TitleTest.md) for a title slide. See [H1H2H3Test.md](../Examples/Features/H1H2H3Test.md) for all three heading levels.

## Mix headings with body content

An H1 or H2 heading followed by body content renders as figlet text above the body. A `#` or `##` heading alone remains a title or section slide.

```markdown
## H2 With Progressive Bullets

* First point revealed on first forward keypress
* Second point revealed on next keypress
```

Run [HeadingMixingTest.md](../Examples/Features/HeadingMixingTest.md) for H1 and H2 headings with text, bullets, code, and tables.

## Add bullets

Use `*` for progressive bullets, which reveal one at a time with each forward keypress. Use `-` for static bullets, which are all visible immediately on slide entry.

```markdown
### Bullet styles

* Reveal this point first
* Reveal this point next

- Show this point immediately
- Show this point immediately too
```

Both styles work in content, image, and multi-column slides. Run [BulletTest.md](../Examples/Features/BulletTest.md) to compare progressive, static, and mixed bullets.

## Create multi-column slides

Put `|||` on its own line between columns. Each column reveals its own progressive bullets.

```markdown
### Two columns

* Left one
* Left two

|||

* Right one
* Right two
```

Run [MultiColumnTest.md](../Examples/Features/MultiColumnTest.md) for two-, three-, and four-column layouts. Run [MultiColumnBulletsTest.md](../Examples/Features/MultiColumnBulletsTest.md) for per-column progressive and static bullets.

## Add images

Add a Markdown image to create a side-by-side layout with content on the left and the image on the right.

```markdown
### Slide Title

Text content on the left.

* Progressive bullets supported
* Auto-sized images

![Alt Text](image.png)
```

Deck auto-detects images and auto-sizes them to fit. Use relative or absolute paths for local images. Web images are supported:

```markdown
![Logo](https://example.com/logo.png)
### About Our Brand
Content appears here
```

Web images must use a raster format: PNG, JPG, GIF, or BMP. SVG files are not supported.

Run [ImageTest.md](../Examples/Features/ImageTest.md) for image layouts and [WebImageTest.md](../Examples/Features/WebImageTest.md) for web images.

## Add tables

Markdown tables render as rounded Spectre.Console tables:

```markdown
### Slide Title

| Name  | Role     | Status |
|-------|----------|--------|
| Alice | Engineer | Active |
| Bob   | Designer | Active |
```

Tables work on content slides, image slides, and multi-column slides. Run [TableTest.md](../Examples/Features/TableTest.md) for alignment and mixed-content examples, or [SingleColumnTableTest.md](../Examples/Features/SingleColumnTableTest.md) for single-column tables. See the [formatting guide](formatting.md) for inline markup in table cells.

## Highlight code

Fenced code blocks with a language identifier get automatic syntax highlighting powered by [TextMate](https://github.com/trackd/TextMate):

````markdown
```powershell
Get-Process | Where-Object CPU -gt 100
```
````

Code renders in a rounded panel with a language header and full color tokenization. Deck supports more than 60 languages, including PowerShell, Python, C#, JavaScript, Rust, Go, SQL, and YAML. When a language grammar is unavailable, Deck falls back to plain monochrome text in the rounded panel and retains the language header.

Run [SyntaxHighlightTest.md](../Examples/Features/SyntaxHighlightTest.md) for supported languages, multi-column code, and fallback behavior.

## Create an intentionally blank slide

In presenter view, a slide containing only `<!-- intentionally blank -->` renders with no heading, content, or pagination. Ordinary presentations currently render the comment as content and may show pagination:

```markdown
---

<!-- intentionally blank -->

---
```

To author presenter-only content, see [speaker notes](presenter-view.md#add-speaker-notes) in the presenter-view guide.

## Validate content with Strict mode

Validate content before presenting:

```powershell
Show-Deck -Path ./presentation.md -Strict
```

The `-Strict` parameter validates:

- Content height doesn't exceed viewport
- Local image files on side-by-side image slides exist (web image URLs are **not** validated)
- Reports all errors before starting
