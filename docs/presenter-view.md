[Back to README Digging Deeper](../README.MD#digging-deeper)

# Presenter view

Presenter view uses two local PowerShell processes. The presenter terminal owns navigation and speaker notes. The audience terminal renders the same slides without notes.

Ordinary `Show-Deck` is unchanged when neither `-PresenterMode` nor `-AudienceMode` is used.

## Add speaker notes

Add one or more `<!-- [NOTES] ... -->` comments to a slide. The marker is case-insensitive and can span multiple lines. Deck combines non-empty blocks in source order with one blank line.

```markdown
### Release checklist

* Confirm the build
* Publish the package

<!-- [NOTES]
Start with the build result.
Keep this text in the presenter terminal only.
-->

<!-- [notes] Mention the rollback plan before publishing. -->
```

Notes are removed from audience content during parsing. Empty notes blocks are ignored. A notes-only section is skipped unless it contains `<!-- intentionally blank -->`, which keeps an audience-blank slide with presenter notes.

Notes-looking comments inside fenced code blocks or inline code spans remain audience content. The first `-->` after a real notes opener ends that notes block.

See [Examples/PresenterView.md](../Examples/PresenterView.md) for a runnable deck.

## Start both terminals

Start the presenter in the first terminal:

```powershell
Show-Deck -Path ./Examples/PresenterView.md -PresenterMode
```

`-Strict` and `-StartSlide` retain their ordinary meanings. See [Strict mode](slide-authoring.md#validate-content-with-strict-mode) and [Start at a selected slide](navigation.md#start-at-a-selected-slide) for details. Source acquisition, parsing, start-slide validation, terminal validation, and optional strict validation finish before Deck creates an endpoint.

Deck displays a four-digit local connection code. In a second terminal, run:

```powershell
Show-Deck -AudienceMode
```

When prompted, enter the four digits shown by the presenter, including any leading zeros. The code is a local connection code, not authentication.

At viable terminal dimensions, the presenter header shows `Code <dddd>`, including while the audience is disconnected. Presenter help and End of Deck also show the code. The below-minimum warning temporarily replaces these code-bearing views. Explicit `-SessionId` and `-Endpoint` parameters remain supported for compatibility. Session IDs and endpoints are opaque. A presenter restart creates a new session ID, endpoint, and connection code.

Both processes must run as the same OS user. On Windows, their elevation must also match. Matching non-elevated processes do not require elevation. Mixed-elevation and different-user connections are rejected before deck content is sent.

Communication is local-only. Deck does not protect against malicious processes already running as the same OS user.

Start presenter view from a URL:

```powershell
Show-Deck -Path https://raw.githubusercontent.com/jakehildreth/Deck/main/Examples/PresenterView.md -PresenterMode
```

## Navigate and read notes

| Action | Presenter keys | Audience keys |
|---|---|---|
| Forward | Right, Down, Space, Enter, `n`, Page Down | Ignored |
| Backward | Left, Up, Backspace, `p`, Page Up | Ignored |
| Scroll notes one line | `j` down, `k` up | Ignored |
| Scroll notes one page | `J` down, `K` up | Ignored |
| Jump to notes top or bottom | `g` top, `G` bottom | Ignored |
| Presenter-only help | `?` | Ignored |
| Local exit | Escape, `q`, Ctrl+C | Escape, `q`, Ctrl+C |

See [Navigate progressive bullets](navigation.md#navigate-progressive-bullets) for progressive-bullet behavior.

Only speaker notes scroll. Notes return to the top after a slide change. Bullet-only changes, help, and End of Deck preserve the notes offset.

Presenter help pauses auto-advance and does not change the audience display. End of Deck appears only in the presenter; the audience remains on the final slide. Press a backward key to return to that slide.

The audience is read-only except for local exit. Closing the audience does not stop the presenter.

## Advance slides automatically

Use auto-advance in presenter view:

```powershell
Show-Deck -Path ./kiosk.md -PresenterMode
```

```yaml
---
autoAdvance: 5000
---
```

Each slide and progressive bullet advances after 5000ms. A slide can override the delay with `<!-- autoAdvance: 500 -->` or disable it with `<!-- autoAdvance: 0 -->`.

See [Auto-advance slides and bullets](customization.md#auto-advance-slides-and-bullets) for configuration details.

## Reconnect and recover

If the audience disconnects, keep presenting. In the audience terminal, run `Show-Deck -AudienceMode` again and enter the same code while the presenter remains active. The replacement audience receives the sanitized deck and the current absolute slide and bullet state.

The audience retries an initial connection for up to 10 seconds. Session or protocol rejection is not retried. A second simultaneous audience is rejected without disrupting the active audience.

A current render acknowledgement marks the audience synchronized. A 10-second render timeout changes only the displayed status to unsynchronized. It does not disconnect, resend, or infer peer loss. Newer navigation supersedes stale acknowledgements and errors.

## Terminal requirements

The presenter requires an interactive terminal with readable dimensions, keyboard input, ANSI cursor control and clearing, UTF-8 and box drawing, and Spectre.Console-compatible rendering.

The minimum presenter size is **77 columns by 17 rows**. Exactly 77x17 is valid. Startup below that size fails before endpoint creation. After startup, resizing below that size shows a warning with current and required dimensions while navigation, auto-advance, the listener, and the audience connection remain active. Restoring a viable size redraws the current view and clamps the notes offset.

Synchronized output mode 2026 is optional. Mouse support, image protocols, true color, and a specific terminal brand are not required.

Audience dimensions are independent. The presenter minimum is not imposed on the audience, and an audience resize rerenders the latest snapshot.

## Cleanup and temporary sources

Normal presenter exit disposes the listener and audience connection. The audience detects the disconnect, shows `Goodbye! <3`, and exits. Deck removes only the presenter-owned Unix socket, discovery data, its per-session directory when empty, and presenter-owned temporary sources. The audience never deletes presenter endpoints, discovery data, or sources.

Local and web assets remain available through audience reconnects. Presenter-owned URL sources are removed at final presenter cleanup. Cleanup failures warn without replacing the primary outcome.

Forced termination can leave stale socket paths or directories. Later Deck processes do not probe, reclaim, or delete them. Remove only known scratch leftovers manually after verifying that no process uses them.

## Limitations

### Accepted macOS Ctrl+C startup limitation

On macOS, Ctrl+C during audience connection startup in a `pwsh -Command` host can leave the host stopped instead of returning to a usable prompt. Use `q` or Escape for startup cancellation.

Coordinator decision `ctrl-c-host-blocker-ab2a9c56`: Jake accepted this host edge-case failure. `q` and Escape work. Deck does not force process exit or add a Deck-specific exit-code workaround.
