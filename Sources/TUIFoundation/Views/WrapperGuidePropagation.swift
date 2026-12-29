//  🖥️ TUI — A Terminal UI framework for Swift
//  WrapperGuidePropagation.swift
//
//  An explicit alignment guide travels out through `.frame`, `.border` and
//  `.offset`, each moving it by where it puts its content, as SwiftUI's does
//  (measured, `Tools/SwiftUIProbes/Alignment guides/layout1.out`, case B;
//  decisions SA-L11). `.padding`'s is beside the stacks', in
//  `StackGuidePropagation.swift`.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

// MARK: - Frame

@MainActor extension FlexibleFrameView {
    /// Its content's answer: a frame places its one view, so a guide in it
    /// is the frame's to report, moved by where the frame put it.
    package static var _providesAlignmentGuide: Bool { Content._providesAlignmentGuide }
}

@MainActor extension FlexibleFrameView: AlignmentGuideQuerying {
    // Decisions B-GUIDE-3.
    /// The content's guide, moved by where the frame places the content: by
    /// the content's own guide for the frame's alignment where it set one,
    /// else by the alignment — the placement
    /// `renderToBuffer` makes, past the frame's edge where that is where it
    /// draws the content. Measured on SwiftUI: a one-cell view whose leading
    /// guide is 5 in a ten-wide frame reports 0 aligned `.leading` (it sits at
    /// −5), 9.25 `.center` and 14 `.trailing`.
    ///
    /// The frame was laid out at `dimensions`, and is taken to have been
    /// offered them: what it offers its content is worked out from them as
    /// the render works it out from its offer.
    package func explicitGuide(
        _ query: AlignmentGuideQuery, in dimensions: ViewDimensions, context: RenderContext
    ) -> Double? {
        var contentContext = context
        let offeredNoWidth = isOfferedNoWidth(in: context)
        contentContext.availableWidth = contentTargetWidth(
            availableWidth: dimensions.width, offeredNothing: offeredNoWidth)
        if offeredNoWidth { contentContext = offeringItsIdeal(contentContext) }
        if let height = contentTargetHeight(availableHeight: dimensions.height) {
            contentContext.availableHeight = height
        }
        if minWidth != nil || idealWidth != nil || maxWidth != nil { contentContext.hasExplicitWidth = true }
        if minHeight != nil || idealHeight != nil || maxHeight != nil { contentContext.hasExplicitHeight = true }
        let measured = measureChild(
            content,
            proposal: ProposedViewSize(width: contentContext.availableWidth, height: contentContext.availableHeight),
            context: contentContext)
        let size = (width: measured.width, height: measured.height)
        let x =
            AlignmentGuideRun.horizontalPlacement(
                of: content, size: size, alignment: alignment.horizontal, in: dimensions.width,
                context: contentContext)
            ?? alignment.horizontal.childOffset(childWidth: size.width, in: dimensions.width)
        let y =
            AlignmentGuideRun.verticalPlacement(
                of: content, size: size, alignment: alignment.vertical, in: dimensions.height,
                context: contentContext)
            ?? alignment.vertical.childOffset(childHeight: size.height, in: dimensions.height)
        return query.explicitValue(
            of: content, in: ViewDimensions(width: size.width, height: size.height),
            context: contentContext
        ).map { query.translated($0, by: (x: x, y: y)) }
    }
}

// MARK: - Offset

@MainActor extension OffsetView {
    /// Its content's answer: an offset moves only where its content is
    /// drawn, so the content's guides are the offset view's.
    package static var _providesAlignmentGuide: Bool { Content._providesAlignmentGuide }
}

@MainActor extension OffsetView: AlignmentGuideQuerying {
    /// The content's guide, unmoved: an offset is laid out where its content
    /// is and only draws it elsewhere, so SwiftUI reports the guide from the
    /// layout's place (measured: `.offset(x: 3)` after a leading guide of 5
    /// still reports 5).
    package func explicitGuide(
        _ query: AlignmentGuideQuery, in dimensions: ViewDimensions, context: RenderContext
    ) -> Double? {
        query.explicitValue(of: content, in: dimensions, context: context)
    }
}

// MARK: - Border

@MainActor extension _BorderRings: AlignmentGuideQuerying {
    /// The bordered view's guide, moved in by every ring around it: a line
    /// and the ring's padding on each side (`ring(style:colour:)`).
    ///
    /// SwiftUI strokes its border inside the view, so its guide comes out
    /// unmoved (measured: a leading guide of 5 under `.border(_:width: 2)`
    /// still reports 5); a terminal border takes cells round its content, so
    /// the guide here is moved by those cells, as by a padding.
    package func explicitGuide(
        _ query: AlignmentGuideQuery, in dimensions: ViewDimensions, context: RenderContext
    ) -> Double? {
        query.explicitValue(insideRing: rings.erasedView, in: dimensions, context: context)
    }
}

extension AlignmentGuideQuery {
    // HUNT-DEPTH-2, 2026-12-05.
    /// The guide of what a border's ring `ring` holds — the next ring in, or the
    /// bordered view — moved by where the ring puts it. `ring` is the value an
    /// erased ring holds, a ``ContainerView`` drawn at `context`'s identity, as an
    /// `AnyView` draws its content: one environment application deeper
    /// (`AnyView.contentContext`). Asked at the `AnyView`'s own depth, as it was,
    /// the bordered view was laid out for the query a depth shallower than it is
    /// drawn, a depth for each ring, and its slots and erased types noted where
    /// the drawing does not note them (a custom layout
    /// in a border, whose subviews the query measures).
    @MainActor
    fileprivate func explicitValue(
        insideRing ring: any View, in dimensions: ViewDimensions, context: RenderContext
    ) -> Double? {
        guard let holder = ring as? BorderRingQuerying else { return nil }
        var ringContext = context
        ringContext.environmentApplicationDepth += 1
        return holder.contentGuide(self, in: dimensions, context: ringContext)
    }
}

/// A border's ring, asked for the guide of what it holds.
@MainActor
private protocol BorderRingQuerying {
    func contentGuide(
        _ query: AlignmentGuideQuery, in dimensions: ViewDimensions, context: RenderContext
    ) -> Double?
}

@MainActor extension ContainerView: BorderRingQuerying where Footer == EmptyView {
    /// The content's guide, moved by the ring's line and padding, laid out
    /// where `_ContainerViewCore.renderToBuffer(context:)` lays it out: at
    /// the core's identity, then the content's, between the lines and inside
    /// the padding. A next ring in is erased, and opened here.
    fileprivate func contentGuide(
        _ query: AlignmentGuideQuery, in dimensions: ViewDimensions, context: RenderContext
    ) -> Double? {
        guard style.hasBorder, title == nil, footer == nil, !style.scrollsOverflowingBody else { return nil }
        let origin = (x: 1 + padding.leading, y: 1 + padding.top)
        let inner = ViewDimensions(
            width: max(0, dimensions.width - 2 - padding.leading - padding.trailing),
            height: max(0, dimensions.height - 2 - padding.top - padding.bottom))
        var contentContext = context.withChildIdentity(type: Body.self)
            .withChildIdentity(type: Content.self, index: 0)
        contentContext.availableWidth = inner.width
        contentContext.availableHeight = inner.height
        let guide: Double?
        if let erased = content as? AnyView {
            guide = query.explicitValue(insideRing: erased.erasedView, in: inner, context: contentContext)
        } else {
            guide = query.explicitValue(of: content, in: inner, context: contentContext)
        }
        return guide.map { query.translated($0, by: origin) }
    }
}

// MARK: - A Memoised Row

@MainActor extension _MemoizedRow: AlignmentGuideQuerying {
    /// Its row's guide, unmoved: the memo draws its row where it is itself,
    /// at its own identity. Builds the row, which a memo that serves its
    /// buffer does not: asked only by a container that places by a guide the
    /// row's type may hold.
    package func explicitGuide(
        _ query: AlignmentGuideQuery, in dimensions: ViewDimensions, context: RenderContext
    ) -> Double? {
        query.explicitValue(of: memoizedContent, in: dimensions, context: context)
    }
}

// MARK: - Position

@MainActor extension PositionView {
    /// Its content's answer: a positioned view places its one view, so a
    /// guide in it is the positioned view's to report, moved by where it put
    /// the view.
    package static var _providesAlignmentGuide: Bool { Content._providesAlignmentGuide }
}

@MainActor extension PositionView: AlignmentGuideQuerying {
    /// The content's guide, moved by where the position puts the content:
    /// its centre on the point, in the space the position view fills, as
    /// `renderToBuffer` draws it (SwiftUI: `.position(x: 3, y: 0)` puts a
    /// one-point view whose leading guide is 5 at 2.5, and reports 7.5; here
    /// the view is a whole cell at 3, and reports 8).
    package func explicitGuide(
        _ query: AlignmentGuideQuery, in dimensions: ViewDimensions, context: RenderContext
    ) -> Double? {
        let size = measureChild(
            content, proposal: ProposedViewSize(width: dimensions.width, height: dimensions.height), context: context)
        return query.explicitValue(
            of: content, in: ViewDimensions(width: size.width, height: size.height), context: context
        ).map { query.translated($0, by: (x: x - size.width / 2, y: y - size.height / 2)) }
    }
}

// MARK: - Overlay and Background

@MainActor extension OverlayModifier {
    /// Its base's answer: an overlay is laid out at its base's size and
    /// place, so the base's guides are the overlaid view's, as SwiftUI's are.
    package static var _providesAlignmentGuide: Bool { Base._providesAlignmentGuide }
}

@MainActor extension OverlayModifier: AlignmentGuideQuerying {
    /// The base's guide, unmoved: the overlay sits on its base, which is
    /// where the overlaid view is (measured: a leading guide of 5 under an
    /// overlay ten wide still reports 5).
    package func explicitGuide(
        _ query: AlignmentGuideQuery, in dimensions: ViewDimensions, context: RenderContext
    ) -> Double? {
        query.explicitValue(of: base, in: dimensions, context: context)
    }
}

@MainActor extension BackgroundLayerModifier {
    /// Its base's answer, as an overlay's is.
    static var _providesAlignmentGuide: Bool { Base._providesAlignmentGuide }
}

@MainActor extension BackgroundLayerModifier: AlignmentGuideQuerying {
    /// The base's guide, unmoved, as an overlay's.
    func explicitGuide(
        _ query: AlignmentGuideQuery, in dimensions: ViewDimensions, context: RenderContext
    ) -> Double? {
        query.explicitValue(of: base, in: dimensions, context: context)
    }
}
