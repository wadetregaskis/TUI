//  🖥️ TUI — A Terminal UI framework for Swift
//  TextRenderer.swift
//
//  SwiftUI's `TextRenderer`, `TextProxy` and `View.textRenderer(_:)`: a value
//  that draws the texts beneath it from their layout (lines, runs, glyphs)
//  into a `GraphicsContext` — the extensible text effects the owner asked
//  for (TEXT-EFFECTS, 2026-10-28; `TextRenderer design study, O16`).
//
//  Created by Wade Tregaskis
//  License: MIT

#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation
import TUICore
import TUIView

/// A value that can replace the default text view rendering behaviour —
/// mirrors SwiftUI's `TextRenderer`.
///
/// ```swift
/// struct Wave: TextRenderer {
///     var time: Double
///     var animatableData: Double {
///         get { time }
///         set { time = newValue }
///     }
///
///     func draw(layout: Text.Layout, in ctx: inout GraphicsContext) {
///         for line in layout {
///             for run in line {
///                 for (index, glyph) in run.enumerated() {
///                     var copy = ctx
///                     copy.translateBy(x: 0, y: -sin(Double(index) * 0.6 - time).rounded())
///                     copy.draw(glyph)
///                 }
///             }
///         }
///     }
/// }
///
/// Text("Hello, world").textRenderer(Wave(time: t))
/// ```
///
/// Positions are in cells, and a glyph lands on whole cells (see
/// ``GraphicsContext``). A renderer that draws outside the text's frame —
/// a wave lifting glyphs a row — draws over the views around it, as
/// SwiftUI's does: the text floats over its neighbours, as `.offset(x:y:)`
/// draws a view away from its place.
public protocol TextRenderer: Animatable {
    /// Draws `layout` into `ctx`.
    func draw(layout: Text.Layout, in ctx: inout GraphicsContext)

    /// The size of the text in `proposal`. The default is the text's own.
    func sizeThatFits(proposal: ProposedViewSize, text: TextProxy) -> ViewSize

    /// How far past the text's frame the renderer draws, on each edge. The
    /// default is none. A cell has no rasterising layer for padding to size:
    /// what is drawn past the frame is drawn wherever it lands.
    var displayPadding: EdgeInsets { get }
}

extension TextRenderer {
    /// The text's own size: what it lays itself out at.
    public func sizeThatFits(proposal: ProposedViewSize, text: TextProxy) -> ViewSize {
        text.sizeThatFits(proposal)
    }

    /// None: the renderer draws within the text's frame.
    public var displayPadding: EdgeInsets { EdgeInsets() }
}

/// A proxy for a text view that custom text renderers use — mirrors
/// SwiftUI's `TextProxy`.
public struct TextProxy {
    let measure: (ProposedViewSize) -> ViewSize

    /// The space the text needs for `proposal`, as it lays itself out.
    public func sizeThatFits(_ proposal: ProposedViewSize) -> ViewSize {
        measure(proposal)
    }
}

extension View {
    /// Draws every text view within this one with `renderer` — mirrors
    /// SwiftUI's `textRenderer(_:)`. A nearer one replaces it.
    ///
    /// - Parameter renderer: What draws the texts.
    /// - Returns: A view whose texts `renderer` draws.
    nonisolated public func textRenderer<T: TextRenderer>(_ renderer: T) -> some View {
        environment(\.textRenderer, AnyTextRenderer(renderer))
    }
}

// MARK: - The environment

/// A text renderer in the environment, compared by value where its type is
/// `Equatable` (so a subtree under an unchanging renderer can be served from
/// the render memo), and unequal otherwise — which it says
/// (`PartiallyComparable`), so the render cache declines the memos under such
/// a renderer rather than reading "unequal" as a change, and clearing them, on
/// every frame.
package struct AnyTextRenderer: Equatable, PartiallyComparable {
    let renderer: any TextRenderer
    private let isEqual: (any TextRenderer) -> Bool

    init<T: TextRenderer>(_ renderer: T) {
        self.renderer = renderer
        isEqual = { other in
            guard let other = other as? T else { return false }
            return Self.equal(renderer, other)
        }
    }

    package static func == (lhs: Self, rhs: Self) -> Bool { lhs.isEqual(rhs.renderer) }

    /// Whether the renderer is `Equatable`, which is when `==` can say anything
    /// but "unequal".
    package var isComparable: Bool { renderer is any Equatable }

    /// `a == b` where `T` is `Equatable`, else `false`.
    private static func equal<T>(_ a: T, _ b: T) -> Bool {
        guard let a = a as? any Equatable else { return false }
        return a.isEqual(to: b)
    }
}

extension Equatable {
    /// Whether `other` is this type's and equal to this.
    fileprivate func isEqual(to other: Any) -> Bool {
        guard let other = other as? Self else { return false }
        return self == other
    }
}

extension EnvironmentValues {
    private struct TextRendererKey: EnvironmentKey {
        static var defaultValue: AnyTextRenderer? { nil }
    }

    /// The renderer the texts beneath draw with (``View/textRenderer(_:)``),
    /// or `nil` for their own drawing.
    package var textRenderer: AnyTextRenderer? {
        get { self[TextRendererKey.self] }
        set { self[TextRendererKey.self] = newValue }
    }
}

// MARK: - Drawing a text with one

@MainActor extension Text {
    /// The size this text needs: a text renderer in force says it, asking the
    /// text's own through its proxy unless it knows better; with none, one
    /// environment read and the text's own (`ownSize(proposal:context:)`).
    public func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        // A `scrollTo` search measures a row only to reach the tags in it, and
        // reads no size (`StackNestedSeek.swift`): a text holds no tag, so it
        // wraps nothing for one. Its wrapping was an eighth of a miss over ten
        // thousand rows. Every other measure pays one nil test.
        if let search = ScrollKeyLocate.search(in: context), !search.marksTarget { return .zero }
        guard let renderer = context.environment.textRenderer?.renderer else {
            return ownSize(proposal: proposal, context: context)
        }
        return renderer.sizeThatFits(
            proposal: proposal, text: TextProxy { self.ownSize(proposal: $0, context: context) })
    }

    /// `drawn`, this text's own drawing, redrawn by the renderer in force, or
    /// itself where there is none — one environment read for every text that
    /// has none.
    func renderedThroughRenderer(_ drawn: FrameBuffer, context: RenderContext) -> FrameBuffer {
        guard let renderer = context.environment.textRenderer?.renderer, !context.isMeasuring else { return drawn }
        return redrawn(drawn, by: renderer, context: context)
    }

    /// `drawn` redrawn by `renderer`, animated toward it where its value
    /// changed under an animation, as an animatable modifier's is.
    private func redrawn<R: TextRenderer>(_ drawn: FrameBuffer, by renderer: R, context: RenderContext) -> FrameBuffer {
        let shown = animatedValue(of: renderer, owner: R.self, context: context, isMeasuring: false) ?? renderer
        let layout = layout(of: drawn, context: context)
        let surface = GraphicsContext.Surface(textOf: drawn.width, drawn.height, context: context)
        var graphics = GraphicsContext(surface: surface)
        shown.draw(layout: layout, in: &graphics)
        let extent = surface.extent(including: drawn.width, drawn.height)
        var redrawn = surface.bufferOverPixels(covering: extent)
        // Links and other regions stay where the words were laid out, as do
        // the layers the text floats.
        redrawn.hitTestRegions = drawn.shiftedHitTestRegions(byX: -extent.minX, y: -extent.minY)
        redrawn.overlays = drawn.shiftedOverlays(byX: -extent.minX, y: -extent.minY)
        // A run of cells that animates on its own (a focused link's breath)
        // replays the text's own drawing of them: kept where the renderer drew
        // those cells as the text did, and dropped where it drew them otherwise,
        // or each tick would draw the text back over the renderer's.
        redrawn.animatedCells = drawn.animatedCells.compactMap { run in
            let moved = run.shifted(byX: -extent.minX, y: -extent.minY)
            return Self.drawsAlike(run, in: drawn, moved, in: redrawn) ? moved : nil
        }
        guard extent.minX != 0 || extent.minY != 0 || extent.maxX != drawn.width || extent.maxY != drawn.height
        else { return redrawn }
        // Drawn past the frame: the text floats over its neighbours, laid
        // out where it was, as `.offset` draws a view away from its place.
        return redrawn.drawnDisplaced(
            by: (x: extent.minX, y: extent.minY), footprintWidth: drawn.width, footprintHeight: drawn.height)
    }

    /// Whether `run`'s cells in `a` hold the same characters in the same
    /// styling as `moved`'s, the same run's place in `b`.
    private static func drawsAlike(
        _ run: AnimatedCellRun, in a: FrameBuffer, _ moved: AnimatedCellRun, in b: FrameBuffer
    ) -> Bool {
        func cells(of run: AnimatedCellRun, in buffer: FrameBuffer) -> ArraySlice<(character: Character?, style: SGRState)>? {
            guard buffer.lines.indices.contains(run.offsetY), run.offsetX >= 0 else { return nil }
            let cells = ScreenSelection.styledCells(of: buffer.lines[run.offsetY])
            guard run.offsetX + run.width <= cells.count else { return nil }
            return cells[run.offsetX..<(run.offsetX + run.width)]
        }
        guard let before = cells(of: run, in: a), let after = cells(of: moved, in: b) else { return false }
        return before.elementsEqual(after) { $0 == $1 }
    }
}
