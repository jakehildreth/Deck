# GitHub releases: branch-triggered, prereleases accumulate then are deleted

Deck publishes on every push: main builds are true releases, non-main builds are prereleases. Every publish — true or pre — also creates a GitHub release with a zipped module artefact. When a true release ships, all accumulated prereleases and their git tags are deleted first. This mirrors gliderui-designer-vscode's flow and keeps the releases page from drowning in per-branch-push CalVer-prereleases, while preserving the full prerelease history until the moment a true release supersedes it.

## Considered Options

- **Tag-triggered true releases (gliderui/unpx model):** rejected. Deck stamps CalVer at build time and PSGallery publishing already keys off branch, not tag; adopting tags would restructure the whole publish flow and stop `Install-Module Deck` from tracking main.
- **Releases only for main builds (no prerelease releases):** rejected. Chosen behavior matches Locksmith2/ESCalator/ADCSGoat, which release both.
- **Keep prereleases forever:** rejected. Branch pushes are frequent; the releases page and `git fetch --tags` would accumulate dead CalVer-pre entries indefinitely.

## Consequences

- Release creation lives in `Build/Invoke-DeckGitHubRelease.ps1` (raw REST, no `gh` dependency), ported from Locksmith2/ESCalator/ADCSGoat with the prerelease-cleanup block added. Those three repos lack cleanup; backport is a separate, deliberate step.
- Cleanup deletes git tags too, so prerelease history is not recoverable after a true release ships. The commits remain reachable via their branches; only the tags and releases are removed.
- The workflow needs `permissions: contents: write` because all fleet repos default `GITHUB_TOKEN` to read-only.
