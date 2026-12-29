# Deliberate deviations from SwiftUI

> This is a working record for TUI's developers, far more detailed than you need in order to use TUI. For the differences that matter when writing an app, see [Coming from SwiftUI](<../../Sources/TUI/TUI.docc/Articles/ComingFromSwiftUI.md>).
>
> **This page is the source of the public list,** [Differences from SwiftUI](<../../Sources/TUI/TUI.docc/Articles/DifferencesFromSwiftUI.md>), which gives the deviations significant to an app author (one the author would notice, or have to change code for) in plain words, without ids or dates: what SwiftUI does, what TUI does, why, and what to change. A new significant entry here goes there too, and its declaration's doc comment links it (`.claude/CLAUDE.md`, "Documentation"). Left out of the public list: the medium's cell rounding (U4–U6, A3, R1, C2, C5–C9 and the like), the fine print of the state machinery and the animation arithmetic (S1–S8, A1, A2), and fine detail of a control, which its own page describes.

TUI aims at rough source compatibility with SwiftUI: SwiftUI code should
compile and mean the same thing, except where a grid of character cells cannot
carry the meaning. The two rules behind that are at the top of
[SwiftUI compatibility guide.md](<SwiftUI compatibility guide.md#two-rules-that-decide-every-case>).

This page lists the places where code that compiles against both frameworks
behaves differently **on purpose**. It is about the behaviour of SwiftUI
features and APIs TUI has, not about what TUI adds or leaves out.

## What belongs here

An entry belongs here when all three hold:

- the SwiftUI spelling compiles against TUI;
- it does something observably different from what it does in SwiftUI. Each
  entry says how SwiftUI's side is known: measured, Apple's documentation, the
  SDK's declaration, or "not measured" where it is only believed;
- the difference was chosen: by an owner's ruling, by a decision recorded in
  the decisions files or on the declaration, or because a terminal leaves no
  alternative.

These do not belong here:

- **APIs TUI declines.** They fail to compile, which is rule 2 working:
  `Tools/APIParity/parity-map.json` (`notImplemented`) and
  [§4b](<SwiftUI compatibility guide.md#4b-swiftui-has-it--tui-wont-bitmap-vs-text-cell>) of the compatibility guide. The `ObservableObject`
  family is the best-known one ([§2.3](<SwiftUI compatibility guide.md#23-reactive-model-is-observable-only-no-observableobject-family>)).
- **TUI-only additions** ([§4c](<SwiftUI compatibility guide.md#4c-tui-only-no-swiftui-equivalent>)) and **SwiftUI APIs not built
  yet** ([§4a](<SwiftUI compatibility guide.md#4a-swiftui-has-it--tui-should-add-it>)).
- **Behaviour that differs between terminals.** That is measured per host in
  [Terminal compatibility survey.md](<../Terminals/Terminal compatibility survey.md>).
- **Bugs.** A difference nobody chose is a defect. Give it a failing test and
  fix it, or put it to the owner; if the ruling is to keep it, it comes here.
  Differences that are known and slated to change, or still open, are listed
  at the end, in [Slated to change](#slated-to-change).

Each entry gives a **status**:

| Status | Meaning |
|---|---|
| **Owner** | The owner ruled on it (dated). |
| **Recorded** | Written down as deliberate in the compatibility guide or on the declaration; no owner ruling is on record. The five that awaited a ruling were answered on 2026-10-13: T8 keeps its filter and gains a bell, and L12, T10, E3 and V7 are closed (the stacks give space by `layoutPriority`; an interpolated key is looked up as SwiftUI spells it too; `\.locale` carries the user's region; a picker's options and a text field's suggestions are read through the member resolution). L14, found the same day, was closed the same evening: a row shares its width among children of one priority as SwiftUI's does (a column is slated to follow). |
| **Lane** | The safe option a lane shipped, written up as a B entry in a decisions file with its fuller version priced. The owner may still revisit it. |
| **Medium** | Forced by what a terminal reports or can draw. Keeping SwiftUI's behaviour is not possible, only approximating it. |
| **Under review** | Kept for now; the owner has an open question on it. |

## How to add an entry

1. Put it in the area it belongs to, under the next free ID. IDs are never
   reused, so a link to `L3` keeps meaning the same thing.
2. Fill the four fields. **SwiftUI**: what it does, and how that is known
   (measured, with the date and the probe; Apple's documentation; the SDK's
   declaration; or "not measured"). **TUI**: what it does, naming the
   declaration or the test that pins it. **Why**: the reason, in a sentence or
   two, or "not recorded" where the decision gives none. **Decided**: where,
   as a link, and the status.
3. Land it in the same commit as the behaviour. A commit that removes a
   deviation deletes its entry and says so in its message.
4. Before "fixing" a difference from SwiftUI, look for it here. Closing a
   deliberate deviation is a regression, not parity.

Units are cells throughout: a *column* is a cell's width and a *row* its
height. Where SwiftUI's numbers are compared with TUI's, a typical cell is
taken to be 8 points wide and 16 tall (the figure decisions B-D2C-3 uses).

## Areas

- [Units and geometry](#units-and-geometry)
- [Layout](#layout)
- [State and data flow](#state-and-data-flow)
- [Environment](#environment)
- [Focus and input](#focus-and-input)
- [Text](#text)
- [Colour and drawing](#colour-and-drawing)
- [Animation](#animation)
- [Scrolling](#scrolling)
- [Lists, tables and controls](#lists-tables-and-controls)
- [Presentation and window chrome](#presentation-and-window-chrome)
- [Lifecycle](#lifecycle)
- [Slated to change](#slated-to-change)

---

## Units and geometry

### U1. Measurements are whole cells, not points

- **SwiftUI:** `.padding(20)`, `VStack(spacing: 8)`, `.frame(width: 120)` and
  `.offset(x: 4)` are `CGFloat` points (the SDK's declarations).
- **TUI:** the same spellings take `Int` cells. `.padding(20)` is twenty
  columns at each side and twenty rows above and below, so an integer literal
  ported from SwiftUI means about 8 times as much across and 16 times as much
  down. A fractional `CGFloat` expression does not compile. A frame's
  maximum is a `FrameDimension`, which an integer literal is, so
  `.frame(maxWidth: 200)` compiles and fills its offer up to 200 columns, as
  SwiftUI's does up to 200 points; a `CGFloat` variable needs `.fixed(Int(…))`.
- **Why:** a terminal addresses whole cells. Half a column cannot be drawn, and
  `CGFloat` would push a rounding decision onto every call site.
- **Decided:** [§2.1](<SwiftUI compatibility guide.md#21-interface-measurements-are-int-not-cgfloat>); the owner names `.padding(20)` as a
  deliberate choice (2026-10-11). **Owner.**

### U2. Geometry values are cell types

- **SwiftUI:** `CGPoint`, `CGSize`, `CGRect` and `CGVector`, in points (the
  SDK's declarations). `UnitPoint`, fractions of a box rather than points, is
  SwiftUI's own in TUI too.
- **TUI:** `CellPoint`, `CellSize` and `CellRect` of `Int` cells, and
  `CellVector` (a rate, `Double` cells per second) for layout geometry:
  `GeometryProxy.size` and `frame(in:)`, `Layout.placeSubviews(in:)` and
  anchors all use them. Pointer locations (`onContinuousHover`,
  `SpatialTapGesture.Value`, `DragGesture.Value`, `DragSession`, `DropSession`,
  `DropInfo.location`) use SwiftUI's `CGPoint` (and `CGSize` for drag
  translation/velocity), measured in cells (fractional on terminals supporting
  SGR-Pixels mouse reporting; square canvas units on a `Canvas`). `CellRect`
  has no `midX`/`midY`;
  `LayoutSubview.place(in:anchor:proposal:)` resolves an anchor in one
  flooring step. An alignment guide's value stays `Double`, so a guide behaves
  as SwiftUI's does: it is floored only after one guide is subtracted from
  another. An anchor kept in `@State` and read in another subtree resolves
  through the global space, from where the anchored view was when the last
  frame was drawn ([§1](<SwiftUI compatibility guide.md#1-match>), the Env / prefs row).
- **Why:** U1's reason. Flooring a midpoint before subtracting a half-size
  moves a centred view by a cell in 210 of 861 (extent, size) cases.
- **Decided:** [§2.2](<SwiftUI compatibility guide.md#22-geometry-is-integer-only-the-pointers-location-is-a-cgpoint>), [B-D5G-5](<../Historical/Layout and geometry/Where a view is - coordinate spaces, geometry readers and scroll visibility.md#b-d5g-5-cellrect-gains-minx-miny-origin-and-size--and-still-no-midxmidy>). **Recorded.**

### U3. Default spacing and padding are one cell or none

- **SwiftUI:** a stack's `spacing: nil` uses the views' preferred spacing,
  `.padding()` a platform-specific default amount, `Grid` platform metrics
  (Apple's documentation; the amounts were not measured).
- **TUI:** `nil` is 0 rows between the views of a `VStack` and 1 column in
  an `HStack`; a `Grid` is 1 column and 0 rows; a lazy grid's `nil` is no
  blank rows or columns. `.padding()`, `scenePadding` and
  `safeAreaPadding(nil)` are one cell on each edge.
- **Why:** terminals are dense. A blank column reads as a word gap and a blank
  row as a paragraph break; adjacent lines are already apart.
- **Decided:** [§2.1](<SwiftUI compatibility guide.md#21-interface-measurements-are-int-not-cgfloat>) (its note on stacks),
  [§1](<SwiftUI compatibility guide.md#1-match>) (the Grid and Lazy grids rows), [B25](<../Historical/Layout and geometry/Safe areas, size classes and layout direction.md#b25-safeareapadding-is-padding-or-a-scroll-views-content-margin>).
  **Recorded.** A row resolves `nil` per pair of views: none beside a custom
  `Layout` that asks for none on that edge ([B20](<../Historical/Layout and geometry/Stack spacing, and what a container counts as its children.md#b20-a-stacks-spacing-nil-is-resolved-per-pair-of-neighbours>)),
  except one inside an `AnyView`, which keeps the column here ([B-BITEMS1-3](<../Historical/Layout and geometry/Stack spacing, and what a container counts as its children.md#b-bitems1-3-a-rows-spacing-nil-per-pair-reaches-layouts-and-the-wrappers-that-move-no-edge>)).

### U4. Gesture distances are cells along either axis

- **SwiftUI:** Euclidean points: a drag starts after 10, a long press fails
  past 10, a tap fails past 40 (measured, macOS 15.8, by lane 17g's probes,
  `Tools/SwiftUIProbes/Gestures (lane 17g)/`, as the decisions file's note on lane 17g says).
- **TUI:** whole cells along either axis. A drag and a long press allow one
  cell by default, the smallest move a terminal reports; a tap allows five
  columns or two rows. `DragGesture(minimumDistance: 10)` written for SwiftUI
  asks for ten cells, on a `Canvas` too, whose locations are in its square
  units (U5).
- **Why:** a terminal reports the pointer by cell.
- **Decided:** [B90](<../Historical/Input, keys and gestures/Gestures, taps and the press a control takes.md#b90-distances-are-cells-along-either-axis>). **Lane** (the fuller version converts points
  through the reported cell size).

### U5. A shape's unit is square

- **SwiftUI:** `Shape.path(in:)` is handed the view's frame in points, square
  on screen; a `lineWidth`, a `cornerRadius` or a dash is in points (the SDK's
  declarations).
- **TUI:** the frame is handed in square units: its columns across, and its
  rows times `\.imageCellAspect` (about 2, the cell's height over its width;
  2 where the terminal does not report it) down. A shape computed from the
  rectangle keeps its proportions — a circle is round — and every literal
  length is in columns, so `lineWidth: 1` is a column wide and half a row tall
  where it runs along a row. A shape's `sizeThatFits(_:)` answers in cells, as a
  custom `Layout`'s does (`ShapeTests`, `PathTests`). A `Canvas` draws in
  the same units, and a tap's, a drag's or a hover's location in its own space
  is in them too, as SwiftUI's is in the points its canvas draws in; other
  spaces (`.global`, named), a view a canvas only partly fills, a `Shape` and a
  drop report in cells (`CanvasPointerLocationTests`; the owner's rulings of
  2026-12-19, Q1219-CANVAS-TAP (a) and Q1219-SHAPE-TAP (a): a `Shape` is mostly a
  backdrop, where its own units would change ordinary taps).
- **Why:** in cells a circle would be twice as tall as it is wide; in pixels the
  numbers are large and wrong by up to 2.3× where the terminal does not say its
  cell size. The aspect is a ratio, in which the display scale cancels.
- **Decided:** [O0](<../Historical/SwiftUI parity process/The refusals re-examined (wave 17).md#o0-shapes-the-unit-of-shapepathin--gates-w1>),
  ruled 2026-10-12: (B); [§2.12](<SwiftUI compatibility guide.md#212-a-shapes-unit-is-square-a-column-across-the-same-down>). **Owner.**

### U6. A stated length is held to 2^16 cells

- **SwiftUI:** a frame, padding, spacing or offset of any size is laid out at
  that size (not measured for sizes near `Int.max`).
- **TUI:** every length an app states in cells — frame bounds, insets,
  stack and grid spacing, spacer minimums, offsets and positions, table column
  widths — is held to ±2^16 (`Int.statedLengthLimit`) where it enters, stated
  or animated (`HostileNumbersLayoutTests`). A negative padding is SwiftUI's
  within that (`NegativePaddingTests`).
- **Why:** a terminal draws a length cell by cell, and lays it out by adding
  lengths: `Int.max` overflowed the first sum and 10^18 asked for that many
  spaces, each taking the app down.
- **Decided:** on the declarations (`StatedLength.swift`,
  `PaddingModifier.insets`). **Recorded.**

---

## Layout

### L1. A fixed `.frame` aligns its content top-leading

- **SwiftUI:** `frame(width:height:alignment:)` defaults to `.center` (the
  SDK's declaration).
- **TUI:** `.topLeading`
  ([View+Layout.swift](../../Sources/TUIFoundation/Extensions/View+Layout.swift#L285-L298)).
  The flexible `frame(minWidth:…maxHeight:alignment:)` keeps `.center`.
- **Why:** in a terminal a fixed width nearly always makes a left-aligned
  column: a label gutter, a slider channel, a table cell. Centring by default
  would shift every such column.
- **Decided:** [§2.7](<SwiftUI compatibility guide.md#27-fixed-frame-default-alignment-is-topleading-not-center>). **Recorded.**

### L2. The stack layouts default to leading, top and top-leading

- **SwiftUI:** `VStackLayout`, `HStackLayout` and `ZStackLayout` default to
  `.center`, like the stack views (the SDK's declarations).
- **TUI:** they default to `.leading`, `.top` and `.topLeading`. `VStack`,
  `HStack` and `ZStack` keep `.center`. So `AnyLayout(isWide ? HStackLayout() :
  VStackLayout())` is not a silent stand-in for the stack views where the call
  site relied on their centring.
- **Why:** L1's top-left reading, extended to the layout values.
- **Decided:** [§2.10](<SwiftUI compatibility guide.md#210-vstacklayout--hstacklayout--zstacklayout-default-alignment-is-leading--top--topleading-not-center>). **Owner** (2026-09-20).

### L3. Lazy stacks honour alignment guides

- **SwiftUI:** `LazyVStack` and `LazyHStack` ignore an explicit
  `.alignmentGuide`: each row sits at its alignment's default (measured,
  macOS 15.8, 2026-10-11, inside and outside a `ScrollView`, in a `ForEach`,
  with `Text` rows). The eager stacks honour it.
- **TUI:** the lazy stacks honour it as the eager ones do, on the placed and
  the windowed paths (`AlignmentGuideRun`; pinned by
  `AlignmentGuideModifierTests` and `AlignmentGuideContainerParityTests`).
- **Why:** SwiftUI's behaviour looks like a bug, and it is undocumented: its
  lazy stacks also report no guide to their parent, not even a custom one
  (measured). No SwiftUI code can rely on a guide doing nothing, and copying it
  would make a guide silently inert in one kind of stack.
- **Cost:** paid only where a lazy row's type carries a guide. Then the uniform
  window (at any row count) and the anchored window (over 256 rows) step aside,
  and the exact slot walk measures every row on every frame, which is what
  keeps the alignment column still as rows scroll in. Not measured on a big
  list.
- **Decided:** [A-GUIDE-1](<../Historical/Layout and geometry/Alignment guides that travel out of their view.md#a-guide-1-swiftuis-lazy-stacks-ignore-an-explicit-alignment-guide-tuis-honour-it--decided-keep-honouring-it>). **Owner** (2026-10-12: keep).

### L5. A view does not draw outside the size it reports

- **SwiftUI:** a frame does not clip
  ([`clipped(antialiased:)`](<SwiftUI compatibility guide.md#29-what-clips-a-floating-layer-and-how-far-a-spring-may-carry-a-view>) documents this). An overlay larger
  than its base, an image larger than its frame, and a child an alignment guide
  pushes past its frame all draw outside it, cut only by the window or a
  clipping view. A stack whose guides need more room than it was offered
  reports the larger size (measured, B-GUIDE-1, B-GUIDE-3).
- **TUI:** a container reports at most what it was offered and draws into a
  buffer of that size. An oversized overlay is cut to its base's box. An image
  larger than its space is cut from its top-leading corner, where SwiftUI's
  overflows centred — except in a `.frame`, an `.overlay` or a `.background`,
  which since 2026-10-18 place a view drawn at its own size (an image at its
  natural size, `.fixedSize()`) by their alignment and draw what lies past
  them past them, as SwiftUI does (B-GUIDE3-1). What a placement puts outside
  its region is the other exception (since 2026-10-12): a single child whose guide places it outside
  its `.frame`, `.overlay` or `.background` is drawn there, as SwiftUI's is, at
  its place in the stacking order and clicked where it is drawn, and a run of
  guided views larger than a region that cannot grow keeps every guide on one
  line and draws the overhang past the region's edge, where SwiftUI's stack
  reports the larger size instead (`PlacementOverflowTests`); a grid's cell
  its guide pushes past the grid's edge is drawn there too, as SwiftUI's is
  (since 2026-11-28, the owner's ruling H76-OVERHANG (a);
  `GridProbeParityTests`).
- **Why:** a terminal buffer has no outside. A view that reported one size and
  drew another would leave every container above it guessing, and measuring
  would stop agreeing with drawing.
- **Decided:** [§1](<SwiftUI compatibility guide.md#1-match>) (the Modifiers row, on `overlay`),
  [B-D3M-2](<../Historical/Images and terminal graphics/An image's natural size, tiles and caps.md#b-d3m-2-an-images-natural-size-is-known-on-four-hosts-and-ghosttys-only-locally>), [B-GUIDE-1](<../Historical/Layout and geometry/Drawing past a region.md#b-guide-1-a-region-smaller-than-the-run-keeps-the-runs-leading-edge-on-its-own>),
  [B-GUIDE-3](<../Historical/Layout and geometry/Drawing past a region.md#b-guide-3-one-child-whose-guide-would-put-it-outside-its-region-is-held-inside-it>). **Recorded**; the guide placements were
  closed by the owner's 2026-10-12 ruling ("try to support it"), and content
  drawn at its own size in a frame, an overlay or a background on 2026-10-18
  ([B-GUIDE3-1](<../Historical/Layout and geometry/Drawing past a region.md#b-guide3-1-content-larger-than-its-frame-or-base-is-still-cut>));
  a stack or another container still cuts what overhangs it (B-GUIDE3-1-P3).
  The other exceptions are displaced drawing, L6,
  and a drop shadow, which is drawn past its view the same way, at the view's
  place in the stacking order (since 2026-10-18, C6).

### L6. Displaced drawing hides what it passes over

- **SwiftUI:** `.offset` and `.position` draw the view at its new place in the
  normal stacking order, with whatever is behind showing through where it
  was and between its glyphs (not measured; Apple's documentation of
  `clipped(antialiased:)`).
- **TUI:** the same stacking order since 2026-10-18 — over the views before
  it, under the views after it, clicked where it is drawn, with nothing
  painted where it was laid out and the blank cells at either end of each line
  left out — and so is a spring transition's overshoot (since 2026-10-12).
  Blanks INSIDE a line still paint: a `Spacer` between two labels of a
  displaced row covers what is under the gap. While a view is arriving in a
  transition, its slot clips it.
- **Why:** a cell holds one glyph and has no transparency, so being over a
  neighbour means erasing it.
- **Decided:** [§2.9](<SwiftUI compatibility guide.md#29-what-clips-a-floating-layer-and-how-far-a-spring-may-carry-a-view>),
  [B-GUIDE3-4](<../Historical/Layout and geometry/Drawing past a region.md#b-guide3-4-offset-and-position-still-float-over-the-views-after-them>).
  **Medium.**

### L7. Lazy containers window what they draw; they do not defer creation

- **SwiftUI:** a lazy stack creates a row as it nears the screen and releases
  it a few updates after it leaves, estimates its own extent, and takes its
  cross-axis size from its first subview (Apple's `LazyVStack` documentation
  and WWDC26's "Dive into lazy stacks and scrolling").
- **TUI:** a lazy stack draws only the rows in its window: on its own, the
  rows that fit; as a `ScrollView`'s direct content, the visible viewport. A
  row out of the window keeps its state (see F1). The cross-axis size hugs the
  widest row placed. Nested below other scroll content (under a heading in a
  `VStack`, beside views in an `HStack`, in a box, a `Grid` cell or a row of
  an outer lazy stack) it is windowed too: the container hands it the part
  the viewport shows (§2.8's pull). It is drawn whole only in a container that
  does not pass the viewport on, as §2.8 lists. A `LazyVGrid` in scroll content taller than its scroll view, or of
  more than 256 views, is drawn as a lazy stack of its rows, and windowed as one (`LayoutLineWindowing.swift`): it
  draws only the rows on screen, and past 256 views measures only those; one the scroll view shows whole, one outside
  a scroll view, and every `LazyHGrid` measure and draw every subview. `List` is the container built to scale.
  SwiftUI's Tab reaches only the rows it has made, and wraps round them
  without scrolling, focus sections or none (measured,
  `Tools/SwiftUIProbes/Tab into rows off screen (1110F)` and
  `Tools/SwiftUIProbes/Focus sections in a lazy stack (1117L)`; LAZY-TAB).
  TUI's goes further: from a row, Tab and Shift-Tab step on into the next
  row off the window, scrolling it in, so a walk started inside the stack
  reaches every row, in a row's focus section or the stack's alike. And
  coming into the stack from outside its scroll view, where SwiftUI's lands
  on the edge row of those it has made, TUI's Tab lands on the stack's first
  row with something to focus and Shift-Tab on its last, however far off
  screen and past however many rows with nothing to focus, scrolling it in,
  as an eager stack's does; a stack with nothing to focus is passed by. So
  it does where the stack is one of several views of the scroll content,
  under a header or over a footer with nothing to focus, past however many
  such views; and Tab from a control in a header above the stack, or
  Shift-Tab from one in a footer below it, walks into it however far too. The
  rows walked to find it run no `onAppear` (LAZY-EDGE: `LazyStackEdgeEntryTests`,
  `LazyStackFocusSectionTests`).
- **Why:** TUI rebuilds the tree each frame and keeps no view objects, so
  for it creating a view is drawing it. The widest placed row is a steadier
  width than the first row's. On the way in, a `LazyVStack` should be
  reached as a `VStack` is, and a program written for SwiftUI only gains:
  the focus lands where the eager stack would put it.
- **Decided:** [§2.8](<SwiftUI compatibility guide.md#28-lazy-stacks-window-the-render-list-is-the-scalable-container>),
  [LazyVGrid.swift](../../Sources/TUIGrid/Views/LazyVGrid.swift).
  LAZY-EDGE approved by the owner on 2026-11-17: the stack walks in from the
  edge by last frame's Tab order, synchronously and with no cap, and keeps
  "nothing to focus" until its rows' data changes. The same goes for a control
  beside the stack in the scroll content, and the walk past the views over or
  under the stack: neither has a cap either (2026-11-17; the first stopped 64
  rows into the stack, the second 64 views short of it). Nor, since
  2026-12-07 (LAZY-1206 D), has Tab from a row of the stack: past the 64 rows
  asked on every frame, a run with nothing to focus is walked to its end on
  the frame the focus moves, synchronously, and kept by the rows' version, or
  where they have no data signature by the keys that have arrived, so no
  frame without a key walks it (2026-12-08). Where the rows on
  screen have nothing to focus, last frame's order holds nothing of the
  stack's, and says only that the key would pass over it: Tab from the
  focused control lands on the scroll view's own stop, which registers just
  after its content, or Shift-Tab leaves that stop for a control outside, or
  Tab leaves the view of the scroll content the focus is in, a header's
  button, for one past the stack. Since 2026-11-18 (the owner: "Try (b)") the
  frame walks the stack in from that edge then, before the key, and draws the
  row found for the ring, so the key goes straight to it: no control on the
  way is told it has the focus, and a key read behind the Tab in the same
  batch of input goes to the row (`LazyStackEdgeArrivalFrameTests.keyTimeInterim`).
  The walk is made on every frame the focus stands beside such a stack, so its
  answer is kept for the rows' data: a stack with nothing to focus is walked
  once until its data changes, a row found is asked again alone, and a column
  of the scroll content keeps the views it walked past likewise. **The cost:**
  every row of a stack with nothing to focus is asked once per change of its
  data, on the first frame the focus stands beside it, even when no Tab
  follows: a button over 10,000 lines of text builds 10,014 rows on its second
  frame (the first has no order to go by), then none
  (`LazyStackEdgeWalkCostTests`); a `DisclosureGroup` of 10,000 lines, its
  button focused, 10,072 rows on its second frame where it built 72. Made after the key instead
  (2026-11-17 to 11-18), the walk ran only in the frame after a Tab that
  passed over the stack, which took the focus on to the row before it was
  written (`FrameSettling`), but the key had moved the focus to the control
  past the stack first: a text field there saw `onEditingChanged(true)` then
  `false`, and a Return typed with a Shift-Tab off the scroll view's stop
  pressed the button above the scroll view. That path remains for a Tab last
  frame's order could not foresee, and there so does that limit: the first key
  after launch, read before a second frame is drawn, and a Tab behind another
  key in the same batch that moved the focus or changed the rows.
  The walk finds a text's links, which are focus stops (B85), as it finds a
  control: Tab and Shift-Tab come in at a link 300 rows down a `LazyVStack` of
  `Text` as a `VStack`'s do. Until 2026-11-19 they passed it, because the walk
  draws its rows with no mouse dispatcher, so that no row it only looks at
  leaves a click region or a hover in the live one, and a link was a stop only
  where there was a dispatcher; now the focus system alone makes it one
  (`LazyStackTextLinkWalkTests`).
  **Recorded.**

### L8. A lazy stack lays its sections out whole

- **SwiftUI:** a stack lays out a `Section`'s header, rows and footer as its
  own children, and a modifier on the section applies to each part (the
  grid's case measured, B70; the rest not measured).
- **TUI:** a lazy stack keeps its own sections whole when it pins, and a
  `ForEach`'s sections whole when it does not. A modifier on such a section
  wraps it once: `.padding(.top, 10)` pads above its header only. A centred
  view in one can land a cell from where the stack would centre it. A sectioned
  `LazyVGrid` fills the width it is offered, where a grid of fixed columns
  otherwise hugs them.
- **Why:** pinning needs the section to know which lines are its header, and
  windowing by section keeps a long stack's cost to what it draws.
- **Decided:** [B-D1S-1](<../Historical/Layout and geometry/Sections and pinned headers in lazy stacks.md#b-d1s-1-a-lazy-stack-keeps-its-own-sections-whole-all-of-them-pinned-a-loops-unpinned>), [B70](<../Historical/Layout and geometry/Sections and pinned headers in lazy stacks.md#b70-a-sectioned-lazyvgrid-is-a-stack-of-sections-each-around-a-grid-of-its-views>). **Lane.**

### L9. Some shapes of content count as one child

- **SwiftUI:** an `if` without `else` that is false is no child; an `AnyView`
  around several views is several children; a view of the app's own whose
  body is several views is taken apart even when it is modified or its body is
  an `if`/`else`, and the modifier applies to each part (measured, D1S
  probes).
- **TUI:** an `if` without `else` that is a `ForEach` row's only view is one
  child, empty while false; an `AnyView` that is a `ForEach` row is one child,
  and so is a modified view of the app's own that is one (elsewhere a
  modified or erased one, `Rows().padding()` or `AnyView(Rows())`, is taken
  apart, each part modified, since 2026-12-21, lane menu-width-1221); one
  whose body is an `AnyView` or an
  effect on several views is one child (a body that is an `if`/`else` or a
  modifier on several views is taken apart since 2026-10-19, decisions
  [B-LAYOUT-8](<../Historical/Layout and geometry/Stack spacing, and what a container counts as its children.md#b-layout-8-a-body-that-is-an-ifelse-or-a-modifier-on-several-views-is-those-views-a-modifier-on-such-a-view-is-still-one-child>)). A stack neither draws
  nor spaces an empty child, so only an app's own `Layout`, which counts
  subviews, sees the first difference.
  A container that reads its content rather than drawing it — a dialog's
  buttons, a `Picker`'s options, a field's suggestions, a `Canvas`'s symbols —
  builds every row anyway, so it takes such a row apart and has what the row
  holds, as in SwiftUI (since 2026-12-21; before, it found nothing there).
- **Why:** counting these exactly means building every row on every walk,
  which costs a lazy stack its window and a loop its row memo.
- **Decided:** [B-D1S-3](<../Historical/Layout and geometry/Stack spacing, and what a container counts as its children.md#b-d1s-3-an-anyview-that-is-a-loops-row-is-one-child>), [B-D1S-5](<../Historical/Layout and geometry/Stack spacing, and what a container counts as its children.md#b-d1s-5-a-loop-whose-rows-vary-is-built-to-be-counted>),
  [B-D1S-6](<../Historical/Layout and geometry/Stack spacing, and what a container counts as its children.md#b-d1s-6-a-modified-view-of-the-apps-own-or-one-whose-body-is-an-ifelse-is-one-child>). **Lane.**

### L10. `safeAreaInset` puts the bar beside the view; there is no safe area

- **SwiftUI:** `safeAreaInset` lays the bar beside the view and also grows the
  view's safe area, so a `ScrollView` runs under the bar, a background extends
  beneath it, and `ignoresSafeArea()` reaches into it (measured, W05).
- **TUI:** only the first half. A scroll view stops at the bar, and a
  `List` or `TextEditor` under `safeAreaPadding` is padded whole rather than
  having its rows inset. `ignoresSafeArea` and `GeometryProxy.safeAreaInsets`
  do not compile.
- **Why:** in a cell grid the difference shows only as colour under the bar's
  blank cells, and a real safe area costs a field on the layout's hot path
  and a parity risk at every container.
- **Decided:** [B6](<../Historical/Layout and geometry/Safe areas, size classes and layout direction.md#b6-safeareainset-puts-the-bar-beside-the-view-there-is-no-safe-area>), [B25](<../Historical/Layout and geometry/Safe areas, size classes and layout direction.md#b25-safeareapadding-is-padding-or-a-scroll-views-content-margin>). **Owner** (2026-10-12: not
  convinced; do not build the safe area).

### L11. A border moves a guide by its ring, and a few wrappers stop one

- **SwiftUI:** `.alignmentGuide` passes out through every single-child
  modifier written after it, each translating it by where it put its content;
  `.border` strokes inside the view and moves nothing, so a leading guide of 5
  under `.border(_:width: 2)` still reports 5 (measured 2026-10-18,
  `Tools/SwiftUIProbes/Alignment guides/layout1.out`, case B).
- **TUI:** the same through `.padding`, `.frame`, `.position`, `.offset`,
  `.overlay`, `.background` and every wrapper that keeps its content's
  geometry, `.badge` among them (`AlignmentGuideWrapperTests`; SwiftUI's
  `.badge` passes it too, `badge.out`): `.onTapGesture`, `.tint`,
  `.onAppear`, and an environment write, whose content is asked in the
  context the write lays it out in, so a guide under `.lineLimit(1)` is found
  where the limited content draws it. `.border()` moves the guide in by
  its ring — one line across and one down (the blank cell across went on
  2026-11-17, L20) — and a
  `.toolbar`, a list row's insets or colours and a `BufferModifier` of the
  app's own that does not state `_keepsContentGeometry` stop it.
  `layoutValue(key:value:)` and `layoutPriority(_:)` are read through every
  single-content wrapper but the ones that lay their content out anew
  (`.padding`, `.frame`, `.position`, `.fixedSize()`), as SwiftUI loses a
  priority there (`Tools/SwiftUIProbes/Layout priority/priority.out`).
- **Why:** a terminal border takes cells round its content, so the content's
  guide is where the content is, inside the ring; and a guide is a closure
  evaluated against the dimensions its view laid out at, so a wrapper that
  moves its content without saying by how much would report a position from
  the wrong coordinate space. A wrong position is worse than a documented
  stop.
- **Decided:** [SA-L11](<../Historical/Layout and geometry/Alignment guides that travel out of their view.md#b-layout-3-a-border-moves-a-guide-by-its-ring-and-a-few-wrappers-stop-one>).
  **Lane.**

### L13. A guide pushes a view at most 2^20 cells, and a runaway guide is reported

- **SwiftUI:** uses a finite guide as given at any magnitude: a guide of `1e300`
  places its view that far along, without a word, and its width is lost to
  rounding. A guide of `+∞` or NaN stops the app ("view origin is invalid") in
  every placement tried; one of `-∞` does not stop it, but places the view
  nowhere a layout can use: at the root, its x is infinite and its width NaN
  (measured 2026-10-12 at the root only, decisions B-GUIDE-2).
- **TUI:** one guide pushes a view at most 1,048,576 cells along its
  container (`AlignmentGuideRun.maximumPush`), or as far as the container's
  extent or its widest view if that is further; the `TUI_MAX_ALIGNMENT_PUSH`
  environment variable raises it, up to 2^30. A push past it, and a guide that
  is not a finite number (NaN, `+∞` or `-∞`) on a view with a width and a
  height, is a logic error,
  reported through `SoftTrap` (an assertion in a debug build, once in a release
  build), and the view is placed as if its guide were at its own origin. On a
  view with no width or no height a guide that is not a number takes that
  place silently (`AlignmentGuideTests`).
- **Why:** no layout is a million cells along; such a guide is a runaway
  expression. Unbounded, a guide of `1e300` traps sizing a line, and a push of
  `1e7` or more builds a line that many cells long for each pushed row on every
  frame, and neither names the guide. `-∞` is reported with the other two:
  SwiftUI does not stop on it, but what it places is no position either. A
  small terminal squeezes rows to nothing, where `d.width / d.height` is
  legitimately infinite.
- **Decided:** [B-GUIDE-2](<../Historical/Layout and geometry/Alignment guides that travel out of their view.md#b-guide-2-one-guide-pushes-a-view-at-most-4096-cells-whatever-the-containers-extent--decided-220-and-a-push-past-it-reported>).
  **Owner** (2026-10-12: 2^20, a push past it reported, an environment
  variable to override it).

### L15. A fill larger than its space is cut to it

- **SwiftUI:** `aspectRatio(_:contentMode: .fill)` and `scaledToFill()` offer
  the view the smallest size of the ratio that covers what they are offered,
  and the view is that size, drawn past its frame unless `.clipped()` is
  written: a 2:1 colour filling a 200×200 frame is 400×200, centred
  (measured 2026-10-14, `PROBES-1014/aspect-ratio`).
- **TUI:** the view is offered the same size, and drawn in a frame of the
  space it was offered, centred, so it is cut to that space and takes no more
  in the layout (`_AspectRatioView`, `AspectRatioLayoutTests`).
- **Why:** a terminal has no outside to draw into: what lies past a view's
  space is another view's cells, and the layout around it was sized for the
  space, not the fill.
- **Decided:** the owner's ruling of 2026-10-14 (the semantic audit's item 32,
  option a: a real layout modifier). **Lane.**

### L16. Offered nothing, a frame's ideal height is not its height

- **SwiftUI:** a frame with an ideal height and no maximum, offered no
  height (under `.fixedSize()`), is exactly its ideal:
  `Text("x").frame(idealHeight: 3).fixedSize()` is three rows tall
  (measured 2026-10-18, `Tools/SwiftUIProbes/Alignment guides/layout1.out`,
  case D2). Offered a height, it is its content's.
- **TUI:** across, the same (`FrameIdealOfferedNothingTests`); down the
  column such a frame is its content's height even offered nothing.
- **Why:** a TUI stack asks every child its natural height by offering it
  none, so "offered no height" is that ask, not SwiftUI's unspecified
  proposal, and answering the ideal there would lay the frame out at its
  ideal in every column, where SwiftUI's stacks offer a height and get the
  content's. The width has a mark of its own for the true ask (the
  ideal-width probe, and `.fixedSize()`'s flag when it draws). A height mark
  would take another bit of the measure generation.
- **Decided:** [B-LAYOUT-6](<../Historical/Layout and geometry/Sharing space - overfull columns and ideal sizes.md#b-layout-6-a-frames-ideal-is-its-size-offered-nothing-across-not-down>).
  **Lane.**

---

### L17. A child with no extent takes no stack spacing

- **SwiftUI:** a stack charges its spacing on both sides of every child that
  is a view, whatever its size: a `VStack(spacing: 10)` of two `Text`s is 42
  points, and an empty `VStack` or `Color.clear.frame(height: 0)` between them
  makes it 52. A `nil` or an `EmptyView` adds nothing, being no child at all
  (measured 2026-09-24, the guide's `NSHostingView` probe).
- **TUI:** spacing goes only between children that take a row (a column, in
  an `HStack`) or are spacers (`LinearSpace.totalSpacing(occupiedChildren:spacing:)`,
  pinned by `EmptyContentLayoutTests.emptyStackTakesNoSpacing`), so an empty
  child adds nothing, as `nil` and `EmptyView` do.
- **Why:** a gap is a whole blank row here, and a child with nothing in it
  should not cost two: "A B" becomes "A C B" when C arrives, never "A, two
  gaps, B" while it is empty. It also keeps `EmptyView` and an empty view
  agreeing, which SwiftUI's rule does not; and nothing jumps that would not
  have to, since siblings move once, by C's first row and its gap, as C
  appears.
- **Decided:** the owner, 2026-10-26 (S3-NO-EXTENT-SPACING): keep TUI's rule.
  **Owner.**

### L18. A column with room for all its children cuts none of them

- **SwiftUI:** a stack shares its length by flexibility whether or not its
  children fit: the least flexible first, each offered an equal share of what
  is left, so a child that can shrink is cut to its share beside one that
  fills (a `Color`) even where the stack has room for both at their ideal
  sizes (`Tools/SwiftUIProbes/Layout priority/share.out`).
- **TUI:** a row does the same (L14); a column does only when it is
  overfull. With room for every child at its natural height, each fixed child
  keeps it and the filling children share the rest
  (`LinearSpace.fitsAtNaturalHeights(_:isFlexible:spacing:available:)`, pinned by
  `StackSharingTests.columnThatFitsKeepsItsRows`).
- **Why:** sharing needs each child's minimum, and a column's is not known:
  offered no height, a column answers none whatever it holds
  (`ClampsHeightToOffer`, which is what makes A-LAYOUT-1 affordable), and so
  does any view around one. Beside a child that fills, a column of
  fixed-height rows was then dealt half the height of a stack that had room
  for all of it, and in a `ScrollView`, which draws its content at the height
  it measured, rows went missing from the page (the owner, 2026-10-28, #10).
  What SwiftUI would still cut here is a child of several lines that can
  shrink; TUI draws it whole.
- **Decided:** lane, 2026-10-28 ([A-LAYOUT-1](<../Historical/Layout and geometry/Sharing space - overfull columns and ideal sizes.md#a-layout-1-a-column-shares-an-overfull-height-its-childrens-minimums-answered-cheaply>)
  is about an overfull column). **Lane.**

### L19. In a vertical scroll view, a content-sized view is its content's height, and only what shows is built

- **SwiftUI:** a `Table` in a vertical `ScrollView` with no frame is 0 points
  tall and shows nothing: its ideal height is 0, and a scroll view offers its
  content no height. `.scrollDisabled(true)` and `.fixedSize(horizontal:
  false, vertical: true)` leave it at 0; a `.frame(height:)` or
  `.frame(minHeight:)` gives it that height, and past its last row it draws
  empty rows, striped where rows alternate (measured 2026-11-11, macOS 15.8.3,
  `Tools/SwiftUIProbes/Tables in a scroll view (1111T)/tables.out`). A `List`
  there is likewise its ideal height, not its content's.
- **TUI:** along an axis its parent leaves unbounded — a vertical scroll
  view's, `.fixedSize`'s — a view whose size depends on its content takes its
  content's size: a `Table` and a `List` their rows', header and border with
  them; a `TextEditor` its text's; a grouped `Form` its sections'; a nested
  vertical `ScrollView` its content's, scrolling nothing of its own; the split
  views their panes'. The scroll view around them scrolls them and builds only
  the rows on screen, wherever they stand in its content (SCROLL-FIT's pull):
  a 10,000-row table under a title builds a screenful a frame, its header and
  horizontal bar pinned to the viewport's edges while its rows are under them,
  and its cursor revealed through the outer view. A frame gives a height, as
  in SwiftUI, and the view fills it and scrolls itself; so does
  `.containerRelativeFrame(.vertical)`, the viewport's height. Fillers
  (`Color`, shapes, `GeometryReader`, `.frame(maxHeight: .infinity)`) take
  their minimum there, as SwiftUI's do. `ScrollView(.horizontal)` proposes its
  own height to its content, so a table or list in it that takes what it is
  offered is that tall and scrolls its rows, as in SwiftUI; content taller
  than it (eager stacks) still scrolls down, which SwiftUI would cut off on a
  short terminal (A-SCROLLFIT-2 (b)): an extension no SwiftUI program can trip
  over.
- **Why:** SwiftUI's zero hides the table, so no SwiftUI program relies on it:
  one that works frames its tables, and that works the same here. The owner's
  SCROLL-FIT ruling (2026-11-08) asks for the content's size instead. Before
  it, a table was capped at the scroll view's height and scrolled its own rows
  (TABLE-IN-SCROLL-HEIGHT, which hid the page's title above it from the
  keyboard), and a list took 4,096 lines, thousands of them blank; drawn whole,
  a 10,000-row table built every row on every frame (an idle redraw 44 → 70 ms,
  debug), which the pull makes O(visible).
- **Decided:** [SCROLL-FIT](<../Historical/SwiftUI parity process/The owner's decisions of 2026-11-08.md>)
  and A-SCROLLFIT-1 to 3; built in [the SCROLL-FIT design](<../Historical/Scrolling/SCROLL-FIT design.md>)'s
  lanes P1–P9, turned on in P7 (2026-11-14). It replaces
  [TABLE-IN-SCROLL-HEIGHT](<../Historical/SwiftUI parity process/The owner's decisions of 2026-11-08.md#the-morning-page-answered-2026-11-11>)
  (2026-11-11). **Owner.**

### L20. A border is drawn round its content, not over its edge

- **SwiftUI:** `.border(_:width:)` strokes the line inside the view's bounds,
  over the edge of whatever the view draws there, and takes no room: the
  bordered view is the size of its content, and `content.padding(n).border(…)`
  is how a SwiftUI program puts room between the two (Apple's documentation;
  the semantic audit's layoutmods probe, "Considered and refuted").
- **TUI:** the line takes a cell on every side of the content, outside it,
  so a ring adds 2 columns and 2 rows (`Text("Hi").border()` is 4 × 3, and
  `width: 2` nests a second ring round the first). Nothing else is added:
  padding is the inset, as in SwiftUI, and `.padding(.horizontal, 1).border()`
  is the look `.border()` had before 2026-11-17, when it put a blank cell
  either side of the content inside its line
  (`BorderHugsContentTests`). The framework's own boxes built on the same
  path — a menu, a popover, a notification, a `GroupBox`'s box, a grouped
  `Form`'s sections, the `.roundedBorder` and `.squareBorder` fields — keep that
  cell (`bordered(…, insetsContent: true)`), so only an app's `.border` call
  changed.
- **Why:** a cell is either a glyph of the line or a glyph of the content: a
  line drawn over the content's edge would hide its first and last columns
  and rows of text. The extra blank cell the border used to add was not
  forced by the terminal, and made `.padding(1).border()` give two cells of
  room where a SwiftUI program asks for one.
- **Decided:** the owner, 2026-11-17: `.border` drops its blank cell, padding
  is the inset as in SwiftUI, the line stays outside the content, and no
  inset parameter is added. **Owner.**

### L21. A negative spacing pulls a child no further than the start of the stack

- **SwiftUI:** a stack's spacing may pull a child past the start of everything
  before it. `VStack(spacing: -30) { red 20 tall; blue 20 tall }` is 10 tall,
  blue starts 10 points above the stack's frame, and because a stack doesn't
  clip, it draws there, over whatever is above the stack. Measured 2026-11-22
  with `ImageRenderer` on macOS 15 (H-20's probe).
- **TUI:** the pull stops at the start of the stack (`FrameBuffer.appliedGap`,
  shared by `appendVertically` and `appendHorizontally`): the same stack is 20
  rows, blue over all of red. A pull no larger than what precedes it, which is
  every use found, overlaps exactly as SwiftUI's does, the later child on top.
- **Why:** no practical use for the extra pull was found: overlapping avatars
  (`HStack(spacing: -6)` to `-30`), stacked cards and a header image tucked
  behind the content under it all pull by less than the earlier view, and a
  view meant to sit above a stack is placed with `.offset` or a `ZStack`.
  Matching SwiftUI's size is cheap, but matching what it draws needs a stack to
  draw outside its own frame, which TUI's stacks can't; cutting the overflow
  would give SwiftUI's size with a different picture. Re-judge this if a real
  use, or a reason it matters, comes to light.
- **Decided:** the owner, 2026-11-22 (H20-PULL), on the measurement above.
  **Owner.**

### L22. Offered no width, a cell unsized horizontally still sizes no grid column

- **SwiftUI (measured, macOS 15.8.3, 2026-11-28):** under `.fixedSize()`, a
  grid offered no width, a wrapping cell under `.gridCellUnsizedAxes(.horizontal)`
  sizes its column after all: an 11-wide cell in a column its other cell
  makes 2 gives a column of 11 and a grid 13 wide, where TUI's is 4
  (`Tools/SwiftUIProbes/Grid narrower than its columns/h76.swift`, `h76.out`,
  case A; offered 30, SwiftUI's is 4 as well).
- **TUI:** such a cell never sizes its column, offered a width or none
  (`GridLattice.Cell.sizingWidth`); the column is its other cells' width
  whatever the grid is offered, and the cell wraps in it, its row growing to
  hold it (`GridProbeParityTests`).
- **Why:** TUI's filling cells answer the whole width there is when offered
  none, so matching would widen every grid in a stack holding a filling cell
  to the screen.
- **Decided:** the owner, 2026-11-28 (H76-UNSIZED, option (a)). **Owner.**

### L23. A squeezed grid gives a spanning cell what its narrow columns leave

- **SwiftUI (measured, macOS 15.8.3, 2026-11-28):** offered less than it wants,
  a `Grid` deals every column an equal share, and a cell spanning several
  columns gets only the sum of their shares, even where a narrow column needs
  less; the width left over goes unused. The hunt's grid (a 3-wide key and a
  wrapping description spanning two columns over a row of 1-wide cells) is 23
  wide and 3 lines at a width of 30, its description 19 wide, and 30 wide even
  offered its own ideal of 40 (`Tools/SwiftUIProbes/Grid narrower than its
  columns/h45.swift`, `h45.out`, case E).
- **TUI:** a column a spanning cell or a full-width child widened is asked what
  that cell needs, so the spanning cell gets what the narrow columns leave and
  the grid fills its offer: 28 wide and 3 lines at 30, the description 24
  wide (`GridLattice.fit`, `GridNarrowTests`). Growth a span adds to its
  columns is spread over them equally, as SwiftUI does.
- **Why:** as put to the owner with the question: the text wraps into the
  width the grid was offered rather than leaving part of it unused. No reason
  beyond choosing that option was recorded; re-judge it if a SwiftUI program is
  found that relies on the narrower layout.
- **Decided:** the owner, 2026-11-28 (H45-SPAN, option (a)). **Owner.**

### L24. A custom layout squeezed to nothing is cut

- **SwiftUI (measured, macOS 15.8):** it cuts a layout's subviews at no edge
  of the layout, so one given no room, in a `.frame(width: 0, height: 0)`,
  still draws its subviews whole, over what is next to it
  (`Tools/SwiftUIProbes/Custom layout placement (LAYOUT-UNPLACED,
  LAYOUT-ORDER)/layoutplace.out`, the "zero, placed" cases).
- **TUI:** a layout that would take room but is left none, by a stack out of
  rows or a frame of no height, draws nothing (`_LayoutCore.placing`,
  `LayoutDrawOrderTests.squeezedToNothing`). One that answers no size with
  room to spare is drawn whole past its edges, as in SwiftUI.
- **Why:** a short terminal squeezes views to nothing far more often than a
  window does, and the subviews would be drawn over the views below.
- **Decided:** the owner, 2026-12-28 ("Cut them off."). **Owner.**

## State and data flow

### S1. A dynamic property in an optional field is live

- **SwiftUI:** for `var p: MyProperty? = MyProperty()`, `update()` is never
  called, an `@Environment` inside reads its default, and nothing inside is
  bound (measured, macOS 15, decisions-DYNP cases 2 and 2b, and lane SKEY's
  probe). With a
  retroactive `extension Optional: DynamicProperty`, SwiftUI binds it and
  keeps its state across a `nil`.
- **TUI:** looks through the optional: the walk's plan names the field,
  and each body a `nil` check says whether a property is there (S2). The
  `@State` inside is bound, the `@Environment` resolved, `update()` run and
  what it changes written back, and the state survives a `nil` gap, as SwiftUI
  does with the conformance. A `weak` field is not updated, as in SwiftUI.
- **Why:** TUI does not copy a SwiftUI limitation without a very good
  reason, and this one looks incidental. It lets a property be present
  conditionally without moving it into a child view. The cost is portability
  the other way: code relying on it silently loses `update()` on SwiftUI.
- **Decided:** [A-DYNP-1](<../Historical/State and dynamic properties/Finding dynamic properties, and writing back what update() changes.md#a-dynp-1-a-property-in-an-optional-field-tui-treats-it-as-present-swiftui-ignores-it--decided-keep-it>). **Owner** (2026-10-11 and
  2026-10-12: keep unless a concrete correctness reason appears).

### S2. Dynamic properties are planned from declared types, and reach further than SwiftUI's

- **SwiftUI:** finds a view type's dynamic properties once, from the declared
  types of its fields, and installs each at its field's offset in every copy
  of the view. Only fields declared as a `DynamicProperty` are looked into;
  classes get no fields (OpenSwiftUI's reconstruction; consistent with what
  was measured: a field declared as a plain class holding a property subclass
  is never updated, and a dead `unowned` field that is not a property is never
  read).
- **TUI:** plans each type once from its fields' declared types
  ([PropertyPlan.swift](../../Sources/TUIView/State/PropertyPlan.swift)), so
  a custom `Mirror` changes nothing, and a field that cannot hold a property
  is never read. It reaches further: into properties held in optionals (S1)
  and existentials (S3; a class-bound one held `weak` or `unowned` too),
  checked by value each body; into a property subclass
  in a field declared as a plain class, held strongly, `weak` or `unowned`, by
  its object's class each body
  ([B-DYNVFIX-1](<../Historical/State and dynamic properties/Finding dynamic properties, and writing back what update() changes.md#b-dynvfix-1-a-property-subclass-behind-a-plain-class-field-is-reached-through-its-objects-class-each-body-held-strongly-weak-or-unowned>));
  into the contents of class properties (held strongly, `unowned` or `weak`;
  S6); and into modifiers
  stored in fields, whose `@State` is bound and `@Environment` resolved but
  whose properties' `update()` runs only where the modifier is applied, once,
  as SwiftUI's does (measured, DYNP `op.out` vii-c2;
  [B-DYNVFIX-4](<../Historical/State and dynamic properties/Finding dynamic properties, and writing back what update() changes.md#b-dynvfix-4-a-stored-modifiers-properties-are-updated-only-where-the-modifier-is-applied>)).
- **Why:** the owner's ruling (2026-10-12): keep what TUI supports even
  where SwiftUI does not, and fix the bugs inside each reach rather than
  dropping it (session notes `DYNV/notes.md`, `DYNV2/notes.md`).
- **Decided:** [decisions-DYNVFIX](<../Historical/State and dynamic properties/Finding dynamic properties, and writing back what update() changes.md>).
  **Owner** (2026-10-12).

### S3. A property in an existential field is bound, per concrete type

- **SwiftUI:** never binds a property held in an `any DynamicProperty` or
  `Any` field (measured 2026-10-10: `Tools/SwiftUIProbes/Dynamic property discovery/notes.md`,
  cases (vii-a) and (vii-a2)).
- **TUI:** binds, resolves and updates it, whatever the field held on the
  first frame: the walk's plan names the field, and each body reads what it
  holds (S2). Its concrete type is in its state key: a new type starts at its
  defaults, and an earlier type that comes back while the view stays finds
  the state it left.
- **Why:** a property whose type changes at one view identity keeps the view's
  own state, which no workaround on SwiftUI keeps whole.
- **Decided:** [B-SKEY-1](<../Historical/State and dynamic properties/Finding dynamic properties, and writing back what update() changes.md#b-skey-1-an-existential-propertys-new-type-starts-afresh-and-an-earlier-type-that-comes-back-finds-what-it-left>). **Owner** (2026-10-12: keep
  existential fields).

### S4. A binding to a collection's element outlives the element

- **SwiftUI:** an element binding forwards to the collection's subscript (not
  measured past the end).
- **TUI:** a read past the end answers with the value that was there, and a
  write past the end is dropped.
- **Why:** an element binding outlives the frame that made it; a row removed
  while a control still holds its binding must not trap.
- **Decided:** [§1](<SwiftUI compatibility guide.md#1-match>) (the State row: "deliberately not a plain
  forward"). **Recorded.**

### S5. A focused value read ahead of its publisher arrives a frame late

- **SwiftUI:** `@FocusedValue` readers are mostly `Commands` and toolbar
  items, updated outside the view graph (not measured).
- **TUI:** readers are views. One drawn before its publisher in the same
  walk shows a changed value one frame (about 17 ms) late; the run loop asks
  for that frame itself.
- **Why:** removing the late frame takes a second walk of every page that uses
  the API.
- **Decided:** [B34](<../Historical/Input, keys and gestures/Focus, focused values and the default focus.md#b34-a-focused-value-reader-drawn-ahead-of-its-publisher-catches-up-a-frame-later>). **Lane.**

### S6. What a class property holds is installed as the object's, and every view holding it is redrawn by its writes

- **SwiftUI:** runs a class property's `update()`, but installs nothing inside
  it: an `@State` there is a constant binding of its initial value, and an
  `@Environment` reads its default, each with a run-time warning (measured
  2026-10-10: `Tools/SwiftUIProbes/Dynamic property discovery/op.out`, case vii-f).
- **TUI:** installs what the object holds — held strongly, `unowned` or
  `weak` — as the object's
  ([PropertyWalk+Objects.swift](../../Sources/TUIView/State/PropertyWalk+Objects.swift)).
  Its `@State` is the object's own, which no view's key holds: two views
  showing one object read and write one state, no change of the views holding
  it moves or drops it, and a write redraws every view drawn holding it, one
  served from the memo included. An object made anew with each value of the
  one view holding it keeps that view's state from frame to frame, as a view
  value's `@State` does. Its ids are its own. Its `@Environment` is each
  holding view's while that view's body and what it built run. In a closure
  dispatched from inside a holder — a click, a key, a gesture, a `.task` —
  it is that holder's; at rest — a timer, a detached task — the first view's
  drawn holding it. Every holder
  walks it before its body, and its own `update()` runs there, as SwiftUI's
  does.
- **Why:** the owner's ruling (2026-10-12) keeps what TUI supported: a
  class wrapper made per view value, and `@Environment(Model.self)` inside
  one. Binding it per view, as before, sent one view's writes into another's
  state and read another's environment in its closures (DYNV bugs 3 and 4).
- **Left:** an environment-scoped action read through the object from a
  timer or a detached task, such as `dismiss`, acts for the first view drawn
  holding it; read it in the view instead. (From a click, a key, a gesture or
  a `.task`, it acts for the holder it was dispatched from: a sheet's Done
  calls the sheet's `dismiss`.) The `@State` in an enum's case inside
  a long-lived object is the case's payload's: setting the case anew starts it
  at its defaults, and a payload kept and put back brings its state back. And
  an object made on demand in a body and kept, first shown in the pass it was
  made in, is taken for one made with the view's value: after another such
  object at its place, it starts from that one's state, which that one takes
  back when it is shown again.
- **Decided:** [B-DYNVFIX-3](<../Historical/State and dynamic properties/A class property held by several views.md#b-dynvfix-3-what-a-class-property-holds-is-the-objects-every-view-drawn-holding-it-is-redrawn-by-its-writes-each-reads-its-own-environment-while-it-draws-and-an-object-made-with-a-view-value-keeps-its-views-state>). **Lane.**

### S7. A wrong-typed write through an `AnyHashable` projection is dropped and reported

- **SwiftUI:** `Binding<AnyHashable>(_:)` force-casts a written value to the
  base binding's type, so a value of any other type traps (measured
  2026-10-18: `AnyHashable(Int8(7))` written through a projection of a
  `Binding<Int>` fails its cast; probe `Tools/SwiftUIProbes/Small parity items (PARITYMISC)/binding_anyhashable.swift`).
- **TUI:** reports it through `SoftTrap`, which stops a debug build as
  SwiftUI's trap would; a release build drops the write and the base keeps its
  value
  ([Binding+AnyHashable.swift](../../Sources/TUIView/State/Binding+AnyHashable.swift),
  `BindingTests`).
- **Why:** a soft trap is the framework's answer to a programming error with a
  safe fallback: loud where the developer is looking, never a crash in someone's
  terminal. S4 drops a write past a collection's end for the same reason.
- **Decided:** [B-PARITYMISC-1](<../Historical/Controls and forms/Sliders, selections and search.md#b-paritymisc-1-a-wrong-typed-write-through-an-anyhashable-projection-is-reported-and-dropped>). **Lane.**

---

### S8. A closure or `Binding` counts as changed below a parent's write, and an environment is compared whole

- **SwiftUI:** when a parent's body runs again, compares each child's new value
  with its old one, and draws the child again only if the value changed or a
  dependency it tracked did — its state, an environment key it read, an
  observed property it read. A child holding a `Binding`, or a closure whose
  captures didn't change, stops being drawn again after a write or two; one
  whose closure captured what changed goes on being drawn (measured:
  `Tools/SwiftUIProbes/Plain body re-evaluation`). A partial `==`, or a read it
  cannot track, is served stale.
- **TUI:** does the same by comparing fields, for a `ForEach` row, an
  `.equatable()` view and any composite from an app's own modules, and for those
  serves stale as SwiftUI does what nothing tracks. Below a parent's write — a
  view's own `@State`, or an `@Observable` property its body read — a closure or
  a `Binding` in a composite counts as changed, for good, so the view is drawn
  again each time; a `ForEach` row or `.equatable()` view holding either isn't
  re-checked and is drawn again too. A type holding an existential isn't
  memoized at all. A composite's field of plain data every byte of which is
  defined is compared by its bytes, as SwiftUI compares it (measured, O-26,
  2026-11-21: `Tools/SwiftUIProbes/POD-COMPARE`), and so is a view of
  such data, `Equatable` or not; `.equatable()` by its bytes or its `==`; another
  field by its `==`, or by its fields; a `ForEach` row by its element's `==`. Its
  environment is compared whole — every key, but
  the few no row can draw differently for — not key by key as the row read them
  ([Render cycle](<../How TUI works/Render cycle.md>),
  "Re-checking Rows After a Parent Writes" and "Memoizing Your Own Views";
  `RecheckTests`, `SoftDrainTests`, `EnvironmentStampTests`,
  `PlainMemoCorrectnessTests`). What a `ForEach` closure or a row's builder reads
  marks every row below the row's parent for a re-check, rather than the one row
  that read it. Above no write, a closure or a `Binding` is ignored, since the
  parent only ran because the walk runs it: there, TUI matches SwiftUI.
- **Why:** TUI can't see into a closure's context without reflection the runtime
  does not offer, and giving up can only lose a saving, never draw a wrong cell;
  a `Binding`'s value is not in the bytes of the row that holds it; comparing the
  environment whole costs one comparison per environment instead of a record of
  every key each row read. A builder's reads are the parent's view of its rows,
  as SwiftUI re-evaluates a `ForEach` whose closure read what changed.
  `TUI_RUN_BODY_ON_EVERY_FRAME=1` turns the memo on composites off: every
  composite's `body` then runs each frame, and a read nothing tracks is refreshed
  by any frame.
- **Decided:** Option C, approved by the owner on 2026-09-26 and again on
  2026-10-25 ("land convergence now, and then Option C"). The memo on an app's
  composites, on by default, the owner on 2026-11-02. Current.

## Environment

### E1. Two environment values are read-only constants

- **SwiftUI:** `\.layoutDirection` and `\.sidebarRowSize` are settable.
  Right-to-left mirrors every horizontal layout, and a sidebar row size
  resizes sidebar rows (Apple's documentation).
- **TUI:** always `.leftToRight` and `.medium`, and a write does not
  compile. `flipsForRightToLeftLayoutDirection(_:)` returns the view.
- **Why:** nothing would honour a write yet, and a write that is accepted and
  ignored is what rule 2 forbids.
- **Decided:** [B1](<../Historical/Layout and geometry/Safe areas, size classes and layout direction.md#b1-layoutdirection-is-read-only-always-left-to-right>), [B74](<../Historical/Lists, tables and tabs/Badges and the prominence of a row.md#b74-sidebarrowsize-is-read-only-always-medium>). **Lane** (2026-10-12: the
  owner still wants right-to-left, out of scope for now). `\.legibilityWeight`
  was a third, and is settable and honoured since 2026-10-13 ([B2](<../Historical/Colour and styling/Content levels, foreground styles and legibility weight.md#b2-legibilityweight-is-settable-and-every-text-drawing-site-steps-its-weight>)).

### E2. Reduce motion holds TUI's own spatial animations still

- **SwiftUI:** `\.accessibilityReduceMotion` reports the system's Reduce
  Motion setting, and the app decides what to change (Apple's documentation;
  not measured).
- **TUI:** under it, an animated change of `.offset`, `.position`, padding
  or a fixed `.frame`, a visual effect's offset, a shadow's offset, an
  `.animated` scroll transition's offset and a drag preview's flight jump to
  their end. Fades, colours, a shadow's radius, the focus breath, spinners and
  progress still animate. An app's own
  `Animatable` values are left to the app, as in SwiftUI. The value comes from
  the user's `TUI_REDUCE_MOTION`, the app's TUI-only
  `Scene.reduceMotion(_:)`, or, unless the variable says otherwise, the system
  setting only where TUI is sure
  the user is at this machine (refusal review O1, 2026-10-14): the machine an
  app runs on need not be the one its user sits at
  ([ReduceMotion.swift](../../Sources/TUIApp/Environment/ReduceMotion.swift#L4-L9)).
- **Why:** the owner's reading: motion means movement in x and y, and the
  framework's own movement should honour the setting.
- **Decided:** [A-D3M-1](<../Historical/Shapes, effects and animation/Accessibility settings - reduce motion, transparency and contrast.md#a-d3m-1-what-else-reduce-motion-should-hold-still--decided-2026-10-05>), [C-FU2-1](<../Historical/Shapes, effects and animation/Accessibility settings - reduce motion, transparency and contrast.md#c-fu2-1-reduce-motion-does-not-hold-still-an-apps-own-animations>).
  **Owner** (2026-10-05).

### E5. The display preferences come from the user's variables, and from the host only where it is local

- **SwiftUI:** `\.accessibilityReduceTransparency`,
  `\.accessibilityDifferentiateWithoutColor` and `\.colorSchemeContrast`
  report the system's settings, and the system's controls change with them
  (Apple's documentation; not measured).
- **TUI:** each is set by the user's `TUI_REDUCE_TRANSPARENCY=1`,
  `TUI_DIFFERENTIATE_WITHOUT_COLOR=1` or `TUI_INCREASE_CONTRAST=1`, or
  by the host's setting only where TUI is sure the user is at this machine,
  as reduce motion is (E2): macOS's Reduce transparency, Differentiate without
  colour and Increase contrast, and GNOME's high contrast (GNOME has no
  setting for the other two). Reduce transparency draws every material and
  glass opaque. TUI's own drawing does not change for increased contrast
  (its palettes keep their contrast floors either way) or for differentiate
  without colour (its own non-colour cues are to be designed apart, under the
  focus colour rules); both are reported for the app's views to read. The
  values are read-only, and SwiftUI's underscored setters write them.
- **Why:** the machine an app runs on need not be the one its user sits at,
  so a host setting counts only with positive evidence (refusal review O1).
- **Decided:** owner ruling P5 (c), 2026-10-23
  ([VISUALS](<../Historical/Shapes, effects and animation/Accessibility settings - reduce motion, transparency and contrast.md#p5-reduce-transparency-differentiate-without-colour-and-increase-contrast-are-read-as-reduce-motion-is>)).
  **Owner.**

### E4. A key a locale's language lacks reads English, not the key

- **SwiftUI:** a `Text` under `.environment(\.locale, _)` reads its key in
  that locale's language only: where the language's table lacks the key it
  shows the key itself; where the app has no table in that language at all it
  reads the development language's (measured 2026-10-18, macOS 15, an app
  bundle with `en`, `de` and `fr` tables; probe `Tools/SwiftUIProbes/Small parity items (PARITYMISC)/locale/`).
- **TUI:** reads it in that language and then in English, every place in
  turn, as it reads every key — so a key the German table lacks reads its
  English words under a German locale rather than `greeting.title`
  (`LocalizationService.reading(_:swiftUIKey:tableName:bundle:in:)`,
  `LocaleStringLanguageTests`).
- **Why:** TUI keeps the fallback every one of its lookups has, rather than
  copying a limitation: a missing translation shows the text it stands in for.
- **Decided:** [B-PARITYMISC-5](<../Historical/Localization/Which language a key is read in.md#b-paritymisc-5-a-locale-override-re-reads-a-texts-key-not-a-buttons-title>). **Lane.**

### E6. The size classes follow the terminal's size

- **SwiftUI:** on macOS, `\.horizontalSizeClass` and `\.verticalSizeClass`
  are `.regular` for every window, whatever its size (Apple's documentation;
  [B3](<../Historical/Layout and geometry/Safe areas, size classes and layout direction.md#b3-size-classes-are-settable-and-nothing-tui-draws-reads-them>)).
  On iOS they follow the device and its orientation: an iPhone is compact
  across, and compact in height on its side.
- **TUI:** each is `.compact` where the terminal is narrower than 80 columns,
  or shorter than 24 rows, and `.regular` otherwise, so an iPhone-first
  layout's compact branch runs in a small terminal, and TUI's own views adapt
  as they do to a written `.compact`: a split view collapses into a stack, a
  popover becomes a sheet, a short terminal's sheet a full-screen cover, a
  tab view's bar becomes its one-row strip. A compact table is the exception
  (COMPACT-TABLE-1): where SwiftUI's on iPhone shows its first column alone
  and no header, TUI's keeps its header and as many columns as fit. The first
  column always stays, keeping 20 cells (or its stated ideal) before a column
  beside it gives way, and is cut to that before any other is dropped; beside
  it the others at their minimum widths, the sort column first, then by
  `TableColumnContent.compactPriority(_:)` (TUI's own; SwiftUI has no column
  priority), then from the left; alone only where not even two columns fit
  (`TableColumnFit`, `_TableCore.compactlyFitted(_:)`, `TableCompactTests`).
  It generalises the file panel's fit (IF1-FIX, 2026-12-08: at 64 columns a
  compact panel drew the names alone, with room for Size and Date Modified),
  whose count is now `TableColumnFit`'s; the panel still fits its own columns
  and stays regular across, so Kind gives way first whatever the sort.
  The classes follow a resize. What an app
  writes wins: `.environment(\.horizontalSizeClass, …)` on a view, or on its
  scene. The run loop publishes them at the root of each frame's environment,
  writing only a compact class, so a terminal of 80 × 24 or more has the
  environment it always had, and a resize that crosses neither threshold
  changes nothing in it (`EnvironmentValues.init(sizeClassesOfTerminalWidth:height:)`,
  `SizeClassFromTerminalTests`). A view drawn with no terminal, such as
  `renderToBuffer` in a test, keeps `.regular`.
- **Why:** an app written for the iPhone first has its compact layout ready,
  and a terminal in a split pane or a small window needs it. 80 × 24 is the
  size a terminal opens at, and the size TUI assumes where it knows none
  (`\.terminalWidth`, `\.terminalHeight`), so it is the size an app can count
  on: one smaller in either direction is compact in it.
- **Decided:** the owner, 2026-12-07 (the iOS list, question 3), superseding
  B3's "change no default". **Owner** (2026-12-07). The compact table:
  COMPACT-TABLE-1, the owner, 2026-12-09 (Q8 (b)), superseding B3's first
  column alone. **Owner** (2026-12-09).

---

## Focus and input

### I1. ⌘ shortcuts bind to a stand-in modifier

- **SwiftUI:** `.keyboardShortcut("s")` is ⌘S; `onCopyCommand` and its
  siblings answer ⌘C, ⌘X and ⌘V (the SDK's declarations and Apple's
  documentation).
- **TUI:** no terminal reports ⌘ on a key in its legacy encodings, so the
  default `.command` is remapped when the shortcut registers, to whatever the
  TUI-only `.commandKey(_:)` names: Control by default, or Option, a bare key,
  or nothing. Under the kitty keyboard protocol a ⌘ chord the terminal passes
  on is delivered with `.command`, as SwiftUI's, but only to `onKeyPress` and
  to shortcuts: a shortcut fires on a real ⌘ only where the app asks
  (`.keyboardShortcutsMatchCommand()`), and on its stand-in always.
- **Why:** a terminal keeps some ⌘ chords for itself (⌘C, ⌘V and ⌘Q nearly
  always, more on some), so a shortcut on a real ⌘ would work on one terminal
  and not the next; the stand-in works on all of them. And delivered to what
  matches a bare key, ⌘K would type a `k` into a field and fire every bare-`k`
  binding.
- **Decided:** [Terminal compatibility survey.md](<../Terminals/Terminal compatibility survey.md#command-is-never-reported>),
  [B-D1K-1](<../Historical/Input, keys and gestures/The kitty keyboard protocol and modified keys.md#b-d1k-1-under-the-kitty-keyboard-protocol-a--chord-is-delivered-to-onkeypress-and-to-shortcuts-on-request>). **Medium.**

### I2. Shift on a typed character is the character's case

- **SwiftUI:** on macOS `KeyPress.modifiers` has Shift for `!` (not
  measured).
- **TUI:** a key that typed a character has Shift only when the character is
  uppercase: `A` has it; `!`, `+` and `_` do not, on every terminal and under
  the kitty protocol too. A shortcut's Shift is read from case. A key the
  terminal composed arrives composed (Option-A as `å` without Option as Meta).
- **Why:** the legacy encodings send only the character. One rule makes an
  event the same on every terminal.
- **Decided:** [§1](<SwiftUI compatibility guide.md#1-match>) (the Key presses row),
  [Terminal compatibility survey.md](<../Terminals/Terminal compatibility survey.md>). **Medium.**

### I3. Unbound Ctrl-H, I, J, M and [ act as Backspace, Tab, Return and Escape

- **SwiftUI:** on macOS these chords are mostly inert (the text system binds
  ⌃H to delete backward; not measured).
- **TUI:** under the kitty protocol, where they arrive as themselves, a
  chord nothing binds goes round once more as its legacy key. A binding on it
  still wins.
- **Why:** on every legacy terminal they are those keys, and users' habits are
  built on that.
- **Decided:** [B-D1K-3](<../Historical/Input, keys and gestures/The kitty keyboard protocol and modified keys.md#b-d1k-3-ctrl-h-i-j-m-and--fall-back-to-their-legacy-keys-when-nothing-binds-them>). **Lane.**

### I4. `.focusable(false)` covers a subtree, and is additive

- **SwiftUI:** `.focusable(false)` speaks for one view: on a `VStack` it leaves
  the buttons inside focusable (Apple's documentation, per semantic audit
  item 29; not measured).
- **TUI:** it reaches every control in the subtree, and an inner
  `.focusable(true)` does not reopen a subtree an ancestor closed. A click
  still activates. A plain button under it is its label alone: elsewhere it
  keeps two cells in front of the label for the focus bullet, which it can
  never show here.
- **Why:** a TUI modifier wraps a subtree. Additive is what stops a Tab
  stop appearing with nothing drawn behind it.
- **Decided:** [FocusableModifier.swift](../../Sources/TUIFoundation/Modifiers/FocusableModifier.swift#L37-L43).
  **Recorded.**

### I5. The first control takes the focus by itself

- **SwiftUI:** `prefersDefaultFocus(_:in:)` applies "when no other view has
  focus" (Apple's documentation; its examples are tvOS's, and macOS was not
  measurable offscreen).
- **TUI:** a screen or a newly presented sheet focuses its first control by
  itself. That automatic choice does not count as a view having the focus
  until something happens to it: the user moves the focus, clicks or scrolls
  it, or presses a key while it holds the focus, or the app or `.defaultFocus`
  moves it. Until
  then a preferred default takes over from it, on whichever frame its scope
  appears (pinned by `takesTheUntouchedAutomaticFocus`, `doesNotSteal` and
  `declinedKeyEndsTheAutomaticChoice`). A focus the user, an `@FocusState`
  write or `.defaultFocus` placed is never taken. Nor is the focus given to a
  section the app emptied: once an `@FocusState` is set to `nil` (or `false`)
  while one of its controls holds the focus, nothing in that section is
  focused until Tab, an arrow or a click puts the focus somewhere, as in
  SwiftUI (narrowed by the owner's ruling O-12 (a), 2026-11-21; pinned by
  `FocusStateResignTests`). A sheet presented meanwhile still focuses its
  first control.
- **Why:** a keyboard interface needs somewhere to start. An app that resigned
  the focus asked for none, and Tab or an arrow from no focus enters the ring
  at its edge.
- **Decided:** [B35](<../Historical/Input, keys and gestures/Focus, focused values and the default focus.md#b35-what-when-no-other-view-has-focus-means-for-a-preferred-default>). **Owner** (2026-10-12: an explicit focus overrides the
  default, and the automatic choice must not count as held; shipped
  2026-10-13). **Owner** (2026-11-21, O-12 (a), hunt FOCUS-6): narrowed, an
  app's `@FocusState = nil` is honoured.

### I6. Undo keys are Control chords, and TUI's own undo manager raises nothing

- **SwiftUI:** undo is ⌘Z, and `NSUndoManager` raises on an unbalanced group
  (the raise measured on macOS 15, B-D1K-5).
- **TUI:** a text control coalesces a typing run into one undo step, as
  the macOS text system does (measured on macOS 15.8, B-D1K-6; until
  2026-10-18 each input event's edits were one step). The keys are data: undo on
  Ctrl-Z, Ctrl-minus and Ctrl-/; redo on Ctrl-Y (a text control's yank while
  one has the focus), Ctrl-Shift-Z, Ctrl-_ and Option-_,
  replaced app-wide with `.undoShortcuts(_:)`. A `SecureField` registers
  nothing. Where Foundation has no `UndoManager` (Linux, Windows), TUI's own does
  nothing, or makes a step of its own, where `NSUndoManager` raises, and posts
  no notifications.
- **Why:** a terminal app that raised would die holding the terminal in raw
  mode. Ctrl-Z is the key a terminal user reaches for.
- **Decided:** [B-D1K-5](<../Historical/Text, editing and the clipboard/Undo.md#b-d1k-5-undomanager-on-linux-is-tuis-own-without-notifications-or-selectors>), [B-D1K-6](<../Historical/Text, editing and the clipboard/Undo.md#b-d1k-6-a-text-controls-undo-steps-are-per-event-they-last-as-long-as-the-control-an-editors-longer-and-a-secure-field-has-none>),
  [B-D1K-7](<../Historical/Text, editing and the clipboard/Undo.md#b-d1k-7-the-undo-and-redo-keys-are-data-ctrl-z-among-them-redos-reach-only-some-terminals-and-the-status-bar-is-the-route-everywhere>). **Owner** for Ctrl-Z (2026-10-04); **Lane** for the
  rest.

### I7. Clipboard commands and shortcut localization

- **SwiftUI:** `onCopyCommand`, `onCutCommand` and `onPasteCommand` move item
  providers of any type; `KeyboardShortcut.Localization.automatic` remaps a
  shortcut for the keyboard layout and mirrors it right-to-left (Apple's
  documentation, B8).
- **TUI:** the commands exist on Apple platforms only (gated on
  `UniformTypeIdentifiers`, so they fail to compile on Linux and Windows rather
  than do nothing). Where the terminal speaks OSC 5522
  they carry any type, as SwiftUI's do: a copy writes every representation its
  items register that has a MIME type beside their text, and a paste reads every
  type the clipboard holds that the focused view's paste commands accept, by
  `UTType` conformance. Elsewhere they carry text: a copy writes every item that
  loads as a string, one per line (a copy of no text at all copies nothing), and
  a paste offers the clipboard's text, triggering only for a type that accepts
  text. A copy goes to the terminal's clipboard by OSC 52
  where the terminal writes it, or to this machine's only when the user is
  provably at this machine, and otherwise says in the status bar that nothing
  was copied
  ([ClipboardWriter.swift](../../Sources/TUIFoundation/App/ClipboardWriter.swift#L65-L76));
  a paste is the terminal's bracketed paste, the app's own last copy or the
  local helper, never an OSC 52 read. SwiftUI's own `copyable`, `cuttable`,
  `pasteDestination` and `PasteButton` need no item providers and carry text
  on Linux and Windows too (Windows through the Win32 clipboard), so no
  TUI-only spelling is needed. Every `Localization` behaves
  as `.custom`: AppKit's remap for the keyboard layout is compiled code that
  cannot be copied, and needs to know what the user's layout can type, which a
  terminal does not say; mirroring (five pairs, documented in `NSMenuItem.h`)
  is [slated](#slated-to-change) to follow right-to-left.
- **Why:** a terminal's clipboard holds one string, and a terminal reports the
  character typed, not the key's place on the keyboard.
- **Decided:** [B8](<../Historical/Input, keys and gestures/How keys are named - shortcut symbols and spellings.md#b8-keyboardshortcutlocalization-is-recorded-and-every-strategy-behaves-as-custom>); decisions B9, answered on 2026-10-12 (the
  owner asked whether OSC 52 was in the path, and what portable versions would
  take) and removed, since nothing was left to build. **Medium.**

### I8. A row's selection waits for a gesture on the row

- **SwiftUI:** a plain-style button fails when its press is released off it,
  and a drag attached to it then reports its end (measured, macOS 15.8, lane
  17g's probes). A `List` selects the row at the press, before a double tap
  on the row is decided.
- **TUI:** a control that acts on its click is a recognizer, as on macOS
  (B89's fuller version, 2026-10-27). One that acts on the press itself, such
  as a text field or a slider, waits for the gestures ahead of it to give up.
  A `List` row selects at the release, so a `.gesture(TapGesture(count: 2))`
  on the row holds its selection back by the double-tap interval.
- **Why:** TUI's list selects at the release, where a click is told from a
  reorder drag. Selecting at the press would be a change to the list, not to
  the arena, and has not been made.
- **Decided:** [B89](<../Historical/Input, keys and gestures/Gestures, taps and the press a control takes.md#b89-a-control-takes-the-press-once-the-gestures-ahead-of-it-give-up-it-cannot-wait>). **Lane.**

### I9. Gesture timing

- **SwiftUI:** a table row's double-click uses the system's interval, 0.5 s.
- **TUI:** a long press ends, and a multi-tap gives up, on the first frame at
  or past its deadline, counted from the event that armed it. A tap's next click counts if released within 0.35 s of
  the last release, as measured on SwiftUI; a list row's double-click counts
  presses within 400 ms. A
  drag's velocity is a least-squares fit of the last 100 ms of reports, as
  UIKit's pan recognizer fits them (SwiftUI's own estimator is unknown). A
  disabled view's gestures are given up at the disable, as on macOS, on the
  frame after the one that disabled it (B-F2-2, no longer a deviation).
- **Why:** the run loop checks deadlines at each frame's start, and each click
  interval follows its own macOS counterpart: a tap's the measured tap, a
  row's `NSTableView`'s (B92, B93).
- **Decided:** [B91](<../Historical/Input, keys and gestures/Gestures, taps and the press a control takes.md#b91-a-drags-velocity-is-an-average-of-the-report-to-report-speeds>), [B92](<../Historical/Input, keys and gestures/Gestures, taps and the press a control takes.md#b92-timed-recognizers-run-on-the-frame-clock>), [B93](<../Historical/Input, keys and gestures/Gestures, taps and the press a control takes.md#b93-two-double-click-windows-a-rows-and-a-taps>),
  [B-F2-1](<../Historical/Input, keys and gestures/Gestures, taps and the press a control takes.md#b-f2-1-a-press-drained-before-the-frame-that-fails-a-double-tap-restarts-it>), [B-F2-2](<../Historical/Input, keys and gestures/Gestures, taps and the press a control takes.md#b-f2-2-a-disabled-views-gestures-are-given-up-at-the-next-press-as-a-removed-views-are>). **Lane.**

### I10. Drag and drop stays inside the app

- **SwiftUI:** payloads are `Transferable` and can leave the app; a drop
  operation decides the pointer's badge and what the source is told;
  spring-loaded controls highlight while a drag waits over them, and after
  the user's spring-loading delay (Apple's documentation, B10 and B82).
- **TUI:** a payload needs no `Transferable` and never leaves the app. A
  drop's action gets a `DropInfo` carrying the cell and the modifiers held at
  release. `.copy`, `.move`, `.delete` and `.alias` all accept a drop; only
  `.cancel` and `.forbidden` refuse it. A one-cell badge on the preview, not
  the pointer, names the proposed operation: `+`, `↗` or `⊘`, and none for a
  move, a delete or a cancel. A drop session's `localSession` is
  never `nil`. A spring-loaded control activates after the user's
  spring-loading delay where the session is local, and half a second
  elsewhere (or `TUI_SPRING_LOADING_DELAY`, or an app's
  `.springLoadingDelay(_:)`), drawn hovered while it waits and pressed as it
  fires, as macOS draws it.
- **Why:** there is no system pasteboard to drag through, CoreTransferable is
  Apple-only, and a terminal's mouse reports carry the modifiers through the
  whole drag.
- **Decided:** [B10](<../Historical/Input, keys and gestures/Drag and drop.md#b10-item-provider-drag-and-drop-stays-in-the-app-and-only-cancel-and-forbidden-change-a-drop>), [B82](<../Historical/Input, keys and gestures/Drag and drop.md#b82-spring-loading-a-paused-drag-activates-a-control-drawn-waiting-and-firing>), [B83](<../Historical/Input, keys and gestures/Drag and drop.md#b83-the-drag-and-drop-session-values-ship-nothing-hands-them-out-yet>),
  [DragAndDropSession.swift](../../Sources/TUIFoundation/Input/DragAndDropSession.swift#L16-L23).
  **Medium.**

### I11. A content shape is whole cells, and shapes only the frame it is written on

- **SwiftUI:** `contentShape(_:eoFill:)` makes a view hit-test against the
  shape's path, in points; each view is hit-tested against its own shape, so
  in `.contentShape(Circle()).padding().onTapGesture { … }` the gesture
  answers inside the circle only, the padding taking no hits (Apple's
  documentation; not measured).
- **TUI:** a content shape is the cells its shape covers at least half of,
  the rule a clip keeps a cell by ([C9](#c9-a-clip-shape-keeps-or-clears-whole-cells)).
  The view's own regions are cut to them, and so are those of the modifiers
  whose frame is the shape's — `.contentShape(Circle()).onTapGesture { … }`,
  a `Button` whose label it shapes; a modifier with a `.padding()` or a
  `.frame` between it and the shape has a frame of its own, and takes all of
  it. A `Rectangle` keeps the frame (`ContentShapeTests`).
- **Why:** a view's hit area is its frame here (refusal review P3), and the
  shape reaches the modifiers around it as markers in its buffer, at the
  frame's corners: a modifier laid out at another frame finds none of its own
  size. Hit-testing each view against its shape would change how every hit
  area is found, which the frame-as-hit-area rule does not ask for.
- **Decided:** [B-W1B-3](<../Historical/Shapes, effects and animation/Shapes.md#b-w1b-3-a-content-shape-is-carried-to-the-modifiers-around-it-as-geometry-markers>). **Lane.**

### I12. `sensoryFeedback`'s `.error` and `.warning` ring the bell

- **SwiftUI:** `sensoryFeedback(_:trigger:)` and its `condition:` and closure
  forms play haptic feedback when the trigger changes; on macOS most kinds
  play on no hardware ("Only plays feedback on iOS and watchOS", Apple's
  documentation), `.alignment` and `.levelChange` on a Force Touch trackpad.
- **TUI:** `.error` and `.warning` ring the terminal's bell, once per change
  of the trigger the frame sees, never for its first value, and once a frame
  with every other ring (`\.ringBell`, a control's refused input). Every other
  kind (`.success`, `.selection`, `.impact`, …) is unavailable, so it fails to
  compile, its message naming `.error`, `.warning` and `\.ringBell`
  ([SensoryFeedback.swift](../../Sources/TUIFoundation/Modifiers/SensoryFeedback.swift),
  `SensoryFeedbackTests`).
- **Why:** the bell is the one feedback a terminal has, and it says "no": the
  two kinds that mean something went wrong can say it; a `.success` would say
  the opposite, and a `.selection` would ring on every arrow.
- **Decided:** [the owner's decisions of 2026-11-08](<../Historical/SwiftUI parity process/The owner's decisions of 2026-11-08.md#the-api-polish-questions-answered-2026-11-10>),
  BELL. **Owner** (2026-11-10).

### I13. A lazy stack focuses a row it has not built when a `@FocusState` or `.defaultFocus` names it

- **SwiftUI:** a `LazyVStack` makes only the rows near the screen, and a
  `@FocusState` set to a value bound in a row it has not made, or a
  `.defaultFocus` naming one, finds no control: the focus stays where it was,
  or goes to the first control (measured, macOS 15,
  `Tools/SwiftUIProbes/Focus state on rows off screen` and `Default focus on
  rows off screen`).
- **TUI:** the stack looks for the row, as its eager stack's rows are found:
  first the row whose `ForEach` id is the value, found by the ids alone and
  built alone (`.focused($focus, equals: item.id)`, the usual idiom), then,
  only where that row does not bind the value, every row out from the window,
  each built against a scratch focus manager, without running its
  `onAppear` and keeping none of the state drawing it made, a slice of each
  frame (4 ms) while the frames go on drawing, until one binds the value or
  every row has been looked at. The row is focused and scrolled into view. A
  move of the focus meanwhile, by a key, a click, the pointer or the app,
  ends the search, so a late find never takes the focus from where it was
  put; a newer write replaces it. A search that found nothing is not made
  again for the same value while the rows stay the same, however often the
  value is written. A default whose control has not been drawn anywhere
  waits a pass, so only the column its controls drew in looks, and a default
  on a field outside the stack walks none of its rows; the first control is
  not focused meanwhile
  ([StackBoundFocusSeek.swift](../../Sources/TUIFoundation/Views/StackBoundFocusSeek.swift),
  [StateStorage+ThrowawayDraws.swift](../../Sources/TUIView/State/StateStorage+ThrowawayDraws.swift),
  `LazyStackFocusSeekTests`, `WindowedFocusStateSeekTests`,
  `WindowedDefaultFocusSeekTests`). Measured (2026-12-07): a write naming row
  300, 10,000 or 100,000 of 100,001 rows by its id builds that one row, the
  frame costing 29, 31 and 70 ms in a debug build with the window's own rows.
  In release (`Stress` `session/lazy-focus-*`, 80×24, 2026-12-08, the machine
  busy), searching 4 ms a frame: a frame during a search took 6.8 ms on
  average (p95 9.6 ms), 7.4 ms (p95 12.1 ms) for a value no row binds; the row
  at 100,000 bound by a value that is not its id was found 1,457 frames and
  9.6 s after the write; a value no row binds had been looked for in all of
  100,001 rows after 1,653 frames, 13.4 s, and of 10,001 after about 120
  frames, 0.7 s. Found by its id, the row at 100,000 took one or two frames,
  14 ms on average. The run's peak resident size grew from 400 to 2,000
  frames (49 to 55 MB for a value no row binds), in smaller steps the longer
  the run (195 searches of 10,001 rows peaked at 80 MB, 48 at 75 MB), with
  every cache's entry count the same after 22 searches as after 2 (debug):
  no store grows by a search.
- **Why:** the owner's principle for lazy containers (2026-12-06): a lazy
  container gives up behaviour only where keeping it costs, and SwiftUI's
  gives up more than it needs. Found by its id, the row costs one build
  however far down it is; the search, paid only by a value no id names, takes
  a slice of each frame until it ends, so no frame is slow and no row is out
  of reach.
- **Decided:** APPROVED by the owner, 2026-12-07. Proposed 2026-12-06 (the
  lazy containers' limits, item 1). The owner's words: it is defensible to
  take a little longer on a first frame, such as opening a view or loading
  a dataset, where a per-frame cost in steady state would be another story;
  and better to take a while than to fail only sometimes. The search was
  first bounded to the 256 rows nearest the window, on one frame, so a row
  bound by some other value past them was not found; on the owner's word the
  same day it goes on, a slice a frame, to the end. The end over rows that
  change while it looks (owner, 2026-12-27, TUI-LAZY-SEARCH b): a search that
  has looked at every row and seen them change goes round once more, from the
  window, and a value that lap finds no row for is dropped, whatever the rows
  did during it. Before, each lap that saw a change took another, so over a
  log that never stops growing a value no row binds was looked for for good.
  The bound is the data's, each row twice at most; a row that comes to bind
  the value afterwards is not focused until the app writes the value again.

### I14. A paging tab view turns its page with ← and →, from its dots or from inside the page

- **SwiftUI:** `TabView` in `.tabViewStyle(.page)` (iOS, tvOS, watchOS)
  turns its page with a swipe, whether or not
  `.page(indexDisplayMode:)` shows the dots; the dots themselves turn it with
  a tap on either side. Not measured: Apple's documentation and the platforms'
  behaviour.
- **TUI:** there is no swipe. The dots are a Tab stop, and ← and → turn the
  page from there. They also turn it from inside the page: the page hears the
  arrows the focused control lets go through the move-command route (the one
  `onMoveCommand` uses), so a text field or a slider keeps its arrows, and
  from a button the page turns and the focus moves to the new page's first
  control. Under `.never` that is the keyboard's way to turn the pages, and a
  page with nothing to focus makes the tab view itself the Tab stop, its dots
  drawn over the page's bottom row while it has the focus. The arrows step
  over a disabled page and stop at the ends
  ([TabViewPage.swift](../../Sources/TUITabs/Views/TabViewPage.swift),
  `TabStripHandler.turnPage`, `TabViewPageTurnFromInsideTests`,
  `TabViewPageStyleTests`).
- **Why:** a terminal has no swipe, and a keyboard user must be able to turn
  the pages whatever the dots show. Arrows a control does not use are the
  ones a horizontal scroll view passes on, so the page takes only those.
- **Decided:** the owner's ruling PAGE-NEVER (c), 2026-12-08, on the open
  questions of 2026-12-07; the Tab stop for a page with nothing to focus is
  the lane's. **Owner** (2026-12-08).

### I15. A focusable view shows its focus as a tint behind it, not a ring round it

- **SwiftUI:** on macOS a view made focusable with `focusable(_:interactions:)`
  is drawn with a focus ring round it while it has the focus (Apple's
  documentation of `focusEffectDisabled(_:)`). A probe on 2026-12-27 (macOS
  15.8.5) could not read the ring: run from a shell its window is never key,
  and a ring is drawn only in a key window, so a focused `TextField` showed
  none either. What it did read: a `focusable()` view is focused as soon as
  it is shown, the first responder is SwiftUI's own proxy view with the
  default `focusRingType` and empty `focusRingMaskBounds`, and focus adds no
  AppKit view or layer, so a ring, if drawn, is SwiftUI's own drawing; a view
  focusable for `.activate` alone does not take the focus without keyboard
  navigation turned on (`Tools/SwiftUIProbes/Focus effect on a focusable view
  (I15)/focusring.out`, `NOTES.md`). The ring itself is still **not
  measured**: that needs a person looking at a window on screen.
- **TUI:** the focus wash a list's cursor row breathes
  (`Palette.focusWashPulse()`) is drawn behind the view's cells, on the shared
  clock. Only where the view leaves a cell's background unset: a cell that
  paints its own keeps it, so a view that fills every cell shows no tint.
  The view's size does not change. Described in the catalogue's Focus System
  article, "A focusable view's tint".
- **Why:** a ring needs a cell on every side of the view, which a terminal
  layout has no spare cells for.
- **Decided:** written down in the Focus System article and on the public
  list; no owner ruling is on record. **Recorded.**

### I16. Tab goes through a custom layout a subview at a time

- **SwiftUI:** Tab goes by where each control is: the topmost first, then
  every control on its row, left to right, two controls being on one row where
  they overlap vertically at all. The order a `Layout` calls `place` in, and
  the order of its content, make no difference. It goes control by control,
  whatever view each is in: with two columns of two buttons side by side, each
  column a `VStack`, the focus went a c b d, in an `HStack` and in a custom
  layout alike. Marking each column a `focusSection()` keeps it whole, a b c d.
  Measured on 2026-12-28 (macOS 15,
  `Tools/SwiftUIProbes/Custom layout placement (LAYOUT-UNPLACED,
  LAYOUT-ORDER)/layoutfocus.out` and `layoutfocus2d.out`).
- **TUI:** the same rows, of the layout's **subviews**: from the top, left to
  right in a row, any vertical overlap making a row
  (`LayoutPlacedSubview.readingOrder(of:heights:turns:)`). The controls inside one
  subview are visited together, before the next subview's, so two columns go
  a b c d with or without `focusSection()`, as they do in an `HStack` of TUI's.
  A view as tall as two rows of others is read in the first of them, and leaves
  them two rows. TUI's own layouts (`VStackLayout`, `HStackLayout`,
  `ZStackLayout`, `FlowLayout`, `GridLayout`) keep their content's order, which
  is what the views they stand for do. What is drawn over what is a separate
  question, and is SwiftUI's (`zIndex`, then the content's order). Pinned by
  `LayoutFocusOrderTests`.
- **Why:** a subview is usually a pane, and a column of settings is read down,
  not across into the next one. It also keeps a layout's order the same as the
  stacks', which TUI has always walked view by view.
- **Decided:** the owner, 2026-12-28 ("sure, go row by row"), on am's report
  that Tab went round its panes in the order they were placed in.

---

## Text

### T1. Font styles are intensity, not size

- **SwiftUI:** `.font(.title)` draws larger type, `Font.system(size:)` names a
  size, and a `Font.Design` (`.serif`, `.monospaced`) picks a face (Apple's
  documentation).
- **TUI:** the eleven text styles map to three intensity tiers: bold
  (`largeTitle` to `headline`), normal (`subheadline`, `body`, `callout`) and
  faint (`footnote`, `caption`, `caption2`). A point size does not compile. A
  design is accepted and ignored: every cell is in the terminal's one face
  ([Font.swift](../../Sources/TUIFoundation/Styling/Font.swift#L164-L176)).
- **Why:** a terminal has one font size, but "this is a heading" survives as
  intensity, and semantic styles are everywhere in SwiftUI code.
- **Decided:** [Two rules](<SwiftUI compatibility guide.md#two-rules-that-decide-every-case>) (rule
  2's worked example). **Owner** (2026-08-15, the three-tier mapping).

### T2. A localized key goes on looking past a named table

- **SwiftUI:** `Text("greeting", tableName: "Onboarding")` shows `greeting`
  when that table lacks the key (A14; not measured).
- **TUI:** it goes on to the registered strings, `Localizable`, and then
  TUI's own strings. TUI's own words fall back to the app's
  `Localizable` only in a language TUI has no translation for. The user's
  languages are read up to and including the first one TUI ships, then
  English.
- **Why:** an app gets some strings rather than keys, and can borrow TUI's.
- **Decided:** [A14](<../Historical/Localization/Which language a key is read in.md#a14s-lookup-order--decided-2026-10-05>), [B-FU2-1](<../Historical/Localization/Which language a key is read in.md#b-fu2-1-a-language-tui-does-not-ship-is-read-only-as-far-as-the-first-it-does>). **Owner**
  (2026-10-05).

### T3. Markdown in a `Text` key is TUI's own parse

- **SwiftUI:** Foundation's parser (B86 measured its quirks).
- **TUI:** `InlineMarkdown`, which agrees with Foundation on a 138-case table
  and 550,000 random strings, on every one of HTML's 2,125 named character
  references, and on link reference definitions (both since 2026-10-26: a
  41-case table and 40,000 random strings of reference syntax), and on links
  whose host or port Foundation's `URL(string:)` refuses, which both draw as
  their text alone (a 34-case table, 2026-10-26). Two differences are in the
  drawing:
  `^[…](inflect: true)` is drawn without inflection, and a code span is plain
  text, every cell being monospaced already.
  And one extension (2026-10-28): the attributes of a `^[text](…)` are read
  for a vocabulary of TUI's own — `foregroundColor`, `backgroundColor`,
  `underlineStyle`, `underlineColor`, `strikethroughStyle`,
  `strikethroughColor`, `font`, `fontWeight`, `dim`, `blink`, `inverse`,
  `textScale` — each applied as the `Text` modifier it names, so everything a
  `Text` can do to its words is reachable from a key. SwiftUI's `Text` reads
  none of them: they are not parity. Where Foundation's decoder throws (a list
  that is not JSON5, a value of the wrong type), a `Text` cannot, so it draws
  the text without the list, or without the one value; and it takes an
  unquoted name (`red`) where JSON5 wants `"red"`. Foundation's grammar and
  precedence are kept otherwise: an inner attribute beats an outer one, the
  first of two equal keys wins, and a link drops the attributes inside it
  (measured on macOS 15.8.1,
  `Tools/SwiftUIProbes/Markdown attribute syntax/decode.swift`).
- **Why:** Foundation's Markdown parser is Darwin-only. The keys: the owner's
  ruling of 2026-10-27, that everything `Text` can do must be reachable from
  inline Markdown, which on Linux and Windows is the only Markdown a `Text` has.
- **Decided:** [B86](<../Historical/Text, editing and the clipboard/Links, Markdown and attributed text.md#b86-tuis-markdown-parse-is-its-own-with-two-known-differences>). **Medium.**

### T4. Links are underlined, and a link inside a `Text` is a Tab stop

- **SwiftUI:** a `Link` and a link in a `Text` are accent-coloured, not
  underlined; a link in a `Text` is clickable and opens through the
  environment's `OpenURLAction` (the colours measured on macOS 15.8, B85; the
  click from Apple's documentation), and macOS gives it no place in the Tab
  order by default (not measured).
- **TUI:** both are underlined (`.linkUnderline(false)` removes it). A link
  in a `Text` carries an OSC 8 hyperlink for the terminal to open, and is a
  control as a `Link` is: a Tab stop that breathes while focused, opened by
  Return or a click (or copied, under `.linkActivation(.copy)`) with its
  destination shown in a popover, and `Link`'s menu on Shift+F10 or a
  right-click. Under `.linkDisplay(.urlInParentheses)` or `.urlOnly` it writes
  its URL out instead and is no control, as a `Link` is not.
- **Why:** a terminal has no pointer affordance for a link, so the underline
  is what marks one; and a link only the pointer could open would break the
  no-mouse-only rule, so the keyboard reaches it the way it reaches every
  other control (the owner's ruling B85-KEYBOARD, 2026-10-23).
- **Decided:** [Link.swift](../../Sources/TUIFoundation/Views/Link.swift#L41-L44)
  (**Recorded**), [B85](<../Historical/Text, editing and the clipboard/Links, Markdown and attributed text.md#b85-a-link-in-a-text-is-drawn-and-hyperlinked-and-is-a-control>) (**Lane**).

### T5. A live text in help and in a tab's title is read once

- **SwiftUI:** a live `Text` or key stays live in a button's title, a text or
  secure field's placeholder and a table column's header, and is read once in
  a window's navigation title and an alert's title and message (measured,
  macOS 15.8, `Tools/SwiftUIProbes/Live titles (TEXTFMT)/`). Help, which
  shows only while the pointer rests, and a tab's title are not measured.
- **TUI:** live where SwiftUI's is measured live, and read once where it
  is measured read once, as SwiftUI does (owner ruling B51-LIVE, 2026-10-24).
  Help (`help(Text)` and a key) and a tab's title are read once, when built;
  so is TUI's own chrome (`Card`, `Panel`, `Dialog`, `AlertPanel`, the
  status bar), which has no SwiftUI meaning to match.
- **Why:** help is a string the tooltip and the focused control's hint draw in
  the chrome's style, and a tab's title is laid out as a chip from its string;
  keeping either live means carrying the clock into those, for behaviour
  SwiftUI's is not known to have.
- **Decided:** [B51](<../Historical/Text, editing and the clipboard/Formatting and live text.md#b51-a-live-text-read-for-its-string-is-read-once-when-it-is-built>), [B51-LIVE in TEXTFMT](<../Historical/Text, editing and the clipboard/Formatting and live text.md>). **Lane.**

### T6. Text selection selects what is drawn

- **SwiftUI:** `textSelection` defaults to `.disabled` (Apple's
  documentation), and a selection stays inside one `Text`, in a `Table` inside
  one cell (measured, macOS 15, B-D4X-7).
- **TUI:** with no modifier, a drag on the page's background, plain text or
  a scroll view's content selects; list and table rows keep their own meaning
  unless `.enabled`. A selection may cross from one `Text` into the next, and
  under a scope around a `Table` a row's crosses its columns; a cell's own
  `.textSelection(.enabled)` keeps to the cell, as macOS's does (2026-10-24). One begun inside a bordered container
  keeps to its interior, unless the app says `.textSelectionScope(.pane)` or the drag goes more than 3 rows or 6 columns outside it, which widens it to the scope the container sits in (A-TEXT2-1). What is selected is the page, not the
  menus and popovers over it.
- **Why:** an app that reports the mouse takes the terminal's own selection
  away, and that selection reached any text.
- **Decided:** decisions A13 (**Owner**, shipped 2026-10-05 and removed from
  the decisions doc; its deferred parts are in
  [Future options](<../Future options.md#handing-the-mouse-to-the-terminal-a132>)),
  [B-D4X-6](<../Historical/Text, editing and the clipboard/Copying out of a terminal - the clipboard, screen selection and session keepers.md#b-d4x-6-the-screen-selection-is-on-wherever-a-drag-does-nothing-else>), [B-D4X-7](<../Historical/Text, editing and the clipboard/Copying out of a terminal - the clipboard, screen selection and session keepers.md#b-d4x-7-row-text-under-enabled-is-kept-to-the-row-not-to-the-cell>),
  [B-D4X-8](<../Historical/Text, editing and the clipboard/Copying out of a terminal - the clipboard, screen selection and session keepers.md#b-d4x-8-what-is-selected-is-the-page-not-the-layers-over-it>) (**Lane**).

### T7. Text entry keys

- **SwiftUI:** a `TextField`, on one line or vertical, takes a newline from
  Option-Return and a line separator (U+2028) from Ctrl-Return, and neither
  submits; Shift-Return submits, as Return does (measured on macOS 15.8.3,
  `Tools/SwiftUIProbes/Modified Return and the default button (MODKEY-1)/`).
  `TextEditor`'s find bar opens with ⌘F; a field can hold several selection
  ranges.
- **TUI:** a vertical field takes Option-Return and Ctrl-Return as SwiftUI's
  does, where the terminal delivers them: Option-Return where it sends Option
  as Meta, Ctrl-Return only under the kitty keyboard protocol (a legacy
  encoding sends it as Return). Ctrl-O and Ctrl-J put in a newline everywhere.
  A field on one line takes neither chord, and they do nothing there: they
  submit nothing and press no default button (MODKEY-1). A vertical field wraps one cell short of its edge, keeping that cell
  for the caret. The find bar opens with Ctrl-F, as ⌘F does, and Ctrl-G finds
  the next match, bar up or not; Shift-Ctrl-G the previous only where the
  terminal tells Shift apart (the kitty protocol). Every match is tinted, the
  current one selected over it, and macOS's options (Ignore Case; Contains,
  Starts With, Full Word) are a row under its search field, a toggle and a
  button that steps through the three, rather than a menu. A field selects
  one range: an app's multiple selection selects its first. Ctrl-U kills
  from the caret to the start of its line in every text control, as
  readline's `unix-line-discard` does at a shell prompt — the whole text
  before the caret in a field on one line, the caret's logical line in a
  vertical field and a `TextEditor`, never its line break — as one undoable
  edit that Ctrl-Y yanks back (a `SecureField` keeps no kill). macOS binds
  no Ctrl-U (Cocoa's `StandardKeyBinding.dict`); ⌘⌫ deletes to the start of
  the line there. Ctrl-W likewise kills the word before the caret, as
  readline's `unix-word-rubout` (words lie between blanks, so a path goes in
  one kill), staying on the caret's line, and keeps the key from an app's ⌘W
  (owner ruling O9, 2026-10-26); Cocoa's Ctrl-W is `deleteToMark:`, which
  TUI has no mark for.
- **Why:** what the terminal delivers. A field on one line holds one line, so
  a chord that would break it does nothing rather than act as Return (the
  owner's ruling MODKEY-1, 2026-12-09; the vertical field's line breaks were
  asked for on 2026-12-12). ⌘ is the terminal's, so ⌘F and ⌘G are
  Control chords, and the editor gives up Emacs Ctrl-F (Right arrow does the
  same) where it has a find bar; a field keeps it. A legacy terminal sends
  Shift-Ctrl-G as Ctrl-G. Ctrl-U is what a terminal user's fingers expect
  of any line they type into, and ⌘⌫ is the terminal's, as every ⌘ chord is. A menu of options would make the text editor's
  module depend on the menus' and the pickers'.
- **Decided:** [B62](<../Historical/Text, editing and the clipboard/Text fields and the wrapping editor.md#b62-a-vertical-textfield-is-a-text-field-that-wraps-not-an-editor-with-a-fields-chrome>), [B63](<../Historical/Text, editing and the clipboard/Text fields and the wrapping editor.md#b63-a-newline-from-the-keyboard-option-return-where-the-terminal-sends-it-ctrl-o-everywhere>), [B65](<../Historical/Text, editing and the clipboard/Text fields and the wrapping editor.md#b65-a-text-fields-selection-is-one-range>),
  [B81](<../Historical/Text, editing and the clipboard/Text fields and the wrapping editor.md#b81-the-find-bar-ctrl-f-opens-it-ctrl-g-finds-the-next-match-and-its-options-are-a-row>). **Medium**, with **Lane** choices of key.

### T8. `textContentType` filters what can be typed

- **SwiftUI:** `textContentType(_:)` is a hint for autofill (Apple's
  documentation).
- **TUI:** a terminal has no autofill, so the content type is an allowed
  character set: typed and pasted characters that no valid value holds are
  dropped, and the terminal's bell rings — once for a paste, however many it
  drops (`.oneTimeCode` takes digits only, `.emailAddress` letters, digits,
  `@`, `.` and the rest of RFC 5322's ``!#$%&'*+-/=?^_`{|}~``). Every
  `NSTextContentType` member is spelled; one whose values are free text (a
  name, an address part, `.dateTime`) filters nothing. A `TextEditor` filters
  as a field does, and a line break is a character like any other, refused
  where the type cannot hold one, as in a vertical field (2026-10-18,
  [B-PARITYMISC-2](<../Historical/Text, editing and the clipboard/Text fields and the wrapping editor.md#b-paritymisc-2-every-nstextcontenttype-is-spelled-free-text-types-filter-nothing-and-a-texteditor-filters-as-a-field-does>)).
- **Why:** a terminal has no autofill, so the type was given a meaning a
  terminal can carry.
- **Decided:** [TextContentType.swift](../../Sources/TUIStyling/Styles/TextContentType.swift#L11-L17).
  **Owner** (2026-10-13): kept: "We should not accept invalid characters in
  an email address field", but not silently: a dropped character rings the
  terminal's bell, and each set admits every character a valid value holds.

### T9. A date field's order is fixed

- **SwiftUI:** a `DatePicker`'s fields follow the locale's order, and the
  `.graphical` style draws a clock for the time (not measured).
- **TUI:** the inline field is `YYYY-MM-DD HH:MM` whatever the locale
  (`\.locale` deliberately does not reorder it; the calendar and time zone do
  apply), and `.graphical` draws an hour-and-minute field under the month.
- **Why:** the typing model depends on the columns holding still under the
  caret.
- **Decided:** [DatePicker.swift](../../Sources/TUIPickers/Views/DatePicker.swift#L43-L55). **Recorded.**

### T10. `Text`'s own `foregroundStyle` changes at once under an animation

- **SwiftUI:** a colour set inside `withAnimation` fades, whether it is set
  with `Text`'s own `foregroundStyle(_:) -> Text` or with the `View` modifier
  (not measured for `Text`'s; documented as animatable).
- **TUI:** the `View` modifier's colour fades, as `.background` and
  `.border` do; `Text`'s own overload keeps the colour in the view value, so
  nothing asks the animator and it changes at once
  (`ColorAnimationTests`). Wrap the text — `VStack { Text(…) }.foregroundStyle(…)`
  — to fade it.
- **Why:** fading it would put an animation-store lookup in every `Text`, the
  most-drawn view, every frame, for every app.
- **Decided:** WL-Q1 (settled by the owner's rulings, 2026-10-19): study it with
  A40's cheaper per-`Text` animation state, and adopt it only under the ~1%
  bar A40 set. **Medium**, until that study.

### T11. A floating-point number interpolated into a key is not padded to six digits

- **SwiftUI:** `Text("\(3.5)")` draws `3.500000`, and `Text("\(Float(3.25))")`
  `3.250000`: a number interpolated with no specifier is written through its
  printf conversion (`%lf`, `%f`) in the locale, whose precision is six
  fraction digits, trailing zeros and all (measured, macOS 15.8, 2026-10-24,
  `Tools/SwiftUIProbes/Interpolated values drawn (TEXTFMT)/`). An integer is
  grouped, `1,234,567`.
- **TUI:** the number is written in `\.locale` as `.number` writes it:
  grouped as SwiftUI's is, with the locale's separators, but a floating-point
  number has at most six fraction digits and **no trailing zeros** — `3.5`,
  `3,5` in `de`, `3.141593`, `0.3` for `0.1 + 0.2`; `∞` and `NaN` for `inf`
  and `nan` (`InterpolatedNumber`, `InterpolatedNumberTests`). The key is
  SwiftUI's (`%lf`), so translations match.
- **Why:** the owner: "I don't think we want to mimic things like turning
  "3.5" into "3.500000" because that's ugly and IMO a bug in SwiftUI." Six
  digits at most is `%lf`'s own precision, so a number reads as SwiftUI's
  with the padding taken off, not as the seventeen digits the shortest
  round-tripping form would write for `0.1 + 0.2`.
- **Decided:** [B-TEXTFMT-1](<../Historical/Text, editing and the clipboard/Formatting and live text.md#b-textfmt-1-a-number-interpolated-without-a-specifier-is-drawn-in-the-locale-without-swiftuis-padding>).
  **Owner** (2026-10-24).

### T12. A redacted text field or editor hides its text as a `SecureField` does

- **SwiftUI:** redaction does not reach a text field. Under
  `.redacted(reason: .placeholder)`, and with `.privacySensitive()` under
  `.privacy`, a `TextField` draws its text pixel for pixel as an unredacted one
  does, holds it, takes the focus, moves by words (Option-Left from the end of
  `hunter2 abc` stops at 8) and selects a word on a double-click (0..<7), where
  a `SecureField` stops at 10 and selects all of it (measured, macOS 15.8,
  2026-11-10, `Tools/SwiftUIProbes/Redacted text fields/redactedfield.out`; a
  `Text` beside it is redacted, so the harness draws redaction).
- **TUI:** a `TextField` (either axis) or a `TextEditor` whose text is redacted
  — `.redacted(reason:)` with `.placeholder` or `.privacy`, the latter where
  the input is marked `.privacySensitive()`, and not inside `.unredacted()` —
  draws a glyph for each character (`░`, or the secure field's `●` for
  privacy), spaces and wide characters included, its line breaks kept, its
  rows wrapped where the mask wraps; its prompt is a skeleton too. It behaves
  as a `SecureField` does for everything the text could leak through: no copy
  or cut (the context menu's Copy is off), no kill kept for Ctrl-Y, every word
  motion and word deletion one character, a double-click selecting the field's
  whole text (an editor's whole line), and an editor offers no find bar
  (`TextFieldHandler.isSecure`, `TextEditorHandler.isSecure`;
  `RedactedTextFieldTests`, `RedactedTextEditorTests`). Typing, pasting in and
  undo work as before.
- **Why:** the owner (2026-11-10): text hidden by redaction "should not reveal
  its contents in any way", word motion included; a `SecureField` already
  hid its text that way, so a redacted input reuses it.
- **Decided:** [HIDDEN-TEXT](<../Historical/SwiftUI parity process/The owner's decisions of 2026-11-08.md#the-api-polish-questions-answered-2026-11-10>).
  **Owner** (2026-11-10).

### T13. A disabled `TextEditor` fades everything it draws, its runs' colours included

- **SwiftUI (measured, macOS 15.8.3, 2026-11-19):** `.disabled(true)` changes
  no pixel of a `TextEditor`'s text: the default ink and a stated
  `.foregroundStyle(.red)` draw exactly as enabled, and the `NSTextView`'s
  colours are unchanged; only clicks stop reaching it. A `TextField` beside it
  does fade (grey #262626 to #A7A7A7, red #FF3B30 to a paler #FF847D). The
  attributed editor, macOS 26 API, was not measured
  (`Tools/SwiftUIProbes/Disabled editor ink and toggle subtitles (1119)/notes.md`).
- **TUI:** a disabled editor draws its plain text in the palette's tertiary
  tier, a stated `.foregroundStyle` included, as a disabled `TextField` does;
  and every run with colours of its own — an attributed editor's runs and a
  line styler's — keeps its hue faded toward the page by
  the fade a disabled slider gives its
  accent track: its ink, its field and its underline's or strikethrough's
  colour. Its bold, italic and lines stay. Where a 16- or 256-colour terminal
  rounds a run's faded colour to the entry it draws the colour in enabled, the
  fade says nothing there, and the whole editor is drawn faint (italic too
  where faint doesn't show), the fallback THEME-16 (2026-11-10) gives a
  control whose disabled grey rounds to its enabled colour. Enabled, the runs
  are drawn as stated, at no extra cost (`_TextEditorCore.RowStyling.RunFade`;
  `TextEditorForegroundStyleTests`).
- **Why:** a terminal has no greyed-out window chrome to say an editor is
  off, so its text is what says it, as every other disabled control's does.
  Fading the plain text alone left an attributed or highlighted editor half
  faded, its coloured runs reading as live; fading their hue rather than
  greying them keeps highlighted code legible as code.
- **Decided:** the owner's ruling A-DISED-1, option (b), 2026-11-19.
  **Owner.**

### T14. A paragraph's `alignment` is not among the `\.swiftUI` scope's stored keys on the macOS 26 SDK

- **SwiftUI:** `AttributeScopes.SwiftUIAttributes` declares `alignment` as a
  stored property, `@available(macOS 26, *)` (the SDK's declaration, SwiftUICore
  in the 26.2 SDK; SwiftUI is built with library evolution, which allows a
  stored property newer than its type). Foundation finds a scope's keys through
  its stored properties, so decoding or encoding an `AttributedString` with
  that scope (`AttributeScopeCodableConfiguration`, `including: \.swiftUI`)
  carries a paragraph's alignment (believed from that; not measured, since it
  needs macOS 26).
- **TUI:** on the macOS 26 SDK, where the attribute is Core Text's own (the
  owner's ruling attralign), the scope's `alignment` is a computed property
  (`AttributeScopes+CoreText.swift`), so `string.alignment`, a container's and a
  run's work as in SwiftUI, but a coder or Markdown parse given `\.swiftUI`'s
  scope does not see the key, and leaves the alignment out. Elsewhere (Linux,
  Windows, WebAssembly) it is stored, as SwiftUI's is.
- **`lineHeight` too** (A-ATTRED-13, built 2026-11-19): the scope's `lineHeight`
  is computed on Apple platforms for the same reason
  (`AttributeScopes+LineHeight.swift`). Core Text's key is not Codable, so no
  coder carries it in SwiftUI either; what differs is only what else finds a
  scope's keys through its stored properties. The owner's approval of T14 on
  2026-11-19 covers it: the same language rule, the same shape.
- **Why:** Swift refuses `@available` on a stored property of a type built
  without library evolution ("stored properties cannot be marked potentially
  unavailable", measured with `Tools/SwiftUIProbes/Paragraph attribute types
  (attralign)/`), and TUI must keep the macOS 15 floor; a stored member of
  Core Text's macOS 26 type would not compile at that floor at all.
- **Decided:** owner's ruling A-ATTRED-14, approved 2026-11-19. Forced by the
  language, under the owner's ruling attralign (2026-11-19), recorded in the
  [G3 design](<../Historical/Text, editing and the clipboard/An attributed TextEditor - design (G3).md>)
  §7. **Owner.**

### T15. The selection moves through the app's edit of the text, as `NSTextView`'s does

- **SwiftUI (measured, macOS 15.8.3, 2026-11-21):** when the app sets the
  `@State` a `TextEditor(text:)` or `TextField(text:)` is bound to, any change
  at all — a pure append included — puts a caret at the end of the new text;
  only the same string again keeps the selection. With a selection binding
  (`TextEditor(text:selection:)`, `TextField(text:selection:)`) a text-only
  write keeps the binding's selection by its numbers, never shifted, and one
  that shortens the text under it traps ("String index is out of bounds"). An
  `NSTextView` whose storage is edited moves its selection instead
  (`Tools/SwiftUIProbes/SELECTION-REPLACE/`, Parts 1, 1b, 3 and 4).
- **TUI:** a `TextField`, a `SecureField` and a `TextEditor` move their
  selection through the app's edit as `NSTextView` does: an edit wholly
  before it shifts it, one wholly after it leaves it, one that touches it
  collapses it to a caret at the end of what the edit put in, so a text
  replaced whole leaves a caret at its end. The edit is what lies between the
  old and new texts' common start and end, compared as bytes
  (`AppTextEdit`; `AppTextEditSelectionTests`, a test for each measured row,
  `AppTextEditBindingTests`). A selection the app writes in the same update
  wins, trimmed to the text where it runs past the end; a text-only write
  with a selection binding carries the selection and writes it back to the
  binding once the frame is drawn, so the app sees it shifted where SwiftUI
  would have kept its numbers, and never past the end; nothing traps
  (`ShorterTextSelectionTests`). An editor's block is carried where the lines it spans are untouched,
  and dropped otherwise (in an editor bound to an `AttributedString`, on any
  edit not wholly after it). Undo, redo and Replace All set the selection
  they always did.
- **Why:** a log streamed into an editor, a text synced from another user, a
  reformat: SwiftUI's caret at the end loses the user's place on every
  change, and its kept numbers (before the ruling, TUI's too, while they
  fitted) leave a selection over text nobody selected, which the next key
  replaces (hunt finding TEXTIN-11).
- **Decided:** the owner's ruling O-28 (a), 2026-11-22. **Owner.**

### T16. A suggestion with no completion is pickable, and fills the field with its label's words

- **SwiftUI (Apple's documentation for `textInputSuggestions(_:)`):** "If you
  omit the text completion modifier for a particular suggestion view, SwiftUI
  displays the suggestion, but the suggestion view doesn't react to taps or
  clicks." Such a row is shown and inert.
- **TUI:** such a row can be picked like any other, and fills the field with
  its label's words as written: a `Text`'s, read through the modifiers written
  on it, a memoised `ForEach` row, an `AnyView` or a `Label`, whose title they
  are; anything else is drawn for them at its ideal width, with no line limit,
  case transform or redaction from the subtree. The menu's drawn row is not
  read, so neither the screen's width nor a `.textCase` above changes what is
  written to the binding (`suggestionWords(of:in:)`;
  `SuggestionCompletionWordsTests`).
- **Why:** TUI's API, its Example and its documentation are built on it: the
  modifier's own example, *Text Input and Forms*, and the Example's and
  Stress's menus offer `Text` suggestions without a completion. And no SwiftUI
  program misbehaves: its inert rows simply become pickable, each writing what
  it says. A SwiftUI program sees nothing break. The words rather than the
  drawn row since hunt H-39, which found a long or wrapped label writing cut
  text to the binding.
- **Decided:** the owner's ruling H39-DEFAULT (a), 2026-11-23; first noted in
  item 67 of [the semantic audit of August
  2026](<../Historical/SwiftUI parity process/The semantic audit of August 2026.md>). **Owner.**


### T17. An editor follows a caret the app's change carries off the screen

- **SwiftUI (measured, macOS 15.8.3, 2026-12-06,
  `Tools/SwiftUIProbes/Editor scroll through an app write (HUNT-EDITOR-WRITES)/`):**
  an `NSTextView` whose storage the app edits, and SwiftUI's `TextEditor(text:)`
  over one when the app writes its `@State`, keep the scroll where it was in
  points: lines put in above push what is on screen down, and a caret the edit
  carries below the visible rect is not followed.
- **TUI:** a `TextEditor` keeps its top line through the app's change, as
  `NSTextView` does, and then scrolls by rows to follow a caret the change
  carried off the screen, as it follows the caret after anything but the wheel
  (``TextEditor``'s "Text the app changes").
- **Why:** a log appended to an editor whose caret sits at its end keeps its
  tail in view, and the caret, which the next key acts at, stays where the
  person can see it; the same rule as on a resize (RESIZE-FOCUS (a), the
  focused caret kept in view).
- **Decided:** the owner's ruling EDITOR-FOLLOW (a), 2026-12-06. **Owner.**
---

### T18. Undo steps back through the app's write to the text, and never to a text that never was

- **SwiftUI (measured, macOS 15.8.3, 2026-12-06):** a `TextEditor(text:)`
  keeps its undo steps when the app writes its text, and the write is no step
  of its own; an `onChange` that rewrites what is typed is taken into the
  typing's step. The steps keep their places in UTF-16 units, so after an
  edit above them an undo takes the app's text away instead of the typing,
  after one between two steps the older one's undo raises and ends the app,
  and after a text replaced whole it cuts letters off the new text. A
  `TextField(text:)`'s steps are its field editor's, in an undo manager of its
  own: the app's write is a step there, its undo changes the field but never
  the bound text, and the focus leaving takes every step away
  (`Tools/SwiftUIProbes/Editor undo through an app write (EDITOR-UNDO)/`).
- **TUI:** undo steps back through time; it never ends the app and never
  brings back a text that never was, and a `TextField` and a `TextEditor`
  treat the app's write to their bound text alike:
  1. a write in the update of the person's edit (an `onChange` that
     normalises or checks it) is folded into the person's step, whose undo
     gives back the text before the key;
  2. any other write (a document loaded, a sync, an append, a reformat) is a
     barrier: undo stops at it, and the steps before it, and any redo, cannot
     be reached;
  3. a write in the update of the person's edit for which the app registered
     a step of its own with `\.undoManager` (an autocorrection's) is that
     step, in the one history the app's undo manager keeps: undo takes back
     just it, the next undo the person's typing, and redo brings both back;
  4. a write made under `Transaction.preservesTextUndo` (TUI's own property)
     keeps the person's steps, each moved around the app's edit; a step whose
     text the edit changed goes, with every one before it.

  An editor bound to an `AttributedString` follows 1 to 3; its steps are
  kept whole and cannot be moved, so it takes 4 as a barrier. A field's undo
  writes the binding, as everything in its history does, and its steps stay
  in the app's undo manager through a change of focus (B-D1K-6).
- **Why:** SwiftUI's undo after such a write takes back the wrong text, or
  ends the app; its field's undo leaves the field showing a text the app
  never sees. The owner kept the editor's case 1, made the field and the
  editor one model, and made keeping the steps through the app's write
  something the app asks for, at the write, rather than a modifier on the
  view ("simple things easy, hard things possible").
- **Decided:** the owner's ruling EDITOR-UNDO, 2026-12-06. **Owner.**

---

## Colour and drawing

### C1. A colour is a five-byte value

- **SwiftUI:** a named colour from an asset catalogue keeps its light and dark
  variants and chooses where it is drawn, whatever the variants are;
  extended-range components survive (Apple's documentation; not measured).
- **TUI:** a colour set's variants (and a dynamic `NSColor`'s, read under
  aqua and darkAqua) are kept as a two-byte place in a process-wide table of
  (light, dark) pairs and chosen where the colour is drawn, as in SwiftUI. The
  exceptions are chosen when the `Color` is made, by the default palette's
  colour scheme: two variants that differ in opacity (a `Color` has one alpha),
  a variant that is not plain RGB (a system-colour reference, a palette role, a
  pattern), and any new pair once the process has made 65,536 different ones. A
  colour's components are clamped to 8-bit sRGB when it is made (a
  `Color.Resolved` keeps the extended range).
- **Why:** `Color` is five bytes with no padding, carried by every `Text` and
  every cell run; there is room for a two-byte place in a table and one alpha,
  not for two colours.
- **Decided:** the owner's ruling B-D6M-1, option 3 (2026-10-24), built as
  [B-D6M-4](<../Historical/Colour and styling/Named colours, asset catalogues and dark values.md#b-d6m-4-an-asset-catalogue-colour-chooses-its-variant-where-it-is-drawn>);
  [§1](<SwiftUI compatibility guide.md#1-match>) (the Color values row). **Owner.**

### C2. A gradient is one or two samples a cell, corrected for the cell's shape

- **SwiftUI:** gradients and meshes are drawn per pixel; a `RadialGradient`'s
  radii are points (the SDK's declarations; B95 compared SwiftUI's mesh
  pictures with probes).
- **TUI:** each cell takes the colour at its centre, so a smooth ramp is a
  staircase on a glyph terminal (a terminal that takes pictures draws a
  gradient behind blank cells as a picture). Where the terminal draws Block
  Elements to the line's edges, a blank cell that a ramp changing down a
  column fills is two samples, `▄` in its bottom half's colour over its top
  half's: a gradient view, `.background(gradient)` behind the content's bare
  cells, and a rectangle-family shape's whole cells (since 2026-10-24, owner
  ruling B95). Apple Terminal, whose Block Elements fall short of the line,
  keeps one sample; so does a cell with a glyph, a translucent or blended
  ramp, and a terminal with no colour. Copying such a region gives `▄`, not
  spaces. A gradient filling a shape that is rasterized (C8) is sampled per
  half cell on every terminal, a step half a row tall, as the shape's edge is.
  `RadialGradient`'s radii are cells measured across, with the height derived
  through the cell's aspect so a circle looks like one; `AngularGradient`'s
  angles are corrected the same way. A mesh's patches are evaluated exactly
  where SwiftUI tessellates (a level or two of difference).
- **Why:** a cell shows at most two colours, split by a glyph; a cell is about
  twice as tall as it is wide, so radii and angles are corrected for a circle
  to look like one, and the second sample goes down the cell, where the
  resolution is coarse.
- **Decided:** [B95](<../Historical/Shapes, effects and animation/Pixel effects - transforms, masks, drawingGroup, blend modes and meshes.md#b95-a-mesh-is-one-sample-a-cell-on-a-glyph-terminal-and-a-picture-where-the-terminal-takes-one>),
  [§3, "Closed: `foregroundStyle`…"](<SwiftUI compatibility guide.md#closed-foregroundstyle-takes-some-shapestyle>),
  [AppearanceAndColors](../../Sources/TUI/TUI.docc/Articles/AppearanceAndColors.md#L237-L241).
  **Medium.**

### C3. `Text("a").foregroundStyle(.secondary)` was the palette's tier (closed 2026-11-19)

- **SwiftUI:** the hierarchical level, resolved against the foreground style
  above, not a level `foregroundStyle(_:_:)` names: under
  `.foregroundStyle(.red, .blue)` it is red at the secondary level, #FF9C96
  (measured, macOS 15.8.3, `Tools/SwiftUIProbes/Text foregroundStyle levels (TXTFG)/`).
- **TUI, until 2026-11-19:** on a `Text` it bound `Color`'s `.secondary`, the
  palette's secondary tier, because `Text.foregroundStyle` returning `Text`
  took only a `Color`, so that a gradient on one fragment of a concatenation
  failed to compile rather than being lost.
- **Closed:** lane TXTFG gave `Text` SwiftUI's generic
  `foregroundStyle<S: ShapeStyle>(_:) -> Text`. A level is resolved where the
  text is drawn, as SwiftUI resolves it, at no cost in a `Text`'s size; a
  gradient on a fragment bands across the text, one ramp per text
  ([§3](<SwiftUI compatibility guide.md#closed-foregroundstyle-takes-some-shapestyle>)).
  Was [B22](<../Historical/Colour and styling/Content levels, foreground styles and legibility weight.md#b22-the-content-levels-and-the-two--and-three-style-foregroundstyle>). **Lane.**

### C4. Images size by cells, and are read once

- **SwiftUI:** an image that is not resizable is its natural size in points,
  overflowing its frame centred; a tiled image repeats at its natural size and
  cap insets are points; an `NSImage` drawn into after it is shown shows its
  new pixels; `Image(systemName:)` always draws its symbol (Apple's
  documentation; not measured).
- **TUI:** the natural size applies where the terminal's cell size in points
  is known (Apple Terminal, Warp, iTerm2, Ghostty on its own Mac); elsewhere
  an image fits what it is offered. A larger image is cut from its top-leading
  corner. Tiles and caps follow the same rule: at the natural size, with caps
  in points, where the cell's size is known (since 2026-10-19, B-D3M-3);
  elsewhere at the scale the whole image fits at. An image made from a `CGImage` or `NSImage` is read once and keeps
  its first pixels. `Image(systemName:)` draws nothing unless a font supplies
  the symbol's glyph (on a Mac, a terminal using SF Mono with the SF Symbols
  font installed).
- **Why:** a cell grid has no points unless the terminal says how big a cell
  is; noticing an in-place edit would mean hashing pixels every frame.
- **Decided:** [§2.4](<SwiftUI compatibility guide.md#24-image-uses-kittysixel-pixel-graphics-with-cell-fallback-sf-symbols-render-as-glyphs-on-apple>), [B-D3M-2](<../Historical/Images and terminal graphics/An image's natural size, tiles and caps.md#b-d3m-2-an-images-natural-size-is-known-on-four-hosts-and-ghosttys-only-locally>),
  [B-D3M-3](<../Historical/Images and terminal graphics/An image's natural size, tiles and caps.md#b-d3m-3-tiles-and-caps-follow-the-natural-size-and-caps-are-in-points>). **Medium**, with **Lane** choices.

### C5. A material frosts what is behind it and is a translucent surface

- **SwiftUI:** a `Material` blurs what is behind it and tints it, with
  vibrancy for the content on it, a thicker one blurring more and letting
  less through; an inactive window's materials go flat (Apple's
  documentation; not measured).
- **TUI:** what a `Material` covers is frosted — its glyphs dropped, and
  each cell the average colour of a box of cells around it, a glyph's ink
  counted at a constant share of its cell — and a palette surface at a
  fraction of its opacity (`.ultraThin` 0.35 to `.ultraThick` 0.92; `.bar`
  the bars' surface at 0.8) is composited over that, cell by cell (since
  2026-10-24, owner ruling O5-FROSTED, option (b); before, the glyphs behind
  stayed). The box grows with the thickness: 3 × 1 cells for `.ultraThin`,
  5 × 3, 7 × 3, 9 × 5 and 11 × 5 for `.ultraThick`, `.bar` a thick
  material's; `.materialFrost(_:)` (TUI-specific) sets one box for a subtree,
  or `.none` for the glyphs dropped and nothing averaged. Over nothing but the
  page it is the tint. One that does not appear active is NOT flat, as
  SwiftUI's is: it stays frosted, its surface half way from its own opacity
  to opaque (`Material.inactiveOpacity`; owner, 2026-10-26: flat glass in an
  inactive window "looks like a bug", and it may dim or turn a little more
  opaque instead). Only reduced transparency draws it opaque and unfrosted
  (`Material._paint(in:)`; `MaterialTests`, `MaterialFrostTests`). Nothing of
  TUI's sets `\.backgroundMaterial`.
- **Why:** a cell has no sub-cell detail to blur, so a blur at cell
  resolution is a box average of whole cells, and a dropped glyph is what a
  blur does to a letter at that scale. The box is about as tall as it is
  wide because a cell is about twice as tall as it is wide; the thinnest
  blurs along its row alone (`Opacity as composition.md` §111).
- **Decided:** [O5](<../Historical/SwiftUI parity process/The refusals re-examined (wave 17).md#o5-materials-and-glass-materialactiveappearance-plus-differentshape-material-w13s-material-backgroundmaterial-p14s-glass>),
  ruled 2026-10-12: option (b); the frost, [O5-FROSTED](<../Historical/Shapes, effects and animation/Materials and glass.md#o5-frosted-a-material-frosts-what-is-behind-it>),
  ruled 2026-10-23: (b), or (c) if (b)'s cost is significant; shipped as (c),
  then as (b) once the owner had seen both (2026-10-24), its degree
  following the thickness. **Medium**. Glass, the same surface with a rim, is
  [C11](#c11-glass-is-a-material-with-a-highlighted-rim-not-a-lens).

### C6. A shape draws within its frame

- **SwiftUI:** a stroke is centred on the shape's outline, so half of it lies
  outside the frame and is drawn there; an offset, rotated or scaled shape
  draws wherever its path goes (Apple's documentation; not measured).
- **TUI:** a shape draws only the cells of its frame. A rasterized stroke
  loses its outer half where the outline touches the frame — a stroked circle
  is thinner at its four extremes — and a moved shape is cut at the frame's
  edge. `strokeBorder(_:lineWidth:antialiased:)` draws the whole line, inside.
  A rectangle-family stroke drawn in lines sits in the outermost cells either
  way (`ShapeTests`).
- **Why:** a view's buffer is the size it reports ([L5](#l5-a-view-does-not-draw-outside-the-size-it-reports));
  drawing past it would mean a floating layer per shape.
- **Decided:** [B-W1-5](<../Historical/Shapes, effects and animation/Shapes.md#b-w1-5-a-shape-draws-within-its-frame>). **Lane.**

### C7. A rectangle-family shape draws in the terminal's own glyphs

- **SwiftUI:** every shape is rasterized, its corners curved at the radius
  given and its strokes as wide as asked (Apple's documentation).
- **TUI:** `Rectangle`, `RoundedRectangle`, `UnevenRoundedRectangle`,
  `Capsule` and `ContainerRelativeShape`, stroked no wider than a column and
  undashed, are a box of light line glyphs — `┌` where a corner's radius is
  zero, `╭` where it is not, whatever the radius — in whatever `Appearance` is
  in force; `stroke` and `strokeBorder` draw the same box. Filled, their
  rounded corners are cut at quadrant resolution, by at least one quadrant
  however small the radius, and one row tall the ends are the caps `▐ ▌`; on
  Apple Terminal a corner is a whole cell. A single cell, every corner at
  once, is its coverage: a one-cell capsule is a block. `Rectangle().fill(s)`
  is `Color` as a view, byte for byte (`ShapeTests`, `ShapeRasterTests`).
- **Why:** these shapes' edges land on cell boundaries, and the glyphs are the
  medium's own drawing of them; a radius below half a cell has no other way to
  show, and a corner the caller rounded should look rounded.
- **Decided:** refusal review W1; [B-W1-2](<../Historical/Shapes, effects and animation/Shapes.md#b-w1-2-a-rectangle-family-stroke-is-a-box-of-light-lines-whatever-the-appearance>),
  [B-W1-3](<../Historical/Shapes, effects and animation/Shapes.md#b-w1-3-a-rectangle-family-fill-cuts-its-rounded-corners-in-quadrants>). **Lane.**

### C8. Every other shape is antialiased per half cell, and never a picture

- **SwiftUI:** a shape is rasterized per pixel and antialiased (Apple's
  documentation).
- **TUI:** a `Circle`, an `Ellipse`, a `Path`, a shape of the app's own and
  any transformed or trimmed shape is rasterized at half-cell resolution — a
  column across, half a row down — each half drawn at the share of it the shape
  covers, as alpha, composited over what is behind (`FillStyle(antialiased:
  false)` draws a half at least half covered, whole). It is cells on every
  terminal, including those that take pictures; with no colour, it is the
  half-block glyphs alone. A gradient or a mesh filling it is sampled at the
  same half cells (`ShapePainter`), so its ramp steps half a row at a time
  (C2). A dash pattern that would be walked more than
  65,536 lengths along a stroke — a dashed line to the edge of the plane —
  draws the line unbroken, where CoreGraphics walks every dash (0.13 s over
  10⁷ units, unfinished over 10⁹; measured); one shorter than a pixel draws
  unbroken in both (`ShapeRasterTests`).
- **Why:** a shape's picture always has transparent pixels, which a terminal
  composites against the cell it is placed in rather than against what TUI
  knows is behind it — the reason a translucent gradient declines the picture
  path too (`BackgroundModifier.pictured`).
- **Decided:** [B-W1-4](<../Historical/Shapes, effects and animation/Shapes.md#b-w1-4-the-rasterizer-draws-half-blocks-at-their-coverage-and-no-shape-is-a-picture>). **Lane.**

### C9. A clip shape keeps or clears whole cells

- **SwiftUI:** `clipShape(_:style:)` clips the view's pixels to the shape,
  antialiased unless the fill style says not (Apple's documentation).
- **TUI:** a cell of the view is kept where the shape covers at least half
  of it and cleared to what is behind the view otherwise; the fill style's
  antialiasing does not apply. A `Rectangle` keeps the frame, as `clipped()`
  does (`ShapeModifierTests`).
- **Why:** a cell holds one glyph, so it is kept or not, by the ½ rule every
  glyph decision takes (`Opacity as composition.md` §6a).
- **Decided:** refusal review W1 ("rects clip to the frame; other shapes mask
  cells at coverage ≥ ½"), [B-W1-11](<../Historical/Shapes, effects and animation/Shapes.md#b-w1-11-a-clip-keeps-a-cell-at-half-coverage-and-leaves-the-hit-area-alone>). **Lane.**

### C10. A shadow is whole cells, cast by the cells a view paints

- **SwiftUI:** `shadow(color:radius:x:y:)` and `ShadowStyle` blur, tint and
  offset a view's per-pixel alpha, the radius and the offsets in points (the
  SDK's declarations and Apple's documentation; not measured).
- **TUI:** they are whole cells. The shadow is cast by the cells the view
  paints — a glyph, or a cell with a field, reverse video or a line of its
  own — moved `x` columns and `y` rows, at the colour's alpha, and `radius` is
  an alpha falloff across that many cells beyond it, `1 / (radius + 1)` less a
  cell and rounded at the corners, up to a radius of 32 cells, past which it
  is drawn as 32. So a ported `radius: 8` is eight cells, as `.padding(8)` is,
  where SwiftUI's is eight points; and a label with no background casts the
  shape of its letters a whole cell at a time. What the
  shadow falls on keeps its glyphs, ink and field darkened together
  (`ShadowTests`, `ShadowFieldTests`). A shadowed style
  (`ShapeStyle.shadow(_:)`) is cast the same way from the cells drawn with
  the style alone — a shape's, a background's fill, a text's letters — at
  the style's own alpha, a ramp's at its representative colour's
  ([B-W1B-1](<../Historical/Shapes, effects and animation/Shadows.md#b-w1b-1-a-styles-shadow-is-cast-by-whatever-draws-with-it-from-the-cells-it-drew>);
  `ShapeStyleShadowTests`).
- **Why:** a terminal addresses whole cells (U1), and the one alpha a cell has
  that matters to a shadow is whether the view paints it. The limit is cost: a
  shadow costs the square of its radius at every render and every frame
  ([B-O6-1](<../Historical/Shapes, effects and animation/Shadows.md#b-o6-1-a-shadow-is-cast-by-the-cells-a-view-paints-and-falls-off-by-whole-rings>)).
- **Decided:** [O6](<../Historical/SwiftUI parity process/The refusals re-examined (wave 17).md#o6-shadowstyle--w16-shadow-w13-shapestyleshadow--m>),
  ruled 2026-10-12: option (b), cells as-is, documented;
  [B-O6-1](<../Historical/Shapes, effects and animation/Shadows.md#b-o6-1-a-shadow-is-cast-by-the-cells-a-view-paints-and-falls-off-by-whole-rings>). **Owner.**

### C11. Glass is a material with a highlighted rim, not a lens

- **SwiftUI:** `glassEffect(_:in:)` renders a shape behind the view filled
  with a physical glass material — it refracts, blurs and tints what is
  behind it, and lays its foreground effects over the view; interactive glass
  reacts to touches and the pointer (Apple's documentation and the macOS 26
  SDK's declarations; not measured — this Mac runs macOS 15).
- **TUI:** the shape is filled with a material's surface — `.regular` the
  regular material's (0.65 of the page's surface), `.clear` the ultra-thin
  one's (0.35), a tint that colour instead — composited cell by cell over what
  it covers, frosted as under a material (C5) — its glyphs dropped, its colours
  averaged over thin's 5 × 3 box for `.regular` and ultra-thin's 3 × 1 for
  `.clear` — and rimmed: its outline drawn behind the view in the border's ink
  lifted (the tint's, tinted), in the lines of the appearance in force (a
  Braille outline, a solid band, or none under `.blank`). Glass that does not
  appear active stays frosted, half way to opaque, as a material does (C5); a tint instead keeps the
  glass's opacity and is greyed to a quarter of its colour, as an inactive window's accent controls go grey
  on macOS, since more of a tint is more of its colour (2026-10-28). Interactive glass lifts its rim
  again under the pointer; it takes no click and no focus. Layout is
  untouched, and the rim shows only in the view's blank cells — pad the view,
  as SwiftUI's examples do (`GlassEffectTests`). In a `GlassEffectContainer`,
  glass of one kind that touches, overlaps or comes closer than the spacing (in
  cells), or shares a union, is one shape — the rectangle round it — where
  SwiftUI's shapes blend by degrees (`GlassEffectContainerTests`); glass
  arriving there under an animation fades in, `.matchedGeometry` too, without
  SwiftUI's growing out of a nearby glass (`GlassEffectTransitionTests`).
- **Why:** a cell has nothing below it to bend, and its blur is a material's
  frost, the glyphs behind dropped and the colours averaged over a box one
  thickness smaller than its material's, as glass lenses more than it blurs
  (C5); a rim is what is
  left of glass's edge at cell resolution, and drawn in the appearance's lines
  it sits beside the app's boxes and buttons as one of them.
- **Decided:** [O5](<../Historical/SwiftUI parity process/The refusals re-examined (wave 17).md#o5-materials-and-glass-materialactiveappearance-plus-differentshape-material-w13s-material-backgroundmaterial-p14s-glass>),
  ruled 2026-10-12: option (b) for Glass, with option (c)'s rim;
  [B-GLASS-1](<../Historical/Shapes, effects and animation/Materials and glass.md#b-glass-1-glass-is-a-materials-surface-with-a-highlighted-rim-behind-the-view>),
  [B-GLASS-2](<../Historical/Shapes, effects and animation/Materials and glass.md#b-glass-2-the-rim-is-drawn-in-the-appearances-family>),
  [B-GLASS-5](<../Historical/Shapes, effects and animation/Materials and glass.md#b-glass-5-a-container-draws-glass-that-comes-near-as-one-shape-round-all-of-it>),
  [B-GLASS-6](<../Historical/Shapes, effects and animation/Materials and glass.md#b-glass-6-glass-arriving-in-a-container-fades-in-an-id-keeps-a-glass-that-moves>). **Owner**, with **Lane** choices.

### C12. An image paint is one colour a cell, and its tile is a span of the fill where the cell's size is unknown

- **SwiftUI:** an `ImagePaint` repeats its region of the image at the
  region's size in points times the scale, from the top-leading corner of
  what is filled, or from the origin `in(_:)` names; its pixels are drawn,
  and an image is never late (measured on macOS 15.8,
  `Tools/SwiftUIProbes/Image paint/`).
- **TUI:** each cell is one colour, the mean of four samples of the
  picture, on every terminal: an image paint is never sent as a picture. A
  tile is its size in points over the terminal cell's
  (`\.imageCellPoints`); where the cell's size is not known (under tmux,
  over ssh to Ghostty) one tile spans what is filled, across, at the scale,
  and the tiling in points is lost. A picture that loads — a file, a URL —
  paints nothing until it has; a symbol, `Image(systemName:)`, has no pixels
  and paints nothing; a new picture shows at once under `withAnimation`
  (`ImagePaintTests`).
- **Why:** a cell holds one colour of field or ink; a picture of the tiles
  would sample the image a second time, at the terminal's pixels, and a
  terminal composites a picture against its own cell, not against what is
  behind it ([C8](#c8-every-other-shape-is-antialiased-per-half-cell-and-never-a-picture)).
  Without the cell's size there are no points to tile by ([C4](#c4-images-size-by-cells-and-are-read-once)).
- **Decided:** [B-W1B-4](<../Historical/Shapes, effects and animation/Shapes.md#b-w1b-4-an-image-paint-is-sampled-cell-by-cell-and-paints-nothing-until-its-picture-is-there>). **Lane**, with **Medium** limits.
---

## Animation

### A1. A retargeted spring's duration does not blend, and `tracksVelocity` is read by nothing

- **SwiftUI:** a spring retargeted mid-flight hands its velocity to the next,
  blending the two springs' durations over `blendDuration`;
  `interpolatingSpring` and the other curves add overlapping animations;
  `Transaction.tracksVelocity` carries velocity forward (Apple's
  documentation).
- **TUI:** the velocity is handed on and overlapping animations add, as in
  SwiftUI (O3, 2026-10-18): a merging spring starts the next at the speed the
  value was moving, and any other animation runs beside the one it
  interrupts. The next spring takes its own duration at once, so
  `blendDuration` has nothing to blend; `tracksVelocity` is recorded and read
  by nothing.
- **Why:** each animation is a closed-form function of time from its start;
  a blend would make the curve depend on the one before it for as long as
  the blend lasts. TUI's own continuous controls, which `tracksVelocity`
  serves in SwiftUI, report a cell at a time and carry no velocity worth
  tracking.
- **Decided:** [B55](<../Historical/Shapes, effects and animation/Animation timing - curves, springs, keyframes and completions.md#b55-tracksvelocity-is-recorded-and-read-by-nothing-iscontinuous-is-set-by-tuis-own-continuous-controls>), [B58](<../Historical/Shapes, effects and animation/Animation timing - curves, springs, keyframes and completions.md#b58-spring-is-swiftuis-numbers-two-quirks-kept-and-one-not>);
  the velocity and the adding were B58's lane, landed with O3. **Medium**.

### A2. Animation arithmetic follows the documentation where SwiftUI's answers do not

- **SwiftUI (measured):** `UnitCurve.linear` and the circular curves do not
  clamp out-of-range input; `circularEaseInOut.inverse` is the curve itself; a
  bounce at or below −1 is NaN; an overdamped spring's `velocity` is one more
  than the derivative of its `value`; a keyframe spring is evaluated backwards
  before its start; a zero-length keyframe is NaN.
- **TUI:** clamps, as `value(at:)` documents; answers the true inverse;
  stops a bounce at −0.999; answers the derivative; holds the start value
  before the start; arrives at once. Three other spring quirks are kept,
  because ported arithmetic reads them.
- **Why:** where SwiftUI's answer contradicts its own documentation, or is
  NaN, the documented answer is the one code can rely on.
- **Decided:** [B57](<../Historical/Shapes, effects and animation/Animation timing - curves, springs, keyframes and completions.md#b57-unitcurve-is-swiftuis-arithmetic-except-where-its-answers-contradict-its-documentation>), [B58](<../Historical/Shapes, effects and animation/Animation timing - curves, springs, keyframes and completions.md#b58-spring-is-swiftuis-numbers-two-quirks-kept-and-one-not>), [B60](<../Historical/Shapes, effects and animation/Animation timing - curves, springs, keyframes and completions.md#b60-keyframe-timelines-follow-swiftuis-curves-measured>).
  **Lane.**

### A3. Transitions move in whole cells, and a custom one is drawn by scrubbing

- **SwiftUI:** a transition interpolates its modifiers; `.scale` shrinks the
  view; `.blurReplace` blurs it as it scales between 0.9 and its size (measured,
  [`Tools/SwiftUIProbes/Transitions/tr4.out`](<../../Tools/SwiftUIProbes/Transitions/tr4.out>)); a removed view's content stays live; a transition may change the
  view's size and re-lay its siblings (Apple's documentation, B52); each part
  of a `combined` transition runs under its own animation (measured,
  [`Tools/SwiftUIProbes/Transitions/tr2.out`](<../../Tools/SwiftUIProbes/Transitions/tr2.out>) T12).
- **TUI:** `.move`, `.offset` and `.slide` move in whole cells; `.scale`
  uncovers the view from its anchor a cell at a time, and a scale above 1 draws
  the view whole. `.blurReplace` is that reveal from 0.9 of the view plus a
  fade, the blur drawn as the fade; `.upUp`, which grows as it leaves, leaves
  by the fade alone. A custom `Transition`'s body is drawn by rendering it at its
  end phase and at `.identity` and interpolating the values between; while a
  view leaves, its content is the picture it last drew, and the view keeps its
  `.identity` size throughout. The views around it glide as SwiftUI's do
  where A6 says. A `combined` transition plays as one effect under one
  animation for each half: the first part's own, or else the second's.
- **Why:** a frame is rebuilt from the tree, and a removed view no longer
  exists in it; a transition's parts share one presence, which a part with an
  animation of its own would split.
- **Decided:** [§2.9](<SwiftUI compatibility guide.md#29-what-clips-a-floating-layer-and-how-far-a-spring-may-carry-a-view>), [B52](<../Historical/Shapes, effects and animation/Inserting and removing views - transitions and the default fade.md#b52-a-custom-transitions-body-is-drawn-at-each-frames-point-between-its-phases>), [B54](<../Historical/Shapes, effects and animation/Inserting and removing views - transitions and the default fade.md#b54-a-scale-transition-uncovers-from-its-anchor-and-a-scale-above-1-draws-the-view-whole>),
  [B-TRANSITIONS2-4](<../Historical/Shapes, effects and animation/Inserting and removing views - transitions and the default fade.md#b-transitions2-4-a-combined-transition-plays-under-one-animation-for-each-half>);
  [A34](<../Historical/Shapes, effects and animation/Inserting and removing views - transitions and the default fade.md#a34-blurreplacetransition-is-its-scale-and-a-fade>);
  the size a custom body changes waits on [A-TRANSITIONS2-1](<../Historical/Shapes, effects and animation/Inserting and removing views - transitions and the default fade.md#a-transitions2-1-b52-a-custom-transition-that-changes-its-views-size--lay-the-body-out-at-each-frames-size>).
  **Medium.**

### A4. A content transition is a dissolve in each text and image

- **SwiftUI:** each leaf reads `\.contentTransition` and animates its own
  content; `.interpolate` morphs matching glyphs, and `.numericText` rolls
  digits "in certain environments" (Apple's documentation, B61).
- **TUI:** each `Text` and raster `Image` reads it too (since 2026-10-24,
  owner ruling B61), so an inner `.contentTransition(.identity)` exempts its
  part; but what a leaf draws is a dissolve of its old cells into its new
  ones, whatever the transition: `.interpolate` keeps a cell whose character
  is the same and moves its colours, and `.numericText` and `.opacity`
  dissolve. A leaf takes its new size at once. The symbol-effect transitions
  are fades of the symbol.
- **Why:** a cell holds one glyph, so there is no glyph shape to morph or
  roll; the opacity compositor blends a cell's colours and hands its glyph
  over half way.
- **Decided:** [B61](<../Historical/Shapes, effects and animation/Inserting and removing views - transitions and the default fade.md#b61-a-content-transition-dissolves-each-text-and-image>), [§1](<SwiftUI compatibility guide.md#1-match>) (the Symbol effects row).
  **Lane.**

### A5. A text that changes under an animation snaps

- **SwiftUI:** with no `.contentTransition`, a `Text` whose string changes
  inside `withAnimation` cross-fades: the environment's default transition is
  none of `.identity`, `.opacity` and `.interpolate` (measured, A40).
- **TUI:** the change is drawn at once unless `.contentTransition(_:)` is
  written above it (A4).
- **Why:** a default dissolve makes every `Text` keep its last drawing in
  state, whether or not anything animates: measured on 2026-10-15 at up to
  +500% a frame (`fanout`), +69% on `textwall`, +13.5% on `menus`.
- **Decided:** [A40](<../Historical/Shapes, effects and animation/Inserting and removing views - transitions and the default fade.md#a40-should-a-content-change-dissolve-by-default-under-an-animation>). **Owner**: agreed on 2026-10-05 to dissolve
  by default if that cost under about 1%; measured far over it on
  2026-10-15, so a change is drawn at once.

### A6. Places glide in whole cells, and only in some containers; of sizes, only a border's glides

- **SwiftUI (measured, macOS 15.8, 2026-10-17, `Tools/SwiftUIProbes/Insertion and removal (FB16)/FB16Probe.swift`
  with presentation frames every 0.5 s):** a change of layout takes effect at
  once, and under an animation every view whose frame changed glides to its
  new one — the view below an inserted row moved 187 → 194 → 202 → 218 →
  234 → 247 over an 8 s linear animation, for every transition, `.identity`
  included. A removed view plays its removal where it was, drawn beneath its
  siblings (its layer comes first in every removal sample), while they close
  up over it. Frames glide in points, sizes as well as positions, in every
  container.
- **TUI:** the children of an eager `VStack`, `HStack` and `ZStack` and
  the subviews of a `Layout` glide from their old places to their new ones,
  in whole cells, rounded half away from zero; a view leaving an eager stack
  or a `ZStack` gives its room back at once and is drawn where it was,
  beneath its siblings unless a `.zIndex` lifts it (`StackGlide`,
  `StackGlideTests`); a `Grid`'s cells glide as one flat list of them
  (`GridGlideTests`). A lazy stack's rows glide too, on each of the paths it
  windows them by, the rows below a removal gliding up over it while it
  plays where it was (`WindowedRowFade`, `WindowedRowGlideTests`; owner
  ruling WINDOWED-GLIDE b, 2026-12-06). A row the window did not draw last
  frame that the change brings on screen glides in from past the viewport's
  edge, as SwiftUI's does, by as far as the nearest row drawn on both frames
  moved; where that row did not move — a row scrolled in, or one brought in
  while the top-row hold keeps the rows on screen still when rows come above
  them (R13) — it is placed directly, and those rows do not move at all. A `List`'s and a
  `Table`'s rows glide the same way (`ListTableRowGlideTests`), though a row
  leaving one goes at once. In a `Layout`, where a `nil` is rendered on its own,
  and for a view leaving a lazy stack by an `if` (a slot among its rows), a removal
  keeps its room while it plays and gives it back at once after. A bordered
  box's drawn size glides to its new one in whole cells, under the change's
  animation, from the same frame and by the same rounding as the places
  around it, so its rule and the view against it stay flush on every frame;
  what was inside it and is now past its rule — a view leaving where it
  was — is cut at the rule, and what it carried past its old outline is
  drawn as before (`SizeGlide`, `ContainerViewCore+Glide.swift`,
  `BorderGlideTests`; owner, A-FB16-1 option 2, 2026-12-14). Its layout is
  the new size from the frame of the change. A modal sheet whose detent
  changes under an animation glides to its new height a row at a time
  against the bottom edge, its content laid out at each height on the way
  (`ModalPresentationModifier+DetentGlide.swift`, `SheetDetentGlideTests`;
  owner, Q1215-GLIDE-SHEET, 2026-12-15); a live sheet's dock, and a sheet's
  size the reader or a presentation sizing changes, still jump. Any other view's own size — a
  background, a frame — changes at once. A child that comes to draw nothing — a stack whose only
  content has left — stands where it was while the change plays, and one
  that comes to draw something is placed directly, so the view leaving or
  arriving in it does not move with the gap the empty stack gives back
  (§3: a child with no extent takes no stack spacing); a removal animated
  longer than the change finishes at the stack's new place. A conditional
  drawn whole — a view's whole `body`, a modifier's content — draws a
  branch it leaves by a transition of its own over the branch it takes,
  past its frame, where SwiftUI draws it beneath (measured, [`Tools/SwiftUIProbes/Transitions/tr1.out`](<../../Tools/SwiftUIProbes/Transitions/tr1.out>) T8);
  one with none goes at once (A10).
- **Why:** a terminal draws whole cells; a glide is remembered per
  container (`PlacementStore`), and a windowed container remembers only the
  rows it drew, so a row it did not draw has no picture to glide; `List` and
  `Table` compose their rows as lines and have not been given that memory
  yet. A size for every view that glides (SwiftUI's model, A-FB16-1 option
  3) would lay each view's contents out again at every size in between; a
  border needs only to be drawn at one, which costs a box one lookup a frame
  at rest.
  Only a container composites a fade against what is beneath it; for two
  fades crossing, over and beneath are the same blend with the weights
  swapped.
- **Decided:** [decisions FB16](<../Historical/Shapes, effects and animation/Inserting and removing views - transitions and the default fade.md>),
  B-FB16-1 to B-FB16-8, B-FB16-13, A-FB16-1;
  [B-TRANSITIONS2-2](<../Historical/Shapes, effects and animation/Inserting and removing views - transitions and the default fade.md#b-transitions2-2-a-conditional-drawn-whole-draws-the-branch-it-leaves-over-the-one-it-takes>).
  **Owner** for the model (FB16 (a′), 2026-10-18), and for the windowed
  containers' glides (WINDOWED-GLIDE b, 2026-12-06: build the fuller version
  of B-FB16-2 so the rows on screen glide in every windowed container);
  **Lane** for what stops short of it.

### A7. An update can come earlier in the turn than SwiftUI's, and changes made where no walk can run share one

- **SwiftUI (measured, macOS 15.8.1, 2026-10-18 and 2026-10-31,
  `Tools/SwiftUIProbes/Transactions of observed changes/`, `txn.out` and
  `txn2.out`):** one turn's changes are drawn in order, one update for each
  transaction, and two scopes of one animation are one transaction. A body
  reading two values, one written plainly and one inside `withAnimation`, is
  updated once at the first change's values, under its transaction, and again
  at both, under the other's, in either order: the plain value jumps and the
  animated one moves. An `@Observable` write under another transaction runs the
  update of what waits before it is made, as the write begins, so that update
  comes in the turn; otherwise, and always for `@State`, the updates come as the
  turn ends. A `withAnimation` that writes nothing starts no update, and its
  completion runs as its body returns.
- **TUI:** the same updates, in the same order, at the same values, for `@State`
  and `@Observable` alike (`ObservedChangeTransactionTests`). A walk draws one
  (`AppState.transactionScopeWillBegin(_:)`, "An Update For Each Transaction" in
  `State.swift`), and only the frame after the last is written. What differs:
  - **When an update comes.** It comes before the next change, wherever that
    is in the turn. So a `withAnimation` that spends an `@Observable` body's
    observation is walked as it ends, and its `onChange` actions run before the
    code after it, where SwiftUI runs them when the turn ends, if nothing else is
    written. Between a plain and an animated `@State` write the walk comes between
    them too, where SwiftUI's come when the turn ends.
  - **An extra walk.** A plain change followed by a `withAnimation` that writes
    nothing, or only reads, is walked as the scope begins, before it can be known
    to write nothing. The body runs once more than SwiftUI's, under the same
    transaction, and nothing draws differently. Two scopes of one animation
    writing `@Observable` properties are walked one by one, where SwiftUI merges
    them; each change animates just the same.
  - **Where no walk can run**, every change made there waits for the next pass,
    and they share it, under the last transaction. That is in a view's
    effects and completions, during a frame's own walk (made again for what they
    wrote, `FrameSettling`); off the main actor; on no app's task, such as a GCD
    block or a timer, except for what a `@State` write reports itself; and past
    `UpdateWalks.maximumBetweenFrames` walks between two frames. There an unanimated
    observed change followed by a `withTransaction` scope takes that scope's
    transaction, as the last write's report cannot be seen
    (`AppState.transactionScopeEnded(_:)`), completions and all.
- **Why:** nothing in a body says which change moved which value, so a pass can
  only be under one transaction, and SwiftUI's rule takes a pass for each.
  Observation offers no way to see a write after a body's observation has fired
  but a walk, which re-arms it, so a walk must come before the write can be made:
  that is what brings an update forward. The walks that decline do so for safety
  and cost: a walk cannot be made inside a walk, nor the tree read off the main
  actor, and a loop of scopes cannot be allowed to hold the main thread for a walk
  apiece.
- **Decided:** [B-APPSTATE-5](<../Historical/State and dynamic properties/Per-app render state - no singletons.md#b-appstate-5-a-walk-for-each-transaction>),
  replacing [B-APPSTATE-2](<../Historical/State and dynamic properties/Per-app render state - no singletons.md#b-appstate-2-an-observed-change-reported-with-no-transaction-takes-the-next-scopes>).
  **Owner** for trying it (2026-10-31); **Lane** for what stops short of it.

### A8. A matched view is laid out again at each frame's size, and a removed one is carried at the size it was

- **SwiftUI (measured, macOS 15.8, 2026-10-18,
  [`Tools/SwiftUIProbes/Matched geometry/mg3.out`](<../../Tools/SwiftUIProbes/Matched geometry/mg3.out>)):** a view inserted as another of its id is removed is
  laid out at each frame's interpolated size; a follower whose `id` changes
  is laid out once at its new size and its drawing scaled between the two
  frames; the removed view moves toward the inserted one's frame as it fades,
  laid out at its own size and placed in that frame.
- **TUI:** every carried view is laid out again at each frame's size,
  edges rounded to whole cells, and only moved while its size is its own;
  while it is carried it floats over every view, a layer of its own over the
  page — where `.offset` is drawn at its place in the stacking order (L6) —
  and only at rest is it drawn at its place in the stacking order —
  there a terminal's blank cells paint, so a view carried toward the views
  before it would be lost under every container after it;
  the removed view's own cells — found by its geometry marker in the picture
  it left — are carried with the inserted one at the size it was, placed in
  that one's frame as a content of its size is, while what was drawn round
  it in that picture fades where it was, as SwiftUI's does; a transition
  that fades the inserted view fades the cells it draws at another view's
  frame too, as it moves (both 2026-10-19, decisions B-O4-1, B-O4-2). A
  source that its parent moves is not animated by the effect, so a view under
  both an animated layout and a matched geometry effect moves once.
- **Why:** a cell cannot be scaled (refusal review O4, ruled 2026-10-12: a
  re-layout per frame, with translation where the sizes are equal); a
  removed view's content is the picture it last drew (A3), which cannot be
  laid out again.
- **Decided:** [O4](<../Historical/SwiftUI parity process/The refusals re-examined (wave 17).md#o4-matched-geometry-matchedgeometryproperties--w12-matchedgeometryeffect-zoom-matchedtransitionsourceconfiguration-emptymatchedtransitionsourceconfiguration--w09-matchedtransitionsource-navigationtransitionzoom>),
  [B-O4-1, B-O4-2, B-O4-7](<../Historical/Shapes, effects and animation/Matched geometry and the zoom transition.md>).
  **Owner** (the re-layout), **Lane** (the rest).

### A9. A zoom navigation transition is a reveal

- **SwiftUI (Apple's documentation; iOS-only, so not measured here):**
  `.zoom(sourceID:in:)` scales the pushed view up from its source's frame,
  clipped to the source's `clipShape`, and down into it when it is popped.
- **TUI:** the pushed screen is laid out at its full size and uncovered
  through a rectangle growing from the source's frame to the stack's, over
  the screen it replaces; a popped screen is covered back down into the
  source over the screen it returns to. A push with no animation of its own
  zooms under `Animation.default`; none zooms where the transaction disables
  animations, motion is reduced, or no source is on screen. Its clock starts
  on the frame after its first, the first drawn once that one is presented
  (since 2026-10-27): a first frame slow to reach the screen — one sending
  the pushed screen's photo, a second or more — had run the zoom out before
  it was seen. The source's
  `clipShape(_:)` cuts the rectangle's corners by the ½ rule a clip keeps,
  and its `shadow(color:radius:x:y:)` falls on the screen it grows over, in
  cells; both go from the source's to nothing as the rectangle reaches the
  stack ([B-W1B-2](<../Historical/Shapes, effects and animation/Matched geometry and the zoom transition.md#b-w1b-2-a-zoom-sources-clip-shape-and-shadow-shrink-to-nothing-as-the-rectangle-grows>)).
  A picture the terminal draws (Kitty graphics) on the screen being
  revealed or folded away IS scaled and moved, from the source's frame to
  its own on that screen, as SwiftUI's zoom takes its destination from the
  source's frame: a photo zoomed up from its thumbnail starts exactly on the
  thumbnail, and folded back lands exactly on it, nothing of the screen
  drawn across it (the screen's pictures move as one, the box they fill
  together mapped from the source's frame). It is drawn by a second
  placement of its image, so no pixels are sent (since 2026-10-26; the
  owner: "it should scale and move, whereas it's scaling and *clipping*").
  Until 2026-10-27 it was scaled by the map from the whole stack to the
  rectangle, so a photo under its screen's bar landed smaller than its
  thumbnail and popped to it once the zoom was over.
  (`ZoomNavigationTransitionTests`, `ZoomScalingTests`.)
- **Why:** a cell cannot be scaled (refusal review O4, ruled 2026-10-12: the
  zoom is the `.scale` reveal generalised).
- **Decided:** [O4](<../Historical/SwiftUI parity process/The refusals re-examined (wave 17).md#o4-matched-geometry-matchedgeometryproperties--w12-matchedgeometryeffect-zoom-matchedtransitionsourceconfiguration-emptymatchedtransitionsourceconfiguration--w09-matchedtransitionsource-navigationtransitionzoom>),
  [B-O4-5](<../Historical/Shapes, effects and animation/Matched geometry and the zoom transition.md>). **Owner** (the reveal),
  **Lane** (the default animation).

### A10. A branch, a case and a row with no transition fade in, and go at once

- **SwiftUI (measured, macOS 15.8, 2026-10-19,
  [`Tools/SwiftUIProbes/Transitions/tr1.out`](<../../Tools/SwiftUIProbes/Transitions/tr1.out>) T1–T3, T8):** with
  no `.transition` written, a view an animated change puts in fades in where
  it lands, and one it takes out fades out where it was, drawn beneath its
  siblings while they glide: the branch an `if`/`else` flips to and the one
  it leaves, a `switch`'s case, a `ForEach`'s row and an `if`'s view alike.
- **TUI:** an `if`'s view fades in and out. The branch an `if`/`else`
  takes, a `switch`'s case and a `ForEach`'s row fade in where they land;
  the branch it leaves, the case left, a row removed and, in a stack, what
  an `if` hands the stack rather than holding itself — several views, a
  `Group`, an `if`/`else`, or a view under an `.id` written on the `if` — go
  on the frame of the change, while the views around them glide into the
  room. An `if` rendered directly fades out whatever it holds. A branch, a
  case or a row with a transition of its own plays it on the way out, where
  it was, unless something is drawn round the transition, when it goes at
  once. The branch a conditional drawn whole leaves goes the same way
  (`BranchAndRowFadeTests`, `ConditionalRecordTests`). A `Grid`'s cells
  fade as an eager stack's children do (since 2026-10-28). The rows a lazy
  stack, a `List` and a `Table` draw in their window fade in too, and a lazy
  stack's row with a transition of its own plays its removal where it was,
  drawn over the rows, which do not glide there and have already taken its
  room, and only where it paints, so the row beneath shows past its glyphs
  (2026-11-11); a `List`'s or a `Table`'s goes at once, its rows composed as lines
  (`WindowedRowFade`, `WindowedRowFadeTests`, 2026-11-08). A row the window
  reaches by scrolling, or because rows above it went, was a row already,
  and is drawn as it is.
- **Why:** fading a view out after it has gone needs what it drew on the
  frame before, the one thing left of it, so every container kept every
  child's picture from one frame to the next, settled or not. With nothing
  animating that cost up to +7.2% a frame (`tables-scroll`), +2–3.5% across
  a dozen scenarios, and `deep`'s footprint 17.1 → 32.6 MB (A/B,
  2026-10-19). Keeping only the pictures of children that can go still kept
  the rows and branches those scenarios are made of. The owner's rule for
  the default transition (2026-10-14) was to fade both ways and fall back to
  fading in only at a significant cost, above all with no animation. An
  `if`'s view keeps its fade-out: its `if` keeps one picture, which passed
  its own A/B on 2026-10-14.
- **Decided:** [B-TR2PERF-1](<../Historical/Shapes, effects and animation/Inserting and removing views - transitions and the default fade.md#b-tr2perf-1-a-branch-a-case-and-a-row-fade-in-and-go-at-once>),
  [B-TR2PERF-2](<../Historical/Shapes, effects and animation/Inserting and removing views - transitions and the default fade.md#b-tr2perf-2-an-ifs-view-keeps-its-fade-out>).
  **Owner** (the fallback, 2026-10-14); **Lane** (the measurement).

### A11. A phase animator steps at its animation's pace even where nothing animates

- **SwiftUI (measured, macOS 15.8.3, 2026-11-23,
  [`Tools/SwiftUIProbes/Animation curves, springs and keyframes/p12.out`](<../../Tools/SwiftUIProbes/Animation curves, springs and keyframes/p12.out>)):**
  a step whose content has nothing to animate is not paced by its animation.
  `PhaseAnimator([0, 1, 2]) { Text("P\($0)") } animation: { _ in
  .linear(duration: 0.5) }` steps once, to P1, and then never again; so does
  `.easeInOut(duration: 0.5)`, and a `Color` whose width changes with
  animations disabled. With a spring the same `Text` steps every 0.8 s. Where
  the content animates (p9's opacity), each step takes its animation's 0.5 s.
  A one-phase animator rests once it appears, and never asks for its
  animation.
- **TUI:** each step lasts as long as its animation takes to complete, on the
  frame clock whether or not anything in the content animated, so the same
  `Text` animator steps every 0.5 s, round and round; content that animates
  keeps its pace (`PhaseStepPacing` in `PhaseAnimator.swift`;
  `AnimatorViewTests.stillContentIsPaced`, `fadingContentIsPaced`). A step
  whose animation is `nil` is still taken at once, and a round of them still
  rests. A one-phase animator rests, as SwiftUI's does (`onePhaseRests`). A
  SwiftUI program whose animator froze there cycles here instead.
- **Why:** the owner: "Whether or not there's an actual effect shown for the
  animation, it should run at the same speed. It definitely shouldn't
  freeze." Before, such a step completed in the frame that drew it, so the
  phases strobed at the frame rate and the app drew sixty frames a second for
  as long as the animator was on screen (hunt H-66).
- **Decided:** owner 2026-11-23 (H66-PACE (a)). **Owner**.

---

## Scrolling

### R1. Scrolling moves in whole lines and cells, and glides a line at a time

- **SwiftUI:** scrolls in points, with momentum; an animated `scrollTo`
  animates; phases include `.tracking`, `.decelerating` and `.animating`, with
  a velocity; a bounce springs back (the `scrollTo` phases measured, B27; the
  rest Apple's documentation).
- **TUI:** an offset is whole rows and columns, and every scroll moves in
  them.
  - **Programmatic scrolls made inside `withAnimation` glide** (since
    2026-10-24, B27-ANIMATING): a `scrollTo`, a `ScrollPosition` request (a
    row, an edge, an offset) or a written `anchorPosition` edge moves there a
    whole line at a time along the animation's curve — its first pass only,
    for a repeating one — drawn only on the 1/60 s ticks where its line
    changes. A `ScrollView` glides by lines, and by columns along its
    horizontal axis (a purely horizontal view's column `scrollTo`, a
    position's `x` or leading or trailing edge), both axes at once for an
    offset with both. A `List` or a `Table` glides by ROWS, a tall row in one
    step: its height is known only by building it, and a glide must not build
    the rows it passes to count their lines; its cursor and selection stay
    where they were. The landing applies the request once more, unanimated,
    so it ends where the jump would have — the row sought again (rows that
    arrived between the view and it are allowed for), the bottom edge through
    the tail seek (rows that arrived while it glided are followed), a tall
    row's clipped lines put back. Under reduce motion, and in a one-off render
    with no scheduler, it jumps.
  - **Interruptions:** a user's scroll (the wheel, a key, the scrollbar, a
    drag's auto-scroll), a reveal of the focus, or a cursor move in a list
    stops it where it stands; a second animated request glides on from there,
    at rest, under its own animation (no velocity is carried over); an
    unanimated one jumps; a resize lands it at once. A bound
    `.scrollPosition(id:)` is told the row or column it lands on, not each it
    passes.
  - **Keys:** under the TUI-specific `scrollKeyboardAnimation(_:)`, Page
    Up/Down, Home and End glide too. A `ScrollView`'s land where they always
    have — on the page a scroll target behaviour picks, at an edge, at the
    tail — and stay `.interacting`; a `List`'s or a `Table`'s move the cursor
    at once and glide the rows to where its reveal puts them. A key pressed
    during the glide counts from its target, so N presses move N pages, and an
    arrow lands it before it steps. Without the modifier, and under reduce
    motion, the keys jump.
  - **Phases:** a user scroll is `.interacting` until 250 ms pass with no step
    (from the landing, for a key's glide); a programmatic glide is
    `.animating` from the frame it starts to the frame it lands, `.idle` →
    `.animating` → `.idle` as SwiftUI's (measured), and a user's scroll during
    it goes straight to `.interacting`; a jump changes no phase. A `List` and
    a `Table` report them too, as SwiftUI's list is a scroll view — their
    cursor keys move the cursor, not a scroll, and report none — with a
    context geometry whose offset counts each row above the top one as a
    line. `.tracking` and `.decelerating` never occur; the velocity is (0, 0)
    at every report, as SwiftUI's is where it was measured.
  - **Overscroll:** an allowance the app asked for stays where it was pushed
    (bounce behaviour decides only when it applies); `.always` adds a bounce
    of a line or two on an end with none, sprung back a line a frame once the
    scroll goes idle, and pushed by a scroll view's arrow or page key at the
    end as by the wheel (a focused `List`'s or `Table`'s keys move its cursor
    instead). A push into an allowance never glides.
- **Why:** a terminal reports no gesture phases and no momentum, and draws
  no line between two of its rows ([the design
  note](<../Historical/Scrolling/Scroll phases, animated scrolling, flash and bounce.md#appendix-animated-scrolling-the-design-and-its-price-b27-option-3>)).
- **Decided:** [B27](<../Historical/Scrolling/Scroll phases, animated scrolling, flash and bounce.md#b27-scroll-phases-interacting-until-a-quarter-of-a-second-of-quiet-and-no-velocity>), [B27-ANIMATING](<../Historical/SwiftUI parity process/The owner's decisions, 2026-10-18 to 2026-10-25.md#b27-animating>), [B30](<../Historical/Scrolling/Holding the reader's place as rows change above.md#b30-the-transaction-scroll-members-what-no-adjustment-suspends>), [B31](<../Historical/Scrolling/Scroll phases, animated scrolling, flash and bounce.md#b31-bounce-behaviour-gates-the-overscroll-allowance-and-always-springs-back>).
  **Medium**. The owner decided on 2026-10-12 that the velocity is (0, 0) at
  both changes, as SwiftUI reports it, and to add a bounce under `.always`;
  both shipped 2026-10-13.

### R2. A default scroll anchor quantises to three edges, and ignores x but to align

- **SwiftUI:** `.center` keeps the centre fixed; `x` places content on a
  horizontal view (measured, macOS 15, B-D2S-1).
- **TUI:** for where a view opens and what it holds, `y ≥ 0.75` is the
  bottom, `y ≤ 0.25` the top, and anything between anchors nothing, and `x`
  is ignored. The alignment role places narrow content by `x` on a view that
  scrolls across, as SwiftUI's does (since 2026-10-19), except content that
  fills whatever width it is offered, which is drawn at the viewport's width
  where SwiftUI places its ideal width. SwiftUI's two-axis alignment
  arithmetic, which draws an item past the view's bounds, is not copied: each
  axis is placed by its own coordinate.
- **Why:** an offset is whole rows, so there is no centre to hold between two
  of them, and the anchor modes are defined over rows.
- **Decided:** [UnitPoint.swift](../../Sources/TUIFoundation/Views/UnitPoint.swift#L224-L235),
  [B-D2S-1](<../Historical/Scrolling/Paging and view-aligned scrolling.md#b-d2s-1-the-alignment-role-places-content-on-the-vertical-axis-only>). **Recorded.**

### R3. `ScrollPosition.viewID` answers sooner

- **SwiftUI:** a `ScrollPosition`'s readings are the request until the user
  scrolls: after `scrollTo(y: 100)`, `point`, `viewID` and `edge` are `nil` and
  `isPositionedByUser` is `false`; after an animated `scrollTo(id: 10)`,
  `viewID` is `10`. `viewID` names a row the user scrolled to only once the
  user has scrolled (measured, macOS 15, Wave 10).
- **TUI:** the request and the reported row are held separately, and the
  request stays readable until the user scrolls, as SwiftUI's does. But
  `viewID(type:)` also answers on the first frame and after a programmatic
  scroll, with the row the view reports. A reading SwiftUI would give is never
  different, only present sooner. Only code that takes "`viewID` is `nil`" to
  mean "the user has not scrolled yet" behaves differently, and
  `isPositionedByUser` is the test for that.
- **Why:** reading the binding tells an app where the view ended up, however
  it got there; the read-back predates the request model, and its tests pin
  it.
- **Decided:** decisions B23, folded here and removed on 2026-10-12.
  **Owner** (2026-10-04: keep TUI's extras if they are source-compatible,
  which they are; 2026-10-12: keep).

### R4. `ScrollGeometry` leaves out the bars

- **SwiftUI:** overlay scrollers, so the visible area is the frame (every
  reading B26 lists was measured).
- **TUI:** `containerSize` is the viewport less the bar (and less the
  "N more" lines where they are reserved). A vertical view's
  `contentSize.width` is the width it lays its content out at.
- **Why:** a terminal's bar takes cells from the viewport, so what is visible
  is what is left. That keeps the reading apps rely on exact:
  `visibleRect.maxY` reaches `contentSize.height + contentInsets.bottom` at
  the bottom, and no further. The whole frame would make `visibleRect` a cell
  wider than what can be seen. For full-width rows, the common case, the
  content's own width and the layout width are the same number; measuring the
  content across every frame an observer is attached is cheap to add if a use
  turns up.
- **Decided:** decisions B26, folded here and removed on 2026-10-12.
  **Owner** (2026-10-12: keep).

### R5. A scroll indicator is part of the viewport, and always drawn

- **SwiftUI:** overlay scrollers, hidden until something scrolls, hence
  `scrollIndicatorsFlash` (Apple's documentation). SwiftUI's documentation
  says `.scrollContent` margins inset the content "without affecting the
  insets of its scroll indicators", and `.automatic` inset both. Measured on
  macOS 15.8 (2026-10-12, legacy scrollers as the terminal's analogue,
  `Tools/SwiftUIProbes/Scroll position, margins and disabled scrolling (DECB)/margins/`): `.scrollIndicators` margins place the
  scroller exactly as TUI places its bar, shortened by the top and bottom
  margins and moved in by the trailing one, with the columns it moves in by
  taken from the content; `.automatic` agrees by outcome; and `.scrollContent`
  gives exactly `.automatic`'s state, scroller moved too, which contradicts
  the documentation.
- **TUI:** the bar is a column or row of the viewport, drawn on every frame
  the content overflows. A vertical bar is shortened by the top and bottom
  margins and moved in by the trailing one, under `.automatic` and
  `.scrollIndicators` margins; `.scrollContent` margins leave it at the edge.
  `scrollIndicatorsFlash` highlights the indicators for half a second instead
  of revealing them.
- **Why:** a bar is a column of cells and cannot float over content.
  TUI's `.scrollContent` follows SwiftUI's documentation, not macOS's
  behaviour, which contradicts it: an app that wants the bar left at the edge
  says `.scrollContent`, and one that wants it moved says `.scrollIndicators`.
- **Decided:** decisions B24, folded here and removed on 2026-10-12 (the owner
  asked what was recommended; keeping this rule was, with the measurement
  above); [B28](<../Historical/Scrolling/Scroll phases, animated scrolling, flash and bounce.md#b28-scrollindicatorsflash-flashes-the-indicators-for-half-a-second>). **Medium**. The owner asked for a flash to be
  built (2026-10-12): a highlight, shipped 2026-10-13.

### R6. Rows are reported without `scrollTargetLayout()`

- **SwiftUI:** a scroll view reports through `.scrollPosition(id:)` only the
  views of a layout marked with `scrollTargetLayout()` (Apple's
  documentation).
- **TUI:** a vertical stack's rows, lazy or eager (the eager since
  2026-10-15), and a horizontal stack's columns in a horizontal-only scroll
  view (since 2026-10-15), are reported whether or not marked, to
  `.scrollPosition(id:)` and (since 2026-10-19) to
  `onScrollTargetVisibilityChange`; the mark matters only to `.viewAligned`,
  which aligns to the marked stack's rows. So
  SwiftUI code without the mark (forgotten, or a binding used only to scroll)
  behaves differently: a user's scroll writes the binding here, and can fire
  an `onChange` SwiftUI never fires. A scroll view that scrolls both ways
  reports its rows only.
- **Why:** reading back where the view is predates the mark, and most SwiftUI
  code that reads the binding marks a layout, because SwiftUI reports nothing
  otherwise, so it reads the same here (estimate).
- **Decided:** decisions B29, folded here and removed on 2026-10-12 (the owner
  asked whether the difference is intentional: it is, and documented at
  [ScrollTargetBehavior.swift](../../Sources/TUIFoundation/Views/ScrollTargetBehavior.swift#L357-L363)).
  **Lane.**

### R7. `List` and `Table` keep their own scrolling rules

- **SwiftUI (measured, macOS 15):** a `List` never consults a custom scroll
  target behaviour, and honours `scrollClipDisabled`.
- **TUI:** `List` and `Table` honour the built-in behaviours only;
  `.viewAligned` aligns rows at the top whatever its anchor; under
  `scrollClipDisabled` a `List` draws the row past each edge of its window
  outside its frame (drawn, not clicked), and a `Table` keeps clipping.
- **Why:** a list's offset is a row and a clip; a custom behaviour would need
  every row's height above the viewport, the walk a list exists not to make.
- **Decided:** [B-D2S-2](<../Historical/Scrolling/Paging and view-aligned scrolling.md#b-d2s-2-list-and-table-honour-the-built-in-behaviours-and-no-behaviour-of-the-apps-own>), [B-D2S-3](<../Historical/Scrolling/Paging and view-aligned scrolling.md#b-d2s-3-in-a-list-or-table-viewaligned-aligns-rows-at-the-top-whatever-its-anchor>),
  [B-D2S-4](<../Historical/Scrolling/Content past a scroll view's edge.md#b-d2s-4-scrollclipdisabled-reaches-scrollview-list-and-table-keep-clipping>). **Lane.**

### R8. An unclipped scroll view's overflow is hidden cell by cell

- **SwiftUI:** under `scrollClipDisabled` a later view hides the overflow where
  its glyphs are drawn (measured).
- **TUI:** under each run of cells the later view paints; its unstyled blank
  cells — either side of a line and between its words (D2S-SCROLLCLIP,
  2026-10-27) — hide nothing, and a click on overflow drawn there is the
  overflow's.
- **Why:** a cell is drawn or not, so "where it draws" has to be said in
  cells: a glyph hides the whole cell it is in, where SwiftUI's hides only
  its own points.
- **Decided:** [B-D2S-5](<../Historical/Scrolling/Content past a scroll view's edge.md#b-d2s-5-a-later-view-hides-an-unclipped-scroll-views-overflow-from-its-first-painted-cell-to-its-last>). **Medium.**

### R9. A pinned header is opaque, and focus keeps rows clear of it

- **SwiftUI:** a pinned section header has no background; rows show through
  where it draws nothing (measured).
- **TUI:** the header's cells replace the rows' glyphs across the section's
  width (a cell's background shows through). It sits below an "N more above"
  line. Focus moving onto a row scrolls it clear of a pinned header; a
  programmatic `scrollTo(_:anchor: .top)` puts the row under it, as SwiftUI
  does.
- **Why:** a cell holds one glyph, so a row's text showing beside a short
  header reads as one garbled line.
- **Decided:** [B66](<../Historical/Layout and geometry/Sections and pinned headers in lazy stacks.md#b66-a-pinned-header-covers-the-rows-under-it-swiftuis-lets-them-show-through>), [B67](<../Historical/Layout and geometry/Sections and pinned headers in lazy stacks.md#b67-under-the-n-more-above-line-a-pinned-header-sits-below-it>), [B69](<../Historical/Layout and geometry/Sections and pinned headers in lazy stacks.md#b69-focus-keeps-a-row-clear-of-a-pinned-header-a-seek-does-not>).
  **Medium.**

### R10. Scroll visibility and coordinate spaces

- **SwiftUI:** a lazy row that scrolls away is destroyed and reports nothing
  (measured, B-D5G-1); `.scrollView` inside a `List` row is the list's own
  space (not measured).
- **TUI:** a row windowed out of a lazy stack is still in the tree and is
  reported hidden. `.scrollView` inside a `List` row is the list's content
  window, as in SwiftUI (since 2026-10-19), but its rows are not placed before
  they are drawn, so a scrolled list with a reader in its rows draws it twice a
  frame. A `ScrollViewReader` finds an `.id(_:)` only on
  the stack's own children; a `ForEach` row is found by its element's id.
- **Why:** the row is still there (F1), and an app that stops a player on
  "hidden" must hear it. A list renders its rows into a window under its
  chrome, and tells them its own origin until it knows where the window put
  them.
- **Decided:** [B-D5G-1](<../Historical/Layout and geometry/Where a view is - coordinate spaces, geometry readers and scroll visibility.md#b-d5g-1-scroll-visibility-a-removed-view-is-not-reported-a-row-windowed-out-of-a-lazy-stack-is>), [B-D5G-9](<../Historical/Layout and geometry/Where a view is - coordinate spaces, geometry readers and scroll visibility.md#b-d5g-9-a-lists-rows-are-not-placed-by-the-prediction-and-a-list-does-not-own-scrollview>),
  [ScrollViewReader.swift](../../Sources/TUIFoundation/Views/ScrollViewReader.swift#L47-L52).
  **Lane.**

### R11. `ScrollPosition.scrollTo(id:anchor:)` honours its own anchor

- **SwiftUI:** `ScrollPosition.scrollTo(id:anchor:)` ignored the call's anchor
  in the probe: `.top` and `.center` both landed at the minimal position, and a
  transaction's `scrollTargetAnchor` applied even over a `.bottom` call
  (measured, macOS 15.8, 2026-10-12, `Tools/SwiftUIProbes/Scroll position, margins and disabled scrolling (DECB)/anchor/`).
  `ScrollViewProxy.scrollTo` honours the call's anchor first, then the
  transaction's.
- **TUI:** both honour the call's anchor first, then the transaction's.
- **Why:** SwiftUI's `ScrollPosition` reading looks like a defect, and one
  rule for both seeks is easier to rely on.
- **Decided:** [B30](<../Historical/Scrolling/Holding the reader's place as rows change above.md#b30-the-transaction-scroll-members-what-no-adjustment-suspends>), recorded as a deliberate deviation on
  2026-10-12. **Lane.**

### R12. "No adjustment" suspends an eager stack's follow too

- **SwiftUI:** `Transaction.scrollContentOffsetAdjustmentBehavior = .disabled`
  stops a lazy stack's bottom follow under `defaultScrollAnchor(.bottom)`, and
  its hold of the top row when rows are inserted above; with an eager `VStack`
  the follow happens anyway (measured, macOS 15.8, 2026-10-12,
  `Tools/SwiftUIProbes/Scroll position, margins and disabled scrolling (DECB)/disabled/`).
- **TUI:** `.disabled` suspends a declared anchor's adjustments for that
  change in a `ScrollView`, `List` or `Table`, whether the content is eager or
  lazy.
- **Why:** one rule for both kinds of stack; SwiftUI's split looks incidental.
- **Decided:** [B30](<../Historical/Scrolling/Holding the reader's place as rows change above.md#b30-the-transaction-scroll-members-what-no-adjustment-suspends>), recorded as a deliberate deviation on
  2026-10-12. **Lane.**

### R13. `List` and `Table` hold the row at their top

- **SwiftUI (measured, macOS 15.8, 2026-10-12,
  `Tools/SwiftUIProbes/Scroll anchoring/hold.swift` cases 13–15):** a lazy stack
  in a scroll view keeps the row at its top in place when rows are inserted
  above it; a `List` does not — its origin stays, and the rows move down. iOS
  is not measured.
- **TUI:** `List` and `Table` keep their top row in place too, under the
  default `ScrollWindowHold.topRow` (`ItemListHandler.holdTopRow`,
  `ScrollWindowHoldTests`); `.scrollWindowHold(.offset)` gives macOS's
  behaviour.
- **Why:** the owner's ruling is to keep the reader's place when rows arrive
  above, and a list is where that matters most; one rule for every scrollable.
- **Decided:** [A-SCROLLANCHOR-1](<../Historical/Scrolling/Holding the reader's place as rows change above.md#a-scrollanchor-1-list-and-table-hold-their-top-row-where-macoss-list-does-not>).
  **Owner** (2026-10-13: one rule for every scrollable, and the place, not the
  offset, is the better default).

### R14. Removing rows above the top row does not move the rows on screen

- **SwiftUI (measured, macOS 15.8, 2026-10-12,
  `Tools/SwiftUIProbes/Scroll anchoring/hold.swift` case 2,
  `reorder.swift`):** a lazy stack holds its top row through an insertion
  above it, not a removal: five rows removed above leave the origin where it
  was, and the rows on screen move up; nor a row moved from below the screen to
  above it, nor one moved from above to the end.
- **TUI:** the top row keeps its line whichever way the content above it
  changed — inserted, removed, moved past it, or a measured row above resized
  — as long as the row before it or the row after it moved alike; a reorder
  that parts it from both (a sort) keeps the offset, as SwiftUI's does
  (`ScrollWindowHoldTests`). A top row whose id changed in the change that
  inserted rows above it keeps its place, where SwiftUI holds nothing
  (`beside.out` case 2, B-SCROLLANCHOR-6).
- **Why:** the reader's place does not depend on which way the rows above
  changed, and one rule is simpler to rely on.
- **Decided:** [B-SCROLLANCHOR-1](<../Historical/Scrolling/Holding the reader's place as rows change above.md#b-scrollanchor-1-a-removal-above-and-a-row-above-growing-are-held-as-an-insertion-is>).
  **Lane.**

### R15. Under a top or leading margin, `.paging` steps the container

- **SwiftUI (measured, macOS 15.8.1, 2026-10-19,
  `Tools/SwiftUIProbes/Scroll target behaviours/margins2.swift`,
  `hmargins.swift`):** the behaviour is handed the container less the
  content margins, as documented, but `.paging` steps the container plus half
  the top margin (vertically) or the leading margin (horizontally): 90 points
  through a 70-point window under a top margin of 40. With only a bottom or
  trailing margin it steps the container.
- **TUI:** `.paging` steps the container, the window less the margins, so
  every page lands inside them and a page sized with `containerRelativeFrame`
  is the step (`ScrollTargetBehaviorTests.containerPagesUnderMargins`).
- **Why:** SwiftUI's page matches nothing an app can size its pages to, and
  nothing in its documentation describes it; it looks like a slip, and
  copying it would make container-sized pages drift under margins.
- **Decided:** [B-SCROLL-1](<../Historical/Scrolling/Paging and view-aligned scrolling.md#b-scroll-1-paging-under-a-top-or-leading-margin-steps-the-container-not-swiftuis-half-margin-longer-page>).
  **Lane.**

### R16. A `Table` scrolls sideways by whole columns

- **SwiftUI (Apple's documentation, not measured):** a table on macOS scrolls
  horizontally, by points, once its columns' minimum widths exceed its width;
  a column with no stated minimum has `NSTableColumn`'s, 10 points.
- **TUI:** it scrolls a whole column at a time: the first column on screen
  starts at its first cell, and the one the width runs out in is cut short,
  ending in `…`. A column that states no minimum is never narrower than its
  header (`TableHorizontalWindow`, `TableHorizontalScrollTests`). A column
  wider than the table is cut to it and scrolled past, not within; a table's
  only column, which has nothing to scroll to, is cut to it as well
  (`TableSingleWideColumnTests`).
- **Why:** a value cut through at the leading edge reads as another value
  (`12,345` as `345`), and a cell is too coarse to show part of a glyph; one
  cell for a column would show `…` alone, and a column narrower than its
  header no longer says what it is.
- **Decided:** [TABLE-HSCROLL](<../Historical/SwiftUI parity process/The owner's decisions of 2026-11-08.md#the-morning-page-answered-2026-11-11>).
  **Lane.**

### R17. A shrink keeps the focused row, control or caret in view

- **SwiftUI (not measured with a probe):** on macOS a `List` or `Table`, an
  AppKit table underneath, does not scroll to its selected row when its window
  is resized: made shorter, the selection can end up below the visible rows,
  and stays there until the person scrolls (the owner's observation,
  2026-12-01).
- **TUI:** a terminal shrunk under a focused `List` or `Table` scrolls the
  focused row into view, as little as it must, as a pop-up menu's highlight and
  a scroll view's focused control already were (a grouped `Form`, an inline
  `Menu`); a `TextEditor` keeps its caret in view. The scroll is forced by the
  size, not chosen: the position the person chose is kept apart and comes back
  when there is room, where the focus is in view there (`Scroll anchoring.md`
  §6, `ChosenPosition`). Only a list that holds the focus, and only under the
  window rule — a list following its tail or holding a row keeps its rules.
  `ItemListHandler.settleChosenPosition(revealingFocus:)`; `ResizeChosenAndForcedTests`
  and `ResizeRoundTripTests` pin it.
- **Why:** a terminal is resized far more often than a window is, often to a
  size a few rows short, and the cursor row is where the keys act: Return or
  Space on a row nobody can see. Reversible, the scroll costs nothing once the
  terminal is back.
- **Decided:** RESIZE-FOCUS (a). **Owner** (2026-12-01).

### R18. `scrollTo` finds a tag inside a lazy stack's or a `List`'s row

- **SwiftUI (measured, macOS 15.8.3,
  `Tools/SwiftUIProbes/Scroll targets inside ForEach rows (LAZY-1206)`):**
  `ScrollViewProxy.scrollTo` finds a row of `ForEach(0..<100, id: \.self)`
  by its element's id, and by an `.id(_:)` written on the row's own view, in
  an eager `VStack`, a `LazyVStack` and a `List`. An `.id(_:)` on a `Text`
  inside the row's `HStack` it finds only in the eager `VStack`: in the
  `LazyVStack` and the `List` the call does nothing (the lazy stack made rows
  13 to 99 and stayed at the top).
- **TUI:** finds the inner tag in all three. A key no row's element id
  matches is looked for inside the rows: an eager stack's and a lazy stack's
  rows are measured to find it, as they already were to find a tag on a
  nested stack's child, and a `List` builds and measures its rows, in order,
  until one holds it. A scroll to an element's id builds no row to look; a
  tag found inside a row, or a key nobody has, costs a pass over the rows
  before it (every row, for an absent key), once per call. That pass builds
  each row's views and walks them for tags, but lays nothing out: a
  horizontal stack shares out no width and a text wraps nothing for it, and
  a `List` makes no row of its own for it (SCROLLTO-MISS, 2026-12-13: about
  3 ms per thousand rows in a release build, from 8 in a `List` and 6 in a
  `LazyVStack`).
- **Why:** the owner's principle for the lazy containers: find it if it is
  cheap. The cost falls only on a call whose key no row's id matches, which
  SwiftUI answers by doing nothing, and a program written for SwiftUI makes
  no such call on purpose. `ScrollToTagInRowTests` pins the nine cases; the
  `scroll-tag-*` stress sessions price them.
- **Decided:** Owner 2026-12-08: APPROVED (SCROLLTO-TAG-IN-ROW a).

---

## Lists, tables and controls

### V1. A plain click on the selected row clears a single selection

- **SwiftUI:** on macOS a plain click selects and never deselects;
  command-click clears (the `NSTableView` convention; Apple's prose does not
  state it, semantic audit item 1).
- **TUI:** with a `Binding<ID?>`, a click on the selected row clears it,
  unless the row holds a `NavigationLink` the list follows in a stack: a click
  there follows the link again, and only Space clears it (2026-11-30;
  confirmed by the owner 2026-11-30, V1-LINKROW a).
  A double-click is one gesture and leaves the row selected, as on macOS: only
  a second, separate click clears.
  With a `Binding<Set<ID>>` the macOS rule holds in full, with Ctrl-click and
  Option-click toggling a row in place of command-click (Ctrl-click opens the
  row's menu where it has one).
- **Why:** command-click does not reach many terminals, so the convention's way
  back to "nothing selected" is unavailable.
- **Decided:** [§2.11](<SwiftUI compatibility guide.md#211-a-plain-click-on-the-selected-row-clears-a-single-selection-where-macos-keeps-it>), [B-D4T-2](<../Historical/Lists, tables and tabs/Acting on rows - the primary action, context menus and section actions.md#b-d4t-2-ctrl-click-on-a-list-or-table-with-a-menu-opens-the-menu-not-a-toggle>). **Owner**
  (2026-09-21); the narrowing for link rows in a stack confirmed by the owner
  2026-11-30 (V1-LINKROW a).

### V2. The keyboard cursor is apart from the selection

- **SwiftUI:** on macOS the keyboard cursor is the selection (measured,
  macOS 15.8, B-D4T-1).
- **TUI:** the arrows move a cursor and Space or Return selects. So
  `contextMenu(forSelectionType:menu:primaryAction:)`'s Return acts on the
  selection when the cursor row is in it and on the cursor row alone when not;
  type select moves the cursor; background prominence is raised for the cursor
  row (when it is selected) where SwiftUI raises every selected row; a sidebar
  tab view chooses a tab on Return, where a macOS sidebar selects as the cursor
  moves. `.selectionFollowsCursor()` (TUI's) gives macOS's behaviour where an
  app wants it: a key that moves the cursor of a list, table, radio group or
  segmented picker below it selects what it lands on. Under it, Space and
  Return on a single selection's selected row leave it selected (Return still
  presses the row's button or follows its link), so, as on macOS, the keyboard
  can't empty a single selection; a multiple selection keeps their toggle
  (the owner, 2026-12-12, SPACE-UNDER-FOLLOW (b), narrowing A-FIRSTKEY-3;
  Return added the same day, for the ruling's reason).
  The other way round matches: a selection the app writes, or starts with, moves the cursor onto
  it (a `Set`'s first selected row, unless the cursor is on one already), with
  the modifier and without it, so the next arrow goes on from there.
- **Why:** not recorded at first. Space toggling at the cursor is how the keyboard
  builds a selection ([§2.11](<SwiftUI compatibility guide.md#211-a-plain-click-on-the-selected-row-clears-a-single-selection-where-macos-keeps-it>)).
  The owner, APPFB-1 (2026-11-14): it is use-case dependent, some places needing
  the selection to follow the cursor and others where it "is definitely not
  desirable", so both are supported, with the default kept and one modifier,
  through one code path, for the other. The cursor following a selection the
  app writes (tuitree's feedback, Milestone 2, 2026-11-15) is SwiftUI's
  behaviour in both modes: on macOS the next arrow goes on from the selection
  whatever wrote it, since the cursor is the selection, and what APPFB-1 keeps
  apart is the keys' moves selecting, which this is not. A cursor left behind
  sent the next arrow on from a row the app had moved away from — under the
  modifier, selecting the row after the old one. Not scrolled to, as a macOS
  table is not: `scrollTo` does that.
- **Decided:** [B-D4T-1](<../Historical/Lists, tables and tabs/Acting on rows - the primary action, context menus and section actions.md#b-d4t-1-returns-primary-action-acts-on-the-cursor-rows-set-not-on-the-selection-as-such>), [B73](<../Historical/Lists, tables and tabs/Badges and the prominence of a row.md#b73-background-prominence-raised-on-the-rows-a-list-builds-itself>), [B76](<../Historical/Lists, tables and tabs/Tab views - labels, sidebars, customization and minimizing.md#b76-the-sidebar-style-a-list-beside-the-content-chosen-with-return>),
  [B77](<../Historical/Lists, tables and tabs/Moving through a list - type select, Home and End.md#b77-type-select-moves-the-cursor-and-a-prefixs-first-character-gives-way-to-bare-key-bindings>). **Lane.**

### V3. List and table chrome differs from macOS by default

- **SwiftUI (measured, macOS 15.8):** `.automatic` lists and tables have no
  border; a list draws a separator under every row (not `.sidebar`); a
  `.standard` badge sits in a capsule; a section's actions show while the
  pointer is over it.
- **TUI:** `.automatic` is bordered; no separators unless asked — except
  where the terminal draws hairlines (Ghostty), which follow SwiftUI's
  default, take no row, and are left off beside the focused or a selected
  row (A-D6L-2 option 4, 2026-10-24; `listSeparatorStyle(_:)` picks the
  look); a separator no `listRowSeparatorTint(_:edges:)` tints is drawn in the
  border's ink faded half way into the page, since in the border's own ink a
  hairline under every row read as heavier than the rows (2026-10-28); a `.standard` badge sits in a capsule in the control family (since
  2026-10-24: a field a cell wider each side under filled faces, line caps
  under `.controlStyle(.lines)`), as macOS's does, and is no longer a
  deviation; a section's actions show while the focused list's cursor or
  the focus is in the section as well as under the pointer (owner ruling
  B78-VISIBILITY, 2026-10-24; always shown before) — at the header's
  trailing edge in a list that fills its width, after the title in one that
  hugs its rows.
- **Why:** a separator drawn with cells costs a line per row, and only a
  host that draws pictures outside the grid can draw one that does not;
  actions shown only on hover are out of the keyboard's reach, so the cursor
  and the focus show them too.
- **Decided:** decisions A29 and A46 (**Owner**, 2026-10-07: tables stripe by
  default, both keep their border; removed when they shipped),
  [A-D6L-1](<../Historical/Lists, tables and tabs/Stripes, surfaces and separators.md#a-d6l-1-the-surface-look-try-it-then-decide-what-if-anything-becomes-the-default>),
  [A-D6L-2](<../Historical/Lists, tables and tabs/Stripes, surfaces and separators.md#a-d6l-2-should-a-list-draw-separators-by-default>), [B72](<../Historical/Lists, tables and tabs/Badges and the prominence of a row.md#b72-badge-prominence-two-inks-read-from-the-lists-environment>),
  [B78](<../Historical/Lists, tables and tabs/Acting on rows - the primary action, context menus and section actions.md#b78-section-actions-shown-while-the-section-is-in-use-after-the-headers-title>). **Under review** (borders and separators),
  **Lane** (the rest).

### V4. A table row is one line unless asked

- **SwiftUI:** a row grows to its tallest cell, and a table's rows are lazy
  (measured, macOS 15.8, wave 8a's note in the decisions file).
- **TUI:** a cell is one line unless its column's `lineLimit(_:)` allows
  more; the TUI-only `.tableRowHeights(.automatic)` opts into growth. Rows are
  flattened when the table is built, so a `ForEach`'s content runs once per
  element per build. A section header is drawn as lines of the row below it.
- **Why:** the row height is the owner's answer to B44; the rest is not
  recorded.
- **Decided:** decisions B44 (the owner's answer, implemented by
  [lane D4T](<../Historical/Lists, tables and tabs/Acting on rows - the primary action, context menus and section actions.md>)), [B-D4T-5](<../Historical/Lists, tables and tabs/Acting on rows - the primary action, context menus and section actions.md#b-d4t-5-a-section-header-is-lines-of-the-row-below-it-not-a-row-of-its-own>), [§1](<SwiftUI compatibility guide.md#1-match>) (the Data
  row). **Owner** (row height), **Lane** (the rest).

### V5. A collapsed `DisclosureGroup` keeps its content's state

- **SwiftUI** (measured 2026-10-29, macOS 15.8.1, `Tools/SwiftUIProbes/Row state lifetime/`):
  a group that is a row of a `List`, or nested in one, keeps its content's
  state while collapsed; one in a `VStack` or a `LazyVStack` drops it, and its
  content comes back fresh.
- **TUI:** the content's `@State`, `onChange` baselines and branches are
  kept while the group itself is on screen, wherever it is; `.task` and
  `onDisappear` are not covered. So TUI matches SwiftUI in a `List` and keeps
  more than SwiftUI elsewhere.
- **Why:** a nested group opened, or a field typed in, should still be so when
  its parent reopens, in a `VStack` as in a `List`; dropping it there would copy
  a SwiftUI limitation. The owner's rule (2026-10-29): TUI changes to match
  SwiftUI only where a program written for SwiftUI would do something
  undesirable on TUI, not where it merely behaves differently. Here it would
  not: SwiftUI code cannot count on the reset, since SwiftUI itself keeps the
  state in a `List`. A program written for TUI that counts on the state being
  kept in a `VStack` loses it on SwiftUI.
- **Decided:** [DisclosureGroup.swift](../../Sources/TUIFoundation/Views/DisclosureGroup.swift#L58-L63).
  **Recorded.**

### V6. Smaller differences in containers, controls and text

| Behaviour | SwiftUI | TUI | Decided |
|---|---|---|---|
| A `Form` row — a `LabeledContent`, a checkbox, a button — with `.border`, a `ViewModifier` of the app's own, a list row's own modifiers, `.position` or `.alignmentGuide` written on it | (not measured; every modifier measured keeps the row in its place, `Tools/SwiftUIProbes/Form rows`) | a plain row, drawn whole, its label out of the label column. Every other modifier is put back around the row the form lays out (`FormRowRewrapping`, `ContentRewrapping`, 2026-10-14 and 2026-10-19): `.border` is a conditional around its rings, an app's modifier's body may be any view, and a guide or a position is a function of the geometry the form changes | [semantic audit, item 8](<../Historical/SwiftUI parity process/The semantic audit of August 2026.md>), **Recorded** |
| `scrollBounceBehavior(_:axes: .horizontal)` | a horizontal scroll view's leading and trailing edges follow it | recorded and read by nothing: overscroll and its bounce are vertical only. The vertical design does not carry a second axis cheaply: the excursion is drawn by sliding whole lines (`ScrollOverscrollState.slid`, `applyOverscroll`), a horizontal one would shift every styled line by cells, with its hit regions, overlays and wide characters; the horizontal step (`userHorizontalStep`) has no push past an edge to start one; and only `.always`'s spring could drive it, the allowances (`scrollOverscroll(top:bottom:)`) having no horizontal pair (2026-11-08) | [ScrollBounceBehavior.swift](../../Sources/TUIFoundation/Views/ScrollBounceBehavior.swift), **Recorded** |
| A row's `.top` separator | drawn where the style allows | declined; the line between rows is the upper row's `.bottom` | [B-D6L-2](<../Historical/Lists, tables and tabs/Stripes, surfaces and separators.md#b-d6l-2-a-rows-top-separator-is-the-styles-to-decline>), **Lane** |
| Return on a segmented picker | does nothing | chooses the segment under the cursor | [B-D2C-1](<../Historical/Presentation and windows/Dialogs and pickers.md#b-d2c-1-a-segmented-pickers-return-chooses-where-macoss-does-nothing>), **Lane** |
| `Stepper` and `Slider` | draw no value | draw a value read-out | [§1](<SwiftUI compatibility guide.md#1-match>) (Controls row), **Recorded** |
| `.automatic` and `.tabBarOnly` tab views | a segmented bar in the toolbar (measured) | a compact strip; `.grouped` draws folder tabs | [§1](<SwiftUI compatibility guide.md#1-match>) (Containers row), **Recorded** |
| A table row a drop would land on | ringed in the accent | drawn as selected | [B80](<../Historical/Input, keys and gestures/Drag and drop.md#b80-table-row-drag-and-drop-the-rows-own-line-a-selected-look-flat-loops>), **Lane** |
| A drop at the end of a hierarchical table's branch | aimed at the branch's loop or the next row's by the pointer's indentation (measured) | the deeper loop that takes it | [B-LISTS2-7](<../Historical/Lists, tables and tabs/Which rows a list draws.md#b-lists2-7-a-slot-two-loops-of-a-hierarchical-table-reach-goes-to-the-deeper-loop>), **Lane** |
| Dragging a sidebar section | (a landing line between sections: not measured) | dropped onto another section's header, it takes that one's place | [B-LISTS2-4](<../Historical/Lists, tables and tabs/Tab views - labels, sidebars, customization and minimizing.md#b-lists2-4-a-sidebars-sections-move-among-the-identified-sections-and-a-drag-drops-onto-a-header>), **Lane** |
| `modifierKeyAlternate` in a menu | gets the modified view's shortcut plus its modifiers | takes no shortcut of its own | [B-D1K-2](<../Historical/Input, keys and gestures/The kitty keyboard protocol and modified keys.md#b-d1k-2-a-modifier-key-alternate-in-a-menu-does-not-inherit-the-modified-views-shortcut>), **Lane** |
| A compact `DatePicker`'s calendar | (macOS keyboard unmeasured) | takes the keyboard as it opens | [B-D2C-2](<../Historical/Presentation and windows/Dialogs and pickers.md#b-d2c-2-a-compact-date-pickers-calendar-takes-the-keyboard-as-it-opens>), **Lane** |
| A `Section` that is a lazy stack row's `ZStack`'s only child | not the stack's own; does not pin | pins | [B68](<../Historical/Layout and geometry/Sections and pinned headers in lazy stacks.md#b68-which-sections-are-the-stacks-own-the-next-stack-down-and-one-sibling-step>), **Lane** |
| `.searchable`'s field | in the toolbar, presented by a click; scopes show while search is presented (measured, `Tools/SwiftUIProbes/Search presentation past the field (Q-C)`) | always drawn at the top of the subtree, and presented as the focus enters it, as on macOS; scopes show while search is presented (`isSearching`), and also while the focus is in them, which macOS's keyboard never reaches | [B38](<../Historical/Controls and forms/Sliders, selections and search.md#b38-search-scopes-show-while-the-search-is-under-way-by-a-terminals-reading-of-presented-and-cancelled>), **Lane** |
| The opening focus of a searchable whose content has nothing to focus | no view (measured: the window is first responder, `Tools/SwiftUIProbes/Search field focus and Escape`) | the search field, as there is no pointer to count on for a click into it; with a control in the content, that control, as on macOS | [SEARCH-FOCUS](<../Historical/Controls and forms/Sliders, selections and search.md#search-focus-a-search-field-is-not-where-the-focus-starts-2026-11-15>), **Owner** (approved 2026-11-17) |
| Escape in a `.searchable`'s field | empties it and ends the search, with text or without, the focus going to no view (measured, `Tools/SwiftUIProbes/Search field focus and Escape`) | empties it and ends the search; the keyboard goes to the content, past the scopes, as `dismissSearch` gives it back. Where the content has nothing to focus, the field keeps the keyboard with the search ended (`isSearching` and `isPresented` false, as on macOS), and the next thing typed into it starts one | [SearchableModifier.swift](../../Sources/TUISearch/Modifiers/SearchableModifier.swift), **Owner** (approved 2026-11-17) |
| `.foregroundStyle(_:)` on an automatic, bordered or bordered-prominent button, a `.button` toggle, a `NavigationLink` outside a list, a `Menu`'s label, a `.menu` picker's value, a `DisclosureGroup`'s triangle, and a segmented picker's unselected segments | macOS draws these with AppKit, which keeps its own colours (measured, `Tools/SwiftUIProbes/Foreground style on controls (FGSWEEP)`); iOS colours them | take the style, as on iOS; a segmented picker's selected segment keeps its selection colour. A tab view's tabs and a date picker's date do not take it, as on macOS (owner, 2026-12-29) | [§3 FGSWEEP](<SwiftUI compatibility guide.md#closed-foregroundstyle-on-a-control-reaches-the-text-in-it>), **Owner** (approved 2026-11-18) |
| `.searchable` on a `TabView` (macOS 26) | the field goes into the `.search` tab (documented, unmeasured) | a field above the whole tab view | [A50](<../Historical/Lists, tables and tabs/Tab views - labels, sidebars, customization and minimizing.md#a50-search-in-a-tab-view-macos-26-the-search-tab-and-its-activation>), **Owner** (2026-10-04: defer until macOS 26 can be measured) |
| `SystemFormatStyle.DateReference` between the measured readings | keeps a time zone of its own; turns at a new year's first instant (measured) | uses the calendar's zone; turns half a second early | [B49](<../Historical/Text, editing and the clipboard/Formatting and live text.md#b49-systemformatstyle-where-the-rules-go-beyond-the-measurements>), **Lane** |
| An attributed format interpolated into a key | (a custom style's colours: not measured) | draws the characters only | [B88](<../Historical/Text, editing and the clipboard/Links, Markdown and attributed text.md#b88-an-attributed-format-interpolated-into-a-key-draws-the-characters-only>), **Recorded** |

### V8. Home, End and the page keys select under `.selectionFollowsCursor()`

- **SwiftUI:** in a macOS `List` or `Table`, Home, End, Page Up and Page Down
  only scroll: the selection stays where it was, or stays empty (measured,
  macOS 15.8.3, `Tools/SwiftUIProbes/Scroll to a row/firstkey.out`,
  2026-11-16).
- **TUI:** under `.selectionFollowsCursor()` they move the cursor and select
  the row it lands on, as the arrows do: Home the first row, End the last, a
  page key the row a page on (from an empty selection, a page below the first
  row). Without the modifier they move the cursor alone (V2).
  `FirstKeyFromEmptySelectionTests` and
  `SelectionFollowsCursorTests.listMovementSelects` pin it.
- **Why:** APPFB-1 (2026-11-14) named them among the keys that select, and
  the owner kept that on seeing macOS's answer: a keyboard user reaches the
  first and last rows in one key, where scrolling alone leaves the next arrow
  going on from a row the screen no longer shows.
- **Decided:** [A-FIRSTKEY-1](<../Historical/Lists, tables and tabs/The first key from an empty selection.md#a-firstkey-1-home-end-and-the-page-keys-under-selectionfollowscursor-select-as-appfb-1-says-or-only-scroll-as-macos-does>). **Owner** (2026-11-16).

### V9. A borderless button's label is drawn in the accent

- **SwiftUI (measured, macOS 15.8.3, 2026-11-27):** a `.borderless` button's
  label is one colour however it is spelled, `Button("Title")`, a `Text` label
  or a `Label`: the secondary tier (ink 0.57 grey), and the tint once `.tint`
  states one (`Tools/SwiftUIProbes/Style nesting and label colours
  (H-79)/nesting.out`). iOS was not measured.
- **TUI:** both spellings draw the label in the palette's accent; `.tint`
  replaces it, as in SwiftUI. A disclosure header (`DisclosureGroup`) and an
  outline's triangle keep the secondary tier, so a disclosure stays quieter
  than the controls beside it (`_ButtonAppearance.borderless` and
  `.disclosure`; `ButtonTests`).
- **Why:** the accent was already TUI's look for a borderless button with a
  string label; a view label drew grey only because the two spellings fell
  back to different colours (bug hunt FSTY-6). O-17 settled the disclosure
  header (stay secondary, with an appearance of its own) and that borderless
  buttons with a view label turn accent too; shown macOS's measured grey
  afterwards, the owner kept the accent for both. No reason beyond that was
  recorded: re-judge it on a measurement of iOS, or if a SwiftUI program is
  found that relies on the grey.
- **Decided:** O-17 (a), 2026-11-21, and confirmed against the macOS
  measurement as O17-CONFIRM (a), 2026-11-28. **Owner.**

### V10. A step-less slider's keys and wheel move it one cell; Shift a twentieth

- **SwiftUI:** one arrow key moves a step-less `Slider(value:in:)` by a
  twentieth of its range, whatever its width: 50 to 55 on `0...100` at 200 and
  400 points wide, 0.5 to 0.55 on `0...1`. A wheel notch moves it not at all
  (measured, macOS 15.8.3, `Tools/SwiftUIProbes/Slider keyboard and wheel
  increment (H-28)`, 2026-11-28).
- **TUI:** each arrow key, ◀/▶ press and wheel notch moves it by one cell of
  its track as drawn: a `track - 1`th of the range on the head and marker
  tracks (the default `.knob`, `.dot`, `.marker`), whose head sits on one of
  `track` cells, as a click on a cell maps; a `track`th on the fill tracks,
  whose fill grows a cell at a time. However wide the track, never more than a
  cell; however narrow, never less, which would not show. Shift+arrow and a
  Shift notch move by a twentieth of the range, or a cell where a cell is more.
  Home and End go to the ends, and the pointer sets the value under the cell,
  as before. A slider given a `step:` moves by that step, even across several
  cells, and Shift takes `shiftStepMultiplier` steps (five by default), as
  before. `_SliderCore.keyStep(drawnTrackWidth:)` and
  `TrackStyle.cellMoves(width:)` decide it;
  `SliderContinuousStepTests` pins it.
- **Why:** the owner, 2026-11-28: "Sliders should not move by more than one
  cell by default, unless e.g. the user shift-arrows, or the code explicitly
  sets the step size, etc." A terminal track is a handful of cells (31 in a
  40-column slider), so a twentieth jumps several of them at once and leaves
  most of the values a key could reach unreachable.
- **Decided:** **Owner** (2026-11-28).

### V11. Return on a `List` row that is a `Button` presses the button

- **SwiftUI (measured, macOS 15.8.3, 2026-11-30):** Return on a `List` row
  whose content is a `Button`, or whose only control is one (beside a `Text`
  and a `Spacer`), presses nothing, in a list without a selection, with a
  single one and with a set; with a selection the arrows have already
  selected the row, and Return leaves it so. A click on the button presses it
  (`Tools/SwiftUIProbes/Return on a List row that is a Button/buttonrows.out`).
- **TUI:** Return on the cursor row presses the row's button where it is the
  row's only focusable control: the row's content, or a button beside views
  that take no focus (text, images, spacers, shapes). A row with a second
  control (another button, a toggle, a field, a `Menu`) or none is not
  pressed, and a disabled button does nothing. With a selection Return first
  changes the row's selection as on any row (V2: it toggles a single
  selection, §2.11), then presses. Where the row's `NavigationLink` is
  followed, that is all Return does. An app's own primary action
  (`contextMenu(forSelectionType:menu:primaryAction:)`) and a tree's
  disclosure of a branch still come first; Space only selects.
  `RowControls.button` decides it, `ItemListHandler.chooseFocusedRow()` presses;
  `ListButtonRowReturnTests` pins it.
- **Why:** a click on the row's button presses it, so the keyboard needs a way
  to the same action from the row it is on, without a Tab into the row first:
  no interaction is the mouse's alone. A SwiftUI program sees its button's
  action run on Return, where on macOS it ran only on a click; its selection
  changes as before.
- **Decided:** NR-BUTTONROW (b). **Owner** (2026-11-30).

### V12. ⌃A deselects a list whose every row is selected, and ⌃⇧A deselects all

- **SwiftUI:** on macOS ⌘A (Edit ▸ Select All) selects every row of a focused
  `List` or `Table` bound to a `Set`, and again leaves it so; no key deselects
  them all (Apple's documentation; the AppKit convention, not measured). Escape
  keeps the selection and goes on to an `.onExitCommand` around the list
  (measured, macOS 15.8.3, 2026-12-05,
  `Tools/SwiftUIProbes/Escape in a focused list or field (HUNT-ESCAPE)/`), and
  TUI now does the same.
- **TUI:** ⌃A (`RowAction.selectAll`, ⌘A's Control stand-in) selects every
  selectable row, or, when every one is selected already, deselects them all;
  a row under `.selectionDisabled()` is not counted. ⌃⇧A
  (`RowAction.deselectAll`) deselects all where the terminal sends it as itself:
  under the kitty keyboard protocol, though not in Windows Terminal, which keeps
  ⌃⇧A for its own select all (`TerminalClient.keptChords`). A legacy encoding
  sends ⌃⇧A as ⌃A, which then toggles. Both are rebindable through
  `RowShortcuts`. A file panel's list leaves ⌃⇧A unbound, for its Go to
  Applications chord (W14), and keeps the ⌃A toggle. Escape ends extend mode
  (⌃V, TUI's own) and otherwise falls through. `MultiSelectionKeyboardTests`,
  `ListEscapeFallsThroughTests` and `FilePanelCommandTests` pin it.
- **Why:** Escape used to clear a selection, as TUI's only way from the keyboard
  to none selected, and so took the first Escape from a page's back, an exit
  command or a sheet's dismissal. With Escape given back, the keyboard needs
  another way to deselect everything; ⌃A twice is one any terminal can send.
  A SwiftUI program sees a second ⌃A empty the selection where ⌘A left it
  whole, and its `Set` binding written empty.
- **Decided:** HE-LISTESC (c, with ⌃⇧A). **Owner** (approved 2026-12-05).

### V13. A grouped `Form` sizes its width to fit by default

- **SwiftUI:** on macOS, a grouped `Form` stretches its section boxes and rows across all offered width.
- **TUI:** `Form` with `.formStyle(.grouped)` (`GroupedFormStyle()`) sizes its width to fit its widest section or row by default, keeping leading labels and trailing values/controls readable together (and placing its standalone vertical scrollbar immediately beside the hugged boxes when overflowing). Passing `.formStyle(.grouped(fillsWidth: true))` (`GroupedFormStyle(fillsWidth: true)`) restores SwiftUI's full-width layout.
- **Why:** across a wide terminal, full-width grouped rows push short leading labels and trailing controls or values far apart, making forms hard to scan.
- **Decided:** owner ruling (2026-12-10).
- **Decided:** Owner (2026-12-10).

### V14. `.listRowBackground(_:)` on a table cell fills the cell's row

- **SwiftUI (measured, macOS 15.8.3, Xcode 26.3's SDK, 2026-12-13):** a `Table`
  ignores `.listRowBackground(Color.red)` on a cell's view: the row keeps its
  stripe, unselected or selected. `TableRowContent` has no background modifier
  at all (the macOS 26.2 SDK's interface), and `TableRow(x).listRowBackground(…)`
  does not compile. A cell's `.background(Color.red)` fills only the cell's
  content rectangle, inset from the cell's edges, and is drawn over a selected
  row's highlight. A `List` row's `.listRowBackground` fills the row's width and
  is drawn over the selection too, grey or accent
  (`Tools/SwiftUIProbes/Table row backgrounds (TABLE-ROW-BG)/`). iOS not
  measured (no simulator runtime on the development Mac).
- **TUI:** the colour form, on any cell's view, fills the cell's whole row — the
  selection gutter, every cell and the gaps between the columns — over the
  stripe and under the selection and focus highlights, so a selected row reads
  as selected. (TUI's `List` now does the same for its rows: V15.) The first
  column's wins where
  several cells give one. The view form
  (`listRowBackground(_:)` with a view) still draws behind its cell alone
  (`ListRowBackgroundReceiver`, `Table.rowVisualState`;
  `Tests/TUITablesTests/TableRowBackgroundTests.swift`).
- **Why:** a SwiftUI program that writes it gains only the tint it asked for, and
  an app has no other way to tint a table row (am's feedback, item 6): a cell's
  background leaves the gaps and the gutter in the stripe and hides the
  selection.
- **Decided:** lane TABLE-ROW-BG (2026-12-13), under the owner's rule that TUI
  need not copy a SwiftUI limitation no SwiftUI program would misbehave without.
  **Lane.**

### V15. A `List` row's selection is drawn over its `.listRowBackground(_:)` colour

- **SwiftUI (measured, macOS 15.8.3, Xcode 26.3's SDK, 2026-12-13):** a `List`
  row's `.listRowBackground(Color.red)` fills the row's width and is drawn over
  its selection, grey or accent, so a selected tinted row shows the tint and
  not the selection (`Tools/SwiftUIProbes/Table row backgrounds (TABLE-ROW-BG)/`).
- **TUI:** the colour form fills the whole row, from the selection mark's
  column to the far edge, and the list draws its selection and focus
  highlights over it, as a `Table` does (V14): the tinted row shows the
  selection while it is selected, focused or not, the focus while the cursor
  is on it, and the tint otherwise, over the stripe. Where
  `.unfocusedSelectionVisibility(.hidden)` hides an unfocused selection, the
  row shows its tint. The row reports the colour to the list as it renders
  (`ListRowBackgroundReporter`, `RowEditRestrictions.rowBackgrounds`) and draws
  no fill of its own; the list paints it (`_ListCore.rowBackground`). A section's
  header or footer, which no list row draws, still fills itself. The view form
  is unchanged: it is drawn inside the row, behind its content and over the
  highlights, as in SwiftUI, because the list paints a row with colours, not
  with views, and a view may sit anywhere in the row. A dragged row's floating
  copy is the row's content alone, without the colour.
  `Tests/TUIListsTests/ListRowBackgroundSelectionTests.swift`.
- **Why:** a selection the user cannot see is one they cannot act on, and in a
  terminal a row's background is the only place a selection shows; a list and
  a table that disagree about it read as a bug.
- **SwiftUI program:** a selected tinted row now shows its selection; nothing
  to change. To keep SwiftUI's look, give a view (a `Rectangle` filled with the
  colour) instead of the colour.
- **Decided:** Q18 (a). **Owner** (approved 2026-12-13).

### V16. `List`'s type had a third generic parameter, and a selectionless list's selection was `Int` (closed 2026-12-13)

- **SwiftUI (the SDK's declaration):** `List<SelectionValue: Hashable, Content: View>`;
  the selectionless initializers are declared `where SelectionValue == Never`.
- **TUI, until 2026-12-13:** `List<SelectionValue: Hashable & Sendable, Content: View, Footer: View>`,
  the third parameter for TUI's own `footer:` initializers (since 2026-02-08), and a
  selectionless list's `SelectionValue` was `Int` (extensions `where SelectionValue == Int`,
  beside generic forms). SwiftUI code that names the type (`List<Never, some View>`, a stored
  property, a return type, `extension List where SelectionValue == Never`) did not compile,
  or did not apply.
- **Closed:** lane LIST-TWO-PARAMS. `List` is `List<SelectionValue: Hashable, Content: View>`;
  the `footer:` initializers stay, as extra initializers of TUI's own, and keep the footer
  erased (`ListFooter`, compared as the view it erases for the plain memo); every selectionless
  initializer is `where SelectionValue == Never`, the `Int` and generic forms gone, and such a
  list is drawn as one keyed by `Int` with no binding (`_ListCore+Selectionless.swift`), so its
  rows, cursor, badges, windowing and state are what they were. The
  `Sendable` was asked by nothing but the public row types `ListRowType` and
  `SelectableListRow`, which are now `Sendable` where their selection is. A program that spelt
  `List<Int, …, …>` for a selectionless list, or named the footer's type, drops the third
  parameter and writes `Never`. `Tests/TUIListsTests/ListSelectionlessInitTests.swift`.
  Q-API-3 (**Owner**, 2026-12-13).

---

### V17. A `.button` toggle shows its state with a mark, or bold, as well as colour

- **SwiftUI (macOS):** a `Toggle` with `.toggleStyle(.button)` is a button that looks pressed in
  while on (its bezel's fill and the accent); its label is the label alone.
- **TUI:** on a face, the checkbox's mark for its state stands before the label in both states
  (■ and □ by default, `[x]` and `[ ]` under `.toggleCharacterSet(.ascii)`), so the label never moves,
  and the label is bold while on. Under the blank control style, which has no face and shows focus by
  the label breathing in the accent, the label alone, bold while on, and underlined as well on a
  terminal TUI does not know draws bold (`TerminalClient.drawsBold`). `_ButtonStyleBody+ToggleMark.swift`,
  `ButtonToggleMarkTests`.
- **Why:** the state must never be told by colour alone (colour blindness, a monochrome terminal), and
  under the blank style a focused toggle that was off differed from one that was on only by bold
  (the 2026-10-29 styles review). Owner, Q1215-E, 2026-12-15, with the marks taken from the checkbox's
  glyph set rather than a tick and a cross, which on a button reads as "close".
- **Porting:** nothing to change; only the look differs.

---

### V18. A `TabView` without a `selection:` stays on its tab when a tab before it goes

- **SwiftUI:** not measured, and not documented: which tab shows when one before the shown tab is
  removed, or added.
- **TUI:** the shown tab stays shown, wherever it moves to. If it is removed itself, the tab now in
  its place is shown, or the last one left. It is remembered by where it is written, as its state
  is (`ImplicitTabSelection.swift`, `TabStateFollowsTabTests`). It was remembered by its place, so
  closing the tab before it showed the tab after it.
- **Why:** closing one document's tab must not change which document is shown. The choice between this
  and whatever a measurement of SwiftUI shows was put to the owner, who chose this: Owner, TAB-GONE b,
  2026-12-24.
- **Porting:** nothing to change. A program that needs one behaviour on both gives its tabs values and
  the tab view a `selection:`.

## Presentation and window chrome

### W1. Toolbars are the window's two bars

- **SwiftUI:** on macOS, `.toolbar` items go to the window's toolbar;
  `.principal` is centred and `.status` centred in the toolbar (Apple's
  documentation).
- **TUI:** items join a top bar above the page and a bottom bar below it,
  each drawn only while something is placed in it. `.principal` replaces the
  title and `.status` goes to the bottom bar (iOS's readings). A bar appears or
  goes one frame after the page that changed it. The window's title is the
  outermost `.navigationTitle` drawn. A bar too narrow for its items cuts the
  last of them, where macOS moves them into an overflow menu: an item cut to
  nothing takes no focus and no click, and its keyboard shortcut still works.
- **Why:** a bar's rows must be known before the page is laid out.
- **Decided:** [§2.6](<SwiftUI compatibility guide.md#26-toolbars-are-the-windows-bars-commands-are-its-menu-bar>). **Recorded.**

### W2. A toolbar in a popover draws round the view that declared it

- **SwiftUI:** a presentation's toolbar items go to its edges (not
  measured).
- **TUI:** a sheet and a full-screen cover host their toolbar items at
  their edges, as SwiftUI's do (lane TOOLBARS, B-D5C-3's fuller version). In
  a popover, `.toolbar` draws its modal actions in a button row below the view
  it is attached to, and its other placements in a row above it, so a
  `.toolbar` on an inner view of a popover puts its rows there. A popover
  presented from a sheet does the same: its items do not join the sheet's
  rows, and its `.toolbarVisibility(_:for:)` does not hide them.
- **Why:** the popover's presenter is in TUIFoundation, which cannot see
  the toolbar's module; the sheet's is in TUIPresentation, which can.
- **Decided:** [B-D5C-3](<../Historical/Menus, toolbars and chrome/Toolbars and opt-in window chrome.md#b-d5c-3-a-toolbar-in-a-sheet-draws-its-items-round-the-view-that-declared-it>). **Lane.**

### W3. Sheets are their content's size

- **SwiftUI (measured, macOS 15.8):** a sheet is never smaller than 100 × 80
  points; `.form` proposes 470 × 400; boxes in a `VStack` in a sized sheet are
  their content's size.
- **TUI:** no minimum; `.form` proposes `min(64, width)` columns by
  `min(25, height)` rows; boxes stacked in a sized sheet share its size.
- **Why:** a terminal sheet has no material, so its box is what shows its
  size.
- **Decided:** [B-D2C-3](<../Historical/Presentation and windows/Sheets - sizes, detents, live sheets and the page behind.md#b-d2c-3-form-is-25-rows-tall>), [B-D2C-4](<../Historical/Presentation and windows/Sheets - sizes, detents, live sheets and the page behind.md#b-d2c-4-no-minimum-sheet-size>),
  [B-D2C-5](<../Historical/Presentation and windows/Sheets - sizes, detents, live sheets and the page behind.md#b-d2c-5-a-sized-sheets-boxes-share-its-size-in-a-stack-and-size-to-content-in-a-scroll-view--nowhere-else>). **Lane.**

### W4. Detents and live sheets

- **SwiftUI (iOS):** the page keeps its height under a sheet that lets it
  through; a drag indicator shows on a sheet with one detent; a sheet presented
  from a sheet can leave the outer one live (Apple's documentation; not
  measured).
- **TUI:** the page is laid out in the rows above a live sheet, as a smaller
  terminal would lay it out. The grabber is a one-row rule, drawn only with two
  detents or more. A live sheet presented from a modal presentation is a modal.
- **Why:** Tab and the arrow keys would reach a page drawn under the sheet.
- **Decided:** [B-D7S-1](<../Historical/Presentation and windows/Sheets - sizes, detents, live sheets and the page behind.md#b-d7s-1-the-grabber-is-a-rule-of-its-own-and-a-sheet-with-one-detent-has-none-whatever-the-indicator-says>), [B-D7S-4](<../Historical/Presentation and windows/Sheets - sizes, detents, live sheets and the page behind.md#b-d7s-4-a-live-sheet-presented-from-inside-a-modal-presentation-is-a-modal>). **Lane.**

### W5. A critical dialog's caution sign is an emoji

- **SwiftUI:** a large caution symbol beside the message (macOS's alert; not
  measured).
- **TUI:** the title starts with the warning-sign emoji (U+26A0 U+FE0F),
  keeping the warning colour on the border and title.
- **Why:** a terminal cannot draw the large picture; the owner asked for the
  sign.
- **Decided:** [B-D3M-1](<../Historical/Presentation and windows/Dialogs and pickers.md#b-d3m-1-a-critical-dialogs-caution-sign-is-the-️-emoji-not-a-full-size-icon>). **Owner** (asked for it; the large
  picture is a later project).

### W6. Help shows as a popover by default (or in the status bar), and the keyboard can ask for it

- **SwiftUI:** `help(_:)` gives the view a help tag, which macOS shows as a
  tooltip beside the pointer once it rests on the view (Apple's
  documentation; the delay, and whether the keyboard can show one, not
  measured).
- **TUI:** the same text shows once the pointer rests on the view
  (`tooltipDelay`, 0.6 s), on any view, as a panel beside the view by default
  or as a row of the status bar under `tooltipStyle(.statusBar)`; the focused
  control's also shows on the help key `?`, and under `.tooltips(.onFocus)`
  when a control has the focus. `HelpRunLoopTests` pins hover, `?` and
  `.onFocus` through the run loop.
- **Why:** a panel beside the view matches a desktop tooltip without moving
  chrome, a row of chrome never covers the page, and the choice is the app's.
  A key is the keyboard's way of pointing at the focused control.
- **Decided:** the owner's specification in
  [Tooltips and help in a terminal](<../Controls and presentation/Tooltips and help in a terminal.md>)
  (2026-08-24; both presentations, the app's choice, confirmed when they
  shipped, 2026-09-09), the owner's 2026-10-12 ruling that views that
  cannot take the focus have help too, and the owner's 2026-12-10 decision
  making `.popover` the default presentation. **Owner**.

### W6a. A text cut to fit shows the whole of itself as a tooltip

- **SwiftUI:** a truncated `Text` ends in an ellipsis, and an app that wants
  the rest readable adds `help(_:)`. Whether macOS shows an expansion tooltip
  of its own for one, as AppKit's `allowsExpansionToolTips` does for a text
  field, is not documented for `Text`, and not measured.
- **TUI:** the pointer resting on a text that was cut, for want of width, of
  lines or of height, shows all of it, sanitised as the text is, after the
  same delay and in the same style as help; and the help key shows what the
  focused control cut, or the row of a list or a table the keyboard is on (ahead
  of type select there, but not part-way through typing a row's name). Help
  on the text or round it that has words is shown instead. `.tooltips(.never)`
  turns it off, and redacted text has none. A table's string and `Text` cells and
  its column titles do it too, and a button's plain title. Under
  `.tooltips(.always)` a cut text still waits to be asked: a panel for each cut
  cell of a table would cover the table. Pinned by `CutTextTooltipTests` and
  `TableCutTextTests`.
- **Why:** a terminal's columns are few, so far more text is cut than in a
  window, and each app was adding help that repeated the text.
- **Decided:** the owner, 2026-12-28 ("Any field that truncates text should have
  a tooltip that shows the untruncated version. This might belong in TUI as a
  default behaviour?"). **Owner**.

### W7. The page's own shortcut on a command's key is asked first

- **SwiftUI:** on macOS a key equivalent goes to the key window's views first
  and to the main menu only if none takes it (AppKit's Cocoa Event Handling
  Guide, "The Path of Key Events"). Not measured in SwiftUI: the lane's probe
  (`Tools/SwiftUIProbes/The menu bar (O13)/menus.swift`) could not make its window key on
  this machine, and with no key window the main menu took the key.
- **TUI:** a `.keyboardShortcut` the window's content registers keeps its
  key when a command declares the same one; the command's fires where nothing
  on the page binds the key (`KeyboardShortcutRegistry.registeringCommands(_:)`,
  `MenuBarTests.pageShortcutWins`). The bar's own F10 follows the same rule: a
  page's handler that takes F10 is asked first (`MenuBarOpeningTests.pageF10Wins`).
- **Why:** the documented order. The menu bar renders after the page so that a
  command reads this frame's `@FocusedValue`, and "the last registration wins"
  would otherwise have handed every shared key to the menu bar.
- **Decided:** [B-O13-2](<../Historical/Menus, toolbars and chrome/The menu bar.md#b-o13-2-the-pages-own-shortcut-on-a-commands-key-is-asked-first>). **Lane.**

### W8. No command works from behind a modal

- **SwiftUI:** on macOS the menu bar stays usable while a sheet is up; a
  command that reads a focused value sees the sheet's (not measured).
- **TUI:** while a modal holds the input the menu bar is drawn inert, as the
  top bar is: no menu opens — by key or by a click on a title — a menu open
  when the modal comes up closes, and no command's key fires from behind the
  modal (`MenuBarTests.inertUnderAModal`, `MenuBarOpeningTests.clickUnderAModal`).
  The modal's own keys work.
- **Why:** a terminal app has one window, and a command acting on the page
  hidden behind a sheet is a surprise the person cannot see; it is the rule
  every other channel of the page follows under a modal.
- **Decided:** [B-O13-3](<../Historical/Menus, toolbars and chrome/The menu bar.md#b-o13-3-no-command-works-from-behind-a-modal>). **Lane.**

### W9. Windows open one at a time, each over the whole terminal

- **SwiftUI:** `openWindow` opens a window beside the others on the desktop,
  each where the window server places it; any of them can be clicked and
  typed into (Apple's documentation; not measured: no window can be opened on
  this machine, `O9/probe/scenes.swift`).
- **TUI:** the window opens over the whole terminal, in front of the one
  open; the window in front is the only one drawn and the only one the keys,
  the pointer and the focus reach. The windows behind are drawn off-screen, so
  their state, lifecycle and tasks carry on, and each comes back — its focus,
  its bars — when the one in front of it closes (`WindowPresentationTests`).
- **Why:** a terminal app has one surface. Refusal review O9, ruled
  2026-10-12: secondary scenes are full-surface covers stacked over the main
  one, room left for a real windowing model (the presenter's policy, which a
  tiling or overlapping one can replace).
- **Decided:** [B-O9-1](<../Historical/Presentation and windows/Windows - several scenes on one surface.md#b-o9-1-windows-are-full-surface-covers-stacked-over-one-another>). **Owner** (the policy), **Lane** (the details).

### W10. Escape closes a window opened over another

- **SwiftUI:** a window closes by its close button or ⌘W (macOS); Escape is
  the content's.
- **TUI:** with another window open behind it, Escape closes the window in
  front when nothing in it takes the key, as a pushed navigation screen's
  Escape goes back; the status bar calls it "close window"
  (`WindowPresentationTests.escapeClosesAndStateSurvives`). The window opened
  at launch, alone, keeps Escape for its content, as before, and so does a
  window whose content says `.windowDismissBehavior(.disabled)`, as macOS
  takes such a window's close button and ⌘W away (B-O9-10).
- **Why:** a terminal has no close button and no ⌘ key, and a window's content
  need not offer a way out; without one, a window opened over the main one
  would hold the reader.
- **Decided:** [B-O9-2](<../Historical/Presentation and windows/Windows - several scenes on one surface.md#b-o9-2-escape-closes-a-window-opened-over-another>). **Lane.**

### W11. Closing the last window quits the app

- **SwiftUI:** on macOS an app whose windows are all closed keeps running, with
  its menu bar, unless its only scene is a `Window` (Apple's documentation).
- **TUI:** the app quits when its last window closes — by `dismissWindow`,
  by `dismiss()` at a window's root, or by Escape — as `dismiss()` at the top
  quit it before (`WindowPresentationTests.lastWindowQuits`). An app that
  declares no window scene quits at launch.
- **Why:** a terminal app with no window open would show nothing, and could be
  given no input that opens one.
- **Decided:** [B-O9-3](<../Historical/Presentation and windows/Windows - several scenes on one surface.md#b-o9-3-the-last-window-closing-quits-the-app>). **Lane.**

### W12. Settings is a sheet over the window in front

- **SwiftUI:** on macOS the `Settings` scene is a window of its own, which
  `openSettings` opens or brings to the front (Apple's documentation).
- **TUI:** `openSettings`, `SettingsLink` and the menu bar's Settings…
  present the scene as a sheet over the window in front, its content's size;
  Escape or `dismiss()` closes it, and the window behind is inert while it is
  up (`SettingsSceneTests`).
- **Why:** refusal review O9, ruled 2026-10-12: `openSettings` presents the
  `Settings` scene as a sheet.
- **Decided:** [B-O9-6](<../Historical/Presentation and windows/Windows - several scenes on one surface.md#b-o9-6-settings-is-a-sheet-over-the-window-in-front>). **Owner.**

### W13. The Window menu closes a window; File has Close and Close All but no New Window

- **SwiftUI:** with several window groups, File ▸ New is a submenu with a New
  *Title* Window per group, and File holds Close (⌘W) and Close All (⌥⌘W); the
  Window menu holds Minimize, Zoom, the `Window` scenes and Bring All to Front
  (measured on macOS 15.8, `O9/probe/scenes.swift`).
- **TUI:** for an app that can have more than one window open — more than
  one window scene, or a window group that `openWindow` or its key opens more
  windows of — the Window menu holds Close Window, the open windows (the one in
  front checked) and the `Window` scenes (`SceneMenuBarTests`), and File holds
  Close (⌘W) and Close All (⌥⌘W) since 2026-10-26 (`FileCloseCommandsTests`).
  Close All leaves the window at the back open, since closing the last window
  quits. A focused text field keeps Ctrl-W, ⌘W's stand-in, as its word
  rubout, and a key of the window's own content on ⌘W wins over Close. File
  has no New *Title* Window. An app whose one window is all it can have has
  neither menu.
- **Why:** a terminal has no minimising, zooming or bringing to front of other
  apps' windows. ⌘W and ⌥⌘W reach a terminal app only as `commandKey` chords,
  and Ctrl-W is a text field's word rubout, which the owner put first
  (ruling O9, 2026-10-26). New Window's ⌘N is Ctrl-N, a text field's next
  line, and is not built.
- **Decided:** [B-O9-9](<../Historical/Presentation and windows/Windows - several scenes on one surface.md#b-o9-9-the-window-menu-lists-the-windows-and-closes-the-one-in-front>). **Lane.**

### W14. A file panel is TUI's own, browsing the machine the app runs on

- **SwiftUI:** `fileImporter` presents the system's open panel (Apple's
  documentation), which browses the Mac's file system, opens on the folder the
  app last used, sorts folders and files together, and selects as the cursor
  moves (macOS's panels, not measured through SwiftUI).
- **TUI:** a panel TUI draws in a sheet (`FilePanel`): the folder's items
  in a `Table`, folders first, opening on the process's working directory and
  then on the folder of the last choice made through the modifier. Return opens
  a folder or chooses the item under the cursor (or the selection, when the
  cursor is in it), Space selects, Backspace goes up. It browses the
  file system of the machine the app runs on: over `ssh`, the remote one,
  and where TUI has evidence of that (an ssh or mosh session, a tmux
  client attached from one) a notice at the top of the panel (right-aligned
  beside the dialog message when one is shown, or centred on its own top line
  otherwise) names the machine
  (decisions B-FP2-8; `fileDialogRemoteNotice(_:)` hides it).
  `FileImporterPanelTests` pins the keys and the callbacks' order.
- **Why:** a terminal has no system panel to present; the ruling is a panel
  drawn for the terminal. Folders first is the terminal file managers' order,
  the working directory is where a terminal app's user is working, and the
  cursor is apart from the selection in every TUI list (V2). A remote
  session's app reads the remote disk, so that is the one to browse, and the
  user is told it is not theirs.
- **Decided:** refusal review [O10](<../Historical/SwiftUI parity process/The refusals re-examined (wave 17).md#o10-file-panels-from-p16--ml>),
  ruled 2026-10-12; the details are [B-O10-1 to B-O10-4](<../Historical/Presentation and windows/File panels.md>).
  **Owner** (the panel), **Lane** (the details).

### W15. A dialog's default button answers the Return its focused button lets through

- **SwiftUI:** an alert or confirmation dialog keeps `.disabled` and
  `.keyboardShortcut` written on its buttons and shows none of `.help`, `.tint`
  and `.foregroundStyle`; the button marked `.keyboardShortcut(.defaultAction)`
  is the default button, which Return chooses wherever the keyboard focus is
  (measured on macOS 15.8, the `NSAlert` read back:
  `Tools/SwiftUIProbes/Menu items and alert buttons/alert.out`). Where none is
  marked, the first button that is not a Cancel is the default, unless it is
  destructive, when there is none (sets b, d and e there, and `dialog.out`).
- **TUI:** keeps the same two and drops the same three (`AlertAction`,
  `AlertButtonModifierTests`). A dialog opens with the focus on its default
  button, chosen as macOS chooses it (`defaultActionIndex`), so Return chooses
  it until the person moves the focus; with no default button, or a disabled
  one, it opens on the button Escape answers with (`initialFocusIndex`,
  `DialogDefaultButtonFocusTests`). What still differs: the default button
  answers Return only when the focused control lets the key through — TUI's
  rule for every default button, under which a focused button keeps its own
  Return (``KeyboardShortcut``) — so once the focus has moved to another
  button, Return chooses that one, where macOS's still chooses the default.
  And a dialog whose default is disabled, or that has none, answers Return
  with the button the focus opened on, Cancel, where macOS's does nothing.
- **Why:** the dialog's buttons are ordinary `Button`s in its focus section, and
  the default button's rule is the framework's, not the dialog's. Opening on
  the default button gives Return macOS's answer until the focus moves.
- **Decided:** [B-MENUS-1](<../Historical/Menus, toolbars and chrome/Pop-up menus - submenus, type select and an alert's buttons.md#b-menus-1-an-alert-keeps-disabled-and-keyboardshortcut-on-its-buttons-its-default-button-answers-the-return-the-focused-button-lets-through>).
  **Lane**; the focus opening on the default button is the **owner's** ruling
  of 2026-12-20, on that decision's fuller version.

### W16. Escape closes one submenu, and the pointer's way into a submenu is across

- **SwiftUI:** a `Menu` or a `Picker` in a menu is a submenu (measured on macOS
  15.8, `Tools/SwiftUIProbes/Menu items and alert buttons/pickers.out`); a
  radio-group picker there is its label and an empty row as disabled items,
  then its options as enabled items with none checked (measured, same file). Escape, with a submenu open, is believed to close the whole menu,
  and the pointer may cross other rows on its way into a submenu without closing
  it (macOS's tracking; neither measured).
- **TUI:** Escape closes the submenu the keys are in and goes back to its
  row; a second Escape closes the menu (`MenuSubmenuTests`). The pointer over
  another row closes the open submenu at once, so the way to a submenu's lower
  items is across, then down. A radio-group picker in a menu draws inline, its
  label over its options with the selected one checked (`PickerInMenuTests`).
- **Why:** Escape backing out one level is what the lane's brief asked for, and
  what Windows and GTK menus do: the keyboard's way out of a submenu that is
  not its way out of the menu. The pointer's grace needs the direction of its
  last moves, priced in the decision. macOS's radio-group form cannot be used:
  it shows no selection, so TUI checks the selected option, as a picker's
  other menu forms do.
- **Decided:** [B-MENUS-2](<../Historical/Menus, toolbars and chrome/Pop-up menus - submenus, type select and an alert's buttons.md#b-menus-2-a-menu-and-a-picker-in-a-pop-up-menu-are-submenus-opened-by-right-and-closed-by-left-or-escape>).
  **Lane**.
---

### W17. An `item:` presentation keeps each item's state while it is up

- **SwiftUI (measured, macOS 15.8.3, 2026-11-16):** replacing a
  `sheet(item:)`'s item with another of a different id keeps the same window
  and the same content state: the content is handed the new item, and no
  `onDismiss` or `onAppear` runs (`Tools/SwiftUIProbes/Bug-hunt parity items
  (1116B)/sheetitem.swift`, `sheetitem.out`). Not measured for
  `fullScreenCover(item:)` or `popover(item:)`.
- **TUI:** the item's id is the content's identity, so each item's content
  has its own `@State`, scroll positions, selections and focus, and each is
  kept while the presentation stays up (`KeptItemContents`): switched back to
  an item, its content is as it was left and its `onAppear`/`task` run again,
  as a tab's do; up to 16 items left behind keep theirs. Switching runs no
  `onDismiss`; dismissing drops every item's state. All three `item:` forms
  (`PresentationItemIdentityTests`, `SheetItemStateKeptTests`).
- **Why:** an editor presented for a list's selection is about that row: one
  shared state leaked a half-typed draft into the next row's editor (the bug
  fixed 2026-09-20, 47337e48d), while starting over on every switch threw away
  a draft the user only stepped away from. An app that wants macOS's one state
  holds it in the presenting view, or presents on a flag.
- **Decided:** [SHEET-ITEM-STATE](<../Historical/SwiftUI parity process/The owner's decisions of 2026-11-08.md#bug-hunt-parity-items-2026-11-16>),
  option (c), 2026-11-16. **Owner.**

### W18. A popover, toolbar item or other thing written once on a group is shown once

- **SwiftUI (measured, macOS 15.8.3, 2026-12-06):** a modifier written on a
  `Group` of two is put round each member, the members staying two children
  of the container. For most modifiers that is what the app means, but for
  some it makes twice what was written once: `.popover(isPresented:)` on the
  group shows two popovers, and `.toolbar { ToolbarItem { … } }` makes two
  toolbar items (one on a single view). A sheet and an alert on the group
  are presented once, as on one view (`Tools/SwiftUIProbes/Modified groups
  (GROUP-WRAPPERS)/groups.swift`, `groups.out`).
- **TUI:** members are still passed on, each its own child, and what
  the modifier shows or registers is shown or registered once for the group:
  a popover, a toolbar item, a status bar item, a sensory feedback, a search
  scope bar, as well as a sheet, an alert, a confirmation dialog, a navigation
  destination and a file dialog. Until that is built (`OnceAcrossMembers`,
  as `.onAppear` fires once), these modifiers draw the group as one view,
  which shows each once but does not lay the members out apart; the walk in
  `GroupWrapperWalkTests` lists each with its reason. `.keyboardShortcut`,
  which already passes members on, will register its shortcut on the
  first member only.
- **Why:** an app author who writes one popover expects one popover. A copy
  per member is SwiftUI applying every group modifier to each member without
  a special case, which makes such a program misbehave, and the rule is not
  to copy a SwiftUI behaviour that does (owner, 2026-10-11).
- **Decided:** GROUP-PRESENT, option (a), 2026-12-06. **Owner.**

### W19. Save asks before it writes a file in another format than it was read as

- **SwiftUI:** a `DocumentGroup` has no Save to press: a document is saved in
  place as it is edited (Apple's documentation). What it does with a document
  read as a type its `writableContentTypes` leaves out was not measured.
- **TUI:** File ▸ Save of such a document writes nothing until an alert is
  answered. It names the format the file is in and the one the app would
  write instead, and offers Save As… (the save panel, for a separate file;
  the button it opens on), Replace File (over the file, in the other format)
  and Cancel (nothing is written, the document stays edited). Where the app
  writes no related type there is no Replace File. The other format is the
  first type the app writes that the type read conforms to, else the first
  that conforms to it. The alert comes in the saves' order, before whatever
  waited on the save (quitting, New, Open), which Cancel abandons; once a
  document; and never for a type the app writes, for a file whose name says a
  type the app writes, or for a file chosen in the save panel
  (`DocumentSession.formatQuestion(for:)`, `DocumentSaveFormatTests`).
  A document the app itself converted (it set the configuration's
  `contentType`, TUI's own) is asked about too, in other words, since the
  app could write the file as it is: the alert says what the document is
  now and that Save writes it beside the original, under its name with the
  new type's extension (`settings.plist` as `settings.json`), leaving the
  original as it is. Save is the button it opens on; Save As… and Cancel
  remain. The document is then the new file's. A file already at that name
  is asked about before it is replaced (Cancel first), and once the new
  file is written a last alert asks whether to keep the original (Keep, the
  button it opens on) or move it to the Trash: the system's on Apple
  platforms, the FreeDesktop.org home trash on Linux, and never a deletion.
  Windows and WebAssembly have no Trash here, so there the original is kept
  unasked. Where the new type's extension is the file's own there is no
  other name, and the choice is Save As…, Replace File or Cancel
  (`DocumentSession+Conversion.swift`, `DocumentFormatConversionTests`).
- **Why:** a file's format is never changed without the person's explicit
  permission. An app that reads a loose type (any data, a property list of
  either kind) and writes a narrower one would otherwise turn a binary
  property list into an XML one, or a `.conf` file into the app's own text
  format, on a plain Save. An app avoids the question by listing in
  `writableContentTypes` what it writes back as it was read.
  A converted document goes to a new name because a file should not hold a
  format its name does not say, and the original is the person's to keep
  or discard.
- **Decided:** SAVE-LOOSE, the owner's ruling of 2026-12-22; for a
  converted document, TUI-FORMAT-ALERT, 2026-12-27. **Owner.**

### W20. A sheet with no sizing fits its content on both axes

- **SwiftUI (measured, macOS 15.8.5, 2026-12-27):** not the fixed-width form
  sheet `AutomaticPresentationSizing`'s doc comment describes. A sheet with no
  sizing, and one with `.presentationSizing(.automatic)`, is as wide as content
  of a fixed width (120 points of content, a sheet 120 wide; 640, 640; a short
  `Text`, 112) and never less than 80 points tall (content 60 tall, a sheet 80
  tall). Content that takes what it is offered is offered 470 points across: a
  `Color`, a long `Text` that wraps and a `Form` each make a sheet 470 by 80.
  `.form` measures the same but for the `Color`, which it makes 470 by 400;
  `.page` makes that 520 by 460; `.fitted` alone goes below 80 tall (120 by 60,
  112 by 16), and offers a `Color` 100 by 80
  (`Tools/SwiftUIProbes/Sheet with no sizing (W20)/sheetsize.swift`,
  `sheetsize.out`).
- **TUI:** `AutomaticPresentationSizing` proposes nothing on either axis, so
  the sheet is its content's size both ways
  ([PresentationSizing.swift](../../Sources/TUIPresentation/Views/PresentationSizing.swift)).
  `.form` and `.page` give fixed proportions ([W3](#w3-sheets-are-their-contents-size)).
- **Why:** a terminal has few columns, and a sheet should not claim width it
  does not use.
- **Decided:** written down on the declaration; no owner ruling is on record.
  As measured, the difference is smaller than this entry used to say: SwiftUI
  fits content of a fixed size too, across at least. What is left is the
  floor on the height (80 points), and what flexible or wrapping content is
  offered: 470 points there, the content's own size here. **Recorded.**

## Lifecycle

### F1. A row windowed out of a lazy container keeps its state

- **SwiftUI:** a lazy stack destroys a row a few updates after it scrolls away;
  its `@State` goes with it (Apple's `LazyVStack` documentation and WWDC26, as
  in L7).
- **TUI:** the row stays in the tree, with its state, while it is among the
  stack's rows. `onAppear` and `task` still fire on visibility, and
  `onScrollVisibilityChange` reports it hidden (R10).
- **Why:** L7's: TUI keeps no view objects, so nothing ends a row's state
  while the stack still lists the row.
- **Decided:** [§2.8](<SwiftUI compatibility guide.md#28-lazy-stacks-window-the-render-list-is-the-scalable-container>), [B-D5G-1](<../Historical/Layout and geometry/Where a view is - coordinate spaces, geometry readers and scroll visibility.md#b-d5g-1-scroll-visibility-a-removed-view-is-not-reported-a-row-windowed-out-of-a-lazy-stack-is>). **Recorded.**

### F2. Animations carry on in an inactive scene

- **SwiftUI:** Apple advises pausing timers in an inactive scene (Apple's
  documentation).
- **TUI:** an unfocused terminal window is still on screen, so spinners and
  progress bars go on; only the focus indication holds still.
- **Why:** an unfocused terminal window is still on screen and still read.
- **Decided:** [FocusSystem](../../Sources/TUI/TUI.docc/Articles/FocusSystem.md#L345-L347).
  **Recorded.**

---

### F3. Only a control's action is drawn before the next input event

SwiftUI brings a view up to date between any two queued events, so a `.disabled` written by one press stops the
press right behind it, and a `.disabled` written as a character is typed stops the next character (measured on
macOS 15.8: `Tools/SwiftUIProbes/Disabled between queued events`). TUI does the first and not the second. It draws
after a control's action, and reads on: a `Button` however it is pressed, a `Toggle`, a `Link` or a link in a `Text`,
a tap, a `.keyboardShortcut`, a menu's row, a field's `onSubmit`, a status-bar item's action (which is what Escape
on an alert is), a row's primary action. Everything else waiting is handled in one batch, as ever, and drawn once: typing, arrow
keys, moving the focus, scrolling, a drag, a paste, and a `Stepper`'s, a `Slider`'s or a `Picker`'s change of value.

A frame per event would be wasted on them, and a pasted or quickly typed line would cost one frame per character. A
state a typed character writes, or a value a `Stepper` changes, reaches the view at the end of the batch. Once a
held key has left the loop behind by a quarter of a second, even an action does not stop it until it has caught up
(`ActivationHold`), or a key held on slow frames would go on acting for seconds after its release. Every press
still runs.

### F4. A long `GroupBox`, `DisclosureGroup`, `Section` or `FlowLayout` builds only the rows on screen

- **SwiftUI:** these containers have no lazy counterpart and are eager: every
  row is made when the container appears, so each row's `onAppear` and `.task`
  run then, on screen or not (Apple's documentation; the owner's
  A-SCROLLFIT-1).
- **TUI:** in scroll content, past 256 rows — the lazy stack's threshold — a
  `GroupBox`, an expanded `DisclosureGroup` or a `Section` drawn as one view
  directly around its rows, and a `FlowLayout` of more items, draw as a lazy
  stack does: only the rows (a flow's lines) the scroll view shows are built,
  so a row's `onAppear` and `.task` run when it scrolls in. The column is as
  wide as the space it is offered, as a lazy stack's band is, not its widest
  row, which only every row measured could say. A row scrolled in does not
  fade in (`WindowedRowFade`). A flow measures every item to break
  its lines from the top, as before, and a loop over equatable data keeps
  those measures until the data or the width changes. At or below 256 rows,
  outside a scroll view, and for rows a stack or another container in the
  box lays out, every row is built as before (`ImplicitColumnWindowing.swift`,
  `FlowLayoutWindowing.swift`, `WindowedContainersTests`). A loop beside
  other views in scroll content — `GroupBox { header; ForEach }`,
  `LazyVStack { TextField; ForEach }` — is drawn at the same identities
  whatever its count, so a filtered loop crossing 256 rows keeps the views'
  focus and the rows' state (the owner's O-14 (c), 2026-11-21, H-71), marked
  `scrollTargetLayout()` or not, and with its rows read back by
  `.scrollPosition` or `onScrollTargetVisibilityChange` one by one, as the
  stack drawn whole reads them, pinned or not, and with a section beside
  the loop; so is a lazy stack's own `Section` written out around a loop,
  and so are the sections a loop makes, `ForEach(groups) { Section {
  ForEach(group.rows) } }`, as their rows together, or the sections, cross
  256 (the owner's H71-SECTIONS (b), 2026-11-24). Not yet where a section
  beside the loop may hold a long loop of its own, unpinned. A `@FocusState`
  binding set to a row not built focuses it and scrolls it into view, as the
  container drawn whole does and SwiftUI's eager containers and grouped form
  do (measured, `Tools/SwiftUIProbes/Focus state on rows off screen`): the
  column looks for the row whose `.focused` binds the value, drawing its rows
  as Tab's walk does, when a control bound to the same `@FocusState` is drawn
  in it (`StackBoundFocusSeek.swift`, WINDOWED-FIX, 2026-12-06), so a column
  holding none of that binding's controls never walks its rows for it.
  An app's `LazyVStack` looks too, where SwiftUI's does not (I13).
  A `.defaultFocus` naming a row not built is looked for the same way, on the
  pass the default has its one shot, so it focuses the row, scrolls it into
  view and focuses no other control on the way, as the container drawn whole
  does (DEFAULTFOCUS-FAR, 2026-12-06): where SwiftUI applies a default, it
  reaches a row off screen in its grouped form, `GroupBox` and eager stack,
  and not in its lazy stack (measured, `Tools/SwiftUIProbes/Default focus on
  rows off screen`), and in an app's lazy stack (I13).
- **Why:** an app has SwiftUI's remedy for an eager container, the lazy type,
  only where one exists; elsewhere TUI must not make it pay for every row. A
  `GroupBox` of 10,000 rows built every row on every frame (1.5 to 14 s a
  case in a debug build).
- **Decided:** [A-SCROLLFIT-1 and A-SCROLLFIT-5](<../Historical/SwiftUI parity process/The owner's decisions of 2026-11-08.md#the-morning-page-answered-2026-11-11>),
  [SCROLL-FIT design §1c](<../Historical/Scrolling/SCROLL-FIT design.md#1c-containers-with-no-lazy-counterpart-a-scrollfit-1>).
  **Owner** (2026-11-11).

### F5. A navigation stack's covered root draws no rows of its lazy stacks and grids

- **SwiftUI:** while a screen is pushed over a `NavigationStack`'s root, the root's body runs when what it read
  changes, and a `LazyVStack` or a `LazyVGrid` in a `ScrollView` in it evaluates the rows whose inputs changed, as
  with nothing pushed; a covered `List`'s and `Table`'s rows are not evaluated until the pop, and then are (measured
  on macOS 15.8.3, 2026-11-29 and 2026-11-30: `Tools/SwiftUIProbes/Covered navigation root (NAV-HIDDEN)/covered.out`,
  cases A and D, and `covered-lazy.out`, cases E to H).
- **TUI:** the covered root's body runs, as SwiftUI's does, and none of its lazy containers (`LazyVStack`,
  `LazyHStack`, `LazyVGrid`, `LazyHGrid`, `List`, `Table`) builds, measures or draws a row. The rows keep their
  `@State` and `onChange` baselines, and the containers and the scroll views around them their scroll positions,
  selection and focus memory; on the pop the rows draw at once, and an `onChange` of what changed meanwhile runs then.
  A covered row's `onAppear`, `.task` and registrations wait for the pop too, and a `.navigationDestination` written
  inside a lazy row is not found while its row is covered (Apple's documentation says to put one outside a lazy
  container); a screen pushed by a row's `NavigationLink(destination:)` shows the view the row last drew it with,
  its own body still running, until the pop. An eager `VStack`'s rows still run, as SwiftUI's do. A covered `ScrollView` keeps its position and
  reports no change of its geometry until the pop (`EnvironmentValues.isCoveredByPushedScreen`,
  `NavigationCoveredLazyRowsTests`). A pushed screen covered by another is drawn the same way, its body running
  and its lazy rows waiting (`covered-middle.out`, `NavigationCoveredScreenTests`).
- **Why:** the owner's ruling A-NAVHIDDEN-1 (b): the covered root's rows were about a fifth of
  `app-shapes/nav-hidden`'s frame and a sixth of `session/notes`'. For `List` and `Table` it is SwiftUI's own
  behaviour; for the lazy stacks and grids, the deviation.
- **Decided:** [A-NAVHIDDEN-1](<../Historical/Performance/The root under a pushed screen (NAV-HIDDEN).md#a-navhidden-1-draw-no-rows-of-a-covered-roots-lazy-containers>).
  **Owner** (2026-11-30).

### F6. A split view's and an inspector's sizes are kept from one launch to the next

- **SwiftUI (measured, macOS 15.8.3 with Xcode 26.3's SDK, 2026-12-09):** an
  `HSplitView`, a `VSplitView`, a `NavigationSplitView` and an inspector keep
  the sizes the reader gives them only while the app runs. Each is a plain
  `NSSplitView` with no autosave name; neither it nor its controller encodes
  any restorable state; nothing goes to the user defaults, and the next launch
  starts every split where the first one started
  (`Tools/SwiftUIProbes/Split view sizes across launches (SPLIT-SIZES)/splitsizes.swift`,
  `splitsizes.out`). What SwiftUI's own scene restoration keeps in a bundled
  app with window restoration on was not reachable from the probe, and is not
  measured.
- **TUI:** where the reader moves the divider of an `HSplitView`, a
  `VSplitView` or an inspector, the sizes are kept in the window's scene
  storage, beside the app's `@SceneStorage` values, under a key of the split's
  identity, and the next launch puts them back, scaled to the terminal's size
  then. A split nobody resized starts afresh. Only a running app (or a
  `TestApp`) keeps them; a bare render reads and writes no store. An app turns
  it off with TUI's `.splitViewRestoresSizes(false)`, for one split or for
  every split in a subtree, and then nothing is read or written
  (`SplitPaneRestoration`, `View.splitViewRestoresSizes(_:)`,
  `SplitViewRestorationTests`). A `NavigationSplitView`'s column widths are
  not kept.
- **Why:** a terminal app is launched afresh far more often than a Mac
  window is reopened, and many Mac apps keep their splits with
  `NSSplitView`'s autosave. An app that wants SwiftUI's behaviour turns it
  off.
- **Decided:** the owner's ruling SPLIT-RESTORE-1, 2026-12-09, on the open
  questions of 2026-12-07 (Q11). **Owner** (2026-12-09).

## Slated to change

Known differences that are not meant to stay, and open ones nobody has ruled
on. Each waits on the work, or on the ruling, its State names.

| Difference | Where | State |
|---|---|---|
| Size classes, `\.displayScale`, `\.dynamicTypeSize` and `\.isLuminanceReduced` are settable; the size classes are read by `.viewAligned`, and a `.compact` — written, or since 2026-12-07 a small terminal's ([E6](#e6-the-size-classes-follow-the-terminals-size)) — makes a popover a sheet (a tab's too, since 2026-10-24), collapses a `NavigationSplitView` (A21; one collapses too, whatever the class, where its width has no room for its columns side by side, the size class left as it is), shows a `Table`'s first column alone (since 2026-12-09 its header and as many columns as fit, COMPACT-TABLE-1 in [E6](#e6-the-size-classes-follow-the-terminals-size)) and a `.sidebarAdaptable` tab view's strip (a `.bordered` or `.grouped` one's too, under `tabBarMinimizeBehavior`'s `.automatic`, since 2026-10-24), while nothing reads the other three. On macOS SwiftUI's own text ignores the last three too (measured), so this is a planned extension past macOS, not a difference from it | [B3](<../Historical/Layout and geometry/Safe areas, size classes and layout direction.md#b3-size-classes-are-settable-and-nothing-tui-draws-reads-them>) | Owner 2026-10-12: follow a written `.compact` where possible (popover to sheet, split-view collapse, compact `Table` and sidebar tab view); keep the defaults. All four shipped 2026-10-13. The defaults follow the terminal's size since the owner's ruling of 2026-12-07 ([E6](#e6-the-size-classes-follow-the-terminals-size)). The collapse where the width has no room: owner 2026-11-15, [SPLIT-STACK](<../Historical/Presentation and windows/Compact size classes - popovers, split views and the tab popover.md#split-stack-a-split-view-too-narrow-for-its-columns-stack-or-hide>) (a), keep the stack, as SwiftUI's split collapses at compact width; a terminal can't widen its window to bring a hidden sidebar back |
| `KeyboardShortcut.Localization` does not mirror under right-to-left | [B8](<../Historical/Input, keys and gestures/How keys are named - shortcut symbols and spellings.md#b8-keyboardshortcutlocalization-is-recorded-and-every-strategy-behaves-as-custom>) | Owner 2026-10-12: mirror once right-to-left lands |
| In a `List` and a `Table`, a row with a `.transition(_:)` goes at once, where SwiftUI's plays it on the way out; their rows, a lazy stack's and a `Grid`'s fade in under an animation, and a lazy stack's row plays its own removal, since 2026-11-08 (a `Grid`'s since 2026-10-28) | [WindowedRowFade.swift](../../Sources/TUIView/Animation/WindowedRowFade.swift), [B-FB16-5](<../Historical/Shapes, effects and animation/Inserting and removing views - transitions and the default fade.md#b-fb16-5-list-and-table-rows-change-at-once>) | Lane: the rows are composed as lines, past where a picture could be drawn over them; the fuller version is priced with the rows' glides (B-FB16-2, B-FB16-5) |
| A `Tab` with a symbol or a picture draws its title key's Markdown words but not its styles, and a `TableColumn` header too narrow for its styled title draws its words cut, plain; a header that fits and a tab with no icon draw the styles (since 2026-11-08), as every other control's title key does | [B-PARITYMISC-3](<../Historical/Text, editing and the clipboard/Links, Markdown and attributed text.md#b-paritymisc-3-a-column-header-and-a-tab-title-draw-their-keys-markdown-words-not-its-styles>) | Lane: an icon's tab is drawn by the strip as words beside a glyph |
| A modifier reaches multi-view content through some wrappers only: since 2026-11-08 the effect modifiers `.onAppear`, `.onDisappear`, `.task` and `.onChange` hand the members on and fire once, and the gestures and `.keyboardShortcut` hand them on; since 2026-12-06 (GROUP-WRAPPERS) some seventy more do — the focus, key, hover and mouse modifiers, `.contextMenu`, the layers and clips, `.transition`, the list-row modifiers and the preference writers. The presentations, `.popover`, `.toolbar` and the others shown once ([W18](#w18-a-popover-toolbar-item-or-other-thing-written-once-on-a-group-is-shown-once)) still make them one child until `OnceAcrossMembers` reaches them | [§3](<SwiftUI compatibility guide.md#3-open-divergence>) | Open divergence, narrowed |
| An `indirect` enum case's `update()` changes are not written back; nor any enum payload's on WebAssembly | [B-DYNVFIX-2](<../Historical/State and dynamic properties/Finding dynamic properties, and writing back what update() changes.md#b-dynvfix-2-an-indirect-enum-cases-payload-and-every-payload-on-webassembly-and-windows-is-updated-on-a-copy>) | Known; fuller version priced (Windows enum witnesses work since 2026-11-16) |
| A class property (S6): a closure made in a view other than the first drawn holding the object reads the first one's environment (a sheet's Done calling its page's `dismiss`); the `@State` in an enum case in a long-lived object follows the case's payload | [B-DYNVFIX-3](<../Historical/State and dynamic properties/A class property held by several views.md#b-dynvfix-3-what-a-class-property-holds-is-the-objects-every-view-drawn-holding-it-is-redrawn-by-its-writes-each-reads-its-own-environment-while-it-draws-and-an-object-made-with-a-view-value-keeps-its-views-state>) | Known; the fuller version priced |
