## RULES

### Compatibility (non-negotiable, with one known exception)
- **Swift 6.2 compatible**: `swift-tools-version: 6.2`.  Readily make use of language features up to 6.2, such as nonisolated on protocols / classes / structs / enums, test scoping traits, the `@concurrent` attribute, `InlineArray`, `@Observable` types and the `Observations` struct, raw identifier display names for unit tests, default values in string interpolations, weak let, global-actor isolated conformances, isolated synchronous deinit, task naming, regex lookbehind, non-escapable types, `Span` where it's available, etc.
  For yielding accessors use the underscored `_read` and `_modify`. SE-0474's `yielding borrow` / `yielding mutate` would be the official mechanism, but no compiler supports it properly yet: 6.2 and 6.3 accept only the older `read`/`modify` spelling, and 6.4 only `yielding`, and all three only behind `-enable-experimental-feature CoroutineAccessors` (measured 2026-10-09).
- **Cross-platform**: must build and run correctly on macOS, Linux and
  Windows. CI tests macOS 15 and 26 (Xcode 26) and macOS 27 (Xcode 27, and
  swift.org's 6.4 and trunk), Swift 6.2/6.3/6.4 Linux containers on arm64
  plus 6.4 on x86_64, and Windows on Swift 6.4 only: x86_64 on Windows
  Server 2025 and arm64 on Windows 11 (GitHub offers no Windows Server
  arm64 runner). Nightly-toolchain lanes are advisory (owner, 2026-11-16).
  **Windows is supported** (since 2026-11-20; Documentation/Windows port.md
  is the record, and the Running on Windows article what differs for an
  app): every module builds there and the suite passes; keep it so. CI's
  Windows steps for the console layer, the tests and the smoke check are
  advisory until they have passed there; don't make them binding without
  the owner. A
  POSIX-only API (`termios`, `ioctl`, signals, `poll`, `DispatchSource` on
  stdin, `pid_t`, `setenv`) needs a Windows arm beside it — `#if
  os(Windows)`, in the file or in a `+Windows` file of its own — or an
  `#if !os(Windows)` with the reason, where Windows has no counterpart. The
  console layer — the run loop, the `Terminal` class and its raw mode, the
  signal handlers, the stdin source — is `TUIApp`; what is Windows's own
  there is in `WindowsConsole.swift`, `SignalManager+Windows.swift` and
  `FatalSignalTerminalRestore+Windows.swift`. On Windows the C library's
  POSIX names (`isatty`, `getenv`, `write`, `close`) are deprecated, so a
  call to one is a warning there; see those files for what to call instead.
- **Known compiler & cross-platform pitfalls** (each from a real CI failure):
  - **No optional closure-bearing tuples (`((...) -> ..., ...)?`):** use a named `struct` instead. On Windows Swift 6.4 (and Swift 6.5-dev), an optional tuple containing a closure crashes `swift-frontend` in `LoadableByAddress` (`Assertion failed: srcType == tgtType`; see `PendingHoverExit` in `MouseEventDispatcher+Hover.swift` and `HeldPress.Claimer` in `MouseEventDispatcher+PressRoles.swift`).
  - **No chained `await foo(...)()` calls:** bind a returned async closure to a local `let` before `await`. Swift 6.6-dev crashes in `ConstraintSystem.cpp:744` (`!fnTy->is<TypeVariableType>()`) on immediately invoked awaited closures (enforced by SwiftLint `chained_await_call`).
  - **No underflowing subnormal decimal float literals (`1e-308`, `1e-309`, …):** use `Double.leastNormalMagnitude / 2`. Swift 6.4 on `x86_64` warns on precision loss during literal conversion to `Double` (enforced by SwiftLint `subnormal_float_literal`).
  - **Swift 6.4 `-strict-memory-safety` differs from Xcode's default Swift 6.2/6.3:** e.g. `Substring.UTF8View.withContiguousStorageIfAvailable` calls generic `Sequence.withContiguousStorageIfAvailable` and requires `unsafe` on Swift 6.4 even when `String.UTF8View`'s does not. Always verify with `Tools/Dev/quick.py preflight` rather than relying on the default toolchain alone.

### Architecture (non-negotiable)

#### General Principles
- No Singletons
  - A cache that holds anything an app or a test can see, such as downloaded
    images, is not exempt: it travels through the environment (or the render
    context), so an app can give its views a different one.
  - The one exemption is a private, bounded, process-wide memo of a pure
    function: the same inputs always give the same output, and nothing outside
    the memo can tell a hit from a miss. There is nothing to inject, because
    nothing observable differs. The ASCII palette's search-index store is the
    example (`ASCIIPalette+SearchIndex.swift`). Key such a memo by everything
    its function reads.
  - The owner also granted (2026-10-24, ruling B-D6M-1) a value-keyed,
    append-only interner whose places a value carries:
    `LightDarkColorTable.shared`, the (light, dark) pairs a five-byte `Color`
    names by a two-byte place. It is keyed by the value alone (never a bundle,
    a name or an app), a place never changes once given, and it is bounded, so
    every test and app in the process can share it without one seeing
    another. A new interner of this kind still needs the owner's grant.
  - And three process-wide statics (2026-10-27, A-APPSTATE-2): the
    notification queue (`NotificationService.current`), the store
    `@AppStorage` reads when none is named (`StorageDefaults.backend`, as
    SwiftUI's is `UserDefaults.standard`) and the running app's URL opener
    (`TerminalURLOpening.runLoopOpener`). One app runs per process, none of
    them makes a test depend on another, and making them per app would only
    make them harder to reach. Revisit if one starts doing either.
  - And a weakly held table of JSON files' backings (2026-11-21, O-05 (a);
    the owner widened it to every JSON file on 2026-12-12, JSON-STORE-SHARE):
    `JSONFileStorage.files`, so every `JSONFileStorage` over one file shares
    one backing, and so does every `UserDefaultsStorage` over one suite where
    a suite is a JSON file of TUI's own (Linux, WebAssembly, Windows), as two
    `UserDefaults` over one suite do on Apple platforms. It is keyed by the
    file alone, it holds each backing weakly, so a backing goes with its last
    store and the table holds nothing a store does not, and two stores or apps
    in one process sharing a file is the point, not a leak.
- **Before implementing ANYTHING NEW: Search the codebase** for similar patterns, reusable code, existing solutions
- Consolidate and reuse before adding new functions or types
- "Reinventing the wheel" is a code smell: investigate why it exists first

#### Code Reuse Checklist
1. Does a similar feature exist? Use it or extend it
2. Can I reuse a helper function/extension/modifier? Do it
3. Does a pattern already exist? Follow it exactly
4. Am I duplicating logic? Refactor into a shared utility
5. **Never implement features in isolation**: maximise consistency and minimise maintenance burden

#### What may sit at the top level
A guideline, not a hard rule (owner, 2026-12-28). A name inside a type is shorter, since it inherits its context, and autocomplete finds it there. It
is cheaper too: anything added or changed at file scope, `private` or not, recompiles every file downstream that uses the module, while a change to a
type's member recompiles only the files that use the type (measured). `Tools/check-ratchets.py` counts what is left at the top level, and the counts only
fall.

1. **A function or a value goes on the type it is about**: a method or property, a static member, or a caseless `enum` for a family with no type.
2. **Extend a type you don't own (`Int`, `String`, `View`) only when it is the true subject**: the member would make sense to someone who had never
   seen the code that calls it. An argument having that type isn't enough. Public only if the name is unlikely to clash with anybody else's.
3. **Nest a type that means nothing without its parent, and drop the parent's name from it.** Written in the parent's own braces it also costs nothing
   downstream; in an extension it counts as file scope. More than three levels deep, ask first. An environment key goes in the
   `extension EnvironmentValues` that declares its property.
4. **Stay at the top level** where SwiftUI has the name there, or Swift won't nest it (a type in a protocol, a static stored property in a generic type).
   Something several types share may stay too, but consider whether it wants to be a protocol.

#### Correctness before speed or tidiness (non-negotiable)
Each of these was broken by a change that looked like an improvement.

- **Never hide a broken invariant.** Where code says "this is always here" (`context.stateStorage!`), don't make it
  quiet with `?? StateStorage()`, `?? LifecycleManager()` or `?.`: the call then writes to a throwaway object or does
  nothing, and the frame is wrong with nothing to show why. If the value really can be absent, give that case a real
  behaviour and a test of it. If it can't, keep it loud: the unwrap, or an `assertionFailure` beside a fallback that
  is correct. The same goes for a clamp or a `guard … else { return }` added "for safety": say which input reaches
  it, and test that input. A guard for a value that cannot occur is noise, and its test proves nothing.
- **Never crash on input** an app or a person can give: a size of 0 or 1, an empty collection, NaN, a huge number.
  That is the reason for a guard, and each one names its input.
- **Never read uninitialised bytes**, padding included: no comparing or hashing a value by its raw bytes unless every
  byte is one the code wrote. Reorder fields or compare field by field. With `unsafeUninitializedCapacity` and its
  kin, every byte is written before it is read, for a count of 0 too.
- **Text from data never reaches the terminal raw.** Strings an app shows (a file's name, a cell's value) can hold
  escape sequences; every path that draws text passes it through the same sanitising the `Text` view does
  (`Text+Transliteration.swift`). A fast path that draws a string itself keeps that step, with transliteration, the
  style cascade and wrapping.
- **A fast path equals the slow path, or it isn't taken.** Its conditions are exactly those under which both give the
  same result: wide glyphs, combining marks, escape sequences in the string, empty input, width 0, a background
  colour, a hyperlink, another character set (`.toggleCharacterSet(.ascii)`, `TUI_PLAIN_TEXT`). Test the two against
  each other across those, not on the default alone.
- **Measure and render share their code.** A measure written as a hand copy of the render drifts from it. If a copy
  is unavoidable, a test holds the two equal in every configuration the control has.
- **A cache's key holds everything its function reads** (environment, width, palette, focus, locale, the terminal,
  the content's own state), it is bounded, and something drops it. Say all three in a comment at the cache. A new
  process-wide table needs the owner's grant ("No Singletons" above), however it is keyed.
- **Change every site of a convention in one commit.** When a key's format, an id's spelling or a helper's contract
  changes, `grep` for every reader and writer and change them together: a new row key applied where rows are made
  and not where `scrollTo` looks them up is a row that can't be found.
- **A refactor called a move is a move.** No behaviour, access level or doc comment changes ride along; a doc comment
  stays on its declaration when another is inserted above it.

### Workflow
- **NEVER merge PRs autonomously**: stop after creating, let user merge
- **Run `Tools/Dev/quick.py preflight` on the exact `HEAD` commit before handing off commits to push** (`--fast` during iteration, default `preflight` before pushing, and `--full` before major hand-offs or releases; see [`Tools/Dev/README.md`](../Tools/Dev/README.md) for the full check list). Do **not** skip full tests or rely on targeted suites alone before pushing, and if you make *any* follow-up commit after `preflight` (even a one-line fix), re-run `preflight` on the new `HEAD`. Do **not** install git `pre-push` hooks or set `core.hooksPath`, since pushes happen from a separate machine where local build/test checks do not work.
- **Every commit builds, tests included, and "verified" means that commit.** Build the test targets before
  committing a test (`swift build --build-tests`): a test that doesn't compile stops its whole target from running.
  Commits brought onto `main` from a branch or another worktree are new commits there: what passed in a lane has not
  passed on `main`, so run `preflight` on the `main` commit they produce, however small each one was. Never write
  "tests pass", a count, or "certified" in a commit message or a status note for a tree you did not build and run
  at that commit; say what was run, and on what.
- **A commit message says what the diff does.** One change per commit; behaviour, its tests, its documentation and
  its `CHANGELOG.md` entry (top of `## Unreleased`, for anything an app author can see) in that same commit.
- **Leave nothing behind.** No uncommitted edits in a worktree, and no unmerged commits without a note of what they are
  and why they stopped. An item in a work queue is closed with the commit that did it and what was measured; a question
  for the owner is asked, never closed unasked.
- **Reuse worktrees and their build folders.** Keep a worktree and its build folder for the next piece of work; drop them
  only when the disk is short. A new worktree compiles all of TUI again, since `swift build` shares no results between
  folders. Don't rename or move one either: its path is part of every build product.
- **The rule files are the owner's.** `.claude/CLAUDE.md`, `AGENTS.md`, `.swiftlint.yml`, the ratchets and CI are
  changed when the owner asks, or proposed to them. A lint exclusion is a last resort with its reason beside it.
- **When touching `RenderCache`, `BodyKeep`, `FrameBodyKeep`, or `PropertyWalk` (`Sources/TUIView/`):** test with `TUI_KEEP_BODIES=all` (run automatically by `preflight` when `Sources/TUIView/` changes) so kept-body bugs do not hide behind the 20 µs timing threshold on idle local machines, and check `Stress --check-counts` (re-recording `Sources/Stress/Cases/RecordedCounts.txt` with per-case rationale in the commit if a correctness fix intentionally shifts counts).

### Performance & profiling (non-negotiable)
- **Profile with the committed tools.** `Tools/Profiling/` records an
  Instruments Time Profiler trace of `Example` driven through a PTY
  (`record.sh`) and ranks the hot functions (`analyze_timeprofile.py`).
  See `Tools/Profiling/README.md`. Extend these rather than hand-rolling
  one-off profiling.
- **The profiling record lives in the commit message, not in the repo.**
  Raw `.trace` bundles are large (~14 MB; ~5 MB compressed) and
  git-ignored — NEVER commit them; they would bloat the clone for every
  downstream package consumer forever.
- **A change motivated or informed by profiling MUST, in its commit
  message:**
  1. quote the relevant profiling excerpts / numbers — the
     `analyze_timeprofile.py` lines that matter (self / inclusive %, the
     hot functions, module split), and
  2. explain how that profile data informed the change: what was hot, why
     this change addresses it, and the before/after numbers when available.

  This keeps the rationale attached to the change it produced and
  discoverable via `git log` / `git blame`, at zero repo cost. (Commits
  not motivated by profiling — tooling, unrelated fixes — are exempt.)
- **Measure the path people use.** A number for a made-up case, or for a function nothing hot calls, is not a
  result; nor is a faster benchmark whose real caller is unchanged. A decision recorded with measurements (a table in
  a design doc, `Documentation/Performance/Optimisations that did not pay.md`) is reversed only by a new measurement,
  quoted. `Sources/Stress/Cases/RecordedCounts.txt` is re-recorded with each case's reason in the commit message, and
  a count that got worse is explained or fixed, never just recorded.

### Terminal-specific behaviour (non-negotiable)
- **Consult and update `Documentation/Terminals/Terminal compatibility survey.md`** for any
  change that relies on terminal-specific behaviour (`TerminalHost`, cursor
  advance models, `FrameDiffWriter` compensation, chrome glyph selection).
  It is the canonical, version-stamped record of measured terminal
  behaviour; new observations about any terminal go there, measured with
  the probes in `Tools/TerminalProbes/` where possible.
- **A test double is not a terminal.** A change to the bytes TUI sends (a shorter cursor move, padding left to an
  erase, a different SGR spelling) rests on what real terminals do with them: measure first, on the hosts the survey
  lists and under tmux and GNU screen, record it, and gate the change on a per-host fact where hosts differ. If a
  suite fails because `InMemoryTerminal` or `VTScreenModel` disagrees with the new bytes, the double is changed only
  to match a measurement, never to make the suite pass. An unidentified terminal gets the conservative bytes.

### SwiftUI API Parity (non-negotiable)
Public APIs MUST match SwiftUI signatures exactly unless terminal constraints require deviation (document why in comments).

| Aspect | Requirement |
|--------|-------------|
| Parameter names | Exact (`isPresented`, not `isVisible`) |
| Parameter order | Exact (title, binding, actions, message) |
| Parameter types | Match closely (ViewBuilder closures, not pre-built values) |
| Trailing closures | `@ViewBuilder () -> T`, not `String` |

**Before implementing:** Look up exact SwiftUI signature first.
**Any change to public API** (added, removed, renamed, narrowed to `package`, a default changed) arrives with, in the
same commit: its doc comment and DocC page, its row in `Documentation/SwiftUI parity/` (the compatibility guide, and
the deviations doc if it differs from SwiftUI), its `CHANGELOG.md` entry, and the regenerated
`Tools/Release/api-baseline`. Removing or narrowing something an app could name, and adding a SwiftUI name where
SwiftUI doesn't have it (a `View` modifier offered on `Scene`, say), is the owner's decision: ask first.
**TUI-specific APIs:** OK to add as modifiers, extra initialisers or defaulted parameters on SwiftUI's own
initialisers, so long as no SwiftUI declaration is shadowed, renamed or made ambiguous ("Extending SwiftUI's API" below).

### View Architecture (non-negotiable)

#### Public API: Every control is a View with a real body

**The Rule:**
- Every **public** control MUST be a `View` with a real `body: some View`
- The `body` MUST return actual Views (not `Never`, not `fatalError()`)
- All modifiers MUST propagate through the entire View hierarchy
- Environment values MUST flow down automatically

**Why this matters:**
```swift
// This MUST work exactly like SwiftUI:
List("Items", selection: $selection) {
    ForEach(items) { item in
        Text(item.name)
    }
}
.foregroundStyle(.red)  // MUST affect all Text inside!
.disabled(true)         // MUST disable the entire List!
```

#### Renderable: When and where it is allowed

Terminal UI requires procedural buffer assembly (ANSI codes, Unicode borders,
buffer overlays). `Renderable` is the mechanism for this. It is allowed in
these cases:

| Layer | Example | Renderable? |
|-------|---------|-------------|
| **Leaf nodes** | `Text`, `Spacer`, `Divider` | Yes (terminal primitives) |
| **Private `_*Core` views** | `_ButtonCore`, `_VStackCore` | Yes (procedural ANSI rendering) |
| **Layout primitives** | `_VStackCore`, `_HStackCore` | Yes + `Layoutable` (two-pass layout) |
| **Modifier infrastructure** | `ModifiedView`, `EnvironmentModifier` | Yes (context/buffer pipeline) |
| **Public controls** | `Button`, `VStack`, `List` | **No** (must use `body: some View`) |

**The `_*Core` pattern:**
```swift
// Public View: real body, environment flows through
public struct MyControl<Content: View>: View {
    let content: Content

    public var body: some View {
        _MyControlCore(content: content)
    }
}

// Private Core: Renderable for terminal-specific rendering
private struct _MyControlCore<Content: View>: View, Renderable {
    let content: Content
    var body: Never { fatalError("_MyControlCore renders via Renderable") }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        // Read environment from context, render with ANSI codes
    }
}
```

**Preferred: Pure composition (Box.swift is the reference):**
```swift
public struct MyControl<Content: View>: View {
    let content: Content

    public var body: some View {
        content
            .padding()
            .border()
    }
}
```

When possible, prefer composition over `_*Core`. Use `_*Core` + `Renderable`
only when the rendering requires procedural buffer manipulation that cannot
be expressed as View composition.

**WRONG Pattern (public control with Renderable):**
```swift
public struct MyControl: View {
    public var body: Never { fatalError() }  // WRONG!
}

extension MyControl: Renderable {  // WRONG - public types must not be Renderable!
    func renderToBuffer() { ... }
}
```

**Before implementing ANY control:**
1. Can it be composed from existing Views + modifiers? (preferred)
2. If not, does the public View have a real `body` wrapping a private `_*Core`?
3. Does `_*Core` read environment values from `RenderContext`?
4. Test: `.foregroundStyle()` on the control affects its content?
5. Test: `.disabled()` on the control disables interactions?

### Interactive Views: Focus & State (non-negotiable)

All interactive views (Button, TextField, Toggle, Slider, etc.) that participate
in the focus system MUST follow these rules:

#### FocusID generation
- Default focusIDs MUST use `context.identity.path`, never user-facing data
- Pattern: `"\(prefix)-\(context.identity.path)"` (e.g. `"button-\(context.identity.path)"`)
- Never use label text, titles, or other user content for focusIDs (collision risk)

#### Focus registration
- Use the shared `FocusRegistration` helper for all focus setup
- Do NOT duplicate focus registration boilerplate in individual views
- Registration, disabled-state check, and isFocused query are one operation

#### StateStorage property indices
- Every `_*Core` view MUST document its property indices with named constants:
```swift
private enum StateIndex {
    static let focusID = 0
    static let handler = 1
}
```
- Never use bare integer literals for `propertyIndex`
- **Indices `0...` belong to composite `@State`.** A wrapper that renders
  caller-supplied content at its OWN identity (no `withChildIdentity`) must
  use **negative** indices from a reserved range — the table lives on
  `StateStorage.StateKey` — or the content's first `@State` aliases the
  wrapper's box. Leaf cores whose slots can never share an identity with
  composite content keep `0...`.

#### Disabled state
- A disabled control MUST NOT be focusable: it registers with
  `canBeFocused == false`, checked before focus is drawn. Registering is
  allowed, and preferred: focus recovery uses the control's place in the ring
  (owner, 2026-11-21, O-09)
- Disabled styling MUST be visually consistent across all interactive views

### SwiftUI API Design (non-negotiable)

#### Extending SwiftUI's API: never shadow or break it
The rule is SwiftUI compatibility, not a particular shape (owner, 2026-11-16): a
SwiftUI call site must compile and behave exactly as it does in SwiftUI, and
nothing TUI adds may shadow, rename or make ambiguous a SwiftUI declaration.
Within that, a TUI-specific option or extension may take whatever shape suits it:

- **A modifier.** The natural shape for an option that should reach a subtree
  (focusID, emptyPlaceholder, styles, etc.), since an init parameter reaches only
  its own view.
- **An extra initialiser** of TUI's own, beside SwiftUI's. It leaves SwiftUI's
  untouched and costs nothing when unused.
- **An extra parameter on a SwiftUI initialiser,** provided it has a default
  argument, so every SwiftUI call site stays source-compatible.

What stays fixed:
- SwiftUI's own signatures keep SwiftUI's parameter names, order and types
  exactly (see "SwiftUI API Parity" above); a TUI parameter is added, never
  substituted, and always defaulted.
- Minimise init overloads (each extra one costs type-checking time and risks
  ambiguity); prefer `@ViewBuilder` label variants over String convenience inits.
  Check that a new init or parameter makes no existing SwiftUI call ambiguous.

**Deliberate deviations need the owner's approval.** TUI does sometimes depart
from SwiftUI's API on purpose: leaving a SwiftUI API unimplemented, or
implementing a source-incompatible version of one. That is permitted, and at
times necessary and worth it, but only once the owner has reviewed it and
explicitly approved it. Put it to the owner as a question (what SwiftUI has,
what TUI would do instead, why, and what a SwiftUI program would have to
change), never decide it yourself, and record the ruling with its id and date
in `Documentation/SwiftUI parity/Deliberate deviations from SwiftUI.md` and in a
`//` comment at the declaration. The declaration's doc comment describes the
behaviour in plain words; if the deviation is significant, it also carries a
"Differs from SwiftUI" note that links the public list,
`<doc:DifferencesFromSwiftUI>` (see "Documentation" below).

**Fine:**
```swift
List(selection: $selection) { content }
    .focusID("my-list")                  // a modifier: reaches the subtree
Table(rows, children: \.children, expansion: $open) { columns }   // illustrative: a defaulted
                                         // TUI parameter on SwiftUI's init
```

**Wrong:**
```swift
// A required (undefaulted) TUI parameter: SwiftUI's own call no longer compiles.
public init(selection: Binding<Selection>, focusID: String, @ViewBuilder content: () -> Content)
// A renamed SwiftUI parameter, or an overload that makes `List(selection:)` ambiguous.
```

#### Modifier-first for subtree-wide behaviour
TUI-specific behaviour that SwiftUI handles via modifiers, or that should apply
to a whole view hierarchy, SHOULD be a modifier:
- Focus identity: `.focusID(_:)`
- Placeholder text: `.listEmptyPlaceholder(_:)`
- Visual customisation: `.trackStyle(_:)`, `.buttonStyle(_:)`, etc.

### Documentation (non-negotiable)

Doc comments and the DocC catalog (`Sources/TUI/TUI.docc`) are for app authors
(owner, 2026-12-06, D8 and D9):

- **No internal ruling ids or dates** (`A-FOCUSABLE-1`, `O-11 (a)`, "owner,
  2026-11-21", "measured on 2026-10-06") in a `///` comment or a catalog
  article. They mean nothing to a reader. Put them in a `//` comment beside the
  declaration, or in the internal `Documentation/` folder.
- **"Differs from SwiftUI" only for a significant deviation**: one a SwiftUI
  program's author would notice or have to change code for. Whole-cell
  rounding and other things a terminal forces on every view are not. The note
  says what TUI does, in a sentence or two, and links
  `<doc:DifferencesFromSwiftUI>`, the public list, which is written from the
  internal deviations doc. A significant deviation goes in both.
- **Internals stay internal.** How TUI renders, dispatches and caches (the
  render cycle, the app lifecycle, the architecture) lives in `Documentation/`,
  not the catalog. A public article says what an app author needs, and no more.
- **Voice.** British English, with macOS's conventions for grammar, formality
  and terms. Simple sentences, short paragraphs, examples that run. A little
  whimsy where it suits, never at the cost of clarity. Write the docs from
  scratch: never copy Apple's; a short quote is fine when attributed and linked.
- **Pictures.** The catalog ships in every package checkout, so SVG diagrams
  and text facsimiles of TUI's output are fine, and a bitmap needs the owner.

### File Organisation

- Source files SHOULD stay under 500 lines
- If a file exceeds 500 lines, consider splitting: public API in one file, `_*Core` in another
- One view per file (do not combine VStack + HStack + ZStack in one file)
