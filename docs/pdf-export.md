# PDF export (experimental)

**Experimental:** PDF rendering and behavior may change as the feature matures.

`Export-Deck` converts a complete local or HTTP(S) Markdown presentation to PDF. It uses the same slide parsing and content semantics as `Show-Deck`.

## Quick start

```powershell
Export-Deck -Format Pdf -Path ./presentation.md
Export-Deck -Format Pdf -Path ./presentation.md -IncludeNotes
Export-Deck -Format Pdf -Path https://example.com/presentation.md -OutputPath ./exports
```

The default output is `<source-base-name>.pdf` in the current directory. A URL's last path segment supplies the name; `deck.pdf` is used when it has no usable file name. Missing output directories are created.

## Layouts

- **Default:** one landscape Letter page per included slide.
- **Speaker notes:** one portrait page per included slide, with the slide above its notes. Use `-IncludeSpeakerNotes` or `-IncludeNotes`.

Export shows every progressive bullet at full prominence and ignores auto-advance timing. Blank slides without notes are omitted. Blank slides with notes are retained in the notes layout. Multiple notes blocks are combined in source order with one blank line. Notes are plain text, not formatted Markdown.

Inline HTTP(S) links in slides and notes remain clickable. Bare URLs remain unlinked text. Local and web images are included, with relative paths resolved against the source Markdown. Animated GIFs use their first frame. Image alt text is preserved; empty alt text marks an image as decorative.

## Parameters

| Parameter | Default | Purpose |
| --- | --- | --- |
| `-Format` | Mandatory | Output format. Currently only `Pdf`. |
| `-Path` | Mandatory, position 0 | One local Markdown file or HTTP(S) URL. Pipeline input is not accepted. |
| `-OutputPath` | `<source-base-name>.pdf` | Output PDF file or directory. |
| `-Force` | Off | Replace an existing output file. |
| `-PageSize` | `Letter` | Select `Letter` or `A4`. |
| `-TerminalWidth` | `100` | Virtual slide width in columns. Alias: `SlideWidth`. Must be positive. |
| `-TerminalHeight` | `30` | Virtual slide height in rows. Alias: `SlideHeight`. Must be positive. A 16:9 ratio is not required. |
| `-Margin` | `0.5in` | Margin on every edge. Use `in`, `mm`, or `pt`. |
| `-PrintFriendly` | Off | Use white backgrounds and readable print colors without changing image pixels. |
| `-IncludeSpeakerNotes` | Off | Use portrait slide-plus-notes layout. Alias: `IncludeNotes`. |
| `-AllowSmallNotes` | Off | Allow notes from 4 pt through below 8 pt without interactive approval. |
| `-PassThru` | Off | Return one `FileInfo` for the created PDF. The command otherwise returns nothing. |
| `-WhatIf` / `-Confirm` | Standard | Preview or confirm the export through PowerShell `ShouldProcess`. |

Slides are scaled uniformly and centered without changing their aspect ratio. In notes layout, the slide uses the upper portion and notes use the lower portion of the printable area. Full-color export retains Spectre color values, including numbered colors, and applies global and per-slide `h1Color`, `h2Color`, and `h3Color` settings. Inline color markup takes precedence over heading settings.

## Browser selection

Deck tries installed Chrome, then installed Edge, and launch-validates each browser. If neither launches, Deck installs and uses the Chromium version pinned to its Microsoft.Playwright dependency. No separate browser-installation step is required. The fallback downloads Chromium and its headless shell only when needed.

Automation can set `DECK_PDF_BROWSER=Chromium` to require the pinned fallback. This does not change the normal preference for installed Chrome or Edge. Use `-Verbose` to see the selected browser.

## Warnings and errors

- A missing, unreadable, undecodable, or unsupported local or remote image produces a warning with its slide and asset identity. Export continues with an alt-text placeholder.
- Notes start at 11 pt and shrink only when needed, using one size across the document.
- Below 8 pt, interactive export warns and prompts with default **No**. Noninteractive export fails unless `-AllowSmallNotes` is supplied.
- Notes below 4 pt fail export.
- Slide overflow and non-image rendering failures abort export. Source, download, rendering, and output failures are non-terminating command errors. Invalid invocation-wide parameters, including margins that leave no printable area for the selected paper and orientation, are terminating parameter errors.
- Existing files are protected unless `-Force` is supplied.
- Failures do not leave a completed PDF or temporary export files.

## Examples

Export A4 slides with 20 mm margins and return the output file:

```powershell
Export-Deck -Format Pdf ./presentation.md -PageSize A4 -Margin 20mm -PassThru
```

Export a notes document with custom virtual geometry:

```powershell
Export-Deck -Format Pdf ./presentation.md -IncludeNotes -SlideWidth 120 -SlideHeight 36
```

Export print-friendly slides and replace an existing file:

```powershell
Export-Deck -Format Pdf ./presentation.md -PrintFriendly -OutputPath ./print.pdf -Force
```

Preview an export without creating a file:

```powershell
Export-Deck -Format Pdf ./presentation.md -WhatIf
```

For release inspection requirements, see [PDF export manual UAT](pdf-export-uat.md).
