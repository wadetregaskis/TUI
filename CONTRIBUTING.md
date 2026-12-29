# Contributing to TUI

TUI is a SwiftUI-like framework for building Terminal User Interfaces in pure Swift, with no ncurses or external C dependencies (the only C is in-tree: the `stb_image` decoder, used as the image-decoding fallback where ImageIO is unavailable, and, built for WebAssembly alone, two functions that read the stack's bounds). It targets SwiftUI API parity wherever possible.

## Quick start

```bash
git clone https://github.com/wadetregaskis/TUI.git
cd TUI
swift build                    # needs Swift 6.2 or newer
swift test                     # the whole test suite
swift run Example              # the demo app; press q to quit
swiftlint                      # must report no violations
```

To send a change, see [Pull Request Requirements](#pull-request-requirements). The rest of this page is the detail you can look up as you need it: what CI checks, how the modules are laid out, and the rules the code follows.

## Hard Requirements (non-negotiable)

| Requirement | Details |
|-------------|---------|
| **Swift 6.2** | `swift-tools-version: 6.2`. Language features up to 6.2 are fair game; nothing newer. |
| **Cross-platform** | Must build and run on macOS, Linux and Windows (see below). WebAssembly builds and runs (see below). |
| **CI must pass** | All tests and linting must pass before merge. |

### What CI covers

Every job runs `swift build`, the test suite, and both smoke tests
(`Stress --selfcheck` everywhere; the PTY walk on macOS and Linux). On macOS
and Linux the suite runs through `Tools/ParallelTest/parallel_test.py -j 4`
rather than `swift test` — see "Running the suite in parallel" below; Windows
runs `swift test`.

The three released Swift versions, 6.2, 6.3 and 6.4, are each covered on macOS
and Linux, 6.4 alone on Windows, and trunk on macOS and Linux:

| Swift | macOS | Linux | Windows |
|-------|-------|-------|---------|
| 6.2 | Xcode 26 on `macos-15` | `swift:6.2-noble`, arm64 | — |
| 6.3 | Xcode 26 on `macos-26` | `swift:6.3-noble`, arm64 | — |
| 6.4 | Xcode 27 on `xcode-27` (macOS 27); swift.org 6.4 release on `xcode-27` | `swift:6.4-noble`, arm64 and x86_64 | swift.org 6.4 on `windows-2025` (x86_64) and `windows-11-arm` (arm64) |
| main | swift.org trunk snapshot on `xcode-27` | `nightly-main-noble`, arm64 | — |

Released Swift comes from Xcode on macOS. 6.4 also runs from swift.org's
release toolchain, beside Xcode 27 on macOS 27. Trunk comes from
swift.org too: the newest snapshot of `main`, never a release branch's, and
the job checks the snapshot it installed says so.

Linux runs on arm64 (`ubuntu-24.04-arm`), and 6.4 on x86_64 too: the `swift:`
images are multi-arch, so the two 6.4 jobs run the same tag. Windows installs
swift.org's toolchain natively, x86_64 on Windows Server 2025 and arm64 on
Windows 11, because GitHub has no Windows Server arm64 runner and Docker Hub
has Windows images only for Server 2022 on x86_64. Windows tests no trunk.

Until 6.4.0 shipped (2026-09-14) its row was `release/6.4.x` snapshots and
nightlies, advisory; the release images replaced them, and they block. The
next release branch's nightlies take that place when it is cut.

**Compiler warnings.** The build has none, in every target, and the 6.2 macOS
job (`macos-15`) fails if it gains one: it builds every target from a clean
checkout, then `TUIBenchmarks` (`TUI_BENCHMARKS=1`, which no other step
builds), and `Tools/check-compiler-warnings.py` reads both logs. So do the
binding 6.4 jobs, swift.org's and Xcode 27's on macOS 27 and both Linux 6.4
ones, from their own clean build: strict memory safety is on from 6.4 only, so
an expression that uses something unsafe without `unsafe` is a warning there
and nowhere else. A warning in a dependency's own code is printed and not
counted. Locally, a count means
nothing after an incremental build, which compiles only what changed: build
into a fresh `--scratch-path`, or after `swift package clean`.

Every released job takes the newest patch of its line — an Xcode major, a
`swift:6.x` image tag, swift.org's newest 6.4.x — so a patch toolchain arrives
without a workflow edit. It can also break the build without a TUI change;
that is accepted, as the price of never testing a stale toolchain.

WebAssembly is built by its own job, on a pinned 6.3.3 container plus the
matching Swift SDK — pinned because a Swift SDK loads only under the toolchain
version it was built for, and still 6.3.3 because that is the only version the
port has been measured with (see [`Documentation/WebAssembly port.md`](<Documentation/WebAssembly port.md>)).

Lint runs on Linux (arm64) only — it
gates everything else, so a style slip fails in a minute rather than after
eighteen builds.

Four checks run on chosen jobs only:

| Check | Jobs | What it catches |
|-------|-------|-----------------|
| Release build (`swift build -c release`: every library target, Stress, Example and the tools; no tests) | `macOS 15 · Xcode 26`, `macOS 27 · Swift 6.4`, `Linux · Swift 6.3 · arm64` | Failures that exist only under `-O`. Every other build in CI is debug; on 2026-10-08 Swift 6.3.3 could not build the library in release while every job was green. |
| Span back-deployment library (`Tools/check-span-compatibility.sh` on that release build's Stress and Example, and on the objects of every module a library product ships; runs locally after `swift build -c release`) | `macOS 15 · Xcode 26`, `macOS 27 · Swift 6.4` | An executable that links `libswiftCompatibilitySpan.dylib`, which macOS has only from 26, or a library module that refers to one of its symbols (and so links it into every app that uses the module). Copied out of `.build` such an app stops at launch on macOS 15, as every 6.4 build did until 2026-10-10, through swift-collections. |
| Type-check budget (the library rebuilt with every expression capped at a number of solver scopes, `-solver-scope-threshold`) | `macOS 15 · Xcode 26` (6.2.4) at 2,000; `macOS 27 · Swift 6.4` at 1,500 | An expression that has become expensive to type-check, as a count rather than a time, so a slow runner cannot fail it. The count belongs to the compiler, so each job's cap sits just above its own compiler's worst expression. |
| Module map (`Tools/ModuleMap`) | `macOS 15 · Xcode 26` | A reference that would cross a planned module boundary upward. It reads the index store the build wrote, and the map is the same on every Swift. |

The workflow's comment on each step has the measurements behind it and says
how to read a failure.

Nightly-toolchain jobs are **advisory** (`continue-on-error`): visible, but
unable to block a merge, because they break for reasons that have nothing to do
with this package. Everything on a released toolchain — including Windows —
blocks.

macOS 27 runs on GitHub's `xcode-27` image (macOS 27.0 with Xcode 27, and so
Xcode's own Swift 6.4), and is required alongside `macos-15` and `macos-26`;
swift.org's 6.4 (required) and trunk (advisory) jobs run there too.
GitHub still labels that image a preview and warns it may queue; a queued
macOS 27 job holds the `CI` check pending until it runs. When a `macos-27`
label appears, the jobs move to it (see the macOS 27 note at the top of the
workflow).

#### The `CI` gate job

`CI` is a job that runs after everything else and fails if any non-advisory
job did not succeed. **It is the only check that should be marked as a
required status check in the ruleset on `main`** (Settings → Rules →
Rulesets → "Require status checks to pass"). A required check is one GitHub
refuses to merge a PR without, and, for a direct push, one the commit must
already have passed on another branch, which is what keeps `main` to tested
commits (see [Staging and `main`](#staging-and-main)).

Requiring it rather than the individual jobs matters for two reasons:

- Matrix job names change whenever the matrix changes, and branch protection
  matches checks *by name*. Requiring them directly means editing repository
  settings every time a Swift version is added.
- A **skipped** job reports as *success* to branch protection. If `macos` were
  required directly and it got skipped — because `lint` failed, say — the PR
  would look mergeable having built nothing. The gate treats `skipped` as a
  failure, so that cannot happen.

### Staging and `main`

Pushes go to `staging`, not to `main`:

```bash
git push origin main:staging
```

```mermaid
flowchart LR
    staging["Push to staging"] --> lint["lint (SwiftLint & validators)"]
    lint --> macos["macOS (6.2, 6.3, 6.4, main*)"]
    lint --> linux["Linux (6.2, 6.3, 6.4, main*)"]
    lint --> windows["Windows (6.4 x86_64 & arm64)"]
    lint --> wasm["WebAssembly (6.3.3)"]
    lint --> docs["DocC (--strict)"]
    lint --> parity["API parity"]
    macos --> gate["CI gate"]
    linux --> gate
    windows --> gate
    wasm --> gate
    docs --> gate
    parity --> gate
    gate -->|"all required lanes green"| promote["promote.yml (fast-forward main)"]
    promote --> main["main"]
    promote -->|"main moved"| pages["pages.yml (GitHub Pages)"]
```

<sub>`*` Advisory nightly lane (`continue-on-error`). On version tags (`refs/tags/*`), the `consumer` lane also joins the `CI` gate.</sub>

CI runs on every push to `staging`, each push in a run of its own and none
cancelled. When a run passes, `.github/workflows/promote.yml` fast-forwards
`main` to that run's commit and redeploys the site. So `main` only ever holds
commits that passed CI, each the very commit that was tested, and a failing
push costs a CI run rather than a red `main` (owner, 2026-11-09).

- **A later push that fails doesn't hold back an earlier one that passes.**
  Runs can finish in any order; `main` moves forward to whichever passing
  commit is newest, and a run whose commit `main` already contains changes
  nothing.
- **Re-running a flaky job** and getting a pass promotes the commit then.
- **Staging must descend from `main`.** If `staging` is rewritten, or `main`
  moved some other way, the promotion fails and says so: rebase onto `main`
  and push again.
- **Rewriting `staging` takes a commit back.** A commit that `staging` no
  longer contains when its run passes is not promoted, and the run says so in
  a notice: force-push `staging` to the corrected commit, or back to `main`,
  and `main` never sees the one withdrawn. This only holds until its run
  passes: once `main` has a commit, rewriting `staging` fails as above.
- **CI does not run on `main`**: a push that a workflow makes starts no
  workflow, and the commit has already passed. The weekly schedule still runs
  on `main`, as the default branch.
- **The ruleset on `main`** requires the `CI` check, so a push straight to
  `main` is refused unless it is a commit that already passed, which is what
  the promotion pushes. An admin can bypass it in an emergency.

`git config remote.origin.push refs/heads/main:refs/heads/staging` makes a
plain `git push` do this. Releases go the same way ([`RELEASING.md`](RELEASING.md)).

### The project site

A second workflow, `.github/workflows/pages.yml`, publishes the GitHub Pages
site whenever `main` moves (`promote.yml` calls it): a landing page, the DocC reference (built as the
`docs` job builds it), the Example app in WebAssembly (built on the `wasm`
job's toolchain and SDK), and the assets of the `media` release, which hold
the README's pictures. It deploys an Actions artifact rather than committing
to a `gh-pages` branch, so nothing generated enters the history. It is not
part of the `CI` gate, and it does not wait for CI: a push that breaks the
docs or the wasm build fails it too, and the site stays as it was. Run it by hand (*Actions → Pages → Run workflow*) after
changing the `media` release. [`Tools/Site/README.md`](Tools/Site/README.md)
has the layout, the local preview (`Tools/Site/assemble.sh`), and the one
repository setting it needs (Settings → Pages → Source: "GitHub Actions").

### SwiftUI parity on a newer SDK

A third workflow, `.github/workflows/swiftui-parity-27.yml`, runs only by hand
(*Actions → SwiftUI parity (Xcode 27) → Run workflow*). It compares TUI's API
with Xcode 27's SwiftUI on GitHub's `xcode-27` image, for when no Mac at hand
can run that Xcode, and uploads the report as an artifact; it fails nothing.
[`Tools/APIParity/README.md`](Tools/APIParity/README.md) says what it keeps.

### WebAssembly

TUI builds for `wasm32-unknown-wasip1`, and the Example app runs in a browser
— `Tools/Web/build.sh` compiles it, `Tools/Web/serve.py` serves it. The CI job
builds the whole package for wasm, every product and test target included, and
is **binding**: what compiles for WebAssembly today has to keep compiling. The
tests do not run there yet; what that needs is in the port's "Toward full
support (1.0)".

Three things about the toolchain are worth knowing before you try it locally,
because each fails in a way that does not name its cause:

* **Xcode's compiler cannot do it.** It is built without the WebAssembly LLVM
  target and stops at `No available targets are compatible with triple
  wasm32-unknown-wasip1`. Use a swift.org toolchain (`swiftly install 6.3.3`).
* **6.3 is what it has been measured with.** swift.org's 6.2 asserted on
  `TupleView`'s pack conformance, exactly as it did for the Linux static SDK, so
  `TUIView` would not build. That conformance no longer asserts
  (`Tools/CompilerBugs/README.md`, section 3), but nobody has built for
  WebAssembly on 6.2 since.
* **`--static-swift-stdlib` is required**, and the SDK must be named by its
  bundle id rather than by the triple. Without the first, Foundation is missing
  from an SDK that contains it; without the second, SwiftPM may pick the
  embedded-Swift SDK that ships in the same bundle and has no standard library.

The port's shape — what needed a platform arm, what does not work in a browser,
and the two latent bugs it turned up in platform-independent code — is in
[`Documentation/WebAssembly port.md`](<Documentation/WebAssembly port.md>).

### Windows

Windows is **supported** (since 2026-11-20; a 1.0 requirement, owner, 2026-11-09):
the whole package builds there with no warnings in its code on Swift 6.2, 6.3 and 6.4, the console layer included, the suite
passes, and the Example runs in Windows Terminal and in the classic console (conhost), both measured and both known
hosts (the terminal survey's "Windows Terminal and the classic console"). What an app's author needs to know is in
the Running on Windows article (`Sources/TUI/TUI.docc/Articles/RunningOnWindows.md`);
[`Documentation/Windows port.md`](<Documentation/Windows port.md>) is the record of the port, with what each piece
of the console layer became and why, and what is left: CI's Windows jobs made binding.

The CI job is a **ratchet**: every step says for itself whether it is allowed
to fail, so the job as a whole promises exactly *"everything that builds on
Windows today still builds"*. That set can only grow — when a step goes green,
delete its `continue-on-error` and it is binding from then on.

The job is therefore **required** on released toolchains. Observed state:

| Step | Status |
|---|---|
| Every library module from `TUICore` to `TUITabImages`, one step each, in dependency order | pass on both Windows 6.4 jobs (`Windows Server 2025 · x86_64` and `Windows 11 · arm64`; formerly five jobs across 6.2–6.4) — **binding**. `TUICore`, `TUIStyling`, `TUIImage` and `TUIView` (6.3 on) were binding before; the rest, carved out by the module split in October 2026, were advisory with a 30-minute timeout until CI runs 99 and 100 (2026-11-09) saw every one green on every job, and are binding since 2026-11-10. Their history is in `git log` of this file and of `ci.yml`. |
| The four lowest modules' test targets (`TUICoreTests` … `TUIImageTests`) | build on both Windows 6.4 jobs — **binding** since the same date |
| `TUIFilePanelImages`, `TUIJSONStyler`, `TUIEnvironmentDocs`, `TUIApp`, `TUICommands`, `TUIScenes`, the Example | build on the Windows VM (2026-11-16, 6.3.3 on arm64); not yet binding in CI, so advisory (`continue-on-error: true`), each with a timeout |
| `TUI` (the umbrella), build-tests, test, smoke | pass on the VM as CI runs them (2026-11-17 and 18): `swift test` after build-tests, all 15,667 tests, on 6.3.3 in one process and on 6.4.2 under its default build system, a process a target; and `swift run Stress --selfcheck` on 6.2.4, 6.3.3 and 6.4.2. Windows port.md, "The tests", has the details. Not yet seen by CI, so advisory, each with a timeout |

Do not take the table on trust — it is a record of what CI did, and the whole
point of binding the job is that it stays true. `TUIImage`'s failure went
unnoticed for as long as the job was advisory, and this file previously claimed
it passed. It then stayed *advisory in this table* for a month after the flag came
off in CI, which is the same failure from the other end: the ratchet only reads
as a ratchet if the record moves with it.

That failure, for the record, was `ShapeSampling.swift` importing
`Glibc`-or-`Darwin` and then calling `cos`/`sin` unconditionally: on Windows
neither module exists, so there was no `cos` to call. `StackGuard.swift` has the
same two-armed ladder and builds fine, because every *use* there sits behind the
same conditions — which is the distinction to check when adding one.

What were the known blockers — the stdin wake-up, the resize notification, raw mode
and VT output, the PTY smoke harness and the system clipboard — each have a Windows
answer now: `ConsoleInput`, `WINDOW_BUFFER_SIZE_EVENT`, `ConsoleModes`,
`Tools/Smoke/conpty.py` and the Win32 clipboard with a Toolhelp32 locality walk.
Windows port.md, "The console layer", says which and why.

To work on Windows: check the repository out with LF line endings, as CI does
(`git config core.autocrlf false`, `git config core.eol lf`, then check out
again) — several tests read source files and split them on `"\n"`, which a CR LF
never matches, being one `Character` in Swift. Some file-panel tests make
symbolic links, which a Windows user may do only with Developer Mode on or as an
administrator (CI's containers run as one); `swift-docc-plugin`'s checkout needs the same.

After installing a toolchain, quit Windows Terminal, every window of it, and start it
again: its tabs and windows have the environment it started with, so the new runtime is not
on their `PATH`, and a built program stops at launch with "The code execution cannot
proceed because `swift_StringProcessing.dll` was not found". Two toolchains install
side by side, each putting itself on the user's `PATH` and in `SDKROOT`; the first on the
`PATH` compiles, and `SDKROOT` names the last installed, so set both for the one you mean.
With two installed, 6.4's SwiftPM stops before building ("platform 'windows' already
registered"): its default build system reads every platform in the install, so build
with `--build-system native` there, or keep one toolchain installed. An older toolchain does
not install beside a newer one: its installer finds its packages obsolete, installs nothing,
and reports success. Windows port.md, "Toolchain", says how 6.2.4 was unpacked instead.

Two things that are *not* blockers, despite looking like them: `@AppStorage`
already falls back to JSON-file storage off Apple platforms, so the open
Windows `UserDefaults` bug does not affect it; and SwiftLint gained Windows
support in 0.64.0.

## Build, Test & Lint

```bash
# Build. With swiftly's `swift` the SDK is whichever `xcode-select` points at.
# TUI needs Swift 6.2 or newer, and on macOS the macOS 26 SDK, from Xcode 26 or
# Command Line Tools 26 (or newer): Xcode 26.3 runs on macOS 15. The macOS 15
# SDKs (Command Line Tools 16.x) cannot build TUI (the owner, 2026-11-19): with
# one, Package.swift stops with an error saying so before anything compiles. The
# macOS 15 RUNTIME is supported: the package's macOS 15 deployment target, built
# with the 26 SDK, is what CI's macOS 15 lane builds and runs.
swift build

# Build with Xcode's own toolchain too, if `swift` on your PATH is a swift.org
# one (swiftly puts itself first, and DEVELOPER_DIR does not change that). The
# two differ by more than version: Apple's SDKs build the standard library from
# its PUBLIC interface, so an `@_spi` import of `Swift` sees nothing there, and
# the macOS CI jobs use Xcode's. A separate scratch path keeps the two builds
# from invalidating each other. `xcrun --toolchain XcodeDefault` is not enough
# on its own: while `xcode-select` points at the Command Line Tools it runs
# THEIR `swift` (6.1.2 here, 2026-10-07). Xcode's also takes ~26% less time
# over a clean release build than swiftly's 6.2.4, an assertions build — see
# "Build time" in Sources/TUI/TUI.docc/Articles/ShippingAnApp.md.
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swift build --build-tests --scratch-path .build/xcode

# Run all tests (Swift Testing framework)
swift test

# The same tests, in 12 processes instead of 1: 54.1s -> 14.0s (see below)
Tools/ParallelTest/parallel_test.py --calibrate   # once, ~95s
Tools/ParallelTest/parallel_test.py -j 12

# Run a single test suite. NOTE: --filter matches the Swift TYPE name, not the
# @Suite display string — `--filter AlertDismissalTests`, not "Alert dismissal".
swift test --filter <TestSuiteName>

# Lint (must report zero violations)
swiftlint

# Format (configured but not enforced in CI)
swift-format format -i -r Sources Tests

# Build the documentation (one archive covering every module)
Tools/BuildDocs/build-docs.sh            # add --analyze for every diagnostic

# Check the doc links without building: seconds, the kinds --strict catches most
python3 Tools/validate-doc-links.py

# Check that no doc comment or article carries a ruling id, a date, a commit or a
# path into Documentation/ (they go in a `//` comment above the doc comment)
python3 Tools/validate-doc-ids.py
```

> Use the script, not `swift package generate-documentation --target TUI`.
> The latter documents only what the umbrella module itself declares, which
> is nothing: `View`, `Color`, `Binding`, `Text` and everything else are
> declared in the modules it re-exports — see [`Tools/BuildDocs/README.md`](Tools/BuildDocs/README.md).
> Swift Package Index does build that way, a target at a time, which is why
> `.spi.yml` lists every library module, the umbrella first; the docs build
> fails if one is missing.

## Running the suite in parallel

`swift test` runs the suite in one process. 81% of the tests are in
`@MainActor` suites, so they queue on that one actor: 77% of the CPU in the
late part of a run is `syscall_thread_switch` and friends — threads taking
turns, not working. `Tools/ParallelTest/parallel_test.py` splits the suite
across processes, each with its own main actor. Re-measured here (12 logical
cores / 16 GiB) after the test splits in `a7bdea3f` and `638dd69f`, as the
suite time each command reports for itself:

| command | median suite wall | reps | sd | speedup |
|---|---:|---:|---:|---:|
| `swift test` | 54.10 s | 4 | 2.50 | 1.00x |
| `Tools/ParallelTest/parallel_test.py -j 6` | 20.73 s | 6 | 0.74 | 2.61x |
| `Tools/ParallelTest/parallel_test.py -j 8` | 17.32 s | 4 | 0.55 | 3.12x |
| `Tools/ParallelTest/parallel_test.py -j 12` | **13.96 s** | 10 | 0.59 | **3.88x** |

That is −40.1 s a run at `-j 12`, or ~6.7 hours across a 600-run landing batch.
Three paired reps with the arm order randomised agreed on all three arms:
`-j 6` − `-j 12` = +6.64 s, `-j 8` − `-j 12` = +3.47 s, `swift test` − `-j 12`
= +40.14 s, each with the same sign in every rep. The ±2.4 s band this repo
quotes for wall-clock noise is a SINGLE-PROCESS figure — the harness arms
repeat far more tightly, which is what makes the 3.5 s between `-j 8` and
`-j 12` readable at all.

**The curve has not flattened at 12.** The harness prints the floor as part of
its plan — today `popUpReachesItsLastRowAtItsLongest(count:)`, 3.85 s alone, so
`-j` beyond 28 cannot help — but `-j 12` is nowhere near it: the run reaches
10.2x cores on a 12-core machine, so what binds is the machine, not the slowest
test. More cores would keep paying until about 28.

Add ~1.5 s of enumeration, planning and reconciliation for the wall you
actually wait for, plus the incremental build — 0.1–0.8 s if the last thing you
ran was another harness run, but **6.5–7.2 s on the first `swift build
--build-tests` after a `swift test`** (5 of 5 observed; two consecutive builds
with nothing between them cost 0.3 s). A repeat `-j 12` run therefore lands
around 16.3 s of wall, against ~62 s for `swift test`.

Memory at `-j 12` on 16 GiB: the twelve test processes peaked at 2,576 MiB of
combined RSS, the largest single one 265 MiB. `swift test` peaks lower in total
(1,177 MiB) but far higher in one process (1,031 MiB). No arm touched swap —
`vm.swapusage` read `total = 0.00M` before, during and after every run, the
compressor never moved, and there were no swapins or swapouts. `-j 12` is
comfortable here; the ceiling is cores, not RAM.

**CI's macOS and Linux jobs use it**, at `-j 4`, since single-process
`swift test` runs there had grown to 290–650 s and one of them outlasted a
test's 600 s sleep (see the comment on the macOS Test step in
`.github/workflows/ci.yml`; `-j 4` is an experiment, and the arm64 macOS
runners' 7 GB is the thing to watch). The Windows jobs still run `swift
test`, though the harness runs on Windows too (its README's "Toolchains and
platforms" has what it sets up there). The harness runs every test, and fails loudly unless the union of test
IDs returned by its processes matches the enumerated suite exactly, so a
process that quietly ran nothing cannot be mistaken for a pass. That identity
check held in all 25 full-suite runs behind this section: 7,591 tests, 1,082
suites, 21 known issues, nothing missing, extra or duplicated. Two of the 25
did print a reconciliation problem, but it was a gap in how the harness parsed
a summary line — since closed, and recorded in its README — and not a test
that failed to run.

Because the tests are spread differently, anything depending on the
interleaving one process happens to give it can behave differently — that is a
property of the test. [`Tools/ParallelTest/README.md`](Tools/ParallelTest/README.md)
records the tests known to do that today, the flakes seen while measuring, and
why weights are measured serially rather than taken from the timings
swift-testing reports.

## Pull Request Requirements

1. Branch from `main`
2. Fill in the PR template completely
3. The `CI` gate check must be green — it covers macOS, Linux and, on
   released toolchains, Windows; only the nightly-toolchain jobs are
   advisory (see "What CI covers" above)
4. No new SwiftLint warnings, and no compiler warnings (see "What CI covers")
5. Run `Tools/Dev/quick.py preflight` (or `Tools/Dev/quick.py preflight --full`) on your development machine before pushing to catch static/doc/ratchet violations, Swift 6.4 strict-safety warnings, WebAssembly build breaks, and test failures locally (see [`Tools/Dev/README.md`](Tools/Dev/README.md); this is run manually rather than from a git `pre-push` hook)
6. Follow the architecture and API rules below

## Architecture

### SwiftUI API Parity

Public APIs **must** match SwiftUI's exact parameter names, order, types, and `@ViewBuilder` trailing closures unless an owner-approved terminal deviation applies. Look up the exact SwiftUI signature before implementing; see [`.claude/CLAUDE.md`](.claude/CLAUDE.md) ("SwiftUI API Parity" and "SwiftUI API Design") for the canonical rules on extensions and deliberate deviations.

### View Architecture

Every **public** control must be a `View` with a real `body: some View` (never `body: Never` or `Renderable` directly) so modifiers and environment values propagate automatically. Prefer pure composition; reserve `Renderable` for leaf nodes, layout primitives, modifier infrastructure, and private `_*Core` views. See [`.claude/CLAUDE.md`](.claude/CLAUDE.md) ("View Architecture" and "Interactive Views: Focus & State") for the full rules and `_*Core` pattern.

### General Principles

- No singletons. A cache holding anything an app or test can see (downloaded
  images, say) travels through the environment. The one exemption is a
  private, bounded memo of a pure function, such as the ASCII palette's
  search-index store: nothing outside it can tell a hit from a miss, so there
  is nothing to inject.
- Built-in views draw with the palette's roles, never a literal colour, unless
  the colour is content (an image, a swatch, a user's gradient). SwiftLint's
  `framework_colour_literal` rule flags a new literal in `Sources/TUIView`
  and in every directory of the module split (`Sources/TUI`,
  `Sources/TUIFoundation` and the others Tools/ModuleMap/rules.json
  lists), not in the other targets (TUICore, TUIStyling, TUIImage,
  TUIAppKit, TUIFilePanelsAppKit, the macros, the width corpus); see "What built-in controls
  draw with" in the Theming Guide article
- Search the codebase for similar patterns before implementing anything new
- Consolidate and reuse before adding new functions or types
- An environment value whose SwiftUI type is itself Optional takes two levels
  here (`Font??`, `UnitPoint??`, the `Transaction?` a binding holds): the
  outer `nil` is "nobody said", which inherits, and the inner is "said
  `nil`", which is a statement. One level makes an explicit `nil`
  indistinguishable from silence (the semantic audit's root cause 4)

### Concurrency

Swift 6 mode checks this package for data races, and the package keeps it able
to. `@unchecked Sendable` and `nonisolated(unsafe)` turn that off, so the
SwiftLint rule `concurrency_escape` refuses them in `Sources`; the few that have
to stay say why in a comment and disable the rule on their line, and
`grep -rn "disable:this concurrency_escape" Sources` lists them.
`Tools/check-ratchets.py` fails CI if there are more of them than there were (it
counts the constructs, however a comment excuses them), and
the same for sleeps in the tests (`Task.sleep`, `Thread.sleep`, `usleep`). In order of preference:

- **Not `Sendable` at all.** A class the render path holds (a store, a per-frame
  service, a box in the environment) needs nothing: `EnvironmentValues` is not
  `Sendable`, as SwiftUI's is explicitly not, so the compiler keeps what is in it
  on the isolation it was made in. It costs nothing at run time. A key's default
  of such a type is computed (`static var defaultValue: T? { nil }`), since a
  stored one is refused.
- **`Mutex`, or `Atomic` for one value,** for what really crosses threads. Read
  the body of a lock that calls out: `Mutex` is not re-entrant, and on macOS
  re-entry is a SIGKILL, which nothing can catch.
- **`@MainActor`,** on a closure's type (which makes it `Sendable`), a method or
  a type. It is free at run time but for one thing: Swift 6 checks the executor
  on entry to a closure a main-actor function hands to a module built in Swift 5
  mode, as the standard library and `Synchronization` are (SE-0423), about 100 ns
  a time. So isolate no type on a hot path whose methods hand closures to `map`,
  `first(where:)` or `Mutex.withLock`; leave it not `Sendable` instead.
- **`sending`, or a `let` of `Sendable` content.**

### Memory safety

On Swift 6.4 every target builds with strict memory safety (SE-0458,
`Package.swift`): the compiler warns at each use of something unsafe (a
pointer, `unsafeBitCast`, `nonisolated(unsafe)`, `@exclusivity(unchecked)`)
that is not marked `unsafe`, so `git grep -w unsafe` lists every place memory
can be corrupted. It changes no generated code. 6.2 and 6.3 build without the
flag: they want `unsafe` on a call whose closure takes a pointer, which 6.4
calls unnecessary, and no one spelling suits both, so the code is marked as
6.4 checks it.

In a test, an `unsafe` in front of `#expect` or `#require` does not reach into
the macro's expansion, and the warning names the expansion, not your file
(`macro expansion #expect:1:157: warning: …`, the line after it says where it
came from). Read the unsafe value into a `let` marked `unsafe` above the
expectation. Format a number in a message with Swift's own formatting
(`ratio.formatted(.number.precision(.fractionLength(2)))`, `String(value,
radix: 16, uppercase: true)`), not a printf format, which is unsafe.

A type holding unsafe storage must say so. `@safe`, which claims the storage
encapsulated and silences the checker at every use, is refused by the SwiftLint
rule `safe_escape`, and `Tools/check-ratchets.py` holds the exceptions at none
(`ValueHashPlans`, the last, moved to arrays on 2026-11-08: [Strict memory
safety](<Documentation/Historical/Swift language and platforms/Strict memory safety.md>)).
In order of preference:

- **No unsafe storage.** State a class reached through a pointer, to skip
  the run-time exclusivity check, is a stored variable marked
  `@exclusivity(unchecked)` instead; a stored closure over a pointer is a
  protocol held as an existential (`TerminalByteSource`).
- **`@unsafe` on the type,** when it is unsafe to use and its holders are
  statics, locals or other `@unsafe` types.

### Crossing a module boundary

The module split puts
code that was one module into several, and a call between two of them is
compiled differently from a call inside one. These rules keep that from costing
anything at run time:

- **Import what a file uses, in the file.** A module carved out above
  TUIFoundation re-exports it from its `Exports.swift`, which is enough to
  compile, but Swift gives every closure passed to a module that the calling
  FILE does not import (directly, or through a module it imports that
  re-exports it) a run-time check that it runs on the main actor. So each file
  of such a module imports TUIFoundation, and any other carved module it
  uses, itself. Tools/ModuleMap's `imports` check fails CI on a file that
  does not, and its `stale-imports` check on one that still imports a
  carved module it names nothing of (a peel leaves those behind).
- **Widen an accessor, never a class's stored property.** A stored property
  of a class (or a `static var`, or a global) that another module can see is
  one the optimiser cannot prove free of overlapping accesses, so every
  access to it keeps a run-time exclusivity check (`swift_beginAccess`), this
  module's own included (AccessEnforcementWMO). When another module needs it,
  keep the stored property private, as `_name`, and give that module a
  `package` computed property (`package var name: T { get { _name } set {
  _name = newValue } }`) or method over it, not `@inlinable`, as
  `FocusManager.currentPaneID` does; move a property observer to the
  storage. Never mark the stored property `package` or `@usableFromInline`,
  either of which makes it visible outside the module, unless the binary
  shows every access to it is already dynamic. The optimiser decides per
  property, all or nothing, so one `swift_beginAccess` on the property in
  its own module's functions shows that every access to it is checked
  (read with `otool -tV` from a release `Stress` that links those
  functions: the call's address is the object plus the property's field
  offset). Without such a call the property is statically enforced, whether
  or not the class's other properties are checked, and widening it adds a
  check to every access. A property checked already costs nothing more
  when widened, and an `@inlinable` accessor over it is then how a hot read
  from another module avoids a call. `LazyListRowContent.cached` is one such
  property, and four of `ItemListHandler`'s are more (step C2: `tableRowMemo`
  and `returningRows`, which a table in TUITables reads for every row it
  draws, `reorder` and `outlineActivation`); each one's doc comment holds the
  evidence. Even so, measure before widening one: a widened stored property
  also gets a getter, setter and `modify` of its own, for its property
  descriptor, each with a check (code nothing calls), where private storage
  under an accessor is usually statically enforced (ten of the twelve
  `ItemListHandler` properties step C2 tried both ways lost every check).
  Struct fields are not affected.
  A settable property requirement of a `package` protocol hands out its
  class conformers' stored properties the same way; ask for a method that
  sets it instead (`PersistedFocusable.repoint(focusID:)`).
  What the split widened complies, steps B2 and B3's included, which
  predate the rule and were converted after it. Some class stored
  properties were `package` before the split began, most of them
  `RenderCache`'s in TUIView: they are owed the same conversion; do not
  copy one.
- **No stored-property default under an `@inlinable` initialiser** whose
  value is more than a literal scalar (an empty array, say): a default is a
  function of its own that every initialiser runs, and inlined into another
  module the initialiser calls it out of line. Assign the value in each
  initialiser instead; assigning it while keeping the default changes
  nothing (`ClaimingRow.claims`).
- **An `@inlinable` member needs a type the other module can name.** A
  member of a type that is only `package` gets no body another module can
  inline (the client sees it as `package_external`) and is called out of
  line whatever its attribute says. So the type is `@usableFromInline`, as
  are the stored properties the body touches, and it states `Sendable`
  itself where it is `Sendable`: the compiler infers it only for a type that is
  not usable from inline code (UsableFromInlineSendabilityTests pins each one).
  `@inline(__always)` alone does not cross a module either: it reaches only
  callers in the declaring module, so a `package` function that was always
  inlined becomes an out-of-line call from the module that a split moves its
  caller to. Make it `@inlinable` too (step C2: `ScrollRowWindow.resolve`,
  which a table calls every frame with a per-row closure).
- **Build a view in the module whose `some View` results it uses, when
  those results name types the caller cannot see.** A function's opaque
  result (`some View`) is concrete in a caller in another module only if
  every type its underlying type names is `package` or public: at Swift
  6.2.4 a client of a module not built for library evolution substitutes
  the underlying type only when each of those types' effective access is
  above `internal` (TypeSubstitution.cpp L925–929 and L988–994), and
  otherwise keeps the opaque type (L1036–1047). The caller then asks the
  runtime for the type and its conformances
  (`swift_getOpaqueTypeMetadata2`, `swift_getOpaqueTypeConformance2`), and
  the runtime finds the type by demangling its name each time it is asked.
  How often it is asked depends on where the compiler puts the question,
  which only the binary shows. In the calling function itself, every call
  asks: the inline menu's column did, in its getter and in
  `planMenuColumn`. In a lazy accessor that keeps what it finds (a `…Wl`
  lazy witness-table accessor), the process asks once: `_MenuPopupCore`'s
  `focusable(_:)` result does. Inside the callee's module the same call is
  concrete. A `some View` that the result itself returns from another
  function counts too: that function must be above `internal`, and its own
  underlying type is checked the same way. Step B5b's carve met this: it
  moved the inline menu's column into TUIMenus, where it called
  `bordered`, whose result names the internal `_BorderRings`, and
  `foregroundStyle(_:)`, whose result names the internal
  `_StyleEnvironmentView`, and resolved both on every draw. The column is
  TUIFoundation's again, and `_InlineMenuCore` is `package` for
  `InlineMenuStyle` to make. So keep caller and callee in one module, or
  give the other module a concrete entry point: a non-generic `package`
  function that builds the view where its types are concrete. When the view
  it modifies is one of the caller's own types, which the callee's module
  cannot name, the entry point is generic over it: a `package` method on
  `View`, as step B7's are (TUIFoundation's
  View+BuiltForAnotherModule.swift, for a text field's frame, a form's `if`
  groups and grouped section boxes, a search token and a text editor's find
  bar). The caller then reaches it unspecialised (the second class, below),
  and one that returns an `AnyView` boxes its result on every call, and the
  `AnyView` probes the render cache on each draw and measure of it
  (TUIView's `contentContext(noting:)`). That is likely cheaper than the
  lookup, which demangles a name, but unmeasured per call (the carve's A/B
  prices it), and it is paid on every render pass, so the commit names the
  scenarios that reach it. Do not widen the underlying type, nor make the
  callee `@inlinable`, to make it visible: either lets every app see through
  the same modifier as well, which changes the app's own code. The same
  column showed a second class, with the same remedies: a generic function
  (a protocol extension's method is one, generic over `Self`) reaches
  another module only as a call to its unspecialised entry, unless its body
  crosses too, which `@inlinable` does, and which conservative cross-module
  optimisation does only for a small public function; `bordered` is not
  public, so the column called it unspecialised. A release `Stress` shows
  both (`otool -tV`): the `swift_getOpaqueType…` calls, in the caller (each
  call pays) or in a `…Wl` accessor (once), and a `bl` to the generic entry
  where a `specialized` copy would be.

### Persisted settings

What TUI saves for an app is public API: an app built with any 1.n reads what
any 1.m wrote, older or newer, and across major releases TUI tries to keep that
too ([API stability policy](<Documentation/API stability policy.md>), point 5
and decision 8). On macOS the values live in `UserDefaults`, a property-list
value (`Bool`, `Int`, `Double`, `String`, `Date`, `Data`, `URL`, a raw value)
as itself and anything else as its JSON. Elsewhere, and wherever
`TUI_CONFIG_DIR` is set, they live in `settings.json` in the app's
configuration directory: one JSON object whose values are each key's JSON in
base64. `UserDefaultsStorage` on Linux uses the same format in
`UserDefaults.json`. The language a person chose is a file of its own,
`language`, in the same directory.

TUI keeps these keys of its own (`<id>` is a customisation identifier, and the
part in brackets is there only when one is given):

| Key | Type | Kept by |
|-----|------|---------|
| `TUIFilePanels[.<id>].viewMode` | raw value: `list`, `columns` | file panels |
| `TUIFilePanels[.<id>].preview` | raw value: `automatic`, `shown`, `hidden` | file panels |
| `TUIFilePanels[.<id>].showsHiddenFiles` | `Bool` | file panels |
| `TUIFilePanels[.<id>].open.width`, `.open.height`, `.save.width`, `.save.height` | `Int`, in cells | file panels |
| `TUIFilePanels.<id>.directory` | `String`, a path | file panels |
| `TUI Toolbar Configuration <id>` | `{"order": [String]?, "shown": [String: Bool]}` | `toolbar(id:content:)` |
| `tui.colorPicker.palette256.showNumbers` | `Bool` | the colour picker |
| `tui.gradientEditor.recents` | `String`: gradients in `GradientStopsText`'s form, separated by `;` | the gradient editor |
| `scene.<namespace><key>` | the app's value, the last any session saved | `@SceneStorage` |
| `scene@<session digest><namespace><key>` | the app's value, for one terminal session | `@SceneStorage` |
| `scene@sessions` | `{session: {"lastWritten": Double, "keys": [String]}}` | `@SceneStorage` |
| `language` (a file) | a language code | `LocalizationService` |

The settings panel (F2) and the view and accessibility preferences it sets are
not saved: they last for the run.

The tests read committed copies of these files: `settings.json` as TUI writes it
today, and `settings-newer.json` as a later TUI might
(`Tests/TUITestSupport/__Fixtures__/PersistedSettings`,
`PersistedSettingsCompatibilityTests` and the file panels' and toolbar's own).
Never regenerate today's file to make a test pass, because apps already have
that file on disk. Add a key to both files when you add one to the table.

When you change what is saved:

- **Give a new key's reader a default.** A newer reader that finds no value
  uses the default, and an older reader never asks for the key.
- **Make a new field of a saved record optional**, or decode it with
  `decodeIfPresent`, so a record written before the field existed, or by a
  later writer that leaves it out, still reads. Synthesised `Codable` ignores
  a field it doesn't know, which is what an older reader needs. Never make a
  field required that wasn't, and never remove one an older reader requires:
  write it on as before.
- **Decode an unknown enum case to a default.** A later release may add a case,
  and an older reader must not lose the setting or the record around it. Store
  an enum by raw value, which `@AppStorage` and `@SceneStorage` already
  decode to the default when the case is unknown. Inside a record, decode the
  case with a fallback in `init(from:)` rather than letting the whole record
  fail.
- **Clamp what you read.** A size, count or index may be out of range for this
  build, or for the terminal. Clamp it where it is used, and don't save the
  clamped value back.
- **To rename or retype a key,** read the new name first and fall back to the
  old one. Write both until the next major release, and the old one only in
  the form older readers understand. The release after that may drop the old
  name. Never change a key's type in place, because an older reader would read
  the new value as absent.
- **Keep what you don't know.** A store that rewrites a file keeps every key
  it didn't change, whether or not it can read it (`JSONFileStorage` lays its
  own writes over what is on disk).

## Code Style

- Line length: 160 characters (warning), 200 (error)
- 4-space indentation
- Trailing commas in multi-line collections
- See `.swiftlint.yml` and `.swift-format` for full configuration

## Testing

- Uses Swift Testing framework (`@Test`, `#expect`, `@Suite`)
- **Never compare a metatype inside `#expect`.** On a macOS 15 runtime
  `#expect(someType == nil)` is a SIGSEGV that takes the whole test process with
  it and fails no test: the standard library's `==` for metatypes names
  `(any (~Copyable & ~Escapable).Type)?`, which macOS 15 cannot make, and the macro
  hands that type to generic code. Compare first (`let found = someType == nil`),
  then expect the `Bool`.
- **Tests run in parallel, and every suite of every test target shares one
  process.** `.serialized` orders a suite's own tests, not other suites, so it
  does not protect process-wide state. Other tests read that state on other
  threads. Restoring a value does not help either, because its generation
  counter has already moved. So a test never writes, in the shared process:
  the width traits, the reported colours, link, picture or URL-opening
  support, the `TerminalClient` knobs that republish them, the latest
  storage failure and its count (`StorageDiagnostics.report` and `reset`),
  or the environment. Instead it does one of three things:
  - pins the value for its own task (`TerminalWidthTraits.withTraits`,
    `TerminalColors.withCurrent`, `ColorDepth.withCurrent`,
    `TerminalHyperlink.withSupport`, `KittyGraphics.withSupport`);
  - poses the question on arguments (`ColorDepth.detect(environment:)` and
    its siblings);
  - if the publication itself is the subject, writes the value through
    `ProcessWideState` inside an exit test (`#expect(processExitsWith:)`). An
    exit test's body runs in a child process of its own.
  SwiftLint's `process_wide_write_in_tests` forbids the raw writes, and
  `ProcessWideState` refuses a write made outside an exit test. See
  `Tests/TUIAppTestSupport/TestHelpers/ProcessWideState.swift` for the two flakes
  this came from.
- **A test that asserts the framework's own UI words** — "No items", "dismiss",
  "Done" — depends on the language `LocalizationService.shared` picked from
  `LANGUAGE` / `LC_ALL` / `LC_MESSAGES` / `LANG`. Declare that on the suite with
  `.rendersEnglishUI` (see `Tests/TUITestSupport/TestHelpers/RendersEnglishUI.swift`),
  which pins English for the process before the suite runs. Without it the suite
  passes for you and fails for anyone whose POSIX locale is not English;
  `preflight --full` and CI's Swift 6.2 Linux lane run the suite in German to
  find such a suite, and only advise. Do not
  set a locale variable from inside a test: `LocalizationService.shared` is a
  lazy global whose first touch reads the live process environment, so a
  process-wide `setenv` latches that language for every test that follows.
- **Numbers** in rendered chrome are grouped by `\.locale`, which is republished
  from the app language every frame. A test asserting "4,994" pins
  `environment.locale` explicitly rather than relying on the default.
- The suite has a test target per module, so an edit to a module rebuilds
  only the tests that can see it. A test file goes in the target of the
  highest module it needs, counting what its helpers need:
  - `Tests/TUIFoundationTests` when it needs nothing above
    `TUIFoundation` and what it re-exports (views, layout, styling,
    rendering, animation, the environment);
  - `Tests/TUIAppTests` when it needs `TUIApp` (`HeadlessApp`,
    `RenderLoop`, `InputHandler`, `FrameDiffWriter`, `Terminal`, or
    `applyRuntimeServices(from:)`, which builds a render pass's environment)
    and no feature module;
  - `Tests/TUI<Module>Tests` when it needs one feature module —
    `TUILists`, `TUITables`, `TUIMenus`, `TUITextInput`, … —
    with or without `TUIApp`;
  - when it needs two feature modules, one of three integration
    targets: `Tests/TUINumericControlsIntegrationTests` when one of them
    is `TUINumericControls` or a module built on it (`TUIColorPicker`,
    `TUICurveEditors`); else `Tests/TUIListsIntegrationTests` when one
    is `TUILists` or a module built on it (`TUITables`, `TUITabs`,
    `TUIFilePanels`, …); else `Tests/TUIIntegrationTests`. None of them
    depends on the umbrella `TUI`, so each starts building as soon as its
    modules are built, and an edit to `TUINumericControls` rebuilds only
    the first;
  - `Tests/TUIUmbrellaTests` when it tests the umbrella itself, importing
    `TUI` as an app does.

  A module that depends on another counts as the higher alone: a test of a
  `Table` that also uses a `List` goes in `TUITablesTests`, as
  `TUITables` depends on `TUILists`. And a test that only puts a tap or a
  drag on a view it is about something else of (`TUIGestures`,
  `TUIDragAndDrop`) doesn't count them: it stays with its subject, whose
  target lists them. Import the modules at the top of
  what the file needs (`import TUILists`, plus `import TUIApp` where it
  drives the App), not the umbrella `TUI`, which of the framework's
  tests only `TUIUmbrellaTests` and `TUIMacrosTests` depend on; each
  module re-exports what it depends on. `@testable import` a module whose internals the file reaches, and add
  it to the target's `dependencies:` in `Package.swift` if it is not there.
  `Tools/TestSplit` holds the scripts that placed the existing files, from
  the compiler's index of what each one references.
- **A test that drives a view or an app uses `TestApp`** from `TUITesting`, the
  product an app's own tests use (`Sources/TUI/TUI.docc/Articles/TestingYourApp.md`),
  whenever the module it needs sits above `TUIApp` or at it. That is how the product
  stays good enough. What it cannot say, such as one frame drawn by hand at a chosen
  instant, a key with no frame after it, or the render cache's counters, is in
  `Tests/TUIAppTestSupport/TestHelpers/TestApp+Internals.swift` on the same type.
  `InputChainHarness` is for a test of the machinery itself: it hands back the
  frame's `FrameBuffer` and the services behind it, with no window around the view.
  A test in `TUIFoundationTests` cannot see `TUIApp`, so it renders with
  `renderToBuffer` and the helpers in `Tests/TUITestSupport`.
- A test target cannot see another's declarations, so a helper two targets
  share lives in a support target, a plain target split the same way:
  `Tests/TUITestSupport` for the base (with the golden snapshots, its
  `__Snapshots__`), `Tests/TUIAppTestSupport` for helpers needing the App
  (`MockTerminal`, the render-loop harnesses), and a feature's own
  (`TUIListsTestSupport`, `TUITablesTestSupport`, …). A helper only one
  target's files use stays in that target. A test file `@testable import`s
  the support targets whose helpers it uses.
  Every file of a support target is wrapped in
  `#if TUI_TEST_SUPPORT && canImport(Testing)`, under a comment that says
  why; copy both into a new file there. `swift build -c release` builds the
  target too, without testability, so it must compile empty there
  (`Package.swift` says what else was measured). It holds no `@Test` and no
  `@Suite`: it is linked into every test target that uses it, and a suite in
  it would be found in each of them.
- The four lower library modules' own unit tests (`TUICoreTests`,
  `TUIStylingTests`, `TUIViewTests`, `TUIImageTests`) link **only
  that module** and what it depends on, so a module test cannot reach across
  a layer boundary. A declaration's module is its directory's: each directory
  under `Sources/` is a target of its own in `Package.swift`, at its default
  path.
  `Tools/validate-test-boundaries.sh` checks that every test file imports only
  what its target depends on, and that every support-target file is guarded,
  and runs in CI. `Tools/validate-target-imports.py` is the same rule for
  every target, sources included, at the target's DIRECT dependencies: a
  module imported without being declared builds on macOS with Swift 6.2 and
  fails Swift 6.4's links and the WebAssembly build, and one reached only
  through another module's `@_exported import` goes stale in SwiftPM's
  native build, which recompiles a module only when a module it lists
  changes. So list every package module a target's files import, even one
  `TUIFoundation` already re-exports.
- `Tests/ExampleTests` holds tests of the Example app's own views
  (`@testable import Example`), for when a test must drive what the app
  ships rather than a copy of its shape: a copy goes on passing after the
  app's view is changed back. `Tests/StressTests` does the same for the
  Stress harness's own logic (`@testable import Stress`).
- A new environment variable goes in the table in `Sources/TUIEnvironmentDocs`, or in
  the internal list if nobody using TUI would set it. A test fails until it does: see
  [Environment variables for developing TUI](Documentation/Environment%20variables%20for%20developing%20TUI.md).
- To run the whole suite faster while developing, see "Running the suite in
  parallel" above. CI runs the suite the same way on macOS and Linux (`-j 4`),
  and plain `swift test` on Windows.

## Localising the framework

TUI's own words live in `Sources/TUIStrings/Localization/`. An app adds or changes words without touching the framework (see the Localization article); this is for changing what TUI ships.

Keys use a `category.key_name` format, such as `button.ok` or `menu.file`. Each prefix becomes an enum category: every `button.*` key is in `LocalizationKey.Button`. Only `Button` is public, for apps' own buttons; every other category is `package`, so that TUI can change its controls' words. Don't add a key nothing draws.

### Adding a key

#### 1. Update the LocalizationKey enum

Edit `Sources/TUIStrings/Localization/LocalizationKeys.swift`:

```swift
public enum LocalizationKey {
    public enum Button: String {
        // ... existing cases
        case myNewButton = "button.my_new_button"
    }
}
```

Then add convenient extensions. They look the key up as one of TUI's own
words, through the framework's entry points (`Text(frameworkKey:language:)`
and `LocalizationService.frameworkString(for:)`), and never by passing
`key.rawValue` to an initialiser that takes a `String`: that looks it up as
the app's key, so an app whose `Localizable.strings` happens to spell
`button.my_new_button` would change TUI's word by accident (see
[Fallback Behaviour](Sources/TUI/TUI.docc/Articles/Localization.md#fallback-behaviour)
in the Localization article).

```swift
extension Text {
    public init(localized key: LocalizationKey.Button) {
        self.init(frameworkKey: key.rawValue, language: nil)
    }
}

extension LocalizationService {
    public func string(for key: LocalizationKey.Button) -> String {
        frameworkString(for: key.rawValue)
    }
}
```

#### 2. Add it to all the translation files

Add the same key to all 7 translation JSON files:

**en.json**:
```json
{
  "button.my_new_button": "My New Button",
  ...
}
```

**de.json**:
```json
{
  "button.my_new_button": "Mein neuer Button",
  ...
}
```

Similar for `fr.json`, `it.json`, `es.json`, `zh.json`, `ja.json`.

Then paste `en.json` into `LocalizationService+BuiltInEnglish.swift`, between
its `#"""` delimiters: that is the English compiled in, and
`BuiltInEnglishTests` fails, naming the keys, until it matches the file.

#### 3. Update the tests

Add tests in `Tests/TUIFoundationTests/LocalizationKeyConsistencyTests.swift`:

```swift
@Test("All button keys exist in translations")
func allButtonKeysExist() {
    let keys = [
        LocalizationKey.Button.ok,
        LocalizationKey.Button.myNewButton,
        // ... all other button keys
    ]

    for key in keys {
        #expect(englishTranslations[key.rawValue] != nil)
    }
}
```

#### 4. Run the consistency tests

Verify all keys exist in translation files:

```bash
swift test --filter LocalizationKeyConsistencyTests
```

### Adding a language

#### 1. Update the Language enum

Edit `Sources/TUIStrings/Localization/LocalizationService+Language.swift`:

```swift
public enum Language: String, Codable, CaseIterable, Sendable {
    case english = "en"
    case german = "de"
    case french = "fr"
    case italian = "it"
    case spanish = "es"
    case simplifiedChinese = "zh"
    case japanese = "ja"
    case portuguese = "pt"  // NEW

    public var displayName: String {
        switch self {
        case .english: "English"
        case .german: "Deutsch"
        case .french: "Français"
        case .italian: "Italiano"
        case .spanish: "Español"
        case .simplifiedChinese: "简体中文"
        case .japanese: "日本語"
        case .portuguese: "Português"  // NEW
        }
    }
}
```

#### 2. Create the translation file

Create `Sources/TUIStrings/Localization/translations/pt.json` with **all** keys from other language files:

```json
{
  "button.ok": "OK",
  "button.cancel": "Cancelar",
  ...
  // Must include ALL keys (use en.json as reference)
}
```

#### 3. Test the new language

```swift
let service = LocalizationService()
service.setLanguage(.portuguese)
let ok = service.string(for: LocalizationKey.Button.ok)
```

#### 4. Run the consistency tests

```bash
swift test --filter LocalizationKeyConsistencyTests
```

### Translation file format


```json
{
  "category.key": "English text",
  "category.another_key": "More text",
  ...
}
```

The rules:

1. **Flat structure**: No nested objects (all keys are top-level)
2. **Dot-separated keys**: `"button.ok"`, not nested objects
3. **UTF-8 encoding**: Required for non-Latin characters
4. **Valid JSON**: No trailing commas, proper escaping

For example:

```json
{
  "button.ok": "OK",
  "button.cancel": "Cancel",
  "label.unicode_test": "Unicode: café, Ñoño, 日本語"
}
```

## Package Design and Dependencies

- **Modular package**: 41 Swift library modules (two of them, `TUIWidthCorpus` and `TUIJSONStyler`, fixtures for the tests and the demo apps with no product, and `TUIStrings` and `TUITerminalHost` re-exported by `TUIFoundation` without separate products), a macro plugin and 2 in-tree C targets, offered as 37 library products: the `TUI` umbrella, which is everything, a product for each module an app or a library may want on its own, and the opt-in `TUIAppKit`, `TUIFilePanelsAppKit` and `TUIMacros` ([Choosing products](Sources/TUI/TUI.docc/Articles/ChoosingProducts.md); Project Structure below)
- **Per-app state**: every app owns its render state — whether a frame is owed, and the transaction the change behind it was made under — and its views' `@State` and `@Observable` changes reach it through the render cache the app draws with, so two apps in one process never take each other's frames; application state flows through the Environment system. Still process-wide: the localisation service (`LocalizationService.shared`), the notification queue (`NotificationService.current`) and the default `@AppStorage` store (`StorageDefaults.backend`)
- **Pure ANSI rendering**: no ncurses runtime dependency; the only C is the bundled `stb_image` decoder, and only as the fallback where ImageIO is unavailable (selected via `canImport(ImageIO)`, not a hard-coded platform list), and `CWASIStack`'s stack bounds, built for WebAssembly alone
- **Cross-platform**: works on macOS, Linux (XDG paths supported) and Windows (`%APPDATA%`, the console's own calls behind `#if os(Windows)`)
- **Runs in a browser**: builds for `wasm32-unknown-wasip1`; `Tools/Web/build.sh` compiles the Example app to WebAssembly and `Tools/Web/serve.py` serves it into a terminal made of DOM ([how it works](<Documentation/WebAssembly port.md>))
- **Value types**: views are structs, just like SwiftUI

### Package dependencies

- [swift-docc-plugin](https://github.com/swiftlang/swift-docc-plugin) — documentation
- [swift-syntax](https://github.com/swiftlang/swift-syntax) — the `@Animatable` and `@Entry` macros' compiler plugin, built only for an app that depends on the `TUIMacros` product (every client resolves and fetches it)
- [ordo-one/benchmark](https://github.com/ordo-one/package-benchmark) — performance benchmarks, opt-in via the `TUI_BENCHMARKS` flag: `TUI_BENCHMARKS=1 swift package benchmark` (kept out of the default build/test graph)

## Project structure

```
Sources/
├── CSTBImage/            C target: bundled stb_image — image decoder fallback (non-Apple platforms)
├── CWASIStack/           C target: WebAssembly's stack bounds, linker symbols only C can
│                         read (StackGuard); built for wasm alone
├── TUICore/           Primitives, key/input parsing, frame buffer, concurrency helpers
│                         (Concurrency, Environment, Extensions, Input, Rendering)
├── TUIStyling/        Color, theme palettes, border styles (Color, Styles, Theme)
├── TUIWidthCorpus/    The grapheme clusters the width tests and TerminalClientQuirks
│                         iterate; no product, so no library build compiles it
├── TUIView/           View protocol, ViewBuilder, State, Environment, Renderable
│                         (Core, Environment, Rendering, State)
│                         Depends on TUIStyling for ONE reason: `Color: View`
│                         has to be declared in the module that owns `View`, or
│                         a `Color` in a ViewBuilder pack beside a generic view
│                         segfaults the debug runtime (a toolchain bug — see
│                         Sources/TUIView/Core/ColorAsView.swift)
├── TUIImage/          ASCII-art converter (braille / fine-blocks / shape / dithering),
│                         image loading — ImageIO on Apple, else stb_image
│                         (depends on CSTBImage + TUIStyling)
├── TUIAppKit/         Bridges to AppKit: Color(nsColor:), NSColor(_:),
│                         Image(nsImage:) — the module that imports AppKit, so that
│                         SwiftUICore (which AppKit imports) never reaches an app that
│                         imports only TUI. Empty off Apple platforms.
├── TUIFilePanelsAppKit/ The file panels' fileDialogSystemIcons(): NSWorkspace's
│                         icons (the second module that imports AppKit; a module of
│                         its own so that TUIAppKit does not link the file panels).
│                         Empty off Apple platforms.
├── TUI/               The umbrella: Exports.swift (re-exports, no code), and TUI.docc/ (DocC)
│
│   The framework's sources, one directory per module of the planned split
│   (Tools/ModuleMap). Each
│   became a module of its own when it was carved out of TUIFoundation:
│   TUIStrings and TUITerminalHost (step B2), which TUIFoundation
│   re-exports, TUIApp (step B3), TUIColorPicker (step B4, whose
│   curve-editor panels C9b peeled into TUICurveEditors),
│   TUINavigation (step B5, which compiled TUIPresentation's directory
│   too until step C1 peeled it into TUIPresentation), TUILists (step
│   B6, which compiled TUITables', TUITabs' and TUIGrid's
│   directories too until steps C2 to C4 peeled them into TUITables,
│   TUITabs and TUIGrid), TUIChrome, TUIEffects and TUIMenus
│   (step B5b), TUIBitmaps (step B5c) and TUITextInput (step B7, which
│   compiled TUIForms', TUISearch's, TUIPickers' and
│   TUINumericControls' directories too until steps C5 to C8 peeled them
│   into TUIForms, TUISearch, TUIPickers and
│   TUINumericControls). TUICommands and TUIScenes
│   were modules of their own from the start, built on TUIApp,
│   whose Scene they extend, and so were TUIFilePanels, built
│   on TUIPresentation, TUITables and TUITextInput, and
│   TUITabImages (Tab's image: initialisers), built on TUIBitmaps and
│   TUITabs so that neither pays for the other.
│   TUIApp, TUIColorPicker, TUICurveEditors, TUINavigation,
│   TUIPresentation,
│   TUILists, TUITables, TUITabs, TUIGrid, TUIChrome,
│   TUIEffects, TUIMenus, TUIBitmaps, TUITextInput, TUIForms,
│   TUISearch, TUIPickers and TUINumericControls are built on
│   TUIFoundation (TUITables and TUITabs on TUILists as well,
│   TUITabs on TUIPresentation too,
│   TUISearch on TUITextInput and TUIPickers, TUICurveEditors
│   on TUIColorPicker), and the umbrella re-exports them all.
│   TUIGestures came out of TUIFoundation later (December 2026), so
│   that an app without a gesture doesn't link them; TUILists,
│   TUINavigation and TUICurveEditors are built on it, and nothing
│   TUIApp links may be. So did TUIDragAndDrop, on which only the
│   umbrella depends.
│   Inside each: App/, Views/, Modifiers/, Focus/, ...
├── TUIEnvironmentDocs/  The table of every environment variable TUI reads, and the
│                         text for a man page. On nothing, and the umbrella doesn't
│                         re-export it. `swift run tui-environment-docs` prints it
├── TUIEnvironmentDocsTool/  That `tui-environment-docs` executable
├── TUIMacros/         The @Animatable and @Entry macros' declarations (opt-in product)
├── TUIMacrosPlugin/   Their compiler plugin, on swift-syntax
├── TUITesting/        TestApp: an app or a view run in a unit test with no terminal
├── TUIStrings/        SF Symbols name table, inline Markdown, format styles,
│                         localisation (translations in 7 languages) and VERSION,
│                         in the resource bundle TUI_TUIStrings
├── TUITerminalHost/   Terminal facts as values: host, identity, quirks, capabilities
├── TUIFoundation/     The base: everything the modules below share — layout,
│                         stacks, Text, Button, Toggle, focus, state, rendering, ...
├── TUIChrome/         Status bar view, toolbars, notifications, tooltips, help
├── TUIEffects/        Transitions, symbol, visual and colour effects
├── TUIBitmaps/        Image from files and URLs, AsyncImage, the image options
├── TUIMenus/          Menu, ControlGroup, .contextMenu, menu styles
├── TUINumericControls/ Slider, Stepper, Gauge, ProgressView
├── TUITextInput/      TextField, SecureField, TextEditor
├── TUIJSONStyler/     A JSON line styler over TextEditor's highlight seam: a fixture for
│                         the Example, Stress and the tests; no product
├── TUIPickers/        Picker, DatePicker, RadioButtonGroup
├── TUILists/          List, OutlineGroup, list styles, row editing
├── TUIGrid/           Grid, LazyVGrid, LazyHGrid
├── TUIDragAndDrop/    draggable, dropDestination, onDrag, onDrop, the drag configuration
├── TUIGestures/       Gesture and the gestures, .gesture, .onTapGesture, GestureState
├── TUINavigation/     NavigationStack, NavigationSplitView, Inspector
├── TUIPresentation/   alert, confirmationDialog, sheet, presentation modifiers
├── TUIForms/          Form, LabeledContent, GroupBox, Card, Panel
├── TUISearch/         .searchable, search tokens and scopes
├── TUITables/         Table, columns, rows, table styles
├── TUITabs/           TabView, Tab, tab styles
├── TUITabImages/      Tab(_:image:…): a tab's picture found by name, as Image(_:bundle:)
├── TUIFilePanelImages/ fileDialogPicturePreviews(): the file panels previewing a picture
├── TUIColorPicker/    ColorPicker, ColorPickerPanel and GradientEditorPanel
├── TUICurveEditors/   The tone-curve and channel-curve editor panels
├── TUIApp/            App, Scene, WindowGroup, the run loop, the terminal (POSIX, and Windows's console)
├── TUICommands/       Commands, CommandMenu, CommandGroup, .commands: the menu bar
├── TUIFilePanels/     fileImporter, fileExporter, fileMover: the open and save panels
├── TUIDocuments/      DocumentGroup and the File menu that opens and saves
├── TUIScenes/         Settings (a sheet) and AlertScene: scenes shown over the windows
├── Example/        Example app (executable target)
├── DocumentEditor/ A small text editor, written as a SwiftUI document app is (executable)
├── TerminalClientQuirks/ Shows which terminal TUI took this one for and the workarounds
│                         it chose, and checks them by eye (executable)
└── Stress/         Performance stress harness, also a complex-TUI demo (executable)

Tests/                    ~11,600 tests across ~1,560 suites in ~1,360 files, a target per module
├── TUIFoundationTests/  Tests needing only TUIFoundation and what it re-exports:
│                         views, layout, styling, rendering, the environment
├── TUIAppTests/       … the App and run loop, the terminal, input, chrome
├── TUIListsTests/     One target per feature module (Lists, Tables, Menus,
├── TUITablesTests/    TextInput, …) for the tests needing it, and maybe the
├── …                     App, so an edit to a module rebuilds only its tests
├── TUIIntegrationTests/  Tests needing two feature modules (golden snapshots,
│                         i18n consistency, cross-control focus), in three
│                         targets: this, TUIListsIntegrationTests and
│                         TUINumericControlsIntegrationTests
├── TUIUmbrellaTests/  The umbrella itself: `import TUI`, as an app writes it
├── TUITestingTests/   TUITesting's own, written as an app's tests are: no @testable
├── TUIEnvironmentDocsTests/  That every environment variable read is documented
├── TUITestSupport/    Shared helpers, mocks and golden snapshots; App-, Lists-,
│                         Tables-… level helpers in TUIAppTestSupport and the like
├── TUICoreTests/      The low modules' own unit tests, which cannot lean on
├── TUIStylingTests/   anything above them. Each target imports only what it
├── TUIViewTests/      depends on: Tools/validate-test-boundaries.sh enforces it
├── TUIImageTests/
├── ExampleTests/         The Example app's own views, driven whole (@testable import Example)
└── StressTests/          The Stress harness's own logic (@testable import Stress)

Tools/
├── BuildDocs/            Builds the DocC reference as ONE archive covering every
│                         module (the module split is not the reader's problem)
├── Diagrams/             Generates the DocC architecture / lifecycle diagrams from source
├── EmojiBenchmark/       Benchmarks emoji classification strategies
├── EmojiBugScanner/      Probes Terminal.app for emoji cursor-advance quirks
├── GenerateImageGlyphs/  Font-rasterisation calibration tables for the Image glyph renderers
├── GenerateSFSymbols/    Regenerates the baked SF Symbol name → codepoint table
├── ProductSmoke/         One tiny app per library product, each on its product alone,
│                         built and run against the tree as a client would (CI)
├── Profiling/            Instruments Time Profiler tooling (record.sh, drive.py,
│                         analyze_timeprofile.py, idle_cpu.py) and the RenderHarness
│                         executable (no-PTY render loop for `xctrace --launch`)
├── Smoke/                Drives Example, Stress and IdleProbe through a PTY: walks
│                         every page and verifies handshakes, signals, batching and
│                         persistence (Tools/Smoke/README.md)
├── Stress/               Runs Stress's selfcheck and count check as N shards at once
└── TerminalProbes/       Reproducible terminal-behaviour probes backing
                          Documentation/Terminals/Terminal compatibility survey.md

Benchmarks/
└── TUIBenchmarks/     ordo-one/package-benchmark suite (colour, frame buffer, image,
                          input parsing, layout, list/table, render, scroll, text width,
                          view identity); run via `TUI_BENCHMARKS=1 swift package benchmark`
```

## Benchmarks and profiling

- Benchmarks: `TUI_BENCHMARKS=1 swift package benchmark` (full suite) — see `Benchmarks/TUIBenchmarks`. The `TUI_BENCHMARKS` flag opts the `ordo-one/benchmark` dependency into the graph; without it the default build/test stays benchmark-free (no jemalloc requirement, no plugin deprecation warnings).
- Profiling: see [Tools/Profiling/README.md](Tools/Profiling/README.md) (Instruments Time Profiler via a PTY, plus the no-PTY `RenderHarness` for `xctrace --launch`).

### Performance tests

A performance question about a situation (a control, in a container, at a
size, with a count of rows, while something is done to it) is a **perf case**:
one line in a table under `Sources/Stress/Cases/Tables/`, written in a
vocabulary of compositions, containers and script steps. How to write one,
check it and record it is in
[`Sources/Stress/README.md`](Sources/Stress/README.md) ("Perf cases").

- **Add a case** when a change makes a claim about work: that a list builds
  only the rows it shows, that a memo serves, that an edit invalidates only
  what it touched, that a keystroke writes a few rows' bytes. Every case is
  counted by `Stress --check-counts` in the gate and in CI, and a count that
  rises fails until the commit re-records it and says why
  (`TUI_RECORD_PERF_COUNTS=1`). Write a scenario or a session instead when the
  shape deserves a name and checks of its own; write a test with its own
  assertion when it guards one particular fix.
- **Mark a case `timed`** (`t`) only when a count cannot see its cost. Counts
  are deterministic and free; a timed case costs about 90 s of a quiet machine
  in every timed sweep (4.5 s × 10 reps × 2 binaries), so the timed set is
  kept to what fits about an hour, some 40 cases. A case is timed when at
  least one of these holds:

  | Reason | Example |
  |---|---|
  | Its cost is in work no counter sees: per-glyph drawing, compositing, colour arithmetic, emission | gradients, translucency, text effects |
  | It stands for a class of application, where constant factors are what a user feels | `mail-idle` (the `app-shapes` mail client) |
  | It was the site of a regression that counts did not show | the stacks a copying accumulator made O(n²) in time while every call count stayed linear (2026-08) |
  | It is half of a measured pair | `chat-eager-follow`, the eager half of the `chat` / `chat-eager` pair |

  A case that asks only about a complexity class, whether a memo serves, or
  what an edit invalidates, is not timed. When a counted-only case turns out
  to be where time goes, mark it `timed` and say so in the commit.
- **Timing is on demand**, never in the gate:
  `Tools/Profiling/ab_bench.py OLD NEW --cases timed` (or `--tags`), described
  in [Tools/Profiling/README.md](Tools/Profiling/README.md).

## Detailed Architecture Rules

For comprehensive architecture documentation including the `_*Core` pattern, focus system, state management, and interactive view rules, see [`.claude/CLAUDE.md`](.claude/CLAUDE.md).
