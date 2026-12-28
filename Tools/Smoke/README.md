# PTY smoke tests (`Tools/Smoke`)

Drives real TUI executables (`Example`, `Stress`, and `IdleProbe`) through a pseudo-terminal to verify terminal handshakes, raw-mode/signal teardown, interactive render-loop behaviour, and multi-process persistence.

## When to use `Tools/Smoke` vs `TUITesting`

| Use | When |
|---|---|
| **`TUITesting` (`TestApp`)** — default | View layout, focus, state, modifiers, event routing, and rendering logic. Fast, deterministic, cross-platform, and runs in parallel without a terminal. See [`TestingYourApp.md`](../../Sources/TUI/TUI.docc/Articles/TestingYourApp.md). |
| **`Stress --selfcheck`** | Headless render-stack liveness across stress scenarios (runs on every CI lane, including Windows). |
| **`Tools/Smoke` (PTY smoke)** | Behaviour that only manifests with a real TTY, real OS signals, or a real process boundary — anything `MockTerminal` and `TestApp` cannot observe. |

Specifically, add a smoke script here when verifying:

- **Startup handshake ordering** before `RenderLoop` constructs `FrameDiffWriter` (host identity detection, DEC mode 2027 pinning, OSC colour queries, kitty keyboard protocol negotiation).
- **Raw-mode `termios`, signals, and job control** (`⌃\` / `SIGQUIT`, `SIGTSTP` / `SIGCONT`, `SIGTERM`, `SIGHUP`, `\.handOffTerminal`, process-group suspend under a shell wrapper).
- **Real event-loop batching and byte-stream output** (activation batching in `drainTerminalEvents`, raw escape-sequence emission, cursor-advance compensation, caret blink timing, stdout/stderr capture across alternate-screen exit, non-TTY / `TERM=dumb` handling).
- **Interactive-only crash classes and multi-process checks** (stack overflows only hit in the live loop, translucent-colour debug assertions on opened controls, `@AppStorage` and language persistence across relaunch, bundleless executable launches).

## Prerequisites and safe execution

1. **Build the debug binaries first** (produces `.build/debug/Example`, `.build/debug/Stress`, and `.build/debug/IdleProbe`):

   ```bash
   swift build
   ```

2. **Python 3 and `pyte`:** Scripts that reconstruct the terminal screen (`tui_walk.py`, `tui_screens.py`, `persistence_probe.py`, `language_switch_smoke.py`, `output_capture_smoke.py`) require [`pyte`](https://pypi.org/project/pyte/). `ci-pty-smoke.sh` uses system `python3` when `pyte` is installed, and otherwise creates and reuses a virtual environment at `${TMPDIR:-/tmp}/tui-smoke-venv`. All other scripts use only the Python standard library.

3. **Config isolation (`TUI_CONFIG_DIR`):** Every script in `Tools/Smoke/` runs child processes with an isolated temporary `TUI_CONFIG_DIR` so your real preferences are never read or modified. `ci-pty-smoke.sh` defaults `TUI_CONFIG_DIR` to `${TMPDIR:-/tmp}/tui-smoke-config`, while `persistence_probe.py` and `language_switch_smoke.py` always create their own fresh temporary directories (pass `--keep` to inspect them afterwards). If you invoke an app binary directly while debugging, pass `TUI_CONFIG_DIR="$(mktemp -d)"`.

4. **Platform support:** The main suite is POSIX-only (`pty`, `termios`, `fcntl`) and runs on CI's macOS and Linux lanes. On Windows, use `conpty.py` (standard-library `ctypes` against Windows ConPTY; no `pyte` required).

## Running the suite

```bash
# Quick CI smoke (~1 minute): shallow walks plus all handshake/signal/batching checks
Tools/Smoke/ci-pty-smoke.sh quick

# Full CI smoke (~11.5 minutes): every Example and Stress page, persistence, language switch,
# advisory caret-blink check, and the faded-palette sweep
Tools/Smoke/ci-pty-smoke.sh full

# Use a custom build directory (default: .build/debug)
Tools/Smoke/ci-pty-smoke.sh quick .build/arm64-apple-macosx/debug

# Run the Python self-tests for the smoke runners (no Swift build required; runs in CI lint & preflight)
python3 -m unittest discover -s Tools/Smoke -p 'test_*.py'
```

## Script reference

### CI orchestrator and walks

| Script | Binary | `pyte` | Usage / key flags | What it verifies |
|---|---|---|---|---|
| `ci-pty-smoke.sh` | `Example`, `Stress`, `IdleProbe` | auto-venv | `ci-pty-smoke.sh [quick\|full] [build-dir]` | Runs the POSIX CI smoke suite (`quick` on every macOS/Linux lane; `full` on one lane per OS). |
| `tui_walk.py` | `Example`, `Stress` | yes | `tui_walk.py <binary> <count> [--per-item KEYS] [--from-top] [--cols N] [--rows N] [--scale N] [--settle S] [--paint-timeout S] [--application-keys] [--min-items N] [--min-pages N]` | Walks top-level menu items (`Down`, `Enter`, per-item keys, `Esc`), checking liveness, painting, minimum visited items/pages, and application-mode (SS3 / DECCKM) arrow keys. |
| `tui_screens.py` | `Example`, `Stress` | yes | `tui_screens.py <binary> <count> [--per-item KEYS] [--from-top] [--cols N] [--rows N] [--scale N] [--settle S] [--dump-dir DIR]` | Mirrors `tui_walk.py` and lints every reconstructed screen for escape leakage, mid-word clipped scroll indicators, unbalanced box corners, invisible text (`fg == bg`), mojibake (`U+FFFD`), and blank pages. |
| `raw_probe.py` | any TUI app | no | `raw_probe.py <binary> [--keys KEYS] [--cluster STR] [--args ARGS] [--term-program NAME] [--cols N] [--rows N] [--launch S] [--gap S] [--settle S] [--watch S] [--out FILE] [--blink]` | Captures the raw bytes emitted by the app without `pyte` decoding — used for cursor-advance compensation checks (`--cluster`), forced host simulation (`--term-program`), and caret-blink timing regularity (`--blink`, advisory in `full`). |
| `faded_palette_sweep.py` | `Example` | no | `faded_palette_sweep.py [build-dir] [alpha]` | Opens every `Example` page in its own process under a translucent palette and pokes interactive controls (such as pop-up pickers) to catch translucent colours passed directly to the ANSI emitter (which trap in debug builds). |

### Terminal handshakes, signals, and runtime quirks

| Script | Binary | `pyte` | Usage / key flags | What it verifies |
|---|---|---|---|---|
| `identity_smoke.py` | `Example` | no | `identity_smoke.py <binary> [--host NAME\|all] [--bound S]` | Impersonates terminals (`apple`, `apple-key`, `apple-tmux`, `ghostty`, `ghostty-apple`, `kitty-apple`, `silent`, `silent-apple`) and verifies host detection reaches `FrameDiffWriter` compensation before frame one. |
| `mode_pin_smoke.py` | `Example` | no | `mode_pin_smoke.py <binary> [--bound S]` | Verifies DEC mode 2027 (grapheme clustering) is pinned before `RenderLoop` starts when — and only when — needed. |
| `colour_query_smoke.py` | `Example` | no | `colour_query_smoke.py <binary> [--case NAME\|all] [--bound S] [--settle S]` | Verifies OSC palette/background queries are issued once before frame one (including tmux follow-up and SGR 49 clear-background behaviour). |
| `keyboard_protocol_smoke.py` | `Example` | no | `keyboard_protocol_smoke.py [path-to-binary]` | Verifies the kitty keyboard protocol is pushed only when the terminal answers its query, and popped on every exit path (quit, suspend, `SIGTERM`, `SIGHUP`, `SIGUSR1`, abort). |
| `no_terminal_smoke.py` | `IdleProbe` | no | `no_terminal_smoke.py [path-to-IdleProbe]` | Verifies non-TTY runs (pipe, file, `/dev/null`, `TERM=dumb`) print one clean error line to stderr with zero escape codes and exit non-zero, and checks `renderOnce`. |
| `output_capture_smoke.py` | `IdleProbe` | yes | `output_capture_smoke.py [path-to-IdleProbe]` | Verifies stdout/stderr capture while TUI draws, the error toast and Message Log sheet, interleaved replay after leaving the alternate screen on `⌃Q`, and the `TUI_CAPTURE_OUTPUT=0` bypass. |
| `quit_key_smoke.py` | `IdleProbe` | no | `quit_key_smoke.py [path-to-IdleProbe]` | Verifies `⌃Q`, `⌃\` (`SIGQUIT` even when hung, restoring `termios` and exiting cleanly without the Swift crash reporter), `stty quit undef`, and survival across suspend. |
| `hand_off_smoke.py` | `IdleProbe` | no | `hand_off_smoke.py [path-to-IdleProbe]` | Verifies `\.handOffTerminal`: cooked main-screen hand-off, `⌃C` ending only the child command, resize redraws, `⌃Z` stopping both cleanly, and no drawing while handed off. |
| `job_control_smoke.py` | `IdleProbe` | no | `job_control_smoke.py [path-to-IdleProbe]` | Verifies suspend (`⌃⌥Z`) under a shell wrapper (`sh -c` in `bash -i`, stopping the whole process group and resuming on `fg`) and as session leader (reclaiming the terminal immediately). |
| `suspend_probe.py` | `Example` | no | `suspend_probe.py [path-to-binary]` | Standalone job-control probe verifying `⌃Z` stays undo in raw mode while `SIGTSTP`/`SIGCONT` cleanly tears down and restores terminal modes. |
| `activation_batch_smoke.py` | `IdleProbe` | no | `activation_batch_smoke.py [path-to-IdleProbe]` | Verifies real run-loop input batching: control activations draw before the next queued event (so `.disabled` takes effect), typing/arrows/paste stay batched, held-key repeat does not queue a backlog, and keys behind `⌃Q` are ignored. |

### Persistence, localisation, and packaging

| Script | Binary | `pyte` | Usage / key flags | What it verifies |
|---|---|---|---|---|
| `persistence_probe.py` | `Example` | yes | `persistence_probe.py [--binary PATH] [--keep]` | Two-process check that `@AppStorage` settings written in one launch survive relaunch (`full` CI). |
| `language_switch_smoke.py` | `Example` | yes | `language_switch_smoke.py [--binary PATH] [--keep]` | Two-process check that switching language on the Theme page redraws immediately and persists across relaunch (`full` CI). |
| `bundleless_smoke.py` | `Stress` | no | `bundleless_smoke.py [build-dir]` | Copies `Stress` out of the build directory and verifies it runs headless in built-in English without `TUI_TUIStrings.bundle`/`.resources`, and in German when the bundle sits beside it or via a symlink. |

### Shared libraries, Windows ConPTY, and self-tests

| File | Purpose |
|---|---|
| `pty_harness.py` | Shared POSIX PTY helper for smoke scripts. Waits on observable output edges (frame one, mode pop, EOF) rather than fixed sleep windows, and handles clean child teardown. `CASE_WAIT` (120 s) and `stop_at_hang` are for the smokes that wait long for each case and end at the first whose app had to be killed, naming it (`no_terminal_smoke.py`, `quit_key_smoke.py`, `job_control_smoke.py`, `suspend_probe.py`); the rest wait `BOUND` (30 s) for an edge and go on. |
| `conpty.py` | Windows-only ConPTY driver (`ctypes` + `kernel32`, no `pyte`). Import `PseudoConsole` as a library, or run `python Tools\Smoke\conpty.py <exe> [keys...]` for an interactive walk. |
| `test_ci_pty_smoke.py` | `unittest` suite checking `ci-pty-smoke.sh` and `tui_walk.py` floor/page-count logic against stub stand-ins (no Swift build needed). |
| `test_pty_harness.py` | `unittest` suite checking `pty_harness.py`'s stop at the first hang against stand-in programs, with the wait handed in (no Swift build, no long wait). |
| `test_faded_palette_sweep.py` | `unittest` suite checking `faded_palette_sweep.py` verdicts against stub stand-ins (no Swift build needed). |
