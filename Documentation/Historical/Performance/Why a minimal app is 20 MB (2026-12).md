# Why a minimal app is 20 MB (2026-12)

fun's DESIGN.md ("Binary size", 2026-12-20) found that a minimal fun app, TUI and ArcadeKit's scores panel in a
window, links to 20.04 MB stripped in a macOS release build, that TUI is 18.3 of fun's 24.5 MB, and that dead
stripping removes almost nothing from TUI. The owner wants an app to pay for what it uses (A52, à la carte). This
measures why, on today's tree, and prices what would change it. It follows
[Binary size](<../Module split, compile time and binary size/Binary size.md>) (the SIZE3 study of 2026-10-10 and the
lanes after it), whose mechanisms still hold; what is new is how much bigger the same mechanisms have made a hello
world, and what keeps it there.

**Nothing here is a decision.** The options at the end are for the owner to weigh (runtime, then bytes, then compile
time).

## In short

- **A hello world is 19.09 MB on the `TUI` product, 12.96 MB on `TUIApp` alone.** Stripped, release, Xcode's Swift
  6.2.4, at 6ce4d039d. fun's 20.04 MB is this plus ArcadeKit. Importing `TUIApp` while depending on `TUI` changes
  nothing (8 bytes): the product in `dependencies:` decides what is linked, never the `import`.
- **It has doubled since October.** The same hello world on `TUI` was 9.76 MB on 2026-10-11 (Xcode's 6.2.4, trait on),
  and on `TUIApp` 9.06 MB on 2026-10-31. The Swift under `Sources/` (Stress and Example aside) grew from 301k to 526k
  lines over the same time. An app's size tracks the size of the modules it links, nearly one for one.
- **It is code.** 81% of the live bytes are `__text`; all the Swift metadata sections together are 0.95 MB.
- **Dead stripping works, but almost everything is reachable.** With the default traits it removes 2.2 MB (10.4%);
  without `DeadStripUnusedAPI` it removes 0.2 MB (0.9%). The roots are the conformance records: every
  `X: View` record in `__swift5_proto` is kept unconditionally, and it keeps its witness table, which keeps `body`,
  which keeps the private `_XCore` and its renderer. So every view of every linked module is live, used or not.
- **So the unit an app can leave out is the module.** Within a linked module, an app pays for everything. TUIFoundation
  alone is 7.2–7.4 MB in either hello (55% of the `TUIApp` one).
- **The big levers:** depend on `TUIApp` and the products you use (−32%); `-Osize` (−15%, but slower frames); full
  LTO with conditional records (−15 to −18%, not buildable with `swift build`); `-deduplicate` (−6%). On TUI's
  side: TUIApp's own dependencies on TUIPresentation, TUIPickers and TUIForms (0.89 MB in every app), and splitting
  TUIFoundation.

## Method

A scratch package outside the repository (deleted afterwards) depended by path on a worktree of TUI at 6ce4d039d, with
three executables, each `WindowGroup { Text("hi") }` and nothing else:

| Executable | Product it depends on | Import |
|---|---|---|
| HelloTUI | `TUI` | `import TUI` |
| HelloApp | `TUIApp` | `import TUIApp` |
| HelloTUIImportApp | `TUI` | `import TUIApp` |

`swift build -c release` with Xcode 26.3's Swift 6.2.4 (the compiler fun measured with) and SwiftPM's native build
system, through `slot.py`, each variant a clean build into its own scratch path, under a guard on compiler RSS and time
(peak 3.2 GB per process, 2–4 min per build). Then `strip`, as an installed binary would be. Link-only variants re-ran
SwiftPM's own link line from `release.yaml` with flags added (`-map`, `-why_live`, `-deduplicate`, no
`-dead_strip`). The binaries with an entry in the last column of the table below were started in an 80×24 PTY for 2.5 s and checked for `hi` on the screen.

The map names each atom's object file, `…/<Module>.build/<File>.swift.o`, so bytes are attributed to modules and
source files. "Live" below counts atoms the map lists (`__bss`, zero-fill, is in "data" there but not in the file);
"stripped" is the file's size.

## Measurements

Stripped bytes. Change is against the default row of the same column.

| Build | HelloTUI | change | HelloApp | change | draws `hi` |
|---|--:|--:|--:|--:|---|
| as built (unstripped) | 33,369,112 | | 22,659,512 | | |
| **default: release, both default traits, `strip`** | **19,093,240** | | **12,963,176** | | yes |
| HelloTUIImportApp (product `TUI`, `import TUIApp`) | 19,093,248 | 0.0% | | | yes |
| link without `-dead_strip` | 21,309,056 | +11.6% | 14,662,336 | +13.1% | |
| `traits: []` (no `-internalize-at-link`, no unexport list) | 22,340,144 | +17.0% | 15,607,280 | +20.4% | |
| `traits: []`, link without `-dead_strip` | 22,541,352 | +18.1% | 15,640,872 | +20.7% | |
| `traits: []` + `-Xlinker -no_exported_symbols` | 21,082,704 | +10.4% | 14,606,464 | +12.7% | |
| `-Xswiftc -Xfrontend -Xswiftc -conditional-runtime-records` | 19,093,224 | 0.0% | 12,963,160 | 0.0% | yes |
| `-Xswiftc -Xfrontend -Xswiftc -disable-reflection-metadata` | 18,327,560 | −4.0% | 12,429,976 | −4.1% | yes (no `@State` in it) |
| `-Xswiftc -Osize` | 16,182,216 | −15.2% | 10,896,952 | −15.9% | yes |
| `-Xlinker -deduplicate` | 17,890,976 | −6.3% | 12,116,448 | −6.5% | |
| full LTO + `-conditional-runtime-records` (harness, see below) | 16,260,176 | −14.8% | 10,654,832 | −17.8% | yes |
| TUI's modules linked as static archives (emulated) | 15,748,704 | −17.5% | 12,541,600 | −3.3% | **no: exits at once** |
| `-enable-library-evolution` | skipped (crashes the compiler on TUICore, SIZE3) | | | | |

Notes on the rows:

- **`-dead_strip` is in effect.** SwiftPM's link line has it, and taking it out costs 2.2 MB (HelloTUI). With the
  traits off it is worth only 0.2 MB: Swift marks every public symbol "no dead strip", so it is
  `DeadStripUnusedAPI` that gives the linker anything to remove.
- **`-conditional-runtime-records` does nothing without LTO** (16 bytes). It hangs each record on a condition that
  only LLVM's whole-program dead-code pass reads; ld64 keeps every record either way.
- **Full LTO** cannot be built with `swift build` on 6.2.4: with `-Xswiftc -lto=llvm-full` each module's driver
  writes its bitcode under the source file's basename into the current directory (2,093 `.bc` files over the scratch
  package, colliding where two modules share a file name), and the link, which lists `.o` files, fails. The row was
  built by re-running SwiftPM's own compile lines one module at a time (`-num-threads 0 -o <Module>.bc -lto=llvm-full
  -Xfrontend -conditional-runtime-records`, with the default traits' `-internalize-at-link`) and its link line with
  the bitcode and `-lto=llvm-full`. TUIFoundation's job took 86 s; the links 45 s (HelloApp) and 68 s (HelloTUI), at about 2.5 GB. Conditional records leave much in place: TUITextInput still has 0.92 MB of live symbols in HelloTUI, against 1.13 MB without LTO (SIZE3 traced why: the compiler keeps closure-capture, builtin and multi-payload-enum descriptors as unconditional roots, and they name the leaf types).
- **Static archives.** SwiftPM hands the linker every object file of every module in the product's closure, so every
  object's conformance records are roots. Linked from per-module `.a` archives instead, ld loads an object only when
  something already loaded needs one of its symbols: HelloTUI drops 3.3 MB. But both hellos then print their terminal
  probes and exit with status 0 without drawing: TUI finds conformances at run time (635 `as?` casts in its modules,
  `Renderable`, `Layoutable` and others) that nothing references statically, and an object no one references takes
  its conformances with it. Not an option, and SwiftPM, not TUI, chooses the link form anyway.
- **`-disable-reflection-metadata`** still draws a hello, which has no `@State`; SIZE3 found it makes `@State` and
  `@Environment` silently never bind (TUI finds them through reflection, `RuntimeFields.swift`).

Against October: SIZE3's figures for the same hello on `TUI` were 11,476,208 without the trait and 9,764,816 with it
(Xcode's 6.2.4, 2026-10-11); today they are 22,340,144 and 19,093,240. The trait's share is the same (−15% then,
−14.5% now). `TUIApp`'s hello was 8,742,344, then 9,059,544 when TUIApp began linking TUIPresentation (2026-10-31),
and is 12,963,176 now, with TUIForms and TUIPickers linked for the settings panel since 2026-11-08.

## Where the bytes are

Live bytes by module, from the default link's map (HelloTUI; "dead" is what the linker removed from the module):

| Module | Live | Share | Code | Swift metadata | Dead | In HelloApp |
|---|--:|--:|--:|--:|--:|--:|
| TUIFoundation | 7,425,335 | 39.0% | 6,044,704 | 369,660 | 1,258,826 | 7,164,548 |
| TUIView | 1,374,603 | 7.2% | 1,135,148 | 75,737 | 209,231 | 1,355,856 |
| TUITextInput | 1,129,260 | 5.9% | 998,688 | 42,106 | 179,830 | — |
| TUIApp | 1,033,421 | 5.4% | 835,344 | 59,227 | 126,783 | 1,027,535 |
| TUICore | 836,075 | 4.4% | 729,620 | 26,760 | 139,631 | 821,565 |
| TUILists | 810,905 | 4.3% | 682,188 | 38,655 | 167,293 | — |
| TUIFilePanels | 612,610 | 3.2% | 519,964 | 35,104 | 103,384 | — |
| TUITables | 608,215 | 3.2% | 520,504 | 30,798 | 197,958 | — |
| TUIStrings | 519,951 | 2.7% | 280,412 | 21,533 | 70,723 | 516,532 |
| TUIChrome | 513,276 | 2.7% | 430,448 | 21,967 | 84,498 | 513,291 |
| TUINavigation | 390,881 | 2.1% | 313,272 | 21,397 | 85,426 | — |
| TUIStyling | 383,138 | 2.0% | 316,064 | 15,088 | 64,992 | 352,643 |
| TUIPresentation | 337,736 | 1.8% | 261,740 | 20,442 | 103,282 | 336,823 |
| TUIPickers | 330,247 | 1.7% | 277,600 | 15,574 | 61,969 | 329,437 |
| TUITabs | 321,019 | 1.7% | 261,580 | 19,064 | 109,878 | — |
| TUINumericControls | 314,430 | 1.7% | 265,156 | 15,442 | 116,551 | — |
| TUIImage | 312,591 | 1.6% | 248,220 | 10,103 | 48,290 | — |
| TUIForms | 221,479 | 1.2% | 173,264 | 18,543 | 29,091 | 222,859 |
| TUIColorPicker | 214,576 | 1.1% | 165,692 | 17,196 | 30,240 | — |
| TUIBitmaps | 201,069 | 1.1% | 165,168 | 11,654 | 72,865 | — |
| TUIEffects | 187,892 | 1.0% | 142,060 | 13,482 | 46,002 | — |
| TUITerminalHost | 171,345 | 0.9% | 122,948 | 7,223 | 53,414 | 169,089 |
| TUICommands | 163,600 | 0.9% | 133,616 | 10,982 | 43,394 | — |
| nine more TUI modules | 423,978 | 2.2% | | | | — |
| unwind info (linker) | 152,340 | 0.8% | | | | 101,680 |
| CSTBImage (the C picture decoders) | 80 | 0.0% | | | 105,086 | — |
| the app's own code | 1,640 | 0.0% | | | | 1,640 |

What the numbers say:

- **The C decoder is the one thing dead stripping removes whole** (105 KB, 80 bytes left): C has no conformance
  records. The Swift picture code (TUIImage's `ASCIIConverter` and decoders, 313 KB; TUIBitmaps, 201 KB) stays,
  because their types conform to `View` and friends.
- **Modules a `Text` app has no use for are 5.7 MB of HelloTUI**, all there through the umbrella product: the text
  editor and fields (TUITextInput 1.13 MB, of which `TextEditor*.swift` 435 KB), List (0.81 MB), the file panels
  (0.61 MB), Table (0.61 MB), navigation (0.39 MB), tabs, numeric controls, `TUIImage`, ColorPicker, bitmaps,
  effects, commands and the rest.
- **Within TUIApp's closure, 0.89 MB is TUIPresentation, TUIPickers and TUIForms**, which TUIApp links for the quit
  alert (`QuitConfirmation.swift`), the F2 settings panel (`SettingsPanel+Views.swift`, `SettingsPanel+Tabs.swift`),
  the display choices (`DisplayChoices.swift`) and two panels (`KeyboardShortcutOverlay.swift`, `OutputPanel.swift`).
  Every view in those three modules comes with them: `GraphicalDatePickerStyle` alone is 41 KB of every app.
- **TUIFoundation is 7.2 MB of HelloApp**, by directory: `Views` 2.90 MB, `Modifiers` 0.87, `Rendering` 0.81, `App`
  0.58, `Focus` 0.35, `Environment` 0.25, `Styles` 0.24, the rest under 0.2 each. The single largest object is
  `Layout.swift`, 511 KB: `_LayoutCore` drives its flow lines through `VStack`'s lazy windowing, and the compiler
  specialised the whole of `_VStackCore`'s windowing twice (for `ForEach<[LayoutLineRun], Int, _FlowLine>` and
  `ForEach<LazyMapSequence<Range<Int>, LayoutLine>, LayoutLineKey, _LayoutLine>`), 491 KB in every app whether it
  has a custom `Layout` or not. The menu engine is 148 KB, `Spinner` 18 KB.
- **Generic specialisations are 27% of the Swift code** in HelloTUI (4.65 of 17.35 MB of Swift symbols): the largest
  are the standard library's `Dictionary` storage, 574 KB in 1,551 copies, and `_VStackCore`, 491 KB.
- **The inline Markdown parser is needed:** `Text("hi")` takes a `LocalizedStringKey`, whose text is Markdown, as in
  SwiftUI. It is 76 KB (TUIStrings) plus 40 KB (`Text+Markdown.swift`).

## What keeps the code alive

`-Xlinker -why_live` on four symbols a hello world never runs. Each chain ends at a conformance record
(`l_…Hc`, in `__swift5_proto`), which the compiler emits as a no-dead-strip root:

- `_TextEditorCore.renderToBuffer` ← `_TextEditorCore: View`'s `_renderSelf` witness ← its witness table ←
  `TextEditor.body` ← `TextEditor: View`'s `body` witness ← its witness table ← its conformance descriptor ← **the
  `TextEditor: View` record**. A second chain runs through `_TextEditorCore: Renderable` and `: Layoutable`.
- `_TableCore.renderToBuffer` ← `measuredSizeThatFits` ← `_TableCore: Layoutable` ← `_TableCore: View`'s witness
  table ← `Table.body` ← **the `Table: View` record**.
- `GraphicalDatePickerStyle.makeBody` ← its `DatePickerStyle` witness table ← **the `GraphicalDatePickerStyle:
  BuiltInDatePickerStyle` record** (in HelloApp, through TUIApp's link of TUIPickers).
- `_VStackCore.renderUniformSeekWindow` specialised for `_FlowLine` ← `renderWindow` ← `_VStackCore.renderToBuffer`
  ← `_LayoutCore.renderToBuffer` ← **the `_LayoutCore: Renderable` and `: View` records**.

So the candidates in the brief, one by one:

| Candidate | Verdict |
|---|---|
| Protocol conformance records (`__swift5_proto`) | **The cause.** 6,353 records in HelloTUI, each a root that keeps its witness table and everything that reaches. |
| Type records and reflection metadata (`__swift5_types`, `__swift5_fieldmd`, `__swift5_reflstr`) | Small (4,051 type records; the metadata sections 0.95 MB together). `-disable-reflection-metadata` saves 0.77 MB and breaks `@State`. SIZE3 found the closure-capture, builtin and multi-payload-enum descriptors to be roots even under conditional records. |
| `@_exported` imports | No effect on bytes: `import TUIApp` with the `TUI` product links what `TUI` links. Re-exports decide names, products decide linking. |
| The umbrella `TUI` importing every module | Through its product, yes: 6.13 MB of HelloTUI is the modules `TUIApp` does not link. |
| Static registries | None found that keep code alive: the registries in TUI (focus, shortcuts, matched geometry, palettes) are per-app objects, and no `@_section`/`@used` tables exist. |
| `#if` default traits | The two default traits shrink the app (−14.5%); nothing else is compiled in by a trait. |
| Is `-dead_strip` in effect? | Yes, on SwiftPM's link line; it removes 2.2 MB, 0.2 MB without `DeadStripUnusedAPI`. |
| SwiftPM linking every object file | Makes every object's records roots; archives would drop 3.3 MB but break TUI (above). |

## Options

Ranked by saving within each group. Savings are for these hellos; an app that uses a module keeps that module's bytes
whatever it does.

### What an app can do today, with no change to TUI

| # | Option | HelloTUI | HelloApp | Costs |
|--:|---|--:|--:|---|
| 1 | Depend on `TUIApp` and the products the app uses, not `TUI` | −6.13 MB (−32.1%) | — | A product per module used in `Package.swift` (the *Choosing Products* article). A library such as fun's ArcadeKit should do it too: one target in the graph on `TUI` gives the app everything. |
| 2 | Full LTO + `-conditional-runtime-records` | −2.83 MB (−14.8%) | −2.31 MB (−17.8%) | Not buildable with `swift build -c release` on 6.2.4 (bitcode lost); hidden, experimental frontend flag with an open crash report (swift#65021); a 45 s+ link that re-optimises TUI in every app build; no run-time A/B. Not a recommendation today. |
| 3 | `-Xswiftc -Osize` | −2.91 MB (−15.2%) | −2.07 MB (−15.9%) | +4.5% to +20.5% CPU a frame (SIZE3's A/B, before the split; not re-measured). Runtime comes first, so no. |
| 4 | `-Xlinker -deduplicate` | −1.20 MB (−6.3%) | −0.85 MB (−6.5%) | Already in *Shipping Size*: key paths and closures with identical code compare equal. Xcode Release builds already do it. |
| — | `-disable-reflection-metadata` | −0.77 MB | −0.53 MB | Breaks `@State` and `@Environment`. No. |
| — | `-conditional-runtime-records` without LTO | 0 | 0 | Does nothing. |

Options 1 and 4 stack: HelloApp with `-deduplicate` is 12,116,448, −36.5% against HelloTUI's default.

### What TUI could change

| # | Option | Saving | Costs and risks | Confidence |
|--:|---|--:|---|---|
| A | **Cut TUIApp's links to TUIPresentation, TUIPickers and TUIForms**: draw the quit alert, the settings panel, the display choices and the two panels from TUIFoundation alone, or reach them through a hook a module above TUIApp fills | up to 0.89 MB of every `TUIApp` app (−6.9%), less whatever TUIFoundation code they would need instead | The owner ruled every app has the F2 settings panel (2026-11-08), so the panel must stay; this asks only what it is built from. Redrawing a `Form` and `Picker`s by hand is duplicated UI; a hook keeps the panel only for apps on the umbrella or a product that fills it. | measured (the three modules' live bytes) |
| B | **Carve more modules out of TUIFoundation** (7.2 MB, 55% of a `TUIApp` app): the candidates by live bytes are the custom `Layout` engine (0.51 MB), the menu engine (0.15 MB), drag and drop, tooltips, gestures, the glass and mesh effects, the less common views | each carved module's live bytes, for every app that does not use it; a module's bytes add up the same in every link (SIZE3, measured) | The split's costs again: cross-module generics (the 2026-10 split came out between −4.4% and +0.6% a frame against the unsplit tree), a longer product list for app authors, and the upward-dependency rule (`Text`, stacks and `ScrollView` use much of `Rendering` and `Focus`, so most of it stays). A census of which TUIFoundation files a hello actually needs would size it first. | estimate |
| C | **Stop `_LayoutCore` re-specialising `_VStackCore`'s windowing** (for example, give its flow lines one non-generic child type, or call the stack through an unspecialised entry) | about 0.49 MB of every app (−2.6% HelloTUI, −3.8% HelloApp). **Done 2026-12-21, measured:** HelloApp 12,996,096 → 12,499,920 bytes stripped at 846207109 (−496,176, −3.8%); `Layout.swift`'s live bytes 509,367 → 21,384 in the map, TUIFoundation's 7,165,360 → 6,685,017 | `windowedFlow` and `windowedLines` hand the stack back as `any Layoutable` from a function never inlined, so it is measured and drawn by `_VStackCore`'s generic code, the copy every app's `VStack` already runs. A/B (release `Stress`, Xcode's 6.2.4): the windowed paths, `app-shapes/flow-10k` −0.3% [−1.5, +1.0] and `grid-lazy-wheel` −1.2% [−3.2, +1.8], 20 reps, and `customlayout`, `chat-layout`, `layout-list`, the grid, lazy and window cases (warm, and the grid and lazy ones cold) all indistinguishable (cold `grid-buttons-timeline` +2.0% [+0.8, +5.4] once, −0.1% [−0.9, +1.1] at 20 reps). The full default sweep, 10 reps under other lanes' load, called `table-api` +5.3% [+0.8, +8.6] and `framedcolumns` +8.6% [+3.0, +16.3] slower, neither of which draws a windowed layout; at 30 reps with another seed they were −0.4% [−0.7, +0.1] and +0.0% [+0.0, +0.9], and the other 34 indistinguishable or faster. | measured |
| D | **Make records conditional without LTO** | up to the LTO row's saving | Needs the toolchain: ld64 would have to read Swift's record conditions, or SwiftPM link archives with TUI telling the linker which conformances it casts to. Upstream work, not TUI's. | — |
| E | **Fewer `Dictionary` specialisations** (574 KB of HelloTUI in 1,551 copies) | unknown; `-deduplicate` already folds identical ones | Each is a hashed map keyed by a different type on some path; collapsing them means a common key type or `AnyHashable`, with a run-time cost on hot paths. A survey before any change. | measured bytes; saving unknown |

### Recommendations and questions for the owner

1. **SIZE-1220-1 (TUIApp's closure).** Every app pays 0.89 MB (6.9% of the smallest) for TUIPresentation,
   TUIPickers and TUIForms, which TUIApp links for its quit alert and the F2 settings panel. Keep it (a), rebuild
   those on TUIFoundation alone (b), or move them behind a hook filled by a module above TUIApp, so an app on
   `TUIApp` alone gets a plainer panel (c)?
2. **SIZE-1220-2 (TUIFoundation).** Measure which of TUIFoundation's 859 files a hello world needs, as the basis for
   carving more of it out (option B)? It is the only lever of more than a megabyte left on TUI's side, and the most
   expensive. **Ruled (a), measured 2026-12-21:**
   [What TUIFoundation's hello world needs](<What TUIFoundation's hello world needs (2026-12).md>) maps the 3.9 MB a
   hello needs of it and prices the splits (the best four, about 0.8 MB together).
3. **SIZE-1220-3 (`_LayoutCore`).** Try option C behind an A/B? 0.49 MB in every app for a local change.
4. **Docs.** *Choosing Products* says a `TUIApp` hello is "about 40% smaller"; today it is 32%. fun could take
   option 1 for ArcadeKit and its games (its own repository, its own call).
5. **Not recommended:** `-Osize` (runtime), `-disable-reflection-metadata` (correctness), archives (correctness),
   LTO (not buildable with `swift build`; experimental).

## Reproducing

The scratch package, builds and scripts were deleted after the measurements. To redo: a package with the three
executables above, depending on TUI by path; `swift build -c release` with Xcode's toolchain; `strip`; SwiftPM's link
line from `.build/release.yaml` (`"C.<Exe>-arm64-apple-macosx15.0-release.exe"`) re-run with `-Xlinker -map -Xlinker
<file>` or `-Xlinker -why_live -Xlinker <symbol>`; attribute the map's `# Symbols:` by the `<Module>.build/` of each
atom's object file and by the `# Sections:` range its address falls in.
