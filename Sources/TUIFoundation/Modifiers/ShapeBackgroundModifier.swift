//  🖥️ TUI — A Terminal UI framework for Swift
//  ShapeBackgroundModifier.swift
//
//  A shape filled behind a view: `background(_:in:fillStyle:)`, whose rounded
//  corners and caps show through the view's blank cells.
//
//  Created by Wade Tregaskis
//  License: MIT

#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import TUICore
import TUIView

/// ``View/background(_:in:fillStyle:)``'s view: the shape filled, laid in the
/// view's frame and drawn behind it as ``View/background(alignment:content:)``
/// draws any view — with one difference, which is what makes a shape behind
/// padded text look like the shape.
///
/// Behind a view, a background's GLYPH shows only where the view draws no cell,
/// and padding is cells: blank ones. A capsule behind `Text("Tag").padding(.horizontal,
/// 1)` would lose its caps `▐ ▌` under the padding, and a rounded rectangle its
/// quadrant corners. So where the shape's fill draws a glyph — a cap, a quadrant
/// corner, a half block — and the view's cell there shows nothing — a space with
/// no field, no reverse and no line drawn across it — the view's cell is claimed
/// at a field of 0: the compositor's "nothing at all", which leaves the shape's
/// cell as it was. Everywhere else the view is in front, as behind any
/// background; a cell the fill paints whole is field, which shows through a
/// blank cell anyway. A shape covering whole cells (a rectangle) claims nothing.
///
/// The glyphs are the fill's own, drawn as it will draw them, not read off the
/// path's coverage: the box tier cuts a quadrant from every rounded corner
/// however small its radius, and a radius of a quarter column covers its corner
/// cell whole.
nonisolated struct _ShapeBackground<Content: View, S: Shape, Style: ShapeStyle>: View {
    let content: Content
    let shape: S
    let style: Style
    let fillStyle: FillStyle

    @MainActor var body: Never { fatalError("_ShapeBackground renders via Renderable") }
}

@MainActor extension _ShapeBackground: Renderable {
    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        var base = TUIView.renderToBuffer(content, context: context.raisingBackgroundProminence(under: style))
        if base.width > 0, base.height > 0 {
            if ColorDepth.current != .noColor, !context.isMeasuring,
                context.environment.scrollContentWindow == nil, !context.placesChildren,
                !(base.isEmpty && base.overlays.isEmpty && base.hitTestRegions.isEmpty),
                // A rectangle is not the core's to draw: it fills as a
                // background style does, frost, blend mode and gradient
                // picture included.
                !_ShapeFill<S, Style>.fillsAsStyle(shape)
            {
                return compositeSingleDraw(under: &base, context: context)
            }
            base.opacityRegions += claims(over: base, context: context)
        }
        return LayerComposite.composite(
            shape.fill(style, style: fillStyle), under: base, alignment: .center, context: context,
            modifierType: Self.self)
    }

    /// Draws the shape fill once, derives blank-cell glyph claims from the
    /// same `ShapeCells`, and composites the already-drawn fill under `base`.
    ///
    /// The fill is the core that `shape.fill(style, style: fillStyle)` would
    /// come to through ``LayerComposite/composite(_:under:alignment:context:modifierType:)``,
    /// and it is drawn as that view's walk would draw it: the shape at the
    /// value its animation has reached, asked of the store under the key the
    /// view has, and the core at the identity the view's bodies give it. So
    /// a corner radius changed under an animation moves here too, and what
    /// the core keeps by its identity (a colour's fade) is the same record
    /// whichever of the two draws it.
    private func compositeSingleDraw(under base: inout FrameBuffer, context: RenderContext) -> FrameBuffer {
        var shapeContext = LayerComposite.layerContext(context, modifierType: Self.self)
        shapeContext.availableWidth = base.width
        shapeContext.availableHeight = base.height
        typealias Fill = _ShapeView<S, Style>
        let fill = Fill(shape: shape, style: style, fillStyle: fillStyle)
        let drawn = Fill._animated(fill, context: shapeContext, isMeasuring: false) ?? fill
        let core = _ShapeCore(shape: drawn.shape, style: style, drawing: .fill(fillStyle))
        let (cells, layerBuffer) = core.renderCellsAndBuffer(
            context: _ShapeFill<S, Style>.coreContext(under: shapeContext))
        base.opacityRegions += base.claimsShowingGlyphs(of: cells)
        if layerBuffer.isEmpty, layerBuffer.overlays.isEmpty, layerBuffer.hitTestRegions.isEmpty {
            return base
        }
        let offset = (
            x: Alignment.center.horizontal.childOffset(childWidth: layerBuffer.width, in: base.width),
            y: Alignment.center.vertical.childOffset(childHeight: layerBuffer.height, in: base.height))
        return LayerComposite.compositeDrawn(layerBuffer, at: offset, under: base, context: context, modifierType: Self.self)
    }

    /// The claims that let the fill's glyphs show through `base`'s blank
    /// cells: one wherever the fill draws a glyph over a cell of `base` that
    /// shows nothing.
    private func claims(over base: FrameBuffer, context: RenderContext) -> [OpacityRegion] {
        let (columns, rows) = (base.width, base.height)
        let environment = context.environment
        let aspect = environment.imageCellAspect
        let drawn = ShapeDrawing.resolved(of: shape, as: .fill(fillStyle), in: context, columns: columns, rows: rows)
        let painter = ShapePainter(
            paint: style._paint(in: environment).unshadowed,
            extent: context.gradientFrame ?? GradientFrame(width: columns, height: rows),
            aspect: aspect, palette: environment.palette)
        // In colour: with none, a field is a block glyph, and the view's blank
        // cells have always covered those.
        let cells = ShapeCells.drawing(
            drawn.shape, as: drawn.drawing, frame: ShapeFrame(columns: columns, rows: rows, aspect: aspect),
            painter: painter, monochrome: false, blocks: BlockElementDrawing(environment),
            spellsASCII: context.textSpelling.isASCII)
        return base.claimsShowingGlyphs(of: cells)
    }
}

@MainActor extension _ShapeBackground: Layoutable {
    /// The view's size: the shape is laid in it.
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: context.raisingBackgroundProminence(under: style))
    }
}

// MARK: - Each Member of a Group

// Measured: `Tools/SwiftUIProbes/Modified groups (GROUP-WRAPPERS)/`.
/// SwiftUI puts a modifier written on a group round each of its members
/// (measured), so the container round the group still lays out, lists or lays
/// out as form rows each member, this modifier on each.
@MainActor extension _ShapeBackground: ContentRewrapping {
    var wrappedContent: Content { content }

    /// A copy of it round `view`, a member of the group it is written on.
    func rewrapping<V: View>(_ view: V) -> any View {
        _ShapeBackground<V, S, Style>(content: view, shape: shape, style: style, fillStyle: fillStyle)
    }
}

/// Hands the members of a group it is written on to the container round it,
/// each inside a copy of it (``ContentRewrapping``).
@MainActor extension _ShapeBackground: ChildViewProvider where Content: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``ContentRewrapping`` wrapper.
@MainActor extension _ShapeBackground: GridRowProviding where Content: GridRowProviding {}
