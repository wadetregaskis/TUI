# Drawing Your Own Views

Make a view look exactly the way you want, taking the shortest route that gets you there.

## Overview

When no built-in view looks right, there are several ways to draw your own. Each one gives you more control than the one before, and asks more of you in return:

| You want | Reach for |
|---|---|
| Something built from text, colour and boxes | Composition: stacks, ``Text`` and modifiers |
| A filled or outlined figure | A ``Shape``, filled with a colour or a gradient |
| Anything computed: a plot, a chart, a game board | A ``Canvas`` |
| A photograph or an icon | An ``Image`` |
| Every cell exactly as you say | A view that draws its own cells, with ``Renderable`` |

Start at the top and stop at the first one that does the job. Most views never get past the first row, and the last is the one to save for when nothing else will do: a view that draws its own cells takes on work the others do for you.

## Start by Composing

A view made of other views is the one to try first. It's an ordinary SwiftUI view, so modifiers you put on it reach everything inside, and you can give it state, focus and keys as any view has them.

```swift
struct Meter: View {
    let label: String
    let level: Int  // 0...10

    var body: some View {
        HStack(spacing: 1) {
            Text(label)
            Text(String(repeating: "█", count: level) + String(repeating: "░", count: 10 - level))
                .foregroundStyle(level > 7 ? .red : .green)
        }
        .padding(.horizontal, 1)
        .border()
    }
}
```

`Meter(label: "CPU", level: 4)` draws:

```
╭────────────────╮
│ CPU ████░░░░░░ │
╰────────────────╯
```

Block characters, box-drawing lines and a well-chosen colour go a surprisingly long way. <doc:CustomViews> covers composition in depth: views that take content of their own, view modifiers, and modifiers that rework the cells a view has drawn.

## Shapes and Gradients

A ``Shape`` is a figure the size of whatever it's offered: ``Rectangle``, ``RoundedRectangle``, ``Capsule``, ``Circle``, ``Ellipse``, or a ``Path`` you make. Fill one with a colour or any of the gradients, or stroke its outline:

```swift
VStack {
    Capsule()
        .fill(LinearGradient(colors: [.green, .yellow, .red],
                             startPoint: .leading, endPoint: .trailing))
        .frame(width: 20, height: 1)
    RoundedRectangle(cornerRadius: 1)
        .stroke(.cyan)
        .frame(width: 12, height: 3)
}
```

A fill's edges land on half cells, so a curve is smoother than the grid would suggest. A stroke one cell wide is drawn with box-drawing lines, so the rounded rectangle above is drawn as:

```
╭──────────╮
│          │
╰──────────╯
```

A shape works as a background or a clip too: `.background(.blue, in: RoundedRectangle(cornerRadius: 1))` puts a rounded panel behind a view. "Gradients" in <doc:AppearanceAndColors> has the rest of what a gradient can do, including one ramp spread over a whole list.

## Canvas, for Anything Computed

When the picture comes from data or from a loop, draw it in a ``Canvas``. It's SwiftUI's canvas, with SwiftUI's paths, fills, strokes, gradients and transforms, and a few additions of TUI's own for reaching the terminal's pixels one at a time:

```swift
struct Sparkline: View {
    let samples: [Double]  // each 0...1

    var body: some View {
        Canvas { context, _ in
            let grid = context.pixelGrid
            guard !samples.isEmpty else { return }
            for x in 0..<grid.width {
                let sample = samples[x * samples.count / grid.width]
                let y = Int(((1 - sample) * Double(grid.height - 1)).rounded())
                context.setPixel(x: x, y: y, to: .green)
            }
        }
        .canvasGrain(.braille)
        .frame(width: 8, height: 1)
    }
}
```

``GraphicsContext/pixelGrid`` says how many pixels the canvas has, which depends on the terminal and on the grain you choose. In braille, each cell is two pixels across and four down, so this sparkline of sixteen points fits in eight cells:

```
⡠⠊⠢⡠⠊⠢⡠⠊
```

<doc:DrawingWithCanvas> explains how fine a canvas draws on each terminal, how text and views mix with pixels, and what it can't do.

## Pictures

An ``Image`` shows a picture from a file, a URL or your package's resources, at whatever size you give it. A terminal that can show pictures shows it in its own pixels, and any other shows it in coloured half blocks. <doc:WorkingWithImages> has the details, from animated pictures to ones that take a while to arrive. Pixels you make yourself can be an image too, with ``Image/init(pixels:scale:)``: it suits sprites that move about, since a terminal that shows pictures is sent each one once. If you compute a whole new picture every frame, ``GraphicsContext/drawPixels(_:width:height:in:)`` draws it in a canvas without making an ``Image`` of it first.

## Drawing Cells Yourself

A view can skip `body` altogether and say what goes in each cell. It conforms to ``Renderable``, and its `renderToBuffer(context:)` returns a ``FrameBuffer``: one string a row, with colours and styles in it. This ruler is as wide as whatever it's offered:

```swift
struct Ruler: View, Renderable, Layoutable {
    var body: Never { fatalError("Ruler draws itself") }

    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        .flexibleWidth(minWidth: 1, height: 1)
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        let color = context.environment.foregroundStyle?.representative
            ?? context.environment.palette.accent
        let ticks = (0..<context.availableWidth).map { $0.isMultiple(of: 5) ? "┼" : "─" }.joined()
        return FrameBuffer(lines: [ticks.styled(foreground: color)])
    }
}
```

Offered twelve columns, it draws:

```
┼────┼────┼─
```

The pieces:

- **`body`** is never called. A `Renderable` view is drawn through `renderToBuffer(context:)` instead, so `Never` with a `fatalError` is the honest answer.
- **The ``RenderContext``** says how much room there is (`availableWidth` and `availableHeight`, in cells) and carries the environment, from the palette to the foreground style a modifier above has set. Read what you need from `context.environment`.
- **The ``FrameBuffer``** is your picture. `"text".styled(foreground:background:bold:underline:)` colours a string. Anything wider or taller than the room you were given is cut off, so a mistake can't spill over a neighbour.
- **``Layoutable``** says how big the view wants to be before it's drawn: here, any width, one row tall. Leave it out and TUI draws the view once to measure it, then treats what it drew as a fixed size. Whatever size you report, draw that size: a view that says one thing and draws another misplaces its neighbours. ``ViewSize`` has `fixed`, `flexible`, `flexibleWidth` and `flexibleHeight`, and <doc:LayoutSystem> explains how containers share out the room.

The ruler reads the environment's ``EnvironmentValues/foregroundStyle`` for its colour, so `Ruler().foregroundStyle(.orange)` draws an orange ruler. Nothing does that for you: a drawn view honours only the modifiers it reads.

### What a Drawn View Leaves to Others

A view that draws its own cells gives up what `body` brings. It has no ``State`` and no ``Environment`` properties, because those are wired up while a `body` is built, and nothing makes it a Tab stop or hands it keys. So keep it to drawing, and put it inside a composite view that holds the state and takes the focus and the keys:

```swift
struct Zoom: View {
    @State private var steps = 1

    var body: some View {
        HStack {
            Text("Zoom \(steps)×")
            Ruler()
        }
        .focusable()
        .onKeyPress(.rightArrow) {
            steps = min(steps + 1, 9)
            return .handled
        }
    }
}
```

The composite passes the drawn view whatever it needs to know as plain values. Your app's own code sees only `Zoom`, an ordinary SwiftUI view.

## Making It Move

To animate a change, such as a meter rising when its level goes up, use ``withAnimation(_:_:)`` or ``View/animation(_:value:)`` as in SwiftUI: <doc:AnimatingChanges> explains how they look in a terminal. A canvas inside a ``TimelineView`` redraws on a schedule.

Something that moves for as long as it's on screen, like a pulse or a blink, is a different matter. Drawing it afresh every frame costs a pass over the whole view tree each time. <doc:AnimatingYourOwnView> shows how a drawn view hands TUI every frame at once, so the cells change with no view drawn at all.

## See Also

- <doc:CustomViews>
- <doc:DrawingWithCanvas>
- <doc:WorkingWithImages>
- <doc:AnimatingYourOwnView>
