# API stability policy

**Status: decided by the owner on 2026-11-09 (the decisions are at the end), and in force from 1.0.0.** Written as
a draft on 2026-11-08. It is not in the DocC catalog yet: as 1.0 is prepared, the user-facing part becomes a DocC
article ("API stability"), `RELEASING.md` points at it, and the pre-1.0 rule of deleting old spellings outright
(the changelog's preface, `.claude/CLAUDE.md`) changes to the deprecation rule below. Until 1.0.0 is tagged, the
pre-1.0 rule stands.

Still open before 1.0: the CI that keeps WebAssembly and Windows supported (decision 9): WebAssembly's tests, and Windows's jobs made binding. No experiment is left open: the owner decided the last, `TUI_PLAIN_TEXT=transliterate`, on
2026-11-19 (decision 5).

## What 1.0 promises

TUI follows [Semantic Versioning 2.0.0](https://semver.org/) from 1.0.0, with the bump table already in
[`RELEASING.md`](../RELEASING.md): removing or renaming public API, changing a signature, or deliberately changing
behaviour an app could rely on is a major release; a notable feature with nothing broken is a minor one; fixes only
are a patch.

**Source compatibility within 1.x.** A program that builds against TUI 1.m builds against every later 1.n, on a
toolchain and platform that 1.n still supports, without changes to its source. Binary compatibility is not
promised: TUI is a source package built with the app, without library evolution, so there is no ABI to keep.

**What counts as the public API:**

1. Every `public` and `open` declaration reachable by importing a library product, with no leading underscore in
   its name or in the name of any type it is nested in. `Tools/Release/api_baseline.py` records them, one per line,
   in [`Tools/Release/api-baseline/`](../Tools/Release/api-baseline) (9,617 declarations in 38 modules on
   2026-11-08, underscored ones included). A declaration in a module that is not a product (`TUIStrings`,
   `TUITerminalHost`, `TUIWidthCorpus`) is covered when a product re-exports it, which is how clients reach it.
2. The names of the library products, and of the modules they make importable.
3. The package traits (`DeadStripUnusedAPI`, `UnexportTUISymbols`, `CrossModuleOptimization`): their names, and
   which are on by default (the first two).
4. Documented behaviour: what the DocC catalog says a view, modifier or key does, the default key bindings, and
   the end-user environment variables that are not marked experimental (the end-user table in
   `Sources/TUIEnvironmentDocs`).
5. Persisted state, both ways within a major release: an app built with any 1.n reads the settings an app built
   with any 1.m wrote, older or newer (`UserDefaults` on macOS; `settings.json` and `UserDefaults.json` in the app's
   configuration directory elsewhere), at the same paths. Across major releases TUI tries to keep it too, by
   reading an old name as a fallback and writing under both old and new names (decision 8). The keys TUI keeps,
   and how to change one without breaking either direction, are in
   [CONTRIBUTING](<../CONTRIBUTING.md#persisted-settings>).

**What a minor or patch release may still do,** as is usual for Swift packages and not counted as breaking:

- Add declarations. In rare cases a new name or overload makes an app's unqualified reference ambiguous, or
  shadows one of the app's own names; the fix is to qualify it (`TUI.Foo`, `MyApp.Foo`).
- Add requirements with default implementations to public protocols, and cases to any public enum (decision 3).
  Swift has no non-frozen enums outside library evolution, so an app that switches over a TUI enum writes
  `@unknown default:`. Measured on Swift 6.2.4, 6.3.3 and 6.4.0 against an enum from a source package: with
  `@unknown default:` there is no warning, and when a case is added it still compiles, with a warning naming the
  new case; with `default:`, no warning either way; with neither, it stops compiling.
- Fix a behaviour that contradicts the documentation, or that differs from SwiftUI where the difference is not
  recorded as deliberate in [Deliberate deviations](<SwiftUI parity/Deliberate deviations from SwiftUI.md>). A fix that apps are
  likely to have depended on is called out in the release notes.
- Deprecate API (a warning, never an error), under the deprecation policy below.

## What it does not cover

- **Underscored names.** A declaration whose name, or any enclosing type's name, starts with `_` is not API, even
  when it is `public`: SwiftUI and the Swift standard library follow the same rule, and so does swift-collections.
  There are 285 such declarations under 74 names today, each public because a public protocol requires it, a
  public signature names it, a macro expands into a client's code with it, or SwiftUI's own spelling has it. The
  working note `plan/broad/underscored-public.md` (in the maintainers' working notes, not the repository) sorts
  them; the 14 types it found public by accident were made `internal` or `package` on 2026-11-09 (the owner's
  LEAKS ruling), and an audit of the rest the same day hid the one other thing that did not have to be public
  (`_MemoizedView`'s initialiser). The owner ruled the same day that underscored names are not API and may change
  in any release.
- **`package` declarations,** which clients cannot see.
- **`@_spi` declarations.** They are public to the compiler, but a client sees them only after asking for them by
  name, `@_spi(Name) import Module`, and in doing so takes no promise: an SPI may change or go in any release, minor
  and patch releases included, and its changes are not deprecated first. It is how TUI ships an API whose shape
  waits on its first real user. There are two in `TUITextInput`: `@_spi(TextEditorHighlighting)` — the seam a styler
  highlights a `TextEditor` through (`TextEditorHighlighter`, `TextEditorHighlightSession`, `.textEditorHighlighter`,
  and `TUITesting`'s `TestHighlightSession`), SPI until a highlighter outside TUI has been written against it and
  settled (A-ATTRED-10 in the highlighting design,
  [Historical/Text, editing and the clipboard](<Historical/Text, editing and the clipboard/Highlighting a large source in TextEditor - design (G3, A-ATTRED-1).md>)) —
  and `@_spi(TextBuffer)` (`TextBuffer`, `TextBufferSelection`, and `TextEditor`'s `TextBuffer` initialisers), SPI
  until the chunked text model settles.
  Promoting an SPI to public is additive, so a minor release may do it, and from then on it is under the promise.
  The baseline leaves SPI out (`api_baseline.py`), and DocC does not document it: its doc comments do.
- **Experimental, developer and internal environment variables:** every developer and internal variable, and any
  experiment. An experiment can change or go in any release; one that is promoted joins the promise from the release
  that says so. There are none today: the owner promoted the three the end-user table marked as one on 2026-11-15
  (`TUI_ARROW_FOCUS`, `TUI_TEXT_CURSOR_FOLLOWS_FOCUS`, `TUI_GRAPHICS_PLAYBACK`), and the last,
  `TUI_PLAIN_TEXT=transliterate`, on 2026-11-19, which moved `TUI_PLAIN_TEXT` from the internal list to the end-user
  table (decision 5).
- **The bytes TUI writes to the terminal:** the escape sequences it chooses, which cells it repaints and when, its
  glyph and colour choices for a given terminal, and frame timing. These change as terminals are measured and
  output is optimised. What is promised is the documented look and behaviour, not how it is drawn. The golden
  snapshots are TUI's own regression tests, not a contract.
- **Exact layout to the cell where it is not documented,** including changes that bring layout closer to SwiftUI's
  and, when it comes, right-to-left text.
- **Performance, memory, binary size and compile time,** which are measured and kept from regressing, but not
  promised.
- **The `Example` app, the tools under `Tools/`, the benchmarks and the test support targets.**
- **Platforms not listed as supported** (decision 9).

## Supported platforms

macOS 15 and later, Linux, WebAssembly and Windows, all four fully supported from 1.0 (owner, 2026-11-09; the
draft recommended WebAssembly as best effort and Windows later). As of this writing CI is behind the code for two of
them: WebAssembly builds and runs, but CI builds it without running the test suite there; and Windows is supported
(since 2026-11-20: the whole package builds with no warnings and its suite passes on Swift 6.4, measured on Windows 11,
`Windows port.md`), but CI's Windows jobs for the console layer and the tests are advisory until they have
passed there. Both are 1.0 work.

## Minimum Swift and macOS

Today: `swift-tools-version: 6.2` and macOS 15, with Linux supported on the same Swift 6.2. Windows (supported since
2026-11-20) needs Swift 6.4 (owner, 2026-12-06): 6.4 is the only Swift CI tests there, so it is Windows's minimum for
now, and since any release may lower a minimum (below), 6.2 or 6.3 can join it later. Raising either minimum stops some apps building, so the policy has to say which release may do it.
The two notes in `Documentation/Swift language` (raising the floor to macOS 26, raising the minimum Swift to 6.4)
are the evidence for the next such raise. What keeping today's floors costs is kept in a running ledger beside them, [Cost of supporting
Swift 6.2 and macOS 15](<Swift language/Cost of supporting Swift 6.2 and macOS 15.md>).

| Option | What it means | For | Against |
|---|---|---|---|
| **A. A minor release may raise a minimum, announced one minor release ahead** | e.g. 1.4 says "1.5 needs Swift 6.4"; 1.5 does it | Common practice for Swift server packages (from general knowledge, not verified here); TUI can adopt `Span` and new SwiftUI API without waiting for 2.0 | An app on the older toolchain is held at 1.4 |
| **B. Only a major release raises a minimum** | Swift and macOS floors fixed for all of 1.x | Strongest promise | Ties TUI to Swift 6.2 and macOS 15 for as long as 1.x lasts, or forces majors for toolchain reasons alone |
| **C. A trailing window** | e.g. "the three most recent Swift releases"; raising is a minor | Predictable and automatic | Drops a toolchain on Swift's schedule rather than TUI's needs |

**Decided: B** (owner, 2026-11-09): only a major release raises a minimum Swift or macOS, and any release may
lower one. The draft recommended A, a minor release raising one with a release's notice.

## Deprecation after 1.0

Before 1.0, a renamed or superseded spelling is deleted in the same commit. After 1.0 that is a major change each
time, so the rule has to flip. Options:

| Option | What it means | For | Against |
|---|---|---|---|
| **A. Deprecate in a minor, remove in the next major** | The old spelling stays, marked `@available(*, deprecated, renamed: "…")` (a warning with a fix-it), until the next major release removes it | The usual Swift practice; apps get a fix-it and a full major cycle | Old spellings accumulate until the major |
| **B. As A, with a minimum life** | As A, but a deprecated spelling also lives at least N minor releases or M months, even across a major | Protects apps that skip releases | More to carry; a major can't clean up everything |
| **C. Deprecate only at a major** | No deprecations in minors: renames wait for 2.0 | Fewest warnings | Fixing a bad name waits a whole cycle |

**Decided: A** (owner, 2026-11-09): a minor release deprecates, and the next major release removes. Alongside it:

- **SwiftUI's deprecations, case by case.** Today TUI does not implement deprecated SwiftUI API, and offers
  `@available(*, unavailable, message:)` stubs for it instead. When SwiftUI deprecates something TUI already has,
  whether TUI deprecates it too is decided each time, since SwiftUI's replacement may or may not suit a terminal
  (owner, 2026-11-09; the draft recommended always following). A deprecation it does follow works as above.
- **Unavailable stubs are not API.** Removing an `@available(*, unavailable)` stub breaks no program that builds,
  so it may happen in any release. The baseline already leaves them out.

The changelog records each deprecation under its release, saying what replaces it.

## How it is checked

`Tools/Release/api_baseline.py --check` lists every public declaration added and removed since the baseline was
written, and every public conformance and superclass (`Color | conforms to Swift.Hashable`), and a declaration's
line carries its `@available` introduction, so a dropped `Sendable` or a raised availability shows too (since
2026-11-28). Before a release, a removed or changed line means a major release, a deprecation done wrong, or an
underscored or experimental name (which the policy allows); an added one means at least a minor. CI runs the check
(decision 10), so the baseline is rewritten in the commit that changes the public API, and a release's diff of it
is the sum of those commits.

## The decisions

Answered by the owner on 2026-11-09, in chat, and point 5 on 2026-11-15 and 2026-11-19; the record is in
[The owner's decisions of 2026-11-08](<Historical/SwiftUI parity process/The owner's decisions of 2026-11-08.md>).

| # | Decision | Answer |
|---|---|---|
| 1 | What is public API (declarations, product and module names, traits, documented behaviour, end-user environment variables, persisted state) | As written |
| 2 | Underscored names | Not API, and may change at any time. Every remaining underscored public was checked the same day, and the one that did not have to be public (`_MemoizedView`'s initialiser) made `internal`; the 14 accidental ones already were |
| 3 | Which public enums may gain cases | Any, in any release; apps write `@unknown default:` |
| 4 | Which of the 37 library products are promised | All of them |
| 5 | Each experiment: `TUI_ARROW_FOCUS`, `TUI_TEXT_CURSOR_FOLLOWS_FOCUS`, `TUI_PLAIN_TEXT=transliterate`, `TUI_GRAPHICS_PLAYBACK`, the held-press widening (A-TEXT2-1) | **Promoted, 2026-11-15:** `TUI_ARROW_FOCUS`, `TUI_TEXT_CURSOR_FOLLOWS_FOCUS` and `TUI_GRAPHICS_PLAYBACK` are supported options under the promise, their defaults and behaviour unchanged, and the held-press widening (A-TEXT2-1) is accepted as it is. **Promoted, 2026-11-19:** `TUI_PLAIN_TEXT=transliterate` ("looks good; let's commit to it as a supported variable and option"), its default and behaviour unchanged; `TUI_PLAIN_TEXT` moves from the internal list to the end-user table. No experiment is left |
| 6 | Raising the minimum Swift or macOS | B: only a major release raises one; any release may lower one |
| 7 | Deprecation | A: deprecate in a minor, remove in the next major. SwiftUI's deprecations followed case by case |
| 8 | Read compatibility of persisted settings | Both ways within a major; kept across majors where it can be |
| 9 | Supported platforms at 1.0 | macOS, Linux, WebAssembly and Windows, all fully supported; Windows needs Swift 6.4 (2026-12-06) |
| 10 | `api_baseline.py --check` in CI | Yes, from 2026-11-09, on the macOS lane whose toolchain matches the baseline's stamp |
| 11 | The defaults 1.0 freezes that were open: SCROLL-REGIONS, SCROLLBAR-PLACEMENT, and the terminal probes in [Open owner decisions](<Open owner decisions.md>) | **Decided, 2026-11-09, and built:** scrolling moves rows with a scroll region by default, at `exact`, on the terminals measured to do it right (`TUI_SCROLL_OUTPUT=0` turns it off), and scroll indicators went over the content by default (`.overContent`), until 2026-12-24, when the owner had them go beside it wherever there is more than fits (`.besideContent`); the record of the first is [the owner's decisions of 2026-11-08](<Historical/SwiftUI parity process/The owner's decisions of 2026-11-08.md>). No terminal probe is left open there |
