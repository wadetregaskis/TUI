# Drawing with Canvas

Draw paths, gradients, images, text and views from a closure, at the finest grain the terminal offers.

## Overview

``Canvas`` is SwiftUI's: the same initialiser, and a ``GraphicsContext`` spelled as SwiftUI spells it.

```swift
Canvas { context, size in
    let disc = Path(ellipseIn: CGRect(origin: .zero, size: size))
    context.fill(disc, with: .radialGradient(
        Gradient(colors: [.yellow, .red]),
        center: CGPoint(x: size.width / 2, y: size.height / 2),
        startRadius: 0, endRadius: size.width / 2))
    context.stroke(disc, with: .color(.white), lineWidth: 0.5)
    context.draw(Text("Sun"), at: CGPoint(x: size.width / 2, y: size.height / 2))
}
.frame(width: 24, height: 12)
```

A canvas fills what it's offered, as a shape does, and clips to its frame. Reach for one when you're drawing several things at once, or something computed. For a single shape, use the ``Shape`` itself. To animate one, draw it inside a ``TimelineView``.

The initialiser's other parameters are SwiftUI's too: `opaque: true` starts every pixel at the palette's background, so nothing behind shows through, and `colorMode: .linear` mixes gradients and blends in linear light rather than the default `.nonLinear` (``ColorRenderingMode``). `rendersAsynchronously` is accepted and changes nothing; the canvas draws on the main actor as the frame does.

## Sizes are a shape's

`size` and every position are in the square units a ``Shape`` uses: a column across, and about two of them down a row (``EnvironmentValues/imageCellAspect``). So a 24 × 12-cell frame is a 24 × 24 canvas, and a circle in it is round. Line widths and offsets are in the same units.

## Where the pointer is

A tap, a drag or a hover on a canvas reports its location in those units too, as SwiftUI's does in the points its canvas draws in. So the point a tap gives is the point to draw at:

```swift
struct Marks: View {
    @State private var marks: [CGPoint] = []

    var body: some View {
        Canvas { context, _ in
            for mark in marks {
                context.fill(Path(ellipseIn: CGRect(x: mark.x - 1, y: mark.y - 1, width: 2, height: 2)),
                             with: .color(.orange))
            }
        }
        .frame(width: 40, height: 12)
        .onTapGesture { location in marks.append(location) }
    }
}
```

That holds for ``View/onTapGesture(count:coordinateSpace:perform:)``, ``SpatialTapGesture``, ``DragGesture`` (its locations, translation and velocity) and ``View/onContinuousHover(coordinateSpace:perform:)``, written on the canvas or on a frame it fills. Where the terminal reports the pointer in pixels, as Ghostty and iTerm2 do, the location is exact to the pixel; elsewhere it's the top-left of the cell, as on any view.

What stays in cells: `.global` and named coordinate spaces, which belong to other views; a view the canvas only partly fills, such as a padded canvas or a stack with a canvas in it; and a drag's `minimumDistance`. A ``Shape`` reports in cells too, as the views it usually sits behind do.

## How fine it draws

Paths and images land on pixels, and what a pixel is depends on the terminal:

- Where the terminal places pictures in its cell grid, a canvas is a picture, in the terminal's own pixels, or in one for each few of them where a cell has plenty. ``View/terminalGraphics(_:)`` and ``View/gradientGraphics(_:)`` turn this off for a subtree. On terminals with Kitty virtual placements, a canvas larger than 297 cells is tiled into strips and side-by-side bands automatically, so it stays in pixels at any size; on Sixel and classic-placement terminals, a canvas wider than 297 columns draws glyphs, as below.
- Anywhere else, each cell draws a glyph in two colours: by default a quadrant, two pixels by two, which nearly every font has. The Windows console's default font, Consolas, has none, and there a canvas draws half blocks, two pixels a cell, one above the other.

``View/canvasGrain(_:)`` changes that. It's a TUI addition. ``CanvasGrain/pixels(downsampledBy:)`` asks for every pixel the terminal has, for a photograph, small print or an emoji's picture:

```swift
Canvas { context, size in
    context.draw(photograph, in: CGRect(origin: .zero, size: size))
}
.canvasGrain(.pixels())
```

That's four times the pixels to draw and send on a Retina display, so for something that moves every frame, see whether you can tell the difference first. `.pixels(downsampledBy: 2)` takes one for each square of 2 × 2.

The other grains are vocabularies of glyphs, for a look or to reach further on a terminal you know has them.

| ``CanvasGrain`` | Pixels a cell | Glyphs |
|---|---|---|
| ``CanvasGrain/automatic`` | the terminal's, 2 × 2, or 1 × 2 | a picture, or quadrants (half blocks where the font has none, or where the terminal draws them short of the line, as Apple's Terminal does) |
| ``CanvasGrain/pixels(downsampledBy:)`` | the terminal's, or one for each few of them | a picture, or as `automatic` |
| ``CanvasGrain/cells`` | 1 × 1 | a colour |
| ``CanvasGrain/halfBlocks`` | 1 × 2 | `▀ ▄`, as a ``Shape`` is rasterised |
| ``CanvasGrain/quadrants`` | 2 × 2 | `▘ ▝ ▖ ▗ ▚ ▞` and so on |
| ``CanvasGrain/sextants`` | 2 × 3 | Symbols for Legacy Computing, Unicode 13 |
| ``CanvasGrain/octants`` | 2 × 4 | its Supplement, Unicode 16: the finest solid grain, and the least widely drawn |
| ``CanvasGrain/braille`` | 2 × 4 | Braille dots: in nearly every font, and best for lines |

A finer grain gives sharper edges, not more colours: a cell still holds two. A cell where a shape's edge passes shows what's behind the canvas through its empty pixels, and pixels at partial strength blend with what's behind them, as a shape's antialiased edge does.

## Text and views are cells

A text and a resolved symbol draw the cells their views draw. A glyph lands on the whole cell its origin rounds to, at its own size and angle whatever the transform scales or turns. Paths and images honour the whole transform.

Each cell is a glyph or pixels, never both at once. A glyph drawn over pixels takes their colour as its field. A paint over a glyph removes it where the paint hides at least half the glyph's cell: the share of the cell it covers, times its colour's alpha and the context's opacity. So an opaque fill over most of the cell takes it, and a faint one, a highlight at `opacity = 0.15` or a colour at 20 %, leaves the glyph with the paint as its field. A clip keeps a glyph whole or not at all, by whether it keeps at least half the cell. A character two cells wide, such as 漢 or most emoji, stays only where both its cells would.

The glyph a faint paint leaves isn't tinted by it. SwiftUI composites the paint over the text's pixels, so its text shows through a 10 % fill a tenth of the way to the fill's colour; a cell's ink is one colour, and nothing drawn over it can mix into it. The half is where the eye sees more of the paint than of what is under it.

A symbol is a view you can draw as often as you like. It's found by its tag, and takes no input:

```swift
Canvas { context, size in
    guard let star = context.resolveSymbol(id: "star") else { return }
    context.draw(star, at: CGPoint(x: size.width / 2, y: size.height / 2))
} symbols: {
    Text("★").foregroundStyle(.yellow).tag("star")
}
```

## An emoji at any size

An emoji drawn as text is the terminal's: two cells wide, one tall, and no larger. For a larger one, draw its picture. ``EmojiPicture`` is an emoji drawn by the system's font at the size you ask for, in pixels:

```swift
Canvas { context, size in
    let pixels = context.pixelGrid.width / Int(size.width)  // a column's
    let place = CGRect(x: 4, y: 2, width: 8, height: 8)
    if let snail = EmojiPicture("🐌", width: 8 * pixels, height: 8 * pixels) {
        context.draw(snail, in: place)
    } else {
        context.draw(Text("🐌"), at: CGPoint(x: place.midX, y: place.midY))
    }
}
.canvasGrain(.pixels())
```

Made with as many pixels as the rectangle it's drawn in, it's copied as it is, and stays sharp wherever it moves. TUI remembers the pictures it made lately, so ask for them every frame and don't keep them yourself.

The font is the one on the machine your program runs on. There's a picture on a Mac, and `nil` on Linux and Windows for now, so say what to draw instead. A canvas that isn't a picture, in a terminal that has none, has too few pixels to show an emoji well: compare ``GraphicsContext/pixelGrid`` with the canvas's size, and draw text there too.

## State, layers and filters

A context is a value: copy it to draw with a different transform, opacity, blend mode, clip or filter, and both copies draw into the same canvas. `drawLayer` draws into a transparency layer that lands as one drawing, so two overlapping fills inside a half-faded layer don't darken where they overlap.

Blur, shadows, colour matrices, `luminanceToAlpha` and `alphaThreshold` work on pixels, so glyphs pass through them unchanged. The colour filters apply to both.

Not offered, because nothing in a terminal can run them: the shaders (`colorShader`, `distortionShader`, `layerShader`, `Shading.shader`), `withCGContext`, and `projectionTransform`. `FilterOptions.linearColor` isn't offered either. `rendersAsynchronously` is accepted, and the renderer runs on the main actor regardless.

## Reaching the grid

These are TUI additions, for when a path is the wrong tool.

- ``GraphicsContext/pixelGrid`` is how many pixels this canvas has, which varies with the terminal and the grain.
- ``GraphicsContext/setPixel(x:y:to:)`` sets one, past the transform: a plot, a cellular automaton.
- ``GraphicsContext/drawLine(from:to:with:)`` draws a line one sharp pixel wide, where a thin stroke would blur.
- ``GraphicsContext/drawPixels(_:width:height:in:)`` draws a dense bitmap you compute, stretched to a rectangle, without making an ``Image`` of it each frame. For a sprite that keeps its pixels and only moves, an ``Image/init(pixels:scale:)`` of it, placed with `.offset`, is sent to the terminal once rather than painted every frame.
- ``GraphicsContext/setCell(column:row:to:foreground:background:)`` writes a character into a whole cell.

```swift
Canvas { context, _ in
    let grid = context.pixelGrid
    for x in 0..<grid.width {
        let y = grid.height / 2 + Int(sin(Double(x) / 4) * Double(grid.height) / 3)
        context.setPixel(x: x, y: y, to: .green)
    }
}
.canvasGrain(.braille)
```

## See Also

- <doc:DrawingYourOwnViews>
- ``Shape``
- <doc:WorkingWithImages>
- <doc:AnimatingYourOwnView>
