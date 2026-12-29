# Environment variables for developing TUI

These are for working on TUI itself, or are read only by its tests, tools and demos. Someone using TUI has no use for
them, so they aren't on the website. What's for them is in
[Environment Variables](../Sources/TUI/TUI.docc/Articles/EnvironmentVariables.md), generated from the table in
`Sources/TUIEnvironmentDocs`.

## Where each list lives

Every variable read in `Sources` is in exactly one of three places, and a test fails when one is in none or in two:

| Audience | Where it's listed | What reads it |
|---|---|---|
| The person running an app, and what their terminal sets for them | `TUIEnvironmentVariables+EndUser.swift`, and the `detected` rows of `TUIEnvironmentVariables+Developer.swift` | An app's man page or README, from `swift run tui-environment-docs`, and the article |
| Someone building an app | The `developer` rows of `TUIEnvironmentVariables+Developer.swift` | The article |
| Someone working on TUI, a test or a tool | `Tests/TUIEnvironmentDocsTests/InternalVariables.swift`, with why each is kept from users, and this page | This page |

What's generated and what's written by hand:

- The article's tables, between its `<!-- tui-environment-docs: … -->` markers, are generated from the Swift table by
  `swift run tui-environment-docs --update-article`, and `EnvironmentVariableTableTests` fails when they differ.
- An app's man page section and Markdown come from the same table, when the app runs the tool.
- The article's prose around those tables, the man page example in `ShippingAnApp.md`, and this page are written by
  hand. `EnvironmentVariableCoverageTests` holds this page to `InternalVariables.swift`, name for name.

The text for the person running an app is plain: what the variable does for them at the keyboard, its values, its
default, and an example where one helps, with no words about TUI's insides (a test lists the ones it catches). A row's
`code`, read only by developers, can be technical.

## Adding a variable

`Tests/TUIEnvironmentDocsTests` fails if a variable is read in `Sources`, or named in `Tests`, `Tools`, `Benchmarks`,
`scripts` or `.github`, and isn't listed anywhere. So when you add one:

1. Decide who it's for.
   - Someone running an app, or building one: add a row to the table in `Sources/TUIEnvironmentDocs`, then run
     `swift run tui-environment-docs --update-article` to rewrite the article's generated tables. Say what code can do
     about it, under the rule at the top of the article.
   - Someone debugging TUI, or only a test or a tool: add it to `Tests/TUIEnvironmentDocsTests/InternalVariables.swift`,
     with a sentence on why it's kept from users, and to a table here.
2. Follow the conventions: `1` and `0` for on and off, an empty value as unset (`ColorRequest.stated`), and anything
   else ignored rather than guessed at.
3. Read it through a function that takes the environment as a parameter, as `ColorDepth.detect(environment:)` does, so
   that a test can pose the question without writing to the one environment every thread reads. A lazily initialised
   `static let` over that function is what makes it read once.
4. If the app should be able to state the same thing, give it a modifier, never a process-wide setting. Decide which of
   the two wins: `Scene.focusFollowsPointer(_:)` beats its variable, and `Scene.opensURLs(_:)` beats `1` but not `0`.
   What the terminal can do is the person's to say, so there the app can only turn it off, as `.terminalGraphics(false)`
   does. TUI's own overrides, such as `TerminalClient.graphicsSupport`, are for its tests and diagnostics.

## Why the man page comes from an executable, not a plugin

`swift run tui-environment-docs` was first a command plugin, `swift package tui-environment-docs`. Measured on 2026-11-01
with a hello-world app on `TUIApp`, built with `swift build -c release` against a path dependency:

| | Stripped size | In the build's log |
|---|---|---|
| The tree before any of this | 9,109,496 bytes | Nothing |
| With the plugin in the package | 9,109,496 bytes | `[1/1] Compiling plugin TUIEnvironmentDocsPlugin`, before anything else |
| With the executable in the package | 9,109,496 bytes | Nothing |
| With the executable, and the app listing `TUIEnvironmentDocs` and printing the section | 9,159,512 bytes | The module's own files |

So the plugin added no bytes, but it did add a compile to every client's clean build, which is what this was not to do:
SwiftPM compiles every plugin of a package in the graph, used or not, and it builds an executable of a dependency only
when asked. The plugin also needed `--allow-writing-to-package-directory` in a script, even to print. A plugin in a
package of its own would avoid the compile, and would need a second repository and a second dependency.

The last row includes the flags example from the article (`ColorDepth.current`, `TerminalClient`), so the text itself is
at most those 50,016 bytes. `swift run tui-environment-docs` took 13 s from a client that had built nothing of it, and
SwiftPM's messages go to standard error, so its standard output is the text alone.

## The framework

Read by the library modules, for debugging them.

| Variable | Values | What it does |
|---|---|---|
| `TUI_DEBUG_FOCUS` | `1` | Logs the focus system, mouse dispatch and text fields to the file `TUI_DIAGNOSTICS_FILE` names, else to `tui-debug-<user>.log` in the temporary directory (`$TMPDIR`, else `/tmp`). A `SecureField`'s text, and a redacted `TextField`'s, is logged as `<hidden>`. Read once. |
| `TUI_GRAPHICS_EDITS` | `0` or `1` | Whether a tile of a picture that changes is edited in the terminal where it stands (`a=f,r=1`), sending only the pixels that differ, rather than sent again as a new image. On where the terminal's answer to the startup handshake says it can; `0` turns it off. `1` doesn't ask the terminal: on one that ignores the command, the picture stops changing. [Pictures sent as tiles](Images%20and%20terminal%20graphics/Pictures%20sent%20as%20tiles.md) has the design. |
| `TUI_HEADLESS_STREAM` | A path | Writes every byte a `HeadlessApp` sends its terminal to that file, for the output tools. |
| `TUI_KEEP_TIMELINE_ANCESTORS` | `0` | Turns off keeping, from one frame to the next, what the app's views above a running `TimelineView` built in their bodies (`FrameBodyKeep`), so that every entry of the timeline runs them all again, as before, to compare; and memoizing a `List` or a `Button` at its own identity while a timeline is live (`_PlainMemoizedBesideTimelines`), so a control beside the timeline draws itself whole at every entry again; and keeping an `.overlay`'s or a `.background`'s composite across frames while a timeline is live (`LayerCompositeKeep`), so a layer modifier around a timeline composites its two layers at every entry again. Read once. |
| `TUI_OBSERVATION_RETIREMENT` | A name of `ObservationLeases.Retirement` | Which rule a new render cache cancels its observation scopes by, to compare them. `leases` by default. |
| `TUI_KEEP_BODIES` | `0` | Turns off keeping what a measure of an app's `body` evaluated for the draw after it in the same walk, so that it runs twice, to compare: a slow one's, and any one's below an environment value nothing can compare, where no memo keeps anything. `all` keeps every body of an app's, however quick, for a run of the tests. It's about a `body` that runs at all: `TUI_RUN_BODY_ON_EVERY_FRAME=1`, in the public table, is what makes each one run, so with `TUI_KEEP_BODIES=0` as well every `body` runs as it did before either, twice a frame. |
| `TUI_OPTION_C` | `0` | Turns off the render cache's re-checking of a row's value when its data moves (Option C), to compare with and without. |
| `TUI_SCROLL_CENSUS` | A path | Writes one line per frame to that file, saying what each scroll level would have done. |
| `TUI_STILL` | `1` | Nothing on screen changes except as the direct result of user interaction: no breathing, no blinking caret, no spinner motion, no animation ticks, and a change snaps to its end. A `TimelineView` stays at the launch date. An app's own timers aren't stopped, and neither is what the terminal does itself, such as blinking its own cursor. Read once. |

`TUI_SCROLL_OUTPUT` is in the public table for its `0` (or `off`), the way out for someone whose terminal gets scroll
regions wrong, which writes every changed row in place, and its `1` (or `exact`), which asks for them where they aren't
sent unasked. It also takes levels that are for developers alone, not promised, and so not in the table. `exact`, the
default since the owner's decision `SCROLL-REGIONS` (2026-11-09), moves rows with a scroll region where the rows'
contents agree on the shift; `residue` also finds the shift in the part of each row that moved, so a side pane doesn't
hide it; `margins` also moves a band narrower than the screen, with DECSLRM margins, on a host measured to honour them.
Unset, or an unknown value, asks nothing, and the host decides: since the owner's ruling O-34 (b) (2026-11-22), `exact`
on a host measured to do regions right (Apple Terminal, iTerm2, Ghostty, Warp, tmux), and nothing on any other, a
terminal TUI hasn't identified included, since one that ignored `CSI n S` would show old rows and new mixed. A level
set explicitly wins there, up to `exact`; on a measured host the host may still cap it. The table of hosts is the
compatibility survey's ("Moving a band of rows"). Read once.

`TUI_PLAIN_TEXT` was listed here, for testing alone (the owner's ruling of 2026-11-01, that nothing should encourage an
ASCII-only mode), until the owner made `TUI_PLAIN_TEXT=transliterate` a supported option on 2026-11-19; it is in the
public table now. What it changes inside: where it's `1`, or the locale names a character set other than UTF-8,
`PlainTerminalText` folds each row on its way out, cell for cell, the key symbols are spelled before layout and the
framework's own glyphs take their ASCII forms; `transliterate` also spells every `Text`, and every string the framework
draws itself, in ASCII before layout (`TextSpelling.ascii`). The app, `TestApp` and `renderOnce` all read it
([the design note](<Historical/Text, editing and the clipboard/ASCII transliteration before layout.md>)).

## The Example and Stress targets

Read only by those two executables, for clips, sweeps and measuring. `Sources/Stress/README.md` has more on Stress's.

| Variable | Values | What it does |
|---|---|---|
| `TUI_EXAMPLE_PAGE` | A page's case name in `DemoPage`, in any case, such as `buttons` | The page the Example opens on, as `--page` does, which beats it. A name that is no page's opens the menu. The browser demo sets it from its start-page picker. |
| `TUI_EXAMPLE_PICTURE` | A picture's name, in any case | The picture the image page opens on, for a clip of one in particular. |
| `TUI_EXAMPLE_PALETTE_ALPHA` | `0` to `1` | Fades the whole palette, to run the faded-palette sweep (`Tools/Smoke/faded_palette_sweep.py`). |
| `TUI_EXAMPLE_GROUND_ALPHA` | `0` to `1` | Fades the ground alone, to show that the framework survives a ground with nothing behind it. |
| `VISUAL` | A program, and its arguments after it | The editor the Example's hand-off section opens its note in, before `EDITOR`. Elsewhere a shell expands it; on Windows the first word is the program and the rest its arguments. TUI itself reads it nowhere: `handOffTerminal(running:)` runs what an app gives it. |
| `EDITOR` | A program, and its arguments after it | The editor the Example's hand-off section opens its note in where `VISUAL` is not set; with neither, `vi`, or `edit` on Windows. |
| `TUI_STRESS_SCALE` | A whole number | How much of each scenario to build. |
| `TUI_STRESS_SEED` | A whole number | The seed of the scenario's random data. |
| `TUI_STRESS_AUTOPILOT` | `1` or `true` | Runs the scenario without input. |
| `TUI_STRESS_SCENARIO` | A scenario's name | The scenario to open on. |
| `TUI_STRESS_VARIANT` | A variant's name | The scenario's variant. |
| `TUI_STRESS_STRIPES` | A stripe set's name | The stripes that state is kept in. |
| `TUI_RECORD_PERF_COUNTS` | `1` | `Stress --check-counts` re-records the perf cases' counts instead of checking them. |
| `TUI_AUDIT_WALK_DEPTHS` | `1` | In a debug build, `Stress --selfcheck` fails a variant, or a session over its steps (it or `--session`), that measures a view at another environment depth than it draws it at, or notes two erased types at one `AnyView`'s place (`WalkDepthAudit`). |

Stress's command-line flags override these, which is the rule at the top of the article, applied by an app of our own.

## The manifest, the tests and the tools

Read or set by nothing a client of the package builds, except `TUI_BENCHMARKS`, which a client's `Context.environment`
could see and wouldn't set.

| Variable | Where | What it does |
|---|---|---|
| `TUI_BENCHMARKS` | `Package.swift` | Adds the ordo-one benchmark dependency and the `TUIBenchmarks` target. |
| `TUI_BENCH_RUN_VIEW` | `Benchmarks/TUIBenchmarks` | `1` runs the benchmarks that draw views. |
| `TUI_BENCH_MAX_DURATION_MS` | `Benchmarks/TUIBenchmarks` | How long each benchmark runs, in milliseconds. |
| `TUI_AUDIT_DUMP` | `NoColorAuditTests` | A file to write what the audit found to, for a person to read. |
| `TUI_COLLISION_SWEEP` | `StateColourCollisionTests` | Any value runs the whole sweep: every control through every shipped palette at every depth, about five minutes. |
| `TUI_COLLISION_REPORT` | `StateColourCollisionTests` | Any value prints what the sweep found, for a commit message's before and after. |
| `TUI_EDITOR_MEMORY` | `TextEditorMemoryTests` | Sizes in megabytes, such as `1,10`: measures the heap an editor holds for a text of each size, per line. |
| `TUI_EDITOR_TIMING` | `TextEditorLargeTextTimingTests` | Sizes in megabytes, such as `1,8`, or texts' paths: times an editor's first frame and a key at the start, middle and end of each. |
| `TUI_EDITOR_TIMING_ATTRIBUTED` | `TextEditorLargeTextTimingTests` | `1` binds the editor to an `AttributedString` for `TUI_EDITOR_TIMING_KEYS`, rather than a `String`. |
| `TUI_EDITOR_TIMING_FIND` | `TextEditorLargeTextTimingTests` | `1` times the find bar's query too. |
| `TUI_EDITOR_TIMING_HIGHLIGHT` | `TextEditorLargeTextTimingTests` | `1` times the editor with a highlighter. |
| `TUI_EDITOR_TIMING_KEYS` | `TextEditorLargeTextTimingTests` | A number `n` (5 if not a number): times `n` of each kind of edit in the middle of each text, a key, Backspace, Delete, Return, a pasted kilobyte, an undo and a redo. |
| `TUI_EDITOR_TIMING_MARK` | `TextEditorLargeTextTimingTests` | A file each line it prints is also written to, for a sampler waiting to start. |
| `TUI_EDITOR_TIMING_PASSES` | `TextEditorLargeTextTimingTests` | `0` skips timing the layout's passes on their own. |
| `TUI_LAZY_SEEK_COSTS` | `LazyStackFocusSeekTests` | Any value prints a line of what each focus seek through a lazy stack cost, for the record. |
| `TUI_MEASURE_FLEX_PROBE` | `MeasureRenderEquivalenceTests` | Any value runs the probe that reports flexibility. |
| `TUI_TEST_REPORTS` | The tests that only print: `PaletteContrastAuditTests`' two reports, `RenderPerformanceStatistics`, and one each in `AlignmentBoxSquishTests` (two), `ColorDownsamplingTests`, `FaintLevelsAuditTests`, `ImageFidelityConfigTests` and `TextParagraphLineHeightTests` | Any value runs them, with `--filter` for the one wanted: each prints a table for a person to read and asserts nothing, so a normal run skips them. |
| `TUI_SEED_MECHANISM_PROBE` | `TerminalIdentityQueryTests` | A test's own variable, written and read to show how seeding works. |
| `TUI_PERF_TREND_CSV` | `Tools/Profiling/perf_trend.py` | The timing-trend CSV to append to and report from. |
| `TUI_PARALLEL_TEST_LOCK` | `Tools/ParallelTest/parallel_test.py` | The path of the lock that keeps a second run out. |
| `TUI_PARALLEL_TEST_STALL_SECONDS` | `Tools/ParallelTest/parallel_test.py` | How long a shard may say nothing, and do nothing, before it counts as stuck. |
| `TUI_PARALLEL_TEST_BUSY_STALL_SECONDS` | `Tools/ParallelTest/parallel_test.py` | The same for a shard that says nothing but is using the processor. |
| `TUI_PREFLIGHT_ALLOW_SKIPS` | `Tools/Dev/preflight.py` | `1` passes a run whose only trouble is a toolchain or SDK this machine doesn't have; its last line still names them. |
| `TUI_PRODUCT_SMOKE_URL` | `Tools/ProductSmoke` | Where the fixture resolves TUI from. |
| `TUI_RUN_WRAPPER` | `Tools/Dev/quick.py` | A command to prefix its build and test steps with, such as a machine-wide build slot. |
| `TUI_SLOT_PRIORITY` | `Tools/Dev/test_quick.py` | Read by a build-slot wrapper, not by anything in the repository: `1` asks for the next free slot first. `quick.py` keeps it out of the build's environment, which a test checks. |
| `TUI_SWIFT` | `Tools/SwiftTUIComparison` | Set to `swiftly` for a build-slot wrapper, so the build keeps the compiler on `PATH` rather than Xcode's. |
| `TUI_WASM_TOOLCHAIN` | `Tools/Web/build.sh` | The Swift version to build the web demo with. |
| `TUI_WASM_SDK` | `Tools/Web/build.sh` | The WebAssembly SDK's name. |
| `TUI_WASM_SWIFT` | `Tools/Web/build.sh` | The `swift` command to use. |

## Not variables

`TUI_TEST_SUPPORT` and `TUI_VALUE_HASH_CENSUS` look like variables and are compile-time conditions, set with `-D`.
`TUI_X` and `TUI_Y` are names a test makes up.
`TUI_TUIStrings` is the resource bundle.
