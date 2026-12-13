# API parity: TUI vs SwiftUI

`api_parity.py` extracts the public API of **SwiftUI** and of **TUI** with the
same tool and the same flags, normalises both the same way, and reports every
difference that is not deliberate. It is the low-level half of parity — the
symbol vocabulary. It says nothing about behaviour; see [Behaviour](#behaviour)
below for what does.

```sh
Tools/APIParity/api_parity.py            # extract, compare, report
Tools/APIParity/api_parity.py --check    # exit 1 on new gaps or a stale map (CI)
Tools/APIParity/api_parity.py --check --skip-build  # against modules you have just built
Tools/APIParity/api_parity.py --accept   # record today's gaps as the baseline
Tools/APIParity/api_parity.py --stale    # audit the curated map only
Tools/APIParity/api_parity.py --json out.json --work-dir /tmp/parity
python3 -m unittest discover -s Tools/APIParity   # the tool's own tests; no SDK needed
```

Needs macOS with Xcode — SwiftUI's symbol graph comes out of the SDK. Takes a
couple of minutes and about 600 MB of scratch space; pass `--work-dir` to keep
the graphs for poking at, otherwise they are deleted.

It runs a plain `swift build` first. If you build with other flags (a job count,
`-debug-info-format`) or in another environment, that build plans afresh and
recompiles every module, and so does your next one. Build your own way and pass
`--skip-build` instead.

### Against an SDK no development Mac can run

SwiftUI's side is whatever SDK the selected Xcode carries, so the comparison is
only as new as the newest Xcode a Mac at hand can run. For Xcode 27, which needs
macOS 27, a manual GitHub Actions workflow runs the tool on GitHub's `xcode-27`
image instead: [`swiftui-parity-27.yml`](../../.github/workflows/swiftui-parity-27.yml).
Start it from the repository's Actions tab ("SwiftUI parity (Xcode 27)" ▸ Run
workflow; inputs: the Xcode to select, default `27`, and the `--target`, default
`arm64-apple-macosx27.0`). It runs `--json` with `--work-dir`, then
`--deprecated`, fails on nothing, and uploads one artifact holding the printed
report (`parity.txt`), the full result (`parity.json`), the deprecations report
(`deprecated.txt`), the toolchain it ran under, and SwiftUI's symbol graphs
(`swiftui/`), which carry the exact declaration of every gap the report names.
It does not `--accept`: `baseline.json` stays the one recorded against a local
SDK, and the report is read to decide which new SwiftUI API TUI takes on.

## Why not `nm`

Mangled symbols lose argument labels and default values, and mix in inlinable
internals. `swift symbolgraph-extract` emits the compiler's own view of the
public surface, with full declarations. Both sides go through it identically, so
any bias in what counts as public applies equally.

Four things about that extraction are not obvious, and each one silently ruins a
naive diff:

1. **SwiftUI is two frameworks.** `View`, `Text`, `Binding` and most modifiers
   live in **SwiftUICore**, not SwiftUI. Grep `SwiftUI.swiftinterface` for
   `func lineLimit` and you get nothing. Extract only SwiftUI and most of the
   framework looks absent from itself.
2. **Most symbols are duplicates.** A symbol graph replicates every
   protocol-extension member onto every conforming type — `Shape.fill`
   reappearing as `ButtonBorderShape.fill`, and so on across ~800 types. On the
   SDK this was written against that was **79,162 of SwiftUI's 83,254 entries**.
   They are one declaration each and are dropped.
3. **Deprecated API has to go, from both sides.** Otherwise TUI is charged
   with gaps for surface SwiftUI is itself retiring, and a symbol either side
   still has is reported as missing from *both*. `foregroundColor` was the
   example this note was written around — SwiftUI deprecated it in favour of
   `foregroundStyle` — and it no longer illustrates it, because TUI has since
   dropped it for `foregroundStyle` too. The rule outlived the example.

   **But "unavailable" is per-platform, and this comparison is not.** Judging it
   from any domain deleted `Slider`, `Stepper`, `Table` and `Gauge` — all
   unavailable on *tvOS*, all ordinary macOS API — along with every member they
   own: 2,177 live macOS symbols, 180 of them `View` modifiers. Worse, it was
   one-sided, because TUI annotates no platform unavailability at all, so the
   rule only ever subtracted from SwiftUI and turned real gaps into silence.
   Availability is now read on macOS alone; deprecation still counts wherever it
   is spelled.
4. **A symbol graph is only reproducible against its toolchain.** The report and
   the baseline are stamped with the compiler version for that reason.

## What counts as a difference

Symbols are keyed `Owner.name` — `View.padding(_:)`, `EnvironmentValues.locale`,
or a bare name for a top-level type. **Argument labels are part of the key**, so
`alert(_:isPresented:actions:)` and `alert(title:isPresented:)` are different
symbols. That is the rule, not an artefact: labels ARE the API, and SwiftUI
source will not compile against a different spelling. Types may legitimately
differ — a terminal counts cells where SwiftUI counts points, so `Int` for
`CGFloat` is expected and is not reported — but a label may differ only where
the behaviour genuinely differs too.

Overloads that differ only in generic constraints collapse onto one key; a
full signature check belongs in a compile corpus, not here.

A TUI typealias of a TUI type names that type's members too:
`Text.Case = TextCase` offers `Text.Case.uppercase`, which the symbol graph
files under `TextCase` alone. SwiftUI's aliases are not followed, because the
question is whether TUI offers a spelling, and following `Body` and the
attribute scopes would copy whole type trees into the vocabulary.

A property under a projecting wrapper (`@Binding`, `@Bindable`, `@State`,
`@FocusState`, `@GestureState`) also names its `$` twin, which the compiler
synthesizes and a graph built from source therefore leaves out:
`@Binding var isOn` offers `$isOn`.

### Extra OPTIONAL arguments are not a difference

The target is *source* compatibility, not identical declarations (see the two
rules at the top of `Documentation/SwiftUI parity/SwiftUI compatibility guide.md`), so a TUI
function may append parameters of its own after SwiftUI's — `.alert` carries
`borderStyle:`/`borderColor:`/`titleColor:` here. Comparing labels alone reads
those as absences, and the report claiming TUI has no `.alert` is simply
false; a report that cries wolf is one nobody reads.

So a SwiftUI key is counted as **compatible** when its labels are an
order-preserving SUBSEQUENCE of some TUI overload's and every label the call
skips over carries a default — read out of the declaration fragments, which is
where a symbol graph renders ` = nil`. Subsequence rather than prefix because
that is Swift's actual rule: a defaulted parameter can be omitted from
*anywhere*, so `f(a: 1, c: 2)` binds to `f(a:b:c:)`, while the arguments that
remain may not be reordered (SE-0060). Requiring a prefix was sound but
incomplete, and missed `border(_:width:)` and `ScrollView(_:content:)` for
exactly that reason — in both, the added parameter sits in the middle.

Nothing looser qualifies: a reordering, or an extra parameter that is
*required*, genuinely fails to compile and stays a gap.

Two limits are worth stating, because they are the ways this could mislead.

1. It proves the call **compiles**, not that it **means** the same thing.
   `fixedSize()` reaches `fixedSize(horizontal:vertical:)` whatever those
   defaults are, and is only correct because TUI defaults both to `true` as
   SwiftUI does — flip one and the match becomes a silent behaviour difference.
2. It proves *some* overload accepts those labels, never that exactly one does.
   Two equally-good candidates would make the call ambiguous and therefore
   uncompilable, and the reported "`<-`" is a satisfying overload rather than
   the one resolution picks.

Both are why every compatible symbol is printed in full rather than folded into
a count, and why each also appears in the compile corpus below — where the
compiler, not the model of it, has the last word.

### Label deviations are reported separately

A symbol that TUI has under the same name and arity but a different spelling
is worse than one it lacks: the capability is *there*, so nothing looks wrong
until real SwiftUI source fails to compile. Those are pulled out into their own
section rather than buried among absences, and `baseline.json` tracks them
separately so `--check` fails on a **new** one. A recorded deviation the tool no
longer produces does not fail it; it stays in the baseline until the next
`--accept`.

Arity must match for the comparison to mean anything — otherwise every missing
overload (`Button.init(_:image:action:)`, which needs an asset catalogue) would
read as a misspelling.

A TUI declaration that is itself SwiftUI API is never a candidate. It matches
SwiftUI exactly, so it cannot be a misspelling of a *different* SwiftUI
declaration: `View.toolbar(removing:)` is not `View.toolbar(content:)` spelt
wrong. Without that rule, implementing one overload of a family made it read as
a misspelling of every same-arity sibling TUI lacks — 60 of the 80 entries
the list held when the rule was added.

Even with those filters the list contains coincidences:
`Tab.init(_:image:content:)` against `Tab.init(_:value:content:)` is two
different initialisers, not one misspelt. Read it as a shortlist to judge, not
a defect list.

Every absent symbol is then either **explained** or a **gap**:

- `parity-map.json` explains it — a deliberate rename, or something a character
  grid cannot express.
- `baseline.json` lists it — known, accepted, not yet classified.
- Otherwise it is reported, and `--check` fails.

An explanation is inherited by everything inside it: explaining
`AccessibilityRotor` also explains `AccessibilityRotor.Body`. Without that, the
map would need an entry for every member of every type nobody is implementing,
and a new one each time Apple adds a property.

## The curated map

`parity-map.json` is the human half, and the only part that can be wrong in a
way the tool cannot see. Three sections:

| Section | Means | Requires |
|---|---|---|
| `renamed` | the capability exists under another name | `tuikit`: that name. The tool checks it still exists |
| `notImplemented` | deliberately absent | `why`: what a **character grid** cannot express |
| `families` | glob patterns sharing one reason | `match`, `why` |

A `why` that just says the API sounds graphical is not good enough. A terminal
has colour, focus, selection, scrolling, menus, gradients and images; what it
does not have is sub-cell geometry, GPU compositing, pointer hover on most
hosts, and an assistive-technology stack. Say which.

**The map is audited back.** `--stale` reports an entry whose SwiftUI symbol no
longer exists, a rename whose TUI replacement has gone, and — most usefully —
a `notImplemented` entry for something TUI now implements. A map that is
never wrong is a map nobody is reading.

## The baseline

`baseline.json` is the accepted gap list, so `--check` fails on *drift* rather
than on the standing difference between a terminal framework and SwiftUI. When
you close a gap, the tool tells you the baseline is stale and `--accept`
re-records it. When you add API that SwiftUI does not have, nothing happens —
this measures what SwiftUI has and TUI lacks, not the reverse. TUI's own
vocabulary is not a defect.

Seeded 2026-08-15 from an audit of all 650 differences at the time, each
adversarially re-checked. Roughly four in five "missing" findings turned out to
be a rename or something inexpressible, which is the ratio to expect.

## Behaviour

This tool proves two frameworks use the same words. It cannot prove they mean
the same thing — `padding` existing on both says nothing about whether either
inserts the same space. Three things would, in increasing order of cost:

1. **A compile corpus — now seeded.** `CompileCorpus.swift` is SwiftUI source
   that must compile against TUI; `compile_corpus.sh` type-checks it and
   nothing else (a clean exit IS the assertion), with warnings as errors, as
   SwiftUI compiles it without one. It catches what the symbol
   diff cannot, in both directions: a symbol reported MISSING that in fact
   compiles because of added optional arguments, and one reported PRESENT that
   does not, because only the labels matched. Mutation-checked — deleting the
   default on `fixedSize(horizontal:)` makes it fail. CI runs it on the lane
   that checks the API baseline (since 2026-11-10), and it is a corpus of the
   calls that could plausibly break rather than an inventory of every symbol. `UnavailableCorpus.swift` is its other half:
   SwiftUI source that TUI refuses, each line stating the error it must get, under
   the compiler's `-verify` mode. Those errors come from the stubs in the files
   named `*+SwiftUIUnavailable.swift`, which this tool never sees, because it
   drops what is unavailable. `CompileCorpusConcurrency.swift` checks what
   the symbol diff cannot see at all, the isolation and `Sendable` shape of the
   protocols an app conforms to (a style holding a non-`Sendable` model, say),
   in the Swift 6 language mode, where a mismatch is an error, and again with
   `-default-isolation MainActor`. `CompileCorpusHandlerValues.swift` hands a
   closure VALUE (`let action: () -> Void`, or a `@MainActor` type's own method,
   as in `Button("Duplicate", action: duplicate)`) to the handlers that take a
   main-actor closure, `Button`'s action and `.onHover`'s among them, in both
   language modes and with main-actor default isolation, with warnings as
   errors, as far as SIL, where region isolation's diagnostics are made: SwiftUI
   accepts every line without a word, because its parameter type is not
   `Sendable`. So a new warning on any of its lines, in any mode, fails the
   corpus. It also gives each a closure LITERAL that uses main-actor state
   from a nonisolated function, which must still compile.
2. **Differential rendering.** Compile the *same* snippet against both, render
   SwiftUI headlessly (`NSHostingView` + `cacheDisplay`, which
   `Documentation/SwiftUI parity/SwiftUI compatibility guide.md` already cites for label metrics) and
   TUI into a `FrameBuffer`, then compare *structural* facts rather than
   pixels: relative order, which things share a left edge, where text wraps,
   what is clipped. Pixels will never match; "these three labels line up" should.
3. **Behavioural scenarios.** The interaction rules — what Space does versus
   Return, where focus goes on Tab, what Escape closes — have no SwiftUI oracle
   that runs headlessly. Those stay in the test suite and the PTY probes under
   `Tools/Smoke/`, written against the documented intent.

Layer 1 has begun, and the reason to grow it stands: it is deterministic, it
needs no SwiftUI runtime, and it fails loudly on exactly the drift the symbol
diff is blind to. Layer 2 remains the next real build.

## SwiftUI's deprecations that TUI still has

`api_parity.py --deprecated` lists the declarations SwiftUI deprecates on
macOS that TUI still implements, exactly or by a call that compiles
against a TUI overload with more defaulted parameters. The comparison
above drops deprecated symbols from both sides, so these are otherwise
invisible: the 2026-10-12 audit (decisions [21]) found nine that way. Each
line says how SwiftUI deprecates it — a version, `unconditionally`, or `soft`
(`deprecated: 100000.0`, which warns nobody yet) — and whether a live SwiftUI
overload shares its key, where only the two declarations, printed beside each
other, say which overload TUI has (TUI's `onDrop(of: [UTType], …)` is
the live form; SwiftUI's `[String]` form is the deprecated one). It is a
report and fails nothing. CI prints it on the macOS 27 lane, against the
newest SDK; on Xcode 26.3's SDK (2026-10-19) it lists 23.
