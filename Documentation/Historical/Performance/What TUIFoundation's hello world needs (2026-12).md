# What TUIFoundation's hello world needs (2026-12)

[Why a minimal app is 20 MB](<Why a minimal app is 20 MB (2026-12).md>) found that TUIFoundation is over half of a
hello world on `TUIApp` alone, and that a module is the smallest thing an app can leave out: every `View` conformance
record in a linked module is a root, so every view in it is live, used or not. The owner ruled (SIZE-1220-2 (a),
2026-12-21): "Measure first, then decide. A lane maps what a hello world needs and prices each split it could make
(bytes saved, compile time, any runtime cost), as a doc." This is that map and those prices.

**Nothing here is a decision.** The splits at the end are for the owner to weigh (runtime, then bytes, then compile
time). No code changed.

## In short

- **The hello is 12,483,504 bytes stripped** (`WindowGroup { Text("hi") }` on `TUIApp`, release, Xcode's Swift
  6.2.4, at 05de06f84), and TUIFoundation is **6.42 MB of its live bytes** (53.8%).
- **The hello needs about 3.9 MB of TUIFoundation.** The other 2.5 MB is there only because conformance records keep
  it: shapes, `Canvas`, glass and materials, custom `Layout`, gestures, drag and drop, sections, and a long tail of
  modifiers and views that the hello, and everything `TUIApp` draws for it, never reach.
- **Almost none of it can move as it stands.** The 2.5 MB is spread over 758 of TUIFoundation's 859 files, and
  every area of any size is named by code that stays. The largest set of whole files nothing staying refers to is
  0.12–0.16 MB. Each split below needs a refactor first: a few core helpers moved out of the area, or a hook.
- **The four splits worth having save about 0.75–0.85 MB together** (6–7% of the hello): drawing (shapes, `Canvas`,
  glass, materials) 0.36–0.40 MB, custom `Layout` 0.17–0.19, gestures 0.13–0.14, drag and drop modifiers 0.10–0.11.
  Each takes 2.6–7.7% of TUIFoundation's source with it, so a hello's clean build loses 2–7 s each (estimated).
- **For comparison:** SIZE-1220-1 (c), TUIApp no longer linking TUIPresentation, TUIPickers and TUIForms, is 0.89 MB
  on its own; and if the linker honoured conditional conformance records (the study's option D), a hello would need
  8.15 MB of its 11.94 MB of live bytes, a third less, with no split at all.

## Method

A scratch package in this lane's worktree, depending by path on the worktree at 05de06f84, with one executable:
`import TUIApp` and `WindowGroup { Text("hi") }`, on the `TUIApp` product alone. `swift build -c release` with Xcode
26.3's Swift 6.2.4 and SwiftPM's native build system, the default traits on, through `slot.py` (227 s clean, under
other lanes' load); `strip`. SwiftPM's link line from `release.yaml` re-run with `-Xlinker -map`.

**The reference graph.** A small Mach-O reader read the link's 1,550 object files: every atom (a symbol's bytes, as
ld64 splits a section), every relocation as an edge between atoms, and ld64's roots (`_main`, sections and symbols
marked no-dead-strip). Its reachability from those roots reproduces ld64's dead stripping: 6,419,754 live bytes in
TUIFoundation against the map's 6,421,885 (0.03%), and within 3% for every other module. Three ways of asking it:

- **linked:** ld64's own rule: every conformance record a root. This is the binary as built.
- **conditional:** what LLVM's conditional runtime records would keep: a conformance record lives only if its
  type's descriptor is reached (and its protocol's, where that is in the link), and type records, field descriptors
  and other reflection metadata live only when something reaches them. Iterated to a fixed point.
- **needed:** as conditional, but a type's field descriptor does not keep its fields' types alive. This is the
  estimate of what a hello needs: the code its `main`, the run loop and everything `TUIApp` can draw (the F2 settings
  panel, the quit alert, the output panel) can reach, and the conformances of the types that code can make.

**Feature areas.** TUIFoundation's files grouped by a pattern list into 31 areas (shapes, gestures, sections, …). For
each: its linked and needed bytes; the **saving** if its unneeded atoms left the link, by rerunning the linked graph
without them (so bytes elsewhere reached only through the area go too: stdlib specialisations, merged helpers); and
its **coupling**, the code that stays and refers to it.

**Checks against the real linker.** For nine areas, the area's object files were removed from the real link and
their external symbols replaced by 8-byte stubs, so the link completes (the binary is for measuring, not running).
The stripped binary shrank by 65–102% of the live bytes the graph predicted for the same files, 83–94% for the
four splits recommended (a stub costs bytes; the file is padded to pages; symbols go with `strip`): read the graph's
figures below as about 10% above stripped bytes. The "whole files" column of the table is
this measurement; it includes each area's needed residue, which a real split would keep, so it is an upper bound.

**Coupling measured by type-checking.** TUIFoundation type-checked whole-module (`swiftc -typecheck -wmo`, 8–14 s)
without each area's files: the errors are the references a move must cut. Only TUIFoundation itself; the modules
above it that the hello links were counted from source (top-level type names in code, comments and strings removed).

**Compile time.** TUIFoundation's own release job, re-run from `release.yaml`: 92.5 s and 84.4 s wall, 2.7 GB peak,
at a load of about 13 on 14 cores. It is on the critical path of every clean build. A split's effect on it is
estimated in proportion to the lines it moves; no split was built.

## Where the bytes are

TUIFoundation's live bytes by folder, as linked and as needed:

| Folder | Linked | Needed | Not needed |
|---|--:|--:|--:|
| `Views` | 2,329,559 | 1,433,289 | 896,270 |
| `Modifiers` | 819,625 | 268,342 | 551,283 |
| `Rendering` | 801,140 | 630,348 | 170,792 |
| `App` | 577,771 | 496,079 | 81,692 |
| `Focus` | 340,585 | 281,298 | 59,287 |
| `Environment` | 234,527 | 147,044 | 87,483 |
| `Styles` | 225,856 | 161,732 | 64,124 |
| `Styling` | 162,311 | 38,457 | 123,854 |
| `Shapes` | 134,911 | 858 | 134,053 |
| `Input` | 120,226 | 88,120 | 32,106 |
| `Gestures` | 117,089 | 11,188 | 105,901 |
| the other 13 | 556,154 | 357,404 | 198,750 |
| **TUIFoundation** | **6,419,754** | **3,914,159** | **2,505,595** |

And by kind of symbol. The records themselves are tiny; what they keep is not:

| Kind | Linked | Needed | Not needed |
|---|--:|--:|--:|
| ordinary code | 2,692,888 | 1,895,312 | 797,576 |
| generic specialisations | 928,164 | 772,868 | 155,296 |
| value witnesses and outlined copies | 773,634 | 403,599 | 370,035 |
| protocol witness thunks | 728,495 | 268,223 | 460,272 |
| type metadata | 410,019 | 215,430 | 194,589 |
| type descriptors and reflection | 354,578 | 119,654 | 234,924 |
| witness tables | 107,653 | 29,824 | 77,829 |
| conformance descriptors | 82,638 | 18,500 | 64,138 |
| **conformance records** | **12,664** | 2,112 | 10,552 |
| other data | 329,021 | 188,637 | 140,384 |

Across the whole hello: 11.94 MB live as linked, 8.15 MB under conditional records, 7.82 MB needed. The study's full
LTO build with conditional records got a stripped hello from 12.96 to 10.65 MB, much less than that: LLVM still keeps
closure-capture, builtin and multi-payload-enum descriptors as roots, and they name the leaf types.

## What keeps each area alive

As linked, every chain the graph finds starts at a conformance record, as `-why_live` showed in the study:

- `_ShapeCore.renderToBuffer` ← its `Renderable` witness ← its witness table ← its conformance descriptor ← **the
  `_ShapeCore: Renderable` record**. `_SectionCore` and `_LayoutCore` are kept the same way.
- `TapGesture`'s body ← its `Gesture` witness ← **the `TapGesture: Gesture` record**.
- Drag and drop is the exception: `AppRunner.runLoop()` → `InputHandler.handle` → `InputHandler.dispatchKey` →
  `DragAndDropSession`. The run loop drives a drag session in every app.

What the hello needs of each area, and why (the needed edges from code that stays):

- **Shapes** (10.6 KB needed of 271 KB): not shapes, but helpers that live in shape files: `FrameBuffer.
  contentShapeRuns` and `HitTestRegion.cut`, which `Button`, `ControlLabel`, the context menu and the scroll
  indicators use for hit regions; `ShapeCells.buffer()`, which `Text`'s renderer draws through; `FrameBuffer.clearing`.
- **Glass and materials** (45 KB of 145 KB): the shadow and frost rendering, which `BackgroundModifier`, the opacity
  blend and the modal veil use whatever the view; the `Material` environment keys.
- **Custom layout** (38 KB of 219 KB): the subview machinery (`Subview`, `SubviewMembers`, `ContainerValues`,
  `SectionParts`) that `Form`'s content extraction, `TUIApp`'s settings tabs and the output panel use, and
  `LayoutPull`, which `Form`'s column fills.
- **Gestures** (53 KB of 188 KB): the gesture arena and `MouseEventDispatcher`'s routing into it, which the run loop
  calls on every mouse event (`RenderLoop.driveTimedInput`, `MouseEventDispatcher.dispatch`). None of `Gestures/`.
- **Drag and drop** (81 KB of 193 KB): `DragAndDropSession`, which `InputHandler` asks on every key and press.
- **Sections** (38 KB of 225 KB): `FlattenedRowIDs` and `RowEditRestrictions`, which focus registration and the
  stacks use for every row.
- **Menus** (146 KB of 196 KB): the menu engine, which `Picker`'s menu, the toolbar's pull-downs and the context
  menu draw with. A hello needs it through TUIApp's pickers.

One more wrinkle: the compiler gathers a module's shared helpers (merged specialisations of `EnvironmentValues`'
subscript for each key, array buffers of each element type) into one object, here `KeysAfterFrame.swift.o` (77 KB of
a 143-line file). Its edges into every area are the areas' own helpers, not coupling, and were left out of the
coupling counts.

## The splits

Each row: the area, as a module above TUIFoundation that a hello does not link. **Saving** is the graph's estimate
with the needed residue left in TUIFoundation; **whole files** is the real link with the area's object files taken
out, residue and all. **Cut** is what a move must sever: type-check errors in TUIFoundation, then files in the modules
above it that the hello links (TUIChrome, TUIPresentation, TUIPickers, TUIForms, TUIApp) that name the area's types.
**Lines** is the share of TUIFoundation's 195,687 lines, and so of its 84–92 s job (estimate).

| # | Split | Saving | Whole files | Cut | Lines | Runtime at risk | Verdict |
|--:|---|--:|--:|---|--:|---|---|
| 1 | **Gestures**: `Gestures/` (the `Gesture` protocol, `TapGesture`, `DragGesture`, `LongPressGesture`, composites, `GestureState`, `.gesture`, `.onTapGesture`), `.onHover`, `.allowsHitTesting`. The arena stays. | 141 KB | 185 KB | 11 errors in 4 files (`MouseEventDispatcher`, `View+Events`, `OnMouseEventModifier`, `OpacityModifier`); in TUIChrome, the toolbar customisation panel's `.gesture` and the notification toast's `.onHover` (keep `.onHover` in TUIFoundation, or redo both on `onMouseEvent`) | 2.6% (−2 s) | Small: the arena stays in TUIFoundation, so mouse dispatch is unchanged; a recogniser's callbacks would cross a module, as an app's do already. A/B `drag`, `drag-choose`. | **Best ratio.** |
| 2 | **Drawing**: `Shapes/`, `Path`, the shape modifiers (`clipShape`, `contentShape`, `containerShape`, `mask`, `background(_:in:)`), `_ShapeCore` and its rasterisers, `Canvas` and `GraphicsContext`, glass (`glassEffect`, `GlassEffectContainer`), `Material`, shadow and blend-mode styles | 402 KB | 457 KB | 83 errors in 37 files, mostly `FrameBuffer` and `Paint` extensions that live in drawing files and are core (hit regions, shadows, frost, `ShapeCells`): move them first. `ButtonBorderShape: Shape` moves with `Shape`. Nothing above TUIFoundation names a drawing type | 7.7% (−7 s) | Medium: shape drawing and `Canvas` call TUIFoundation's buffers across a module (non-generic). Frost and shadows stay, so backgrounds, sheets and the veil are unchanged. A/B `app-shapes`, `canvas*`, `glass-panel`. | **Biggest; worth it.** |
| 3 | **Drag and drop modifiers**: `draggable`, `dropDestination`, `onDrag`/`onDrop`, `NSItemProvider` transfer, drag configuration, spring loading. The session stays. | 115 KB | 181 KB | 17 errors in 9 files, 11 of them naming `DragAndDropSession`, which stays; TUIApp, TUIChrome, TUIPresentation and TUIPickers name only the session | 2.8% (−2.5 s) | Small: the session the run loop drives stays. A/B `drag*`. | Good, pairs with 1. |
| 4 | **Custom layout**: the `Layout` protocol and `_LayoutCore`, `AnyLayout`, `HStackLayout`/`VStackLayout`/`ZStackLayout`, `ViewThatFits`, the flow layout | 186 KB | 196 KB | 328 errors in 68 files, but 196 of them are `Axis` (declared in `ViewThatFits.swift`) and 12 `SpacingPreferenceProviding` (in `Layout.swift`): move those and the subview machinery (`Subview`, `ContainerValues`, `SectionParts`, which `Form` and the settings panel use) first; what is left touches the stacks; and TUIChrome's `ToolbarItem` uses `ViewThatFits` (keep it, or redo the item) | 2.6% (−2 s) | Medium: `_LayoutCore` already reaches the stacks' windowing through `any Layoutable` (option C), so no new unspecialised path; the stacks' spacing preferences cross over. A/B `customlayout`, `flow-10k`, `chat-layout`, `layout-list`. | Worth it, after 1–3. |
| 5 | **Sections and list rows**: `Section`, row extraction, deferred and outlined rows, `DisclosureGroup`, swipe actions, `refreshable` | 201 KB | 208 KB | 60 errors in 24 files; TUIForms' `FormContentExtraction` and TUIApp's `KeyboardShortcutOverlay` name `Section`, so the hello would link it anyway | 2.9% | Medium-high: `List`, `Form`, `Picker` and menus all walk sections. | **Blocked** until SIZE-1220-1 (b) or (c), and the overlay. |
| 6 | **Link and live text**: `Link`, `HelpLink`, `SettingsLink`, `OpenURLAction`, `TimelineView`, date and timer text | 130 KB | 145 KB | 81 errors in 16 files, all in `Text` and `LocalizedStringKey`: live text is built into `Text` | 1.5% | High: `Text`'s hot paths. | No. |
| 7 | **Theme** and **storage** (`AppStorage`, `SceneStorage`) | 59 KB, 28 KB | 54 KB, 29 KB | The theme row's files hold `Font` too, which is core (36 errors); `Theme` alone is 27 KB. Storage: 1 error | 0.5% each | Small. | Too small for a product each (the owner: modules of 1% or less are overkill). |
| 8 | **Small leaves**: `Spinner`, `ContentUnavailableView`, sensory feedback, redaction, badges, `safeAreaInset` | 75 KB | 57 KB | 73 errors in 17 files (list rows' badges, `Text`'s redaction) | 1.3% | Small. | No coherent product. |

Together, 1–4 save **842 KB** by the graph (7.1% of the hello's live bytes); taking their 140 object files out of the
real link saves 977 KB stripped, including about 210 KB of residue that would stay. So: **about 0.75–0.85 MB**, 6–7%
of the hello, and about 16% of TUIFoundation's source (−14 s on its job, estimated). 1–8 together, sections included,
would be about 1.4 MB by the graph.

Every split costs the same things besides:

- **A product to list.** An app on à-la-carte products that draws a `Rectangle` would list `TUIShapes` (or whatever
  name), as it lists `TUIGrid` for a `Grid` today; an app or library on the umbrella `TUI` sees nothing, and pays
  for everything as before. The *Choosing Products* article and the module index would grow a row each.
- **The split's hazards** (CONTRIBUTING, "Crossing a module boundary"): a `Renderable` conformance the move hides
  draws blank; a conformance declared in a third module crashes at run time. None of these four has a retroactive
  conformance (`ButtonBorderShape: Shape` would be declared in the module that owns `Shape`).
- **A runtime A/B** per batch of two, as the split did in October, which came out between −4.4% and +0.6% a frame.

## Recommendations and questions for the owner

1. **SIZE-1221-1: which, if any, of the four?** (a) gestures and drag and drop now (one lane pair, ~0.25 MB, little
   risk), drawing next (~0.4 MB), layout last; (b) drawing alone, the one split above 0.2 MB; (c) none: 6–7% of a hello
   for four more products is not worth it while the umbrella is the documented default. My recommendation is (a)
   after SIZE-1220-1 lands, because both change what `TUIApp` links and the second should be measured on the first.
2. **SIZE-1220-1 first.** It is the larger lever (0.89 MB), a smaller change, and it unblocks sections (row 5).
3. **The ceiling is the toolchain's.** A third of the hello (3.8 MB of 11.94) is kept only by unconditional records;
   the four splits get about a third of TUIFoundation's 2.5 MB of it. If the owner files the Swift issue
   (SWIFT-BUG, 2026-12-20), ld64 honouring `-conditional-runtime-records` without LTO is the request that would matter
   most, for every module at once.
4. **Not recommended:** rows 5–8 as they stand; any split of `Text`'s live-text path or the menu engine (a hello needs
   three quarters of each).

## The ruling, and the splits as made

**SIZE-1221-1 (a), the owner, 2026-12-21: "All four, cheapest first":** gestures, then drag and drop, then drawing,
then custom `Layout`, each a refactor that makes room and then the move. Measured on the same hello, release, Xcode's
Swift 6.2.4, on one base (c5e419fc7) at each step:

| Split | Module | Hello, stripped | Saved |
|---|---|--:|--:|
| Base | | 12,516,696 | |
| Gestures | `TUIGestures` | 12,416,200 | 100,496 (0.8%) |
| Drag and drop | `TUIDragAndDrop` | 12,316,040 | 100,160 (0.8%) |

**Gestures.** Less than the graph's 141 KB, as the real link's figures ran below it above. What differs from the table's row 1:

- `.onHover` and `.onContinuousHover` stay in TUIFoundation, since the notification toast uses the first.
- The arena knows a gesture as a `GestureRecognizing`, a `package` protocol. A `package` class cannot be subclassed
  from another module, and an `open` one would be public API.
- The toolbar customisation panel's grip drags with `onMouseEvent`, so nothing `TUIApp` links has a gesture in it.
- `TUILists` (an outline's rows), `TUINavigation` (a split view's divider in its header) and `TUICurveEditors` use
  gestures themselves, so they depend on `TUIGestures` and re-export it.

**Drag and drop.** Close to the table's 115 KB. What differs from row 3:

- Spring loading stays in TUIFoundation: a `Button`, a `Toggle` and a segmented picker read it.
- So do the functions that lists, tables, tabs, text fields and the gradient editor build their drags and drops from
  (`_DragHandle`, `DropZone`, `TransferKeys`, the item providers of a payload). A function an app never calls is
  dropped by the linker; only a conformance record keeps code alive. So none of those modules depends on
  `TUIDragAndDrop`, and an app with a `List` leaves it out too.
- `DropInfo` stays, since the session makes it, and its item-provider queries stay beside it. So does `ForEach`'s
  `dropDestination(for:action:)`, which is part of `ForEach`.

## Reproducing

The scratch package, its builds and the tools were deleted. To redo: the package above; `swift build -c release`
with Xcode's toolchain; SwiftPM's link line from `.build/release.yaml` (`"C.HelloApp-arm64-apple-macosx15.0-
release.exe"`) re-run with `-Xlinker -map`. The graph needs a reader for `MH_OBJECT` files (sections, `nlist_64`,
relocations; an atom per symbol, as `MH_SUBSECTIONS_VIA_SYMBOLS` has it; `N_ALT_ENTRY` symbols join the atom before
them); ld64's roots are `_main` (here `-alias _HelloApp_main _main`), `N_NO_DEAD_STRIP` symbols, `S_ATTR_NO_DEAD_STRIP`
sections and module initialisers. A conformance record (`__swift5_proto`) points at its descriptor, whose words at
offsets 0 and 4 are the protocol and the type. For the link checks, drop the objects from `Objects.LinkFileList`
and assemble an 8-byte-aligned stub for each external symbol they defined; `-undefined dynamic_lookup` fails on
`adrp` to data.
