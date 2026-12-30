# Shared app tooling (`Tools/Apps`)

Consolidated scripts shared across the seven apps built on TUI (`am`, `bonsai`, `fun`, `overdu`, `remora`, `tablo`, `wym`) so fixes to the stall watchdog, process-tree cleanup, or PTY key table land once here instead of across seven copies.

## Tools

- **`run_tests.py`** — builds tests (`swift build --build-tests -j 2`) and runs `swift test --skip-build` attached to a PTY with a per-output stall watchdog (default 45 s, configurable via `--stall-timeout` or `TEST_STALL_SECONDS`), macOS `sample` capture on hang, and leaves-first descendant + PGID `SIGKILL` (exit 124).
  - `--package PATH` — package root directory (default `.`).
  - `--no-parallel` — opt-in serial Swift Testing execution (default is parallel). `overdu` previously defaulted to `--no-parallel` to avoid `@MainActor` round-robin stalls; apps that need serial execution should pass `--no-parallel` explicitly in their shim and document the reason in their `DESIGN.md` rather than silently changing the default.
  - `--shards N` — opt-in multi-process sharding (default `1`) for unfiltered runs, distributing suites round-robin across `N` concurrent `--no-parallel` workers (as used by `fun`).
- **`pty_screen.py`** — drives a TUI app in a `pyte` pseudo-terminal, sends scripted keystrokes, prints the screen (with optional `--styles` ink/underline overlay and `--until TEXT` readiness wait), and optionally measures `--idle` CPU and byte output.

## App shim pattern

Once these scripts are in the TUI revision an app resolves, each app's `Scripts/run_tests.py` (or `Scripts/pty_screen.py`) can be a thin shim locating TUI in edit mode (`Packages/TUI`) or the SwiftPM checkout (`.build/checkouts/TUI`):

```python
#!/usr/bin/env python3
import os, sys
root = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
for candidate in (os.path.join(root, "Packages", "TUI"), os.path.join(root, ".build", "checkouts", "TUI")):
    target = os.path.join(candidate, "Tools", "Apps", "run_tests.py")
    if os.path.isfile(target):
        os.execv(sys.executable, [sys.executable, target, "--package", root, *sys.argv[1:]])
sys.exit("error: TUI checkout not found (run `swift package resolve` first)")
```
