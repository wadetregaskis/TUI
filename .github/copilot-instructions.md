# Copilot Instructions for TUI

TUI is a SwiftUI-compatible terminal UI framework in pure Swift (no ncurses or external C dependencies; only in-tree `CSTBImage` and `CWASIStack`).

## Canonical guides

Read the authoritative guide for your task before making changes:

| Guide | Covers |
|---|---|
| [`AGENTS.md`](../AGENTS.md) | Repository directory map, essential dev commands, and core habits |
| [`.claude/CLAUDE.md`](../.claude/CLAUDE.md) | Non-negotiable coding, SwiftUI API parity, `_*Core`/view architecture, focus & state, cross-platform, documentation, and profiling rules |
| [`CONTRIBUTING.md`](../CONTRIBUTING.md) | Contributor workflow, CI matrix, staging/promotion flow, persisted-settings compatibility, module boundaries, testing targets, and project layout |
| [`Tools/Dev/README.md`](../Tools/Dev/README.md) | `Tools/Dev/quick.py` subcommands and fast local build/test/lint loops |

## Critical guardrails (non-negotiable)

- **Swift 6.2 compatibility:** `swift-tools-version: 6.2`. Use language features up to 6.2 only.
- **Cross-platform (macOS, Linux, Windows, WebAssembly):** Never call Apple-only APIs outside `#if canImport(...)` (in tests too). Give every POSIX-only call a Windows arm (`#if os(Windows)`, or `#if !os(Windows)` with rationale).
- **Swift 6.4 strict memory safety:** Write `unsafe` where Swift 6.4 requires it; never use `@safe` (SwiftLint `safe_escape`). Remove unsafe storage or mark the type `@unsafe`.
- **SwiftUI API parity & View architecture:** Match SwiftUI parameter names, order, and types exactly unless an owner-approved deviation exists. Every public control must be a `View` with a real `body: some View` (prefer composition; use a private `_*Core: Renderable` only when procedural buffer assembly is unavoidable). No singletons.
- **Local CI gate:** Run `Tools/Dev/quick.py preflight` on the final `HEAD` commit before pushing (re-run after any follow-up commit). Do not install git `pre-push` hooks, and never merge PRs autonomously.

## Essential commands

```bash
swift build                                 # zero warnings on every target
Tools/Dev/quick.py test <SuiteTypeName>     # Swift type name, not display string
Tools/ParallelTest/parallel_test.py -j 8    # full suite in parallel
Tools/Dev/quick.py lint                     # SwiftLint --strict on changed Swift files
Tools/Dev/quick.py preflight                # local CI gate (validators, 6.4 warnings, WASI, tests)
```
