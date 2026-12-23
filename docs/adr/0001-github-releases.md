# GitHub releases: main-triggered, prereleases deleted after publication

Qualifying pushes to `main` publish to PSGallery and create a GitHub release with a zipped module artefact. Qualifying non-main pushes build and test without publishing. After a true release and its asset publish successfully, Deck deletes all accumulated prereleases and their git tags. This keeps the releases page from accumulating per-branch-push CalVer prereleases while preserving them until a true release supersedes them.

## Considered Options

- **Tag-triggered true releases (gliderui/unpx model):** rejected. Deck stamps CalVer at build time and PSGallery publishing already keys off branch, not tag; adopting tags would restructure the whole publish flow and stop `Install-Module Deck` from tracking main.
- **Publish prereleases from every branch:** not implemented. The workflow reserves its publishing job for `main`; other qualifying branches only build and test.
- **Keep prereleases forever:** rejected. Branch pushes are frequent; the releases page and `git fetch --tags` would accumulate dead CalVer-pre entries indefinitely.

## Consequences

- Release creation lives in `Build/Invoke-DeckGitHubRelease.ps1` (raw REST, no `gh` dependency), ported from Locksmith2/ESCalator/ADCSGoat with the prerelease-cleanup block added. Those three repos lack cleanup; backport is a separate, deliberate step.
- Cleanup runs only after the replacement release and asset are available. A publication failure leaves existing prereleases untouched.
- Cleanup deletes git tags too, so prerelease history is not recoverable after a true release ships. The commits remain reachable via their branches; only the tags and releases are removed.
- The publishing job needs `permissions: contents: write` because all fleet repos default `GITHUB_TOKEN` to read-only.
