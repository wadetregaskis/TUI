//  🖥️ TUI — A Terminal UI framework for Swift
//  AspectRatioLayout.swift
//
//  SwiftUI's `aspectRatio(_:contentMode:)` as the layout modifier it is: what
//  it offers its content, for any view, not only an image.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

// Measured: `PROBES-1014/aspect-ratio`; past its space: `Tools/SwiftUIProbes/Aspect ratio past its
// space (H-65)/aspect.out`.
/// Offers its content the largest size of a ratio that fits what it is offered
/// (`.fit`), or the smallest that covers it (`.fill`), and takes what the
/// content makes of that — as SwiftUI's does (measured on macOS 15.8):
///
/// - The ratio is width over height in POINTS, as SwiftUI's is; a cell is
///   taller than it is wide (``EnvironmentValues/imageCellAspect``), so a
///   square is twice as many columns as rows at the usual aspect.
/// - With no ratio, the content's own ideal size gives it, in cells.
/// - An axis offered nothing in particular — `.fixedSize()`, a scroll view's
///   scroll axis, a natural-extent probe — is unconstrained: the ratio follows
///   from the other axis, and with neither, the content is asked for its own
///   size, the ratio unapplied.
/// - What does not take its offer keeps its size: a `Text` is offered the
///   shape and wraps to it; a `.frame(width:height:)` is what it says.
///
/// A fill larger than what it is offered is laid out at the fill's size, as
/// SwiftUI's is, and cut to what it was offered about its centre, where a
/// frame of that space would centre it, rather than drawn past it: a terminal
/// has no outside to draw into.
nonisolated struct _AspectRatioView<Content: View>: View {
    let content: Content
    /// Width over height, in points, or `nil` for the content's own.
    let aspectRatio: Double?
    let contentMode: ContentMode

    @MainActor var body: Never {
        fatalError("_AspectRatioView renders via Renderable")
    }
}

@MainActor extension _AspectRatioView {
    /// The ratio in cells — columns over rows — or `nil` where there is none
    /// to keep.
    private func cellRatio(context: RenderContext) -> Double? {
        if let aspectRatio {
            let ratio = aspectRatio * context.environment.imageCellAspect
            return ratio.isFinite && ratio > 0 ? ratio : nil
        }
        let ideal = measureChild(content, proposal: .unspecified, context: context)
        guard ideal.width > 0, ideal.height > 0 else { return nil }
        return Double(ideal.width) / Double(ideal.height)
    }

    /// The size of `ratio` to offer the content, given `width` × `height`
    /// (either `nil` where unconstrained), or `nil` when neither axis says
    /// anything, so the content is asked for its own.
    private func target(width: Int?, height: Int?, ratio: Double) -> (width: Int, height: Int)? {
        // Clamping, and held: a ratio of 10^18 is finite, and asks for more
        // columns than `Int` holds.
        func rows(_ columns: Int) -> Int {
            max(0, Int(clamping: (Double(columns) / ratio).rounded()).heldToStatedLength)
        }
        func columns(_ rows: Int) -> Int {
            max(0, Int(clamping: (Double(rows) * ratio).rounded()).heldToStatedLength)
        }
        let width = width.flatMap { NaturalExtent.isBudget($0) ? nil : $0 }
        let height = height.flatMap { NaturalExtent.isBudget($0) ? nil : $0 }
        switch (width, height) {
        case (nil, nil):
            return nil
        case (let width?, nil):
            return (width, rows(width))
        case (nil, let height?):
            return (columns(height), height)
        case (let width?, let height?):
            let byWidth = rows(width)
            switch contentMode {
            case .fit: return byWidth <= height ? (width, byWidth) : (columns(height), height)
            case .fill: return byWidth >= height ? (width, byWidth) : (columns(height), height)
            }
        }
    }
}

@MainActor extension _AspectRatioView: Layoutable {
    /// An axis proposed nothing is the context's, as the render reads it: a
    /// stack's first pass asks `.unspecified` and then draws the view in its
    /// context, and answered as the bare content there (a colour: filling
    /// both axes), a fitted square under a title made its column as wide as
    /// the screen. An axis offered nothing in particular — a natural-extent
    /// budget in the context, a scroll axis or `.fixedSize()` — stays
    /// unconstrained, and the ratio follows from the other.
    ///
    /// Flexible where the content is and the view fills its offer: the axis
    /// the offer binds. A column deals such a view a share of its height, and
    /// a fitted view whose width binds does not fill the column's height.
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        let context = context.owningImageAspect()
        let offered = (
            width: proposal.width ?? context.availableWidth, height: proposal.height ?? context.availableHeight
        )
        guard let ratio = cellRatio(context: context),
            let target = target(width: offered.width, height: offered.height, ratio: ratio)
        else { return measureChild(content, proposal: proposal, context: context) }
        let child = measureChild(content, proposal: .fixed(target.width, target.height), context: context)
        // What the content makes of the shape: a flexible content takes it (its
        // measure reports only the least it needs), a fixed one keeps its own.
        var width = child.isWidthFlexible ? max(child.width, target.width) : child.width
        var height = child.isHeightFlexible ? max(child.height, target.height) : child.height
        // A fill past what was offered is cut to it, so it takes no more.
        let boundWidth = !NaturalExtent.isBudget(offered.width)
        let boundHeight = !NaturalExtent.isBudget(offered.height)
        if boundWidth { width = min(width, offered.width) }
        if boundHeight { height = min(height, offered.height) }
        return ViewSize(
            width: width, height: height,
            isWidthFlexible: child.isWidthFlexible && boundWidth && width >= offered.width,
            isHeightFlexible: child.isHeightFlexible && boundHeight && height >= offered.height)
    }
}

@MainActor extension _AspectRatioView: Renderable {
    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        let context = context.owningImageAspect()
        let offered = (width: context.availableWidth, height: context.availableHeight)
        guard let ratio = cellRatio(context: context),
            let target = target(width: offered.width, height: offered.height, ratio: ratio)
        else { return TUIView.renderToBuffer(content, context: context) }
        var shaped = context
        shaped.availableWidth = target.width
        shaped.availableHeight = target.height
        guard target.width > offered.width || target.height > offered.height else {
            return TUIView.renderToBuffer(content, context: shaped)
        }
        // A picture fills its space itself (`\.imageContentMode`), cut about
        // its centre, and a view drawn at its own size keeps it: both are
        // drawn in a frame of the space, as they always were. Laid out at the
        // fill's size, a picture would be converted for cells nobody sees.
        if drawsAtItsOwnSize(Content.self) {
            return TUIView.renderToBuffer(
                content.frame(width: target.width, height: target.height)
                    .frame(width: offered.width, height: offered.height),
                context: context)
        }
        // A fill larger than its space: laid out at the fill's size, as
        // SwiftUI lays it out, and cut to the space about its centre, where a
        // frame of that space centres it in SwiftUI (`Tools/SwiftUIProbes/
        // Aspect ratio past its space (H-65)/aspect.out`). Drawn in two
        // frames, it was laid out at the offer (a frame offers its content no
        // more than it was offered) and placed top-leading.
        if shaped.placesChildren, !context.isMeasuring {
            let size = measureChild(content, proposal: .fixed(target.width, target.height), context: shaped)
            let cut = Self.centredCut(of: (size.width, size.height), to: offered)
            shaped = shaped.placingChild(gradient: shaped.gradientFrame, x: -cut.x, y: -cut.y)
        }
        let drawn = TUIView.renderToBuffer(content, context: shaped)
        let cut = Self.centredCut(of: (drawn.width, drawn.height), to: offered)
        return drawn.cells(
            inColumns: cut.x..<(cut.x + min(drawn.width, max(0, offered.width))),
            rows: cut.y..<(cut.y + min(drawn.height, max(0, offered.height))))
    }

    /// Where a `size` larger than `offered` on an axis is cut on it to be
    /// centred: the columns and rows left out before the part kept. Rounded
    /// as a frame places content drawn past its edge
    /// (`offsetDrawingPast(childWidth:in:)`).
    private static func centredCut(
        of size: (width: Int, height: Int), to offered: (width: Int, height: Int)
    ) -> (x: Int, y: Int) {
        (
            x: size.width > offered.width
                ? -HorizontalAlignment.center.offsetDrawingPast(childWidth: size.width, in: max(0, offered.width)) : 0,
            y: size.height > offered.height
                ? -VerticalAlignment.center.offsetDrawingPast(childHeight: size.height, in: max(0, offered.height)) : 0
        )
    }
}

// MARK: - Each Member of a Group

// Measured: `Tools/SwiftUIProbes/Modified groups (GROUP-WRAPPERS)/`.
/// SwiftUI puts a modifier written on a group round each of its members
/// (measured), so the container round the group still lays out, lists or lays
/// out as form rows each member, this modifier on each.
@MainActor extension _AspectRatioView: ContentRewrapping {
    var wrappedContent: Content { content }

    /// A copy of it round `view`, a member of the group it is written on.
    func rewrapping<V: View>(_ view: V) -> any View {
        _AspectRatioView<V>(content: view, aspectRatio: aspectRatio, contentMode: contentMode)
    }
}

/// Hands the members of a group it is written on to the container round it,
/// each inside a copy of it (``ContentRewrapping``).
@MainActor extension _AspectRatioView: ChildViewProvider where Content: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``ContentRewrapping`` wrapper.
@MainActor extension _AspectRatioView: GridRowProviding where Content: GridRowProviding {}
