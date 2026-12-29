# Layout System

Arrange views with stacks, padding and frames, and see how sizes are worked out.

## Overview

Layout works as it does in SwiftUI, in whole character cells rather than points. Put views in a stack, add space with padding and spacers, and give a view a size with a frame. The later sections cover grids, reading the space you were given, and custom layouts, and the last one explains how sizes are worked out.

## Stacks

``VStack`` puts views under each other, ``HStack`` beside each other, and ``ZStack`` on top of each other:

```swift
VStack(alignment: .leading) {
    Text("Groceries").bold()
    HStack {
        Text("Apples")
        Spacer()
        Text("3")
    }
}
```

```text
Groceries
Apples                  3
▲                       ▲
└─ leading    Spacer() ─┴─ trailing
```

A ``Spacer`` takes up all the room left over, which is how `3` ends up at the far right. Stacks centre their views unless you pass an `alignment:`.

`VStack` puts no blank row between its views, and `HStack` puts one column. Pass `spacing:` to change that, in cells:

```swift
VStack(spacing: 1) {
    Text("One")
    Text("Two")
}
```

## Padding

`.padding()` adds one cell on each side. A number sets how many, and an edge says where:

```swift
Text("Saved").padding()
Text("Saved").padding(2)
Text("Saved").padding(.horizontal, 2)
```

## Frames

`.frame` gives a view a size, or a range of sizes:

```swift
Text("Name").frame(width: 20)                       // 20 columns, text at the left
Text("Name").frame(width: 20, alignment: .trailing) // 20 columns, text at the right
Text("Name").frame(maxWidth: .infinity)             // all the width there is, text centred
```

A frame with a fixed size puts its content at the top left, where SwiftUI centres it. A flexible frame, like the last one, still centres.

## Choosing a Size

A few more modifiers settle how much room a view takes, as they do in SwiftUI:

- ``View/fixedSize(horizontal:vertical:)`` keeps a view at its natural size
  whatever it is offered, so a `Text` doesn't wrap or truncate.
- ``View/layoutPriority(_:)`` lets a stack give a view its room before its
  siblings when there isn't enough for all of them. A `Text` of several lines
  beside it gives up lines, down to one, truncated.
- `Spacer(minLength:)` keeps at least that many cells between its neighbours.
- `containerRelativeFrame(_:alignment:)` sizes a view by its container, such as
  the scroll view it's in, and `aspectRatio(_:contentMode:)` by a ratio.
- ``ViewThatFits`` shows the first of several views that fits the space it's
  offered:

```swift
ViewThatFits {
    Text("Saved to Documents/Reports")
    Text("Saved")
}
```

To place a view rather than size it, `offset(x:y:)` draws it moved without
moving anything else, `position(x:y:)` puts its centre at a point in its
parent, and ``View/zIndex(_:)`` decides which of overlapping views is drawn on
top. `safeAreaInset(edge:alignment:spacing:content:)` puts a bar along one edge
of a view, with the content making room for it. ``LazyVGrid`` and ``LazyHGrid``
lay out a long run of cells in columns or rows.

## Rows That Line Up: Grid

``Grid`` sizes each column to its widest cell *across every row*, so cells line
up without any of them being given a width — the thing a column of `HStack`s
cannot do, because each of those rows sizes on its own:

```swift
Grid(alignment: .leading) {
    GridRow { Text("Name");   Text("Size"); Text("Kind") }
    Divider()                                  // spans every column
    GridRow { Text("README"); Text("2 KB"); Text("Markdown") }
}
```

```text
Name   Size Kind
────────────────────
README 2 KB Markdown
```

Spacings are whole cells, defaulting to one column and no rows. A cell can span
with ``View/gridCellColumns(_:)``; one wider than the columns it covers widens
them equally, as SwiftUI's does. Placement precedence runs
``View/gridCellAnchor(_:)`` → ``View/gridColumnAlignment(_:)`` → the row's
alignment → the grid's. A cell that should fill its column or row rather than
size it — a rule, a fill — takes ``View/gridCellUnsizedAxes(_:)``. A cell's
own ``View/alignmentGuide(_:computeValue:)-(HorizontalAlignment,_)`` lines its
column up on that guide, as a `VStack`'s children line up, and a row's cells
theirs: a column of prices under a custom guide and
``View/gridColumnAlignment(_:)`` sits on the decimal point, as in SwiftUI. A
cell its guide pushes past the grid's edge is drawn there, outside the grid, as
SwiftUI's is, unless the grid is `.clipped()`.

Offered less width than its columns ask for, a grid shares it among them the
way an `HStack` shares a row among its children, as SwiftUI's does: the least
flexible column is served first, a column of text wraps (or truncates, under
`lineLimit(1)`) and the grid grows taller, a column made rigid with
`fixedSize()` keeps its width, and a column whose cells fill takes what the
others leave — wider than the columns, too.

A ``GridRow`` is not a container of its own: it hands its cells to whatever lays
them out, so outside a grid they are simply views. ``GridLayout`` is the same
lattice as a ``Layout``, for switching with another through ``AnyLayout`` while
every cell keeps its identity:

```swift
let layout = isWide ? AnyLayout(GridLayout()) : AnyLayout(VStackLayout())
layout {
    GridRow { Text("Name");   Text("Size") }
    GridRow { Text("README"); Text("2 KB") }
}
```

## Lines That Wrap: FlowLayout

A row of chips, tags or key hints often needs more width than a terminal has.
``FlowLayout`` places its subviews in a row and starts a new line whenever the
next one would not fit, as text wraps words. SwiftUI has no such layout; this
one is TUI's own.

```swift
FlowLayout(spacing: 1) {
    ForEach(tags, id: \.self) { tag in
        Text(" \(tag) ").inverted()
    }
}
```

In a 24-column space, each tag keeps its ideal width and wraps onto the next row when it would overflow:

```text
│←────── 24 columns ──────→│
 swift   terminal
 layout   tui   macos
```

Each subview keeps its ideal size, and each line is as tall as its tallest
member. `spacing` is columns between neighbours and `lineSpacing` rows between
lines; `nil` for either means what views prefer, as in an ``HStackLayout`` and a
``VStackLayout``: one column and no rows. `alignment` places each line across
the width (its horizontal half) and each shorter member within its line (its
vertical half), and defaults to `.topLeading`.

A subview wider than the whole width starts a line and is offered that width;
one that cannot narrow overhangs the trailing edge. A long ``Text`` arrives
already wrapped to the width there is, and makes its line taller. Offered no width, the layout's
ideal is every subview on one line; offered a width, it reports its widest line
and never more than the width. Like the stacks, it is a ``Layout`` value, so it
switches with another through ``AnyLayout`` without the subviews losing their
state:

```swift
let layout = isWrapping ? AnyLayout(FlowLayout()) : AnyLayout(VStackLayout())
```

## Reading the Space You Were Given

``GeometryReader`` hands its content the size the container was actually
offered, so a view can branch on it:

```swift
GeometryReader { proxy in
    if proxy.size.width >= 60 { HStack { Sidebar(); Detail() } } else { Detail() }
}
```

As in SwiftUI it **fills** the space proposed to it rather than hugging its
content — that is what makes the reported size meaningful — so bound it with a
`.frame(...)` when you want it smaller. Its content is not measured with the
other views: measuring would mean building it, which needs a proxy, which needs the
size the measure is working out.

## Letting People Choose the Size

``View/userResizable(_:)`` gives a view edges to drag, and to move with the arrow
keys once it has the focus. TUI remembers the size. To save it, or to set it,
keep it yourself:

```swift
@State private var size = ProposedViewSize.unspecified

var body: some View {
    LogView()
        .border()
        .userResizable(width: 20..., height: 5...30, size: $size) { isResizing in
            if !isResizing { save(size) }
        }
}
```

An axis is `nil`, and sized by the layout, until someone changes it. The closure
hears when they begin and when they've finished, by the pointer or by the keys.

## Alignment Guides

A stack lines its children up on one *guide*: `.leading` sits at a view's
leading edge, `.center` at its middle, and the container lines those positions
up. ``View/alignmentGuide(_:computeValue:)-(HorizontalAlignment,_)`` moves a
child's guide, so it can hang off the alignment line instead of sitting on it:

```swift
VStack(alignment: .leading) {
    Text("•").alignmentGuide(.leading) { d in d[.trailing] }
    Text("bullet hangs left of this")
}
```

That is all most uses need.

### Alignment Guide Details

The rest of this section is for when a guide doesn't do what you expected. Three things worth knowing:

- **The container can grow past its largest child.** The bullet's guide is now
  its *trailing* edge, so every sibling shifts right to meet it and the column
  ends up wider than the widest line in it. Both passes account for this — the
  measure reports the grown extent, or the parent would reserve too little.
  Where it cannot grow (a child fills it, or it was given less), every guide
  still stays on the line, and what hangs past the edge is drawn past it,
  under the views after the container.
- **A guide is used as given.** It need not lie inside the view: a guide of 5
  on a one-cell view indents its siblings by five cells, as in SwiftUI. Each
  view sits at the largest guide less its own, for every alignment. One guide
  may push a view at most 1,048,576 cells (2^20) along; a guide that would push
  one further, or one that is not a finite number (NaN, `+∞`, `-∞`) on a view
  with a width and a height, is a logic error — an assertion in a debug build,
  reported once in a release build — and the view sits as if its guide were at
  its own origin. The
  `TUI_MAX_ALIGNMENT_PUSH` environment variable raises the bound for a
  canvas that really is larger.
- **A guide travels up through the views that know where they put it,
  and how far depends on its kind.** A custom guide, or a text baseline,
  leaves a `VStack`, `HStack`, `ZStack` or ``Layout``, moved by where its
  view sits (several merge by the alignment's `combineExplicit`). An edge or
  centre guide (`.leading`, `.top`, …) places the children of a container
  of several views and stays in it, as SwiftUI's does; it leaves only a
  container whose content is statically one view (`VStack { G }`). To line
  up views in different containers by an edge, declare a custom
  ``AlignmentID`` whose default is that edge. `.padding()` reports its
  content's guides moved by the inset, and a ``Layout`` can state one of its
  own.
  A view type of your own reports what its `body` does, so a decimal point
  marked on a `Text` inside each row of a column — a row view of your own or
  not — lines the rows up on it. A guide passes the modifiers written after
  it, each moving it by where it puts its content (`.padding`, `.frame`,
  `.position`, `.border()`), or not at all (`.offset`, `.overlay`,
  `.background`, and the modifiers that keep their content where it is, a
  `.badge` among them, an environment write such as `.lineLimit(_:)` asking
  it under the value it writes). It stops only at one that moves its content
  without saying by how much — a `.toolbar`, a list row's insets, a
  `BufferModifier` of your own — which would report it from the wrong
  coordinate space.

Guides are read by ``VStack``, ``HStack``, ``ZStack`` and their lazy twins, and
by the single-child regions `.frame(alignment:)`, `.overlay(alignment:)` and
`.background(alignment:)`, which put their view where its guide meets theirs
even outside the region, and draw it there as SwiftUI does: over the views
before it, under the views after it, and clicked where it is drawn. A scroll
view, a `List`, a `Table`, a menu, a sheet and `.clipped()` keep it inside
them; a cell has no transparency, so whatever it draws past the region hides
what is beneath it. In a **lazy** stack the run is the realised rows, so
prefer guides on content whose realised set is stable; a lazy stack reports none
of its rows' guides to its own parent. SwiftUI's lazy stacks ignore explicit
guides altogether; TUI's honour them on purpose.

Custom guides come from ``AlignmentID``, whose `defaultValue(in:)` receives the
view's ``ViewDimensions``. Note that a guide's value is `Double` even though
every size and position here is a whole cell — see ``AlignmentID`` for why that
is what preserves TUI's long-standing centring rather than shifting it.

## Writing Your Own Layout

When neither a stack nor a frame expresses the arrangement, conform to
``Layout`` and call it like a function:

```swift
struct Diagonal: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> ViewSize { … }
    func placeSubviews(in bounds: CellRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (index, subview) in subviews.enumerated() {
            subview.place(at: CellPoint(x: bounds.x + index, y: bounds.y + index), proposal: .unspecified)
        }
    }
}

Diagonal { Text("one"); Text("two") }
```

A subview that is never placed is still drawn, as in SwiftUI: in the middle of
the bounds, at the size it takes for the layout's own proposal.

Where subviews overlap, a later one in the layout's content is drawn over an
earlier one, and takes the clicks there, as in SwiftUI. The order of the
`place` calls has no say in it, so a layout may walk its subviews backwards, or
skip some, and draw the same. To put one on top out of turn, give it a
``View/zIndex(_:)``: a higher index is drawn over a lower, and the content's
order decides between equals.

<kbd>Tab</kbd> goes through the subviews by where you placed them, as people read: along
each row, from the top row down. Subviews that share a line are one row. All the
controls in one subview are visited before the next subview's, so a layout of two
columns is gone down a column at a time.

``ProposedViewSize`` is SwiftUI's type, in cells, and `ProposedViewSize(_:)`
makes a proposal of a size, whether a subview's ``ViewSize`` or a region's
``CellSize``. Those two stay apart because a ``ViewSize`` also says which axes can
grow; `CellSize(_:)` and `ViewSize(_:)` convert between them. A layout that takes
what it is offered answers `proposal.replacingUnspecifiedDimensions()`, as in
SwiftUI: the proposal, with 10 cells for a dimension left unspecified.
``AnyLayout`` erases the type so a view can switch arrangements without the two
branches tearing down each other's state.

Two things bite layout authors here that do not bite them in SwiftUI, both
because the geometry is integral rather than floating point:

- **Divide last.** `let each = total / count` then `i * each` silently drops up
  to `count - 1` cells; `i * total / count` drops none and stays within one cell
  of even. Floating point hid this by rounding at placement time.
- **Centring is one subtraction, not two.** ``CellRect`` deliberately has no
  `midX` / `midY`, because flooring a midpoint before subtracting half the
  subview's size floors twice and lands a cell off in 210 of 861 (extent, size)
  combinations — the arithmetic ``AlignmentID`` sets out. Reach for
  ``LayoutSubview/place(in:anchor:proposal:)``, which does it in one step and
  clamps the result inside the region.

## How Sizes Are Worked Out

You don't need this section to use stacks and frames. It's for writing layouts and for working out why a view ended up the size it did.

TUI's layout is inspired by SwiftUI's layout protocol. Layout containers like ``VStack`` and ``HStack`` first **measure** each child, then **render** them with allocated sizes. This is what makes flexible spacers, proportional sizing and alignment possible.

### Pass 1: Measure

The parent proposes a size to each child via ``ProposedViewSize``. Each child responds with a ``ViewSize`` that describes how much space it needs and whether it can flex.

```
Parent (VStack)
  ├─ propose(width: 40, height: nil) → Text    → ViewSize(10, 1, flexible: false)
  ├─ propose(width: 40, height: nil) → Spacer  → ViewSize(0, 0, flexible: true)
  └─ propose(width: 40, height: nil) → Button  → ViewSize(12, 1, flexible: false)
```

### Pass 2: Render

After measuring all children, the parent distributes the remaining space among flexible children and renders each child with its final allocated size.

```
Parent allocates:
  Text   → render(width: 40, height: 1)   // Gets full width, fixed height
  Spacer → render(width: 40, height: 8)   // Gets remaining vertical space
  Button → render(width: 40, height: 1)   // Gets full width, fixed height
```

### ProposedViewSize

``ProposedViewSize`` represents the space a parent offers to a child. Either dimension can be `nil`, meaning "use your ideal size."

```swift
public struct ProposedViewSize {
    public var width: Int?
    public var height: Int?
}
```

| Value | Meaning |
|-------|---------|
| `nil` | Use ideal size (no constraint) |
| `0` | Minimum size |
| `> 0` | Available space in characters/lines |

### ViewSize

``ViewSize`` is the child's response: how much space it needs and whether it can expand.

```swift
public struct ViewSize {
    public var width: Int
    public var height: Int
    public var isWidthFlexible: Bool
    public var isHeightFlexible: Bool
}
```

Factory methods make common patterns concise:

```swift
ViewSize.fixed(20, 1)                    // Fixed 20x1, won't expand
ViewSize.flexible(minWidth: 0, minHeight: 0)  // Expands in both directions
ViewSize.flexibleWidth(minWidth: 5, height: 1) // Expands horizontally only
```

### The Layoutable Protocol

Views that participate in two-pass layout conform to `Layoutable` (which extends `Renderable`):

```swift
protocol Layoutable: Renderable {
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize
}
```

A default implementation renders the view and measures the resulting buffer. Custom implementations can calculate size without rendering for better performance.

### How Stacks Lay Out Children

``VStack`` and ``HStack`` follow this algorithm:

1. **Measure** all children with `.unspecified` to learn their natural sizes
2. **Sum** the fixed sizes along the stack axis
3. **Distribute** remaining space among flexible children (spacers, flexible text fields, etc.)
4. **Re-measure** each child along the *cross axis* at its allocated size,
   so the row / column is tall (or wide) enough for any wrapping a narrow
   allocated width forces. Without this step a long `Text` inside an
   `HStack` would silently lose its wrapped lines when the stack squeezed
   it under its natural width.
5. **Render** each child with its allocated size
6. **Compose** the rendered buffers with the specified spacing and alignment

Flexible children share remaining space equally. If multiple spacers exist, they each get an equal portion of the leftover space.

### Which Views Measure Themselves?

``Text``, ``Spacer`` and ``Divider`` conform to `Layoutable` themselves. The
public controls are plain views with a `body`, which draw through a private core
that is `Layoutable`, so they measure themselves too:

| View | Flexibility |
|------|-------------|
| ``Text`` | Fixed (wraps at proposed width) |
| ``Spacer`` | Flexible in stack direction |
| ``Divider`` | Width-flexible |
| ``Button`` | As its style says; the default fits its label |
| ``TextField``, ``SecureField`` | Width-flexible |
| ``Slider``, ``ProgressView`` | Width-flexible |
| ``Image`` | Fixed (aspect-fits the proposed/viewport box) |

A view of your own that draws through `Renderable` without `Layoutable` uses
the default implementation, which renders first, then reports the buffer size as
fixed.

## See Also

- ``ProposedViewSize``
- ``ViewSize``
- ``GeometryReader``
- ``AlignmentID``
- ``ViewDimensions``
- ``Layout``
- ``LayoutSubview``
- ``AnyLayout``
- ``FlowLayout``
- ``Grid``
- ``GridRow``
- ``VStack``
- ``HStack``
- ``Spacer``
