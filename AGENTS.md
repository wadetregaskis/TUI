# AGENTS.md

TUI is a terminal UI framework for Swift with SwiftUI's API. This page says where things are. It's written for coding agents, and it works just as well for people.

## Using TUI in an app

| To | Read |
|---|---|
| Add it to a package and run something | [Getting Started](Sources/TUI/TUI.docc/Articles/GettingStarted.md) |
| Bring SwiftUI knowledge or code across | [Coming from SwiftUI](Sources/TUI/TUI.docc/Articles/ComingFromSwiftUI.md) |
| Build a small app step by step | [Building Your First App](Sources/TUI/TUI.docc/Articles/BuildingYourFirstApp.md) |
| Test an app | [Testing Your App](Sources/TUI/TUI.docc/Articles/TestingYourApp.md) |
| Fix a compile error or odd behaviour | [Troubleshooting](Sources/TUI/TUI.docc/Articles/Troubleshooting.md) |
| Everything else | [The documentation site](https://swift-tui.com/docs/documentation/tui/) |

A compile error of the form `'x' is unavailable: …` is deliberate. It's a SwiftUI spelling TUI doesn't have, and the message says what to write instead.

## Working on TUI

**The rules are in [`.claude/CLAUDE.md`](.claude/CLAUDE.md). Read it before changing code.** It covers compatibility, SwiftUI API parity, how views are built, focus and state, and performance records. [`CONTRIBUTING.md`](CONTRIBUTING.md) has the reasons, and what CI checks.

```bash
swift build                                      # zero warnings, on every target
Tools/Dev/quick.py test SuiteTypeName            # the Swift type, not the display name; failures only
Tools/ParallelTest/parallel_test.py -j 8         # the whole suite, far faster than swift test
Tools/Dev/quick.py lint                          # zero violations, in what you changed
Tools/Dev/quick.py preflight                     # local CI gate: run before pushing (validators, 6.4 warnings, WASI, tests)
Tools/BuildDocs/build-docs.sh --strict           # the documentation, as CI builds it
```

CI also builds and tests on Linux and Windows (Windows's jobs for the console layer and the tests advisory until they have passed there), so don't use Apple-only API outside `#if canImport`, in tests too, and give a POSIX-only call a Windows arm (`.claude/CLAUDE.md`, "Cross-platform").

## Where things are

| Looking for | Go to |
|---|---|
| The code's layout | `Sources/`, one folder per module. `Tools/ModuleMap` checks how they depend on each other |
| What's public and how it's meant to be used | `Sources/TUI/TUI.docc` |
| How the renderer works | [Architecture](<Documentation/How TUI works/Architecture.md>), [Render cycle](<Documentation/How TUI works/Render cycle.md>), [App lifecycle](<Documentation/How TUI works/App lifecycle.md>) |
| Designs, investigations and measurements | [`Documentation/README.md`](Documentation/README.md) |
| Why something is the way it is | [`Documentation/Historical`](Documentation/Historical/README.md). Search it by symbol before calling something a gap |
| What a terminal really does | [`Documentation/Terminals/Terminal compatibility survey.md`](<Documentation/Terminals/Terminal compatibility survey.md>). Measure with `Tools/TerminalProbes`, and record it there |
| How SwiftUI really behaves | `Tools/SwiftUIProbes`, which holds recorded measurements |
| API parity with SwiftUI | `Tools/APIParity`, and [the compatibility guide](<Documentation/SwiftUI parity/SwiftUI compatibility guide.md>) |
| Deliberate differences from SwiftUI | [`Deliberate deviations from SwiftUI.md`](<Documentation/SwiftUI parity/Deliberate deviations from SwiftUI.md>). Check here before "fixing" one |
| Decisions still open | [`Documentation/Open owner decisions.md`](<Documentation/Open owner decisions.md>) |
| The cheapest build, test and lint loop, and habits that save time | [`Tools/Dev/README.md`](Tools/Dev/README.md) |
| Profiling and benchmarks | [`Tools/Profiling/README.md`](Tools/Profiling/README.md). `ab_bench.py` is the A/B tool, and its verdict is the result |
| Driving a real app in a pseudo-terminal | [`Tools/Smoke/README.md`](Tools/Smoke/README.md) |

## Habits that matter here

The rules are in `.claude/CLAUDE.md`; these are the working habits around them. Each is here because skipping it has
cost real time: a run of several hundred commits made without them left a test target that did not compile, compiler
warnings on `main`, tests that could not fail, and behaviour changed with no record.

**Verifying**
- **Run `Tools/Dev/quick.py preflight` on the final `HEAD` commit before handing off commits to push** (`--fast` during iteration, default `preflight` — never targeted suites or `--no-tests` alone — before any push, and `--full` before major hand-offs; re-run after any follow-up commit, and after bringing commits over from another branch or worktree). Do not wire it to a git `pre-push` hook (`core.hooksPath`), since pushes run from a different machine without the local build and toolchain setup.
- **Say only what you ran.** "Tests pass" names the commit and the command. A result from another branch, an earlier commit or a subset is reported as that.
- **Measure before claiming.** Say what you measured and what you inferred, and don't state a cause you haven't established.
- **Find the cause before working round it.** A test that stalls under load is not fixed by running the suite serially or lengthening a timeout. If the cause can't be found, say so where the work-round is, and leave a note to come back.

**Testing**
- **Test through the real thing.** A test that can't fail when the feature breaks is worse than none. Prefer driving the app with `TUITesting`, and use the PTY smokes for what only a terminal shows.
- **See a new test fail first.** Run it without the fix (or trace exactly why it would fail), then with. A test for a guard exercises the input the guard is for.
- **A test changes for a reason of its own.** When code and its test change together so the test passes, say in the commit why the old expectation was wrong. Don't loosen an assertion to an `||`, drop a timeout from a bounded wait, or delete a passing regression test without saying what now covers it.
- **Test every configuration, not the default.** A control with another character set, a plain-text mode, a compact size or a right-to-left layout is measured and drawn in each.
- **Timeouts carry their reasons.** Change the number and the comment together, or neither.

**Changing things**
- **Change behaviour and its documentation in one commit,** `CHANGELOG.md` included, and keep each commit to one change. The message describes what the diff does.
- **Don't quiet a failure.** Replacing `x!` with `x ?? Default()` or `x?.` turns a crash that names its cause into a wrong frame that doesn't (`.claude/CLAUDE.md`, "Correctness before speed or tidiness").
- **Ask before changing what an app can see or name.** New, removed or narrowed public API, a changed default, a control that looks or behaves differently: put it to the owner, and record the answer ([`Documentation/Open owner decisions.md`](<Documentation/Open owner decisions.md>)).
- **A performance change quotes its profile in the commit message,** measured on a path people use. Never commit `.trace` bundles.
- **Mark what is unsafe.** Swift 6.4 builds with strict memory safety, and Xcode's compiler doesn't warn where it does: write `unsafe` where the compiler asks, and never `@safe` (SwiftLint `safe_escape`). Remove the unsafe storage, or mark the type `@unsafe`. Only `preflight` (or a Swift 6.4 build) shows whether you have it right.
- **Move documentation, don't lose it.** A section "moved" exists at its new place, and what linked to it links there. Don't delete a note of an open problem (a `TUI-FEEDBACK.md` entry, a work-round's comment) until the fix is in the revision the reader builds against and the work-round is gone.

**Finishing**
- **Leave the place clean:** no uncommitted edits; unfinished work noted where the next person will look.
- **Reuse worktrees and their build folders:** keep them for the next piece of work; drop them only when the disk is short.
- **Close what you opened.** A queue item is closed with its commit and result; a question for the owner is asked.

## The apps built on TUI

fun, bonsai, tablo, wym, overdu, am and remora live in their own repositories, each with an `AGENTS.md` of its own for what is particular to it (what must never be run, what its tests may touch). Everything on this page applies there too. Two things go wrong most often: committing a `Package.swift` or `Package.resolved` that points at a local TUI checkout, and letting `DESIGN.md` and `README.md` fall behind the code.
