# Appearance and Colours

Control border styles, visual appearances, and the colour system.

## Overview

This article covers **border appearances** (``Appearance`` and ``BorderStyle``) and the **``Color`` system** — named, ANSI, 256-colour, RGB and perceptual colour modes, gradients, opacity compositing, and drop shadows.

- For applying, switching and authoring colour **palettes** and the 17 semantic tokens, see <doc:ThemingGuide>.
- For the catalogue, colour swatches and cycling order of the 17 built-in palettes, see <doc:PaletteReference>.
- For bold, italic and other text styles, see <doc:TextStyling>.

## Appearances

An ``Appearance`` defines the border characters used by containers and the `.border()` modifier. TUI ships with these built-in appearances, in the order they cycle (``AppearanceRegistry/all``):

| Appearance | Border Characters | Example |
|------------|-------------------|---------|
| `.rounded` | `─ │ ╭ ╮ ╰ ╯` | Rounded corners (default) |
| `.line` | `─ │ ┌ ┐ └ ┘` | Thin single lines |
| `.doubleLine` | `═ ║ ╔ ╗ ╚ ╝` | Double-line borders |
| `.heavy` | `━ ┃ ┏ ┓ ┗ ┛` | Bold / heavy lines |
| `.braille` | Braille dots | A dotted line one dot thick |
| `.braille(thickness: 2)` | Braille dots | A bolder dotted line (up to 4 dots) |
| `.block` | `█` | A solid band in the border colour |
| `.blank` | spaces | A one-cell inset with nothing drawn |

### Setting the Appearance

The active appearance flows through the environment, and ``View/appearance(_:)`` sets it for a subtree:

```swift
// Set appearance for all children
VStack {
    Panel("Settings") {
        Text("Uses doubleLine borders")
    }
}
.appearance(.doubleLine)
```

Controls such as sliders and toggles take their look from ``View/controlStyle(_:)`` instead.

### Cycling Appearances at Runtime

People can pick a border style from the settings panel's View tab (F2), or from the menu bar's View menu, which both also offer the palette and the control style. Once an app has turned on the status bar's appearance item with `statusBarSystemItems(appearance: true)`, they can also press `a` to cycle through appearances.

### Custom Appearances

Create additional appearances with a custom ``BorderStyle``:

```swift
let custom = Appearance(
    id: .init(rawValue: "dashed"),
    borderStyle: BorderStyle(
        topLeft: "+", topRight: "+",
        bottomLeft: "+", bottomRight: "+",
        horizontal: "-", vertical: "|",
        leftT: "+", rightT: "+"
    )
)
```


### BorderStyle

``BorderStyle`` defines the actual Unicode characters for border rendering:

Its initialiser takes the four corners, `horizontal` and `vertical`; the T-junctions `leftT` and `rightT` (where a divider meets the side) are optional and default to `vertical`.

Built-in styles: `.line`, `.rounded`, `.doubleLine`, `.heavy`, `.braille(thickness:)`, `.block`, `.none`.

## The Colour System

TUI's ``Color`` type supports multiple colour modes:

### Named Colours

SwiftUI's named colours are the colours they read as: the values Apple's system
palette has, in the light or the dark appearance by the colour scheme in force
where the colour is drawn, as in SwiftUI.

```swift
Color.red    // #FF3B30 (SGR 38;2;255;59;48) light, #FF453A dark
Color.white  // #FFFFFF in both
Color.gray   // #8E8E93 light, #98989D dark
```

The fifteen are `black`, `white`, `red`, `orange`, `yellow`, `green`, `mint`,
`teal`, `cyan`, `blue`, `indigo`, `purple`, `pink`, `brown` and `gray`. The scheme
is the palette's, or a `.environment(\.colorScheme, …)` pin's. Measured or mixed
in a view body (``Color/rgbComponents``, ``Color/opacity(_:over:)``,
``Color/mix(with:by:in:)``), a name reads its light value, as SwiftUI's
`resolve(in: EnvironmentValues())` does. `white` and `black` are the same in both
schemes. `Color.magenta` is TUI's own, #FF00FF: SwiftUI has no magenta.

A named colour looks the same on every terminal that shows 24-bit colour. On a
terminal with only sixteen colours it becomes the nearest slot: nearest to the
colours the terminal reports for its slots, or by xterm's table when it reports
none. So `.red` is SGR 91 by xterm's table and on Terminal.app's default
profile, and 31 on iTerm2's. For the red the user's terminal profile defines,
use `Color.ansi(.red)`.

### Terminal Colours (ANSI)

``Color/ansi(_:)`` names one of the terminal's sixteen colour slots:

```swift
Color.ansi(.red)          // SGR 31, or 41 as a background
Color.ansi(.brightBlack)  // SGR 90, or 100
```

The slots are the cases of ``ANSIColor``, in slot order:

```swift
.black, .red, .green, .yellow, .blue, .magenta, .cyan, .white,
.brightBlack, .brightRed, .brightGreen, .brightYellow,
.brightBlue, .brightMagenta, .brightCyan, .brightWhite
```

A slot is a name, not a colour. The terminal paints whatever the user's
profile keeps in that slot, which need not be red at all, so use one where a
colour should follow the user's terminal scheme. For a colour that looks the
same everywhere, use RGB or a palette role.

A slot measures as the colour the terminal reported for it, and as nothing
until it has: ``Color/rgbComponents`` is `nil`, and xterm's value,
``ANSIColor/xtermRGB``, is not guessed in its place, because the user's profile
need not keep it. Until the terminal reports its sixteen, a blend with a slot
takes whichever end is heavier rather than a colour between, a contrast floor
leaves it as asked, and a focus breath in it holds still.

`Color.palette256(1)` is the same slot spelled by its index, stays `38;5;1`
where the terminal has 256 colours, and measures the same way.

### 256-Colour Palette

```swift
Color.palette256(202)  // orange
```

### True Color (RGB)

```swift
Color.rgb(255, 128, 0)       // orange via RGB components
Color.hex(0xFF8000)          // orange via hex integer
Color.hex("#FF8000")!        // orange via hex string (nil if not a colour)
Color.hsl(30, 100, 50)       // orange via HSL
Color.hsb(30, 100, 100)      // orange via HSB
Color.cmyk(0, 50, 100, 0)    // orange via CMYK
Color.oklch(0.73, 0.18, 52)  // orange via OKLCh
```

### Perceptual Colour

OKLab and its polar form, OKLCh, are spaces in which equal steps look equal, which
HSL's are not: at one HSL lightness, yellow looks far lighter than blue. Build a ramp
of shades in OKLCh by stepping the lightness, or a set of distinct hues by turning the
hue at one lightness and chroma. The numbers are CSS's: lightness 0 to 1, chroma from
0 (about 0.32 at most in sRGB), hue in degrees. These are TUI's; SwiftUI has none.

```swift
let shades = stride(from: 0.3, through: 0.9, by: 0.15).map { Color.oklch($0, 0.12, 250) }
let lab = Color.rgbToOKLab(red: 255, green: 128, blue: 0)   // (lightness, a, b)
let lch = Color.rgbToOKLCh(red: 255, green: 128, blue: 0)   // (lightness, chroma, hue)
```

``Color/deltaE(_:method:)`` says how different two colours look: 0 for the same, 1
for black against white, and about 0.02 for the least difference most people can
see. Use it to check that two series in a chart can be told apart. It is `nil` for a
colour with no RGB to measure, such as a terminal slot the terminal hasn't reported.

### Colour Manipulation

```swift
let lighter = color.lighter(by: 0.2)  // 20% lighter
let darker = color.darker(by: 0.3)    // 30% darker
```

### Gradients

Anywhere a colour is painted, a gradient goes instead: ``View/foregroundStyle(_:)-(S)``
and ``View/background(_:)-(S)`` take any ``ShapeStyle``, and ``LinearGradient``,
``RadialGradient``, ``EllipticalGradient`` and ``AngularGradient`` are
SwiftUI's own types with SwiftUI's own initialisers.

```swift
Text("Gradient text")
    .foregroundStyle(LinearGradient(colors: [.red, .blue],
                                    startPoint: .leading, endPoint: .trailing))
```

By default each view runs the whole ramp inside itself, which is SwiftUI's
meaning. ``View/gradientExtent(_:)`` is the TUI-specific addition SwiftUI has no
spelling for — **one ramp across a set of views**, each taking its own slice by
where it sits:

```swift
VStack {
    ForEach(rows) { Text($0.title) }
}
.foregroundStyle(LinearGradient(colors: [.red, .blue],
                                startPoint: .top, endPoint: .bottom))
.gradientExtent(.subtree)      // first row red, last row blue
```

That case costs what colouring each row by hand costs: a ramp that does not
change along a row is one escape per row, exactly what it would have been. A
ramp that varies *across* a row is a colour change per cell — right for a label
or a panel, dear for a whole page.

The ramp spans the **content**, not the window — so a row keeps its colour as it
scrolls, and forty rows in a ten-row viewport show the first quarter of the ramp.
Every container that places children takes part: the stacks and their lazy
twins, ``ZStack``, ``ScrollView``, ``Form``, ``List``, ``OutlineGroup``, the
grids, and any ``Layout`` you write yourself. Swapping one for another does not
change a colour. ``Table`` reaches the same picture by another road — its
columns yield strings rather than views, so it paints the ramp onto its own
cells, one step per row.

Every colour also carries a gradient of its own — a lighter version of itself at
the top, the colour at the bottom — for the times you want depth rather than a
palette decision:

```swift
Text("Total")
    .foregroundStyle(Color.blue.gradient)
```

It needs room to run: a one-line ``Text`` is one cell tall, so the ramp resolves
at its start. And ``Color/mix(with:by:in:)`` gives the colour partway between
two, which is that same interpolation asked for one point rather than a whole
ramp.

### Which space a ramp is blended in

Between two stops, a gradient can interpolate the sRGB components directly or go
through a perceptually uniform space. The first is the default and the cheaper;
the second is what you want when a ramp looks wrong in the middle:

```swift
LinearGradient(gradient: Gradient(colors: [.blue, .yellow], colorSpace: .perceptual),
               startPoint: .leading, endPoint: .trailing)
```

Blue to yellow is the case that shows it. Blended directly, the midpoint is
`rgb(127, 127, 127)` — the ramp goes through grey, because the two colours are
opposites on both axes at once. Red to blue has a quieter version of the same
problem: its middle comes out darker than either end. ``Gradient/ColorSpace/perceptual``
fixes both, and costs about eight times as much per ramp — paid once per view
that draws one, not once per cell.

``Color/mix(with:by:in:)`` takes the same argument, and — following SwiftUI —
defaults the other way, to ``Gradient/ColorSpace/perceptual``.

A colour or a gradient is also a **view**, filling the space it is offered — so
`ZStack { LinearGradient(…); Text("Title") }` works, and a fill in a stack takes
the slack the other children leave. A sibling drawn over a fill keeps the fill
behind its glyphs, because a cell's glyph and the colour behind it are two
separate statements and text that sets only a foreground has said nothing about
the second. A sibling that names its own background keeps that instead.

``View/backgroundStyle(_:)-(S)`` names a surface for a subtree and
``View/background()`` paints whatever is in force, defaulting to the palette's
own background:

```swift
VStack {
    Text("Total").padding().background()
}
.backgroundStyle(Color.rgb(20, 24, 34))
```

Two deviations from SwiftUI, both because a cell is about twice as tall as it
is wide: ``RadialGradient``'s radii are `Int` **cells** measured along the
horizontal axis, with the vertical derived through
``EnvironmentValues/imageCellAspect`` so a circle looks like one, and
``AngularGradient``'s angles are corrected the same way.
``EllipticalGradient`` follows the box's own shape and needs no correction.

``MeshGradient`` is the two-dimensional one: a grid of positioned colours,
drawn as patches between them. Its positions are in the unit space of whatever
it paints, as a ``LinearGradient``'s points are, so it stretches with its box
and takes no correction either. Each cell takes the mesh's colour at its
centre, which draws a smooth mesh as a staircase of cells — or, used as a view
on a terminal that draws pictures, as a picture with the mesh's colour at
every pixel. Where the terminal draws Block Elements to the line's edges (all
but Apple Terminal), a blank cell that a mesh or a gradient changing down a
column fills is two samples instead, `▄` in its bottom half's colour over its
top half's, which halves the staircase's steps:

```swift
MeshGradient(width: 3, height: 3, points: [
    [0, 0], [0.5, 0], [1, 0],
    [0, 0.5], [0.7, 0.3], [1, 0.5],
    [0, 1], [0.5, 1], [1, 1]
], colors: [
    .red, .purple, .indigo,
    .orange, .white, .blue,
    .yellow, .green, .mint
])
.frame(width: 40, height: 12)
```

### Fading a Whole View

``View/opacity(_:)`` fades everything a subtree draws, without
your having to reach for each colour in it:

```swift
VStack {
    Text("Coming soon").bold()
    Text("This section is not ready yet.")
}
.opacity(0.4)
```

This is real compositing, done with the two things a cell has: the subtree
renders to its own layer, and where that layer is drawn onto what is behind
it, each cell is resolved against the cell beneath. So a view fading over a
coloured panel moves toward the *panel's* colour, not the page's. Hue
survives — a red heading at `0.4` still reads red rather than flattening to
grey — and nesting multiplies, as in SwiftUI: `0.5` inside `0.5` shows at
`0.25`.

Colours compose exactly, at every alpha. **Characters cannot**: two
characters cannot share one cell at half strength each, so where two
characters want the same cell, alpha becomes a decision rather than a mix.

- **Over anything blank** there is no contest: the subtree's characters draw
  at every alpha, in colours blended toward what is behind them, and simply
  fade all the way out.
- **Where a character sits underneath**, at or above `0.5` the subtree's
  character draws; below `0.5` the character behind shows instead, keeping
  its own foreground while its field carries the veil. So `opacity(0)`
  really does reveal what it covers, while still keeping its space and its
  place in the focus ring, as SwiftUI's does. Laid over a control it does not
  take the control's clicks, as in SwiftUI (see <doc:MouseAndGestures>). Nor
  does it keep its own: a control under an `.opacity(_:)` below `1/48` is not
  clicked, as in SwiftUI, which asks each `.opacity(_:)` on its own value.
- **Matching characters never snap**: where both sides hold the same
  character the cell cross-fades exactly, so a colour animation on unchanged
  text is seamless.

Text fading over *different* text therefore swaps characters at the midpoint
rather than dissolving through it. There is no way around that in a cell
grid, and it is the one place this differs visibly from a graphical
compositor.

Two more rules make fading a container behave the way you would expect:

- **A space is not a character.** A faded view's blank cells composite their
  background and let what is behind them show through, so fading a `VStack`
  does not punch a rectangle of blanks through the page.
- **What is behind keeps its own foreground.** A translucent pane over text
  tints the surface under the text, not the text — which stays legible.

### Shadows

``View/shadow(color:radius:x:y:)`` draws a drop shadow with the same
compositing. The cells the view paints — its glyphs, and the cells it gives a
field — are moved `x` columns right and `y` rows down, and darken whatever
they fall on by the shadow colour's alpha: a third, in black, unless you say
otherwise. What is behind keeps its characters, so text under a shadow stays
readable, only darker.

```swift
Text("Saved")
    .padding(1)
    .background(.blue)
    .shadow(radius: 1, x: 2, y: 1)
```

The numbers are **cells**, like `.padding(_:)`'s. `radius` softens the edge:
the shadow fades out across that many cells beyond it, so `0` is a hard
terminal-style shadow and `2` or `3` is already soft. A radius carried over
from SwiftUI's points is far too large here: a cell is about eight points
across, so divide by eight or so. A radius past 32 cells is drawn as 32: a
shadow costs the square of its radius.

The shadow is behind the view: where the view paints its own background, the
shadow is hidden, and where it leaves the background clear — a label with no
`.background` — the shadow shows through around its letters. Past the view's
edges it is drawn over the views before it and under the ones after it, and a
``ScrollView`` cuts it at its edge. A shadow needs a backdrop to darken: on a
near-black page a black shadow is barely there, and a light panel behind the
view, or a coloured shadow — `.shadow(color: .palette.accent.opacity(0.5),
radius: 2)` reads as a glow — shows it.

## Semantic Colours

`SemanticColor` provides palette-aware colour tokens that resolve at render time. This is the bridge between the colour system and the theming system.

Use `Color.palette.*` in a view's `body`. These return semantic tokens:

```swift
Text("Hello")
    .foregroundStyle(.palette.accent)    // resolves to palette's accent color
    .background(.palette.background)
```

Available semantic tokens include:

| Token | Typical Use |
|-------|-------------|
| `.palette.foreground` | Primary text |
| `.palette.foregroundSecondary` | Secondary / dimmed text |
| `.palette.foregroundTertiary` | Disabled / muted text |
| `.palette.foregroundQuaternary` | Dimmest foreground (subtle UI, e.g. spinner tracks) |
| `.palette.accent` | Highlighted elements, titles |
| `.palette.border` | Container borders |
| `.palette.background` | App background |
| `.palette.statusBarBackground` | Status bar background |
| `.palette.appHeaderBackground` | The window's top bar background |
| `.palette.overlayBackground` | Overlay / dimmed background |
| `.palette.success` / `.warning` / `.error` / `.info` | Status indicators |

A ``Palette`` also defines `focusBackground`, `cursorColor` and `fieldBackground`, which the built-in controls draw with. They have no token: set them in a custom palette (<doc:ThemingGuide>).


## Colours in Custom Rendering

This section is advanced: it's for a view that draws its own cells, as <doc:CustomViews> describes. A view built from other views never needs it.

A view that draws itself through `renderToBuffer` has a `RenderContext` to hand, and reads concrete colours from it with `context.environment.palette.*`:

```swift
func renderToBuffer(context: RenderContext) -> FrameBuffer {
    let accent = context.environment.palette.accent
    let border = context.environment.palette.border
    // use directly in rendering code
}
```

> Important: Passing an unresolved semantic colour to low-level rendering triggers a `fatalError`. Always resolve via `Color.resolve(with:)` or use `context.environment.palette.*` in rendering code.

## See Also

- <doc:ThemingGuide>
- <doc:PaletteReference>
- <doc:TextStyling>
