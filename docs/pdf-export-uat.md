# Experimental PDF export manual UAT

PDF export is experimental. Manual UAT is required for the first PDF release and every later rendering, font, geometry, or browser-policy change. Routine releases with none of those changes do not require repeat UAT.

Inspect the representative landscape and notes PDFs in real viewers on Windows x64, Linux x64, and Apple-Silicon macOS. Structural tests and CI artifacts do not replace this inspection. Full PDF tagging and screen-reader testing are not release gates; automated tests cover alt text, link annotations, and print-friendly contrast.

## Generate evidence

Run these steps separately on each operating system. Use a current checkout and record its commit.

1. Open PowerShell 7.4 or later.
2. Set `$repo` to the checkout path, then run:

```powershell
$repo = '/path/to/Deck'
$evidence = Join-Path ([System.IO.Path]::GetTempPath()) 'deck-pdf-uat'
$source = Join-Path $repo 'Tests' 'Fixtures' 'Pdf' 'Comprehensive.md'
Import-Module (Join-Path $repo 'Deck.psd1') -Force

Export-Deck -Format Pdf -Path $source -OutputPath (Join-Path $evidence 'comprehensive-landscape.pdf') -Force -Verbose
Export-Deck -Format Pdf -Path $source -OutputPath (Join-Path $evidence 'comprehensive-notes.pdf') -IncludeNotes -Force -Verbose
Export-Deck -Format Pdf -Path $source -OutputPath (Join-Path $evidence 'comprehensive-print-friendly.pdf') -PrintFriendly -Force -Verbose

Get-ChildItem -Path $evidence -Filter '*.pdf' | Get-FileHash -Algorithm SHA256
```

3. Record the selected browser and version from the verbose output. Normal UAT must use the ordinary Chrome/Edge-first policy. Do not set `DECK_PDF_BROWSER`.
4. Open all three PDFs in a real viewer:
   - Windows: Microsoft Edge or Adobe Acrobat Reader.
   - Linux: Evince or Okular.
   - macOS: Preview or Adobe Acrobat Reader.

## Inspect

Check both required layouts and the print-friendly copy:

- Five pages appear in source order: title, section, rich content, image, and multi-column.
- Landscape pages are wider than tall. Notes pages are taller than wide.
- Text, progressive bullets, table content, code, columns, and the image are visible without clipping or overlap.
- The slide keeps its aspect ratio and is centered. Page margins are even.
- Notes pages contain the correct guidance below each slide. Markdown markers in notes remain literal.
- Slide and notes links open `https://example.com/slide` and `https://example.com/presenter` as applicable.
- Full-color output retains Deck colors. Print-friendly output has a white background and readable text; the image is unchanged.
- The viewer reports no damaged-file or font errors.

Record any failure with the OS, viewer, PDF, page, and a screenshot. Do not mark a cell as passed until both required layouts pass.

## Evidence template

Copy this block into the release issue or evidence record for each OS:

```text
PDF export manual UAT

OS and architecture:
Deck commit:
PowerShell version:
Selected browser and version:
Real viewer and version:
Landscape PDF SHA256:
Notes PDF SHA256:
Print-friendly PDF SHA256:
Content and page order: PASS / FAIL
Geometry, centering, and no clipping: PASS / FAIL
Speaker notes and plain-text behavior: PASS / FAIL / NOT APPLICABLE TO LANDSCAPE
Links: PASS / FAIL
Images and colors: PASS / FAIL
Print-friendly rendering: PASS / FAIL
Overall result: PASS / FAIL
Failure details and screenshot links:
Evidence artifact links:
Tester and date:
```

The release gate passes only when Windows x64, Linux x64, and Apple-Silicon macOS each have an overall PASS with the required evidence.
