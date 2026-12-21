# Presenter view release evidence

## Release status

**BLOCKED. Presenter view is not shippable.** The required six automated cells, three PowerShell 7.4 full real-CLI cells, three current-stable smoke cells, and applicable platform-specific cases have not all passed with complete evidence.

No unexecuted cell is recorded as a skip or pass. Historical prototype captures are not used as production UAT.

## Coordinator decision

Decision `ctrl-c-host-blocker-ab2a9c56`: Jake accepted the macOS `pwsh -Command` Ctrl+C startup host edge-case failure. `q` and Escape work. No forced process-exit or Deck-specific exit-code workaround is allowed.

The new macOS smoke run did not execute Ctrl+C. It executed `q` and Escape startup cancellation for both roles; all four cases exited 0 and cleaned up.

## Automated release matrix

| OS / architecture | Runtime | Status | Evidence or exact blocker |
|---|---|---|---|
| Windows x64 | PowerShell 7.4 / .NET 8 | BLOCKED | Windows x64 and PowerShell 7.4/.NET 8 are unavailable. Not executed. |
| Windows x64 | Current stable | BLOCKED | Windows x64 is unavailable. Not executed. |
| Linux x64 | PowerShell 7.4 / .NET 8 | BLOCKED | A Linux x64 host with PowerShell 7.4/.NET 8 is unavailable. Not executed. |
| Linux x64 | Current stable | UNVERIFIED | [PR #101 CI](https://github.com/jakehildreth/Deck/actions/runs/50729709482) passed Ubuntu Pester with 428 passed and 0 failed. The historical log does not record the actual PowerShell/.NET versions, so this is not counted as a complete release cell. |
| macOS arm64 | PowerShell 7.4 / .NET 8 | BLOCKED | PowerShell 7.4/.NET 8 is unavailable on this host. Not executed. |
| macOS arm64 | PowerShell 7.7.1 / .NET 11.0.1 | PASS | Full suite: 428 passed, 0 failed, 0 skipped. See `macos-arm64-current/TestResults.xml` and `pester-detailed.txt`. |

The macOS Pester command ran from a scratch directory:

```powershell
$config = New-PesterConfiguration
$config.Run.Path = '/tmp/deck-presenter-worker-1.ab2a9c56/Tests'
$config.Run.PassThru = $true
$config.Output.Verbosity = 'Detailed'
$config.TestResult.Enabled = $true
$config.TestResult.OutputFormat = 'NUnitXml'
$config.TestResult.OutputPath = '/tmp/deck-presenter-worker-1.ab2a9c56/docs/evidence/presenter-view/macos-arm64-current/TestResults.xml'
$result = Invoke-Pester -Configuration $config
if ($result.FailedCount -gt 0) { exit 1 }
```

Observed result:

```text
Tests Passed: 428, Failed: 0, Skipped: 0, Inconclusive: 0, NotRun: 0
```

## Real CLI full matrix

All full cells require PowerShell 7.4/.NET 8.

| OS / architecture | Status | Exact blocker |
|---|---|---|
| Windows x64 | BLOCKED | Windows x64 and PowerShell 7.4/.NET 8 are unavailable. C01-C10 and W01 were not executed. |
| Linux x64 | BLOCKED | Linux x64 and PowerShell 7.4/.NET 8 are unavailable. C01-C10 and U01 were not executed. |
| macOS arm64 | BLOCKED | PowerShell 7.4/.NET 8 is unavailable. C01-C10 and U01 were not executed in this required runtime cell. |

The current-stable evidence below does not substitute for these full cells.

## Real CLI current-stable smoke matrix

| OS / architecture | Runtime | Status | Evidence or exact blocker |
|---|---|---|---|
| Windows x64 | Current stable | BLOCKED | Windows x64 is unavailable. Not executed. |
| Linux x64 | Current stable | BLOCKED | An interactive Linux x64 host is unavailable. CI Pester does not replace two-terminal UAT. Not executed. |
| macOS arm64 | PowerShell 7.7.1 / .NET 11.0.1 | UNVERIFIED | Every executed smoke scenario passed. Required visual screenshots were not captured by the headless PTY harness, so the cell is not counted as a complete release pass. |

### Executed macOS smoke scenarios

Environment: macOS 27.2.1 arm64, PowerShell 7.7.1, .NET 11.0.1, uid 502 non-elevated, same user for both processes. The orchestrator preflight reported macOS 27.2.0; the observed `sw_vers -productVersion` result was 27.2.1.

Deck code under test: `b7d656599f56aba1bd807417ec30ed2e58f6d315`, the merged PR #101 commit. This documentation branch changed no presenter implementation code before execution.

The presenter PTY used `TERM_PROGRAM=iTerm.app`, advertising synchronized output mode 2026. The audience PTY used `TERM_PROGRAM=Apple_Terminal`, without that advertisement. `TERM` was `xterm-256color`. Dimensions and exact process arguments are in `macos-arm64-current/commands.txt`.

Harness command:

```sh
python3 -u /tmp/deck-92-uat.Vz9LmA/run_smoke.py
```

Observed result:

| Case | Observed result |
|---|---|
| C01 startup and ordinary compatibility | Ordinary example navigation rendered progressive content without notes and exited 0. Presenter `-StartSlide 2` waited without navigation, printed the exact command and boundary text, and connected at slide 2 with zero bullets. Presenter and audience `q`/Escape startup cancellation exited 0. Noninteractive presenter startup exited 1 before audience startup. |
| C02 navigation, bullets, and notes | Forward/backward bullet and slide behavior matched the contract. `j`/`k`/`J`/`K`/`g`/`G` emitted no revision or audience bytes. Audience navigation, help, and scrolling input were ignored. |
| C03 auto-advance, help, and end | First-action Help paused auto-advance with zero revisions. Revisions 1-4 then arrived without input. End of Deck remained presenter-only; Previous returned and controlled exit was 0. |
| C04 content, Strict, and images | A local image path containing a space and a loopback HTTP image rendered and acknowledged. Strict-valid content started. URL deck sources survived reconnect and were removed at final presenter cleanup. |
| C05 latest acknowledgement | Real audiences rendered absolute revisions and the presenter reached `Audience synced` for initial and reconnected states without a 10-second timeout. Extended stale/timeout evidence remains in PR #100. |
| C06 disconnect and reconnect | A second audience was rejected with exit 1 without disrupting the first. Audience `q` exited 0, presenter navigation continued, and the same command restored the current absolute slide 3 state. |
| C07 protocol and render failures | NOT APPLICABLE to the current-stable smoke suite. The matrix reserves failure injection and extended boundary cases for automated cells and PowerShell 7.4 Full cells. Those required cells are blocked, not skipped. |
| C08 capabilities, sizing, and resize | 76x17 startup exited 1 before endpoint creation. Exact 77x17 started. Below-minimum 76x16 warned while navigation remained active. Restoring 100x30 recovered the view. A 40x10 audience rerendered and synchronized without a presenter minimum. |
| C09 simultaneous presentations | Two independent pairs navigated without cross-effects. A cross-session connection exited 1 with no deck content. Closing one pair did not affect the other. |
| C10 shutdown and cleanup | Controlled presenter/audience exits were 0. Owned endpoints and session directories were removed. Presenter-owned URL sources were removed at final cleanup. |

Raw ANSI logs, stripped text, timestamped actions, exact process arguments, printed sessions/endpoints, fixture hashes, and exit observations are under `macos-arm64-current/`. Public evidence uses the stable placeholders `USER_NAME`, `HOST_NAME`, `UID_NUMBER`, and `DOCKER_SOCKET` for machine- or user-identifying values. Screenshots are not present; this is an explicit evidence gap.

## Documentation and example verification

The documentation check ran from a scratch directory with `DECK_SHOW_LOGO=false`:

```sh
pwsh -NoLogo -NoProfile -File /tmp/deck-92-uat.Vz9LmA/check-docs.ps1 -RepoPath '/tmp/deck-presenter-worker-1.ab2a9c56' -OutputPath '/tmp/deck-presenter-worker-1.ab2a9c56/docs/evidence/presenter-view/macos-arm64-current/documentation-checks.txt'
```

Observed result:

```text
Get-Help tokens passed: 10
README and guide topic tokens passed: 9 each
Example parse passed: 5 slides, combined notes, intentional blank, fenced/inline code preserved
Example sanitization passed: no Notes property or speaker-note text
Local Markdown links passed: 25
DOCUMENTATION CHECKS PASS
```

The ordinary `Show-Deck` PTY scenario in C01 also used `Examples/PresenterView.md` and exited 0 without rendering speaker notes.

## Existing merged implementation evidence

These results are historical evidence for the merged implementation. They do not fill unavailable release cells.

- [PR #99](https://github.com/jakehildreth/Deck/pull/99): real macOS two-PTY startup, navigation, notes, auto-advance, Help/End, reconnect, validation, and ordinary behavior. Final recorded local and CI Pester result: 397 passed, 0 failed. [CI run 50720385221](https://github.com/jakehildreth/Deck/actions/runs/50720385221).
- [PR #99 rework evidence](https://github.com/jakehildreth/Deck/pull/99#issuecomment-7900167589): records the accepted macOS Ctrl+C host failure and the uncompleted silent-handshake CLI UAT. The real-named-pipe Pester cancellation regression passed; silent-handshake CLI UAT is not claimed.
- [PR #100](https://github.com/jakehildreth/Deck/pull/100): real macOS recovery evidence for initial rejection, nonfatal/fatal render errors, second audience, reconnect, silent reconnect, protocol failure, status-only timeout, and cleanup. Recorded automated result: 410 passed, 0 failed.
- [PR #101](https://github.com/jakehildreth/Deck/pull/101): real macOS capability, resize, asset, reconnect, cleanup, ordinary URL, and stale-endpoint evidence. Recorded local result: 428 passed, 0 failed. [CI run 50729709482](https://github.com/jakehildreth/Deck/actions/runs/50729709482) passed Ubuntu Pester with 428 passed and 0 failed.

## Explicit blockers and evidence gaps

1. Windows x64 automated, Full, Current smoke, and W01 cells are unexecuted because the host is unavailable.
2. Linux x64 PowerShell 7.4 automated/Full and current-stable interactive smoke cells are unexecuted because the required host/runtime is unavailable. Historical Ubuntu CI does not provide interactive UAT or complete runtime-version evidence.
3. macOS PowerShell 7.4/.NET 8 automated and Full cells are unexecuted because that runtime is unavailable.
4. U01 different-user, native path-length, stale-endpoint retry, and forced-termination cases are not complete in either required PowerShell 7.4 Full cell. PR #101 provides only limited current-stable stale-endpoint evidence.
5. The macOS current-stable smoke run has raw ANSI and stripped text but no required visual screenshots. Its cell remains unverified.
6. Docker cannot substitute for missing hosts or runtimes. The Docker CLI exists but cannot connect to `/Users/jhildreth/.docker/run/docker.sock`; no Docker daemon is available.
7. The accepted macOS Ctrl+C startup host failure remains documented. It was not executed in the new smoke run; `q` and Escape passed.

The ship rule is not met.
