# Changelog

All notable changes to Deck are documented here. Versions are CalVer (`yyyy.M.dHHmm`) and stamped at build time. Qualifying pushes to `main` publish to PSGallery.

### 2026.12.290930
- Add presenter view with audience connections, speaker notes, recovery, and terminal capability handling
- Restructure user documentation and update PowerShell/Pester guidance
- Resolve module hygiene, rendering, navigation, and release remediation findings
- Fix merged-module self-import by removing the standalone logo script's suppression attribute and empty `param()` (#160)
- Update module dependencies and metadata
- Raise the minimum supported PowerShell version to 7.6 for current TextMate releases
- Install TextMate and PwshSpectreConsole at runtime so fresh systems do not fail during Deck import

### 2026.12.42118
- Add GitHub release publishing: qualifying pushes to `main` create a GitHub release with a zipped module artefact attached (#71)
- True releases delete all accumulated prereleases and their git tags after the replacement release and asset publish successfully (ADR 0001)
- Publish workflow now triggers on `Tests/**` changes and declares `permissions: contents: write`

### 2026.11.271234
- Add community files: CODE_OF_CONDUCT, CONTRIBUTING, SECURITY, SUPPORT (#69)
- Publish workflow triggers on workflow file changes; generated artefacts ignored in git

### 2026.9.121250
- Restore text rendering on image slides broken by an earlier refactor
- Remove deprecated `{width=N}` image suffix syntax (#47)
- Add inline images spec and alignment test examples (#48, #49)

### 2026.8.291538
- H1/H2 headings with body content render as figlet above the body ("heading mixing") (#40, closes #4)
- Progressive bullets now supported in multi-column slides (#40, closes #5)

### 2026.8.291431
- Clickable hyperlinks via OSC 8 with graceful degradation in unsupported terminals (#39, closes #12)
- Leading `- `/`* ` in table cells renders as a bullet; strikethrough support detection with one-time warning and `DECK_STRIKETHROUGH` override (#39)

### 2026.8.280943
- Fix: `-StartSlide` now fails fast on out-of-range values instead of silently resetting (#35, closes #26)
- Repo docs: AGENTS.md, refreshed syntax-highlight examples

### 2026.6.20518
- Reduce flicker on slide transitions via synchronized terminal output (#34)
- Module manifest compatibility updates

### 2026.5.251540
- Bullet markers render as Unicode `•` character (#33)

### 2026.5.251342
- Add `autoAdvance` millisecond timer with per-slide override support (#31)

### 2026.5.241438
- Fix single-column table crash ([char] unboxing in data rows) (#30, closes #22)
- Repair 50 failing Pester tests across 5 root causes (#30)

### 2026.5.241222
- Documentation accuracy fixes; expanded Show-Deck comment-based help and README (#28, #29)

### 2026.5.161342
- Fix .flf font path resolution in the merged module (#21)

### 2026.5.161319
- Build copies Fonts/ into the artefact post-build; publishing now ships from the artefact so PSGallery packages include fonts (#20)

### 2026.5.161252
- Add `-StartSlide` parameter (#16)
- Build: prerelease publishing support, artefact output, re-invoke in clean pwsh to avoid PSScriptAnalyzer assembly conflict, OnMergePSD1 formatting fix (#18), stale FileList removal (#19), TextMate CI install (#17)

### 2026.2.28.1032
- Add New-TableRenderable private helper to render markdown tables via Format-SpectreTable
- Table detection and rendering dispatch on Content, Image, and MultiColumn slides

### 2026.2.28
- Replace PwshSpectreConsole direct dependency with TextMate for syntax-highlighted code blocks
- Add New-CodeBlockPanel private helper to DRY up triplicated code block rendering
- Code blocks with supported languages render with full syntax highlighting via Format-TextMate
- Unsupported languages gracefully fall back to plain monochrome rendering
- Fix duplicate ConvertTo-CodeBlockSegments call in Show-MultiColumnSlide

### Earlier versions (2026.1.x)
CalVer versions 2026.1.10 through 2026.1.18 covered the initial feature build-out: YAML frontmatter, slide splitting, title/section/content slides, borders, progressive bullets, multi-column layouts, image slides with `-Strict` validation, inline formatting, color text, heading colors, figlet font selection and per-slide overrides, web URL and web image support, and comment-based help. See git history for detail.

### 1.0.0
- Initial release
