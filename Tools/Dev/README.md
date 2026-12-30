# Working efficiently on TUI

For agents and people alike: the loop that costs the least to run and to read. Each habit here replaced one that cost
whole build-and-run cycles or thousands of lines of output to read.

## The loop: `Tools/Dev/quick.py`

```bash
Tools/Dev/quick.py build                     # build with tests: only errors and warnings, then one verdict line
Tools/Dev/quick.py test SuiteA SuiteB        # build, then those suites (Swift type names): only the failures
Tools/Dev/quick.py test --no-build SuiteA    # run again without building
Tools/Dev/quick.py lint [BASE]               # SwiftLint --strict on the Swift files changed since BASE (see below)
Tools/Dev/quick.py all [BASE] [--] SuiteA    # all three
Tools/Dev/quick.py preflight [--fast|--full] # local CI gate (validators, Swift 6.4 warnings, WASI, tests)
```

Run `Tools/Dev/quick.py preflight` manually on the development machine on the exact `HEAD` commit before handing off
commits to be pushed (use `--fast` during iteration, default `preflight` before any push, and `--full` before major
hand-offs or releases; if you add a follow-up commit, re-run `preflight`). Default `preflight` runs all static
validators, SwiftLint, `Tools/` Python tests, default build, `modulemap.py check`, Public API baseline, SwiftUI compile
corpora, Swift 6.4 strict-memory-safety warnings, WebAssembly `--build-tests`, solver-scope budgets, full parallel tests,
`TUI_KEEP_BODIES=all` kept-body tests when `Sources/TUIView/` changes, and 4-way sharded `Stress --check-counts`.
`--full` adds, among others, the suite again with one thread for all of Swift's tasks
(`LIBDISPATCH_COOPERATIVE_POOL_STRICT=1`, on a Mac), where a test that blocks its task's thread hangs, as it would on a
machine with few cores, and once in German, where a suite that reads TUI's English words without `.rendersEnglishUI`
fails. That one is advisory: the last line notes it, and the run still passes. Preflight is
intentionally **not** wired to a git `pre-push` hook, because pushes are performed from a different machine that does
not have the local build/toolchain setup.

The fast gates are the checks of CI's `lint` job, and those of its macOS jobs that need no build. A test in
`test_preflight.py` compares the two lists, so a check added to one alone fails there; the Python suites under `Tools/`
are found, not listed. SwiftLint must be the version CI pins (`SWIFTLINT_VERSION` in `ci.yml`), and the solver-scope
caps are read from CI's matrix: 6.4's is checked with the 6.4 toolchain, 6.2's with the default `swift` if it's older.

The default run builds and tests what the change calls for: Swift files, and also the files a gate compares them with or
runs through (`Tools/APIParity/parity-map.json`, `Tools/Release/api-baseline/`, `.swiftlint.yml`,
`Tools/ParallelTest/`). The gates it leaves out are named on a `gates not called for` line. `--full` leaves out none.

A gate that needs a toolchain or an SDK this machine lacks fails the run, which says what it lacks and names what was
not checked on its last line. On a machine that will never have it, `--allow-skips` (or `TUI_PREFLIGHT_ALLOW_SKIPS=1`)
passes, and still names it: `preflight ok, NOT CHECKED: WebAssembly (wasm32) --build-tests (…)`.

The last line also repeats what a gate that passed leaves to do, marked `note`: Stress counts lower than recorded, which
want recording again while the reason is known, and a ratchet's limit above its count, which can come down.

The builds for Swift 6.4, WebAssembly and Linux keep their folders (`.build-preflight-*`) from run to run, and the
`--full` release build keeps its output folder (`.build/<triple>/release`). When one fails to link for an undefined
symbol, which SwiftPM's incremental build can cause by itself after a signature changes, its folder is emptied and it is
built once more, and says so: a failure after that is real.

BASE defaults to where the branch left `main`, and on `main` itself to where it left `origin/main`, so the unpushed
commits are linted (before H-56 the default there was `HEAD`, which linted only uncommitted files). A lint that found
nothing to check says "nothing checked" and since what. With `all`, a first argument that names a commit is BASE, with
or without `--` (`all origin/main` once read it as a suite to test). A BASE given to `lint` or `preflight` that names
no commit (`preflight fast` for `--fast`, `origin/mian`) is refused, with exit 2 from `preflight`: git's failure once
read as "nothing changed", and both passed having checked no Swift. A warning fails the build, as zero is the rule:
"build FAILED (N warnings)", then "tests not run: the build failed" rather than nothing. What counts as one is
`Tools/check-compiler-warnings.py`'s to say, as in CI: a linker's does, and a dependency's is shown and does not. The files that warned are
remembered in `.build/.warned-files` and touched before the next build, which then compiles them and warns again: an
incremental build says nothing of a file it does not compile, so the same command run again, nothing fixed, said
"build ok". A clean build forgets them, and one that fails keeps them. Preflight's Swift 6.4 gate does the same in
`.build-preflight-64/.warned-files`.

It runs suites through `Tools/ParallelTest/parallel_test.py`, never bare `swift test`, which doesn't set up the
environment CI tests in, so colour tests fail spuriously. Its pass is parallel_test's: every group ran exactly the
tests the filter selects, and at least one test ran; "tests ok (0)" is never printed. Each suite named must select a
test: `test ButtonTests TogleStyleTests` fails naming the second, where it once ran the first alone and passed.
(Until H-56 it read a parallel_test "FAILED" whose groups all passed as a pass, to excuse a filter narrower than a
suite running the whole suite; that also passed a group that ran fewer tests than planned, or none. parallel_test now
runs exactly the filtered tests, so nothing is excused.) And it gives SwiftLint Xcode's toolchain, without which
SwiftLint crashes loading SourceKit. `TUI_RUN_WRAPPER` prefixes the heavy steps, the ones that build or run the
suite, with a command of yours, such as a machine-wide build slot.

The build is by the `swift` whose test binaries parallel_test.py will run: `$SWIFT` when it is set
(`SWIFT="xcrun --toolchain <id> swift"`, as CI's macOS lanes set it), plain `swift` otherwise. With `$SWIFT` set it
once built with plain `swift` all the same, and then tested whatever the named toolchain had last built.

The build runs in a fixed environment, parallel_test.py's `build_environment` (the variables that pick the toolchain,
SDK and package graph, and a `PATH` of the swift's directory and the system's), and the tests in yours. In yours, a
build after a run with another `TUI_*` value re-planned, and on Swift 6.2 and 6.3 a fresh plan writes the default
traits' defines in an order that differs per process, so about half of those builds recompiled every module to
identical outputs (measured 2026-11-29). With a `TUI_RUN_WRAPPER` the wrapper gets your environment, for its own
settings, and should give a build it runs the fixed one, as the machine's slot script does.

It builds and tests the checkout it lives in, not the current directory's, so it refuses to run from another checkout
and names both: main's copy run by absolute path from a worktree used to build and test main, and pass, while the
worktree's change sat untested. Run each tree's own copy. Every verdict line ends with the tree and its `HEAD`:
`tests ok (14) in /path/to/worktree @ 0f745bd88`.

On Windows, run it with `python Tools\Dev\quick.py …` (there is no shebang there), with the toolchain that builds on
`PATH` and `SDKROOT` naming its SDK: unlike on macOS, it keeps `SDKROOT`, which the build and the test runner both need
there. `lint` needs a `swiftlint` on `PATH`, which the Windows toolchains do not include.

## Habits

- **Batch edits before building.** A build is minutes; an edit is seconds. Make every edit a fix needs, then build and
  run its tests once. Don't edit a tree while it builds or a gate runs over it: what was built is then not what is on
  disk.
- **Several edits in one call.** An edit that touches several places, or files, can be one script with an exact-match
  check on each replacement, rather than an edit call per place.
- **Ask for the line you need.** `git grep -n PATTERN -- PATHS` (options before the pattern: `git grep -n -A3 …`),
  `sed -n A,Bp FILE`, `--stat`, `--format=%h %s`. Read a long log through `grep -E 'error|warning: |FAILED|passed'`.
- **Don't poll.** A background build, test run or benchmark says when it is done. Checking it in between costs a call
  and tells nothing new; when an estimate is needed, compute it once from how far it has got.
- **Revert to prove a test.** A regression test that passes with its fix taken out tests nothing. Take the fix out,
  run the test, see it fail, put the fix back.
- **Keep the ratchets in your local check.** `python3 Tools/check-ratchets.py` (sleeps in tests, unsafe-concurrency
  exceptions) runs in CI's `lint` job, so a local loop that skips it learns about a rise from CI.
- **Test view-caching changes with `TUI_KEEP_BODIES=all`.** `BodyKeep` only activates for bodies slower than 20 µs, so
  bugs in `BodyKeep`, `FrameBodyKeep`, or `PropertyWalk` can pass on an idle local machine and fail only on a loaded CI
  runner. `preflight` runs the kept-body suites under `TUI_KEEP_BODIES=all` automatically whenever `Sources/TUIView/`
  changes.

## The suite in release

```bash
python3 Tools/ParallelTest/parallel_test.py --release -j 4    # build -c release with the checks on, then run
python3 Tools/ParallelTest/parallel_test.py --release --no-build --filter SuiteName
```

Every other run tests a debug build. This one builds the tests with `-O`, as an app ships, but with the invariant
checks forced on: `assert` and `assertionFailure` kept (`-assert-config Debug`), the `#if DEBUG` checks compiled in
(`-DDEBUG`), plus what any release test build needs (`-enable-testing` for `@testable import`, and
`-DTUI_TEST_SUPPORT`, which the support targets define only for debug). `RELEASE_TEST_FLAGS` in
`Tools/ParallelTest/parallel_test.py` is the one list, and says why each flag is there. It is for what differs under
`-O`: inlining, specialisation, exclusivity, a check only a debug build made.

It is the dearest build there is, so CI runs it only as two advisory jobs: `release_tests_linux` on the weekly schedule
and on manual dispatch, and `release_tests_macos` on manual dispatch only (until the macOS issue below is resolved).
Locally it builds into `.build/release`, a second copy of the build beside the debug one: check the disk first.

Where it stands (2026-11-07, macOS 15.8, Xcode 26.3's Swift 6.2.4): the release build of every test target succeeds,
after one fix (a closure in `EnvironmentStampTests` whose actor a release build did not infer). Running it does not yet:
asked to list its tests, the release test bundle starts a TUI app, which stops at "standard input and output are not a
terminal", and lists nothing. The debug bundle, with the same `Example_main` and `main` symbols, does not. The cause is
not established; the lane stays advisory until it is, and its first run on a Linux runner will say whether it is
macOS's alone.

## Seeing it in a real terminal

Tests check behaviour, not looks; a change to what is drawn wants a look in a real terminal. `Example --page NAME`
(a case name of `DemoPage` in `Sources/Example/ContentView.swift`) opens on that page, and `Tools/Dev/pty_script.py`
feeds the app scripted clicks and keys while the terminal draws its output unchanged. It is for when the window can be
seen but not typed into: an automation tier that allows screenshots only, or background clicks, which macOS hands to the
terminal as a text selection, never as a mouse report the app could read.

```bash
cat > /tmp/look.command <<'X'
#!/bin/zsh
printf '\e[8;72;150t'; sleep 0.5        # resize the window to 150×72 first, so cell positions are known
Tools/Dev/pty_script.py '6,38;13,39;f6' -- .build/debug/Example --page overlays
X
chmod +x /tmp/look.command; open -a Terminal /tmp/look.command
```

Clicks are `COL,ROW` cells, 1-based: read them off a first screenshot (the window's content width over its columns,
and its height over its rows). Use a fresh `TUI_CONFIG_DIR` so the run leaves your settings alone.
