# Throwaway PDF engine prototype

Question: which PDF engine and browser-support policy should Deck use after comparing installed Chrome or Edge, pinned Playwright Chromium, and WeasyPrint on Windows x64, Linux x64, and Apple-Silicon macOS?

This prototype renders one representative semantic HTML fixture. It does not implement Deck's semantic model or production export.

## Run

Install Python 3.12, .NET 8, and PowerShell 7.4+. On macOS, install Homebrew. Then run:

```powershell
python .\run_comparison.py all
```

The command installs pinned dependencies into `.tools`, renders landscape, portrait, and deliberate-overflow fixtures twice where useful, and writes:

- `output/pdf`: PDFs for pinned Chromium, installed Chrome, installed Edge, and WeasyPrint.
- `output/renders`: PNG pages for visual comparison.
- `output/metrics`: installation, browser version, timing, and DOM overflow measurements.
- `output/inspection.json`: page geometry, text, links, images, fonts, colors, and repeatability.
- `output/summary.md`: concise local results.

The GitHub Actions workflow runs the same command on all three required OS and architecture combinations. This branch is a primary-source prototype and must not merge into `main`.
