//  🖥️ TUI — A Terminal UI framework for Swift
//  LayerComposite.swift
//
//  A second layer laid out in a base view's frame and composited with it: the
//  shared half of `.overlay`, and of every modifier that draws one more view in
//  another's box.
//
//  Created by LAYERED.work
//  License: MIT

/// A second layer laid out in a base view's frame and composited with it, over
/// it or under it.
enum LayerComposite {
    /// The child identity a layer drawn over (or under) a base renders at.
    ///
    /// The base renders at the modifier's own identity; the layer under an identity
    /// of its OWN. Rendered through the same context, the two subtrees bind their
    /// `@State` under one `StateKey(identity, propertyIndex)`: same-typed properties
    /// silently share a box, and differently-typed ones make `storage(for:default:)`
    /// swap the box every frame, which resets BOTH sides to their defaults forever.
    /// A badge, a focus ring or a loading veil over a stateful card is an ordinary
    /// `.overlay()`, and any of them holding state corrupted the view underneath.
    ///
    /// Index 1, with the base left where it was: the same shape
    /// `ListRowStyleModifiers` uses for a row's background, and leaving the base at
    /// the parent identity means no existing view's `@State` slot or focus id moves.
    ///
    /// The step is keyed on the MODIFIER's type (`modifierType`), not the layer's:
    /// in `.overlay { Badge() }.overlay { Badge() }` the outer modifier's base is
    /// the inner one, so both render at one identity, and a step keyed on `Badge`
    /// put both badges on one path, sharing state. The outer modifier's type
    /// contains the inner's, so the two steps differ.
    ///
    /// A layer is offered its base's size, a width, though its base may have
    /// been offered none (``EnvironmentValues/offeredNoWidth``): SwiftUI's
    /// overlay proposes its base's size to what it lays over it.
    static func layerContext(_ context: RenderContext, modifierType: Any.Type) -> RenderContext {
        context.withChildIdentity(erasedType: modifierType, index: 1).offeringAWidth()
    }
}

/// Where a layer goes in a base's frame — or why it goes nowhere.
enum LayerPlacement {
    /// The layer, or the base, has nothing at all in it: the base is what
    /// there is to draw.
    case baseOnly
    /// The layer, rendered, and its offset in the base's frame. What of it a
    /// guide put past the base's frame rides among its floating layers, drawn
    /// there (`OverflowingPlacement.insideCarryingOverflow`).
    case placed(FrameBuffer, at: (x: Int, y: Int))
}

extension LayerComposite {
    /// `layer` rendered in `baseBuffer`'s frame and placed in it by `alignment` —
    /// the half an overlay and a background share.
    @MainActor
    static func place<Layer: View>(
        _ layer: Layer, in baseBuffer: FrameBuffer, alignment: Alignment,
        context: RenderContext, modifierType: Any.Type
    ) -> LayerPlacement {
        let overlayContext = layerContext(context, modifierType: modifierType)

        // A base with nothing in it is a view that shows nothing — a body that is
        // an `if` with no `else` — and SwiftUI lays nothing over or under one, as
        // over an `EmptyView`. Drawn alone, a card's background filled the room
        // the message it was for had left.
        //
        // Shortcut a layer with NOTHING in it, likewise — but `isEmpty` only inspects
        // in-flow lines, and a line-empty buffer can still be carrying the
        // whole point of the view. `OffsetView` documents exactly that output:
        // no lines, one `OverlayLayer` holding the offset content, plus its hit
        // regions. Returning the other layer then threw that away — the base
        // side losing the content AND its interactivity, the overlay side
        // losing a `.offset()`-positioned badge entirely. Falling through to
        // `composited(with:at:)` is correct for both: it keeps this buffer's
        // layers and regions and lifts the other's, shifted into place, and it
        // already special-cases a line-empty overlay for exactly this reason.
        if baseBuffer.isEmpty, baseBuffer.overlays.isEmpty, baseBuffer.hitTestRegions.isEmpty {
            return .baseOnly
        }
        if let placement = pulledPlacement(
            layer, in: baseBuffer, alignment: alignment, layerContext: overlayContext, context: context)
        {
            return placement
        }

        // The overlay is laid out IN the base's frame, so it is offered the
        // size the base came back at rather than the whole space this modifier
        // was given. That is SwiftUI's rule, and it is what makes an overlay
        // whose own layout consumes its width — `.overlay { HStack { Spacer();
        // Text("!") } }` — pin to the base's trailing edge instead of to the
        // terminal's, eighty columns away and then clipped off.
        //
        // An axis the base has NO extent on is left alone: a zero-wide frame
        // draws nothing at all, and a base whose whole payload floats (an
        // `OffsetView`) reaches here with no in-flow lines and a layer.
        var framedContext = overlayContext
        if baseBuffer.width > 0 { framedContext.availableWidth = baseBuffer.width }
        if baseBuffer.height > 0 { framedContext.availableHeight = baseBuffer.height }
        // A layer drawn at its own size, larger than the base (`.fixedSize()`, an
        // image at its natural size): offered that size, so it comes back whole,
        // and placed by the alignment past the base's frame (below; decisions
        // B-GUIDE3-1). Only where the base has a frame on both axes.
        var drawsPast = false
        if baseBuffer.width > 0, baseBuffer.height > 0,
            let own = ownSizePastOffer(
                of: layer, width: framedContext.availableWidth, height: framedContext.availableHeight,
                context: framedContext)
        {
            framedContext.availableWidth = own.width
            framedContext.availableHeight = own.height
            drawsPast = true
        }
        // Where the alignment will put the layer, for a ramp spanning the base and
        // the carried geometry origin — from the layer's MEASURED size, worked out
        // only when one of them will be read. A layer that fills the base (a
        // `GeometryReader`) lands at its origin for every alignment.
        if framedContext.placesChildren, !framedContext.isMeasuring {
            let measured = measureChild(
                layer,
                proposal: ProposedViewSize(width: framedContext.availableWidth, height: framedContext.availableHeight),
                context: framedContext)
            framedContext = framedContext.placingChild(
                gradient: framedContext.gradientFrame,
                x: alignment.horizontal.childOffset(childWidth: measured.width, in: baseBuffer.width),
                y: alignment.vertical.childOffset(childHeight: measured.height, in: baseBuffer.height))
        }
        let overlayBuffer = TUIView.renderToBuffer(layer, context: framedContext)

        if overlayBuffer.isEmpty, overlayBuffer.overlays.isEmpty,
            overlayBuffer.hitTestRegions.isEmpty
        {
            return .baseOnly
        }

        // Calculate horizontal position — from the overlay's own explicit
        // `.alignmentGuide` when it set one, so a badge can hang off the corner
        // it is aligned to rather than sit squarely on it.
        let overlaySize = (width: overlayBuffer.width, height: overlayBuffer.height)
        let horizontalGuide =
            AlignmentGuideRun.horizontalPlacement(
                of: layer, size: overlaySize, alignment: alignment.horizontal, in: baseBuffer.width,
                context: framedContext)
            ?? (drawsPast && overlaySize.width > baseBuffer.width
                ? alignment.horizontal.offsetDrawingPast(childWidth: overlaySize.width, in: baseBuffer.width) : nil)
        let horizontalOffset =
            horizontalGuide ?? alignment.horizontal.childOffset(childWidth: overlaySize.width, in: baseBuffer.width)

        // Calculate vertical position
        let verticalGuide =
            AlignmentGuideRun.verticalPlacement(
                of: layer, size: overlaySize, alignment: alignment.vertical, in: baseBuffer.height,
                context: framedContext)
            ?? (drawsPast && overlaySize.height > baseBuffer.height
                ? alignment.vertical.offsetDrawingPast(childHeight: overlaySize.height, in: baseBuffer.height) : nil)
        let verticalOffset =
            verticalGuide ?? alignment.vertical.childOffset(childHeight: overlaySize.height, in: baseBuffer.height)

        // A guide can put the layer partly or wholly outside the base's frame,
        // where SwiftUI draws it — a badge hung off a corner sits beside its label,
        // not on it (measured, `Tools/SwiftUIProbes/Alignment guides/guide2.out`,
        // `guide5.out`). The part the frame holds is composited into it; the rest is
        // drawn past it, at the layer's place in the stacking order. Only where the
        // base has a frame on both axes (see above for one with none), never on a
        // measure pass, which draws nothing and cuts the layer to the base, and
        // only along a placed axis — a guided one, or one a layer drawn at its own
        // size overhangs (``DrawsAtItsOwnSize``): any other layer larger than its
        // base on an axis its alignment places is cut to the base as it always
        // was (decisions-GUIDE3 B-GUIDE3-1), so the region there holds all of it
        // and the clamp below cuts it.
        let position = (x: horizontalOffset, y: verticalOffset)
        if horizontalGuide != nil || verticalGuide != nil, baseBuffer.width > 0, baseBuffer.height > 0,
            !framedContext.isMeasuring
        {
            let region = (
                width: horizontalGuide == nil ? max(baseBuffer.width, position.x + overlaySize.width) : baseBuffer.width,
                height: verticalGuide == nil
                    ? max(baseBuffer.height, position.y + overlaySize.height) : baseBuffer.height)
            if !overlayBuffer.fits(at: position, inWidth: region.width, height: region.height) {
                let placement = overlayBuffer.splitPlacing(at: position, inWidth: region.width, height: region.height)
                return .placed(placement.insideCarryingOverflow, at: placement.insideOrigin)
            }
        }
        return .placed(overlayBuffer, at: position)
    }

    // SCROLL-FIT design 1b, the parallel shape's secondary.
    /// `layer` placed over or under a base that drew only a band of itself — a
    /// pulled lazy stack in scroll content — or `nil` for any other base.
    ///
    /// The layer is laid out against the whole content, as SwiftUI lays it out
    /// against the whole stack: offered the content's width and its (estimated)
    /// height, placed there by `alignment`, and only what of it the band holds is
    /// drawn, at its line in the band. So `.overlay(alignment: .bottom) { badge }`
    /// sits under the content's last row, not at the foot of every screen of it,
    /// and a layer the band misses draws nothing. A layer as tall as the content
    /// — a colour, a shape, anything that fills the space it is offered — is
    /// drawn the band's height, at its top: what it draws over the band is what
    /// it draws over any band of it, a fill being the same all down.
    @MainActor
    private static func pulledPlacement<Layer: View>(
        _ layer: Layer, in baseBuffer: FrameBuffer, alignment: Alignment, layerContext: RenderContext,
        context: RenderContext
    ) -> LayerPlacement? {
        guard !context.isMeasuring, baseBuffer.width > 0, baseBuffer.height > 0,
            let window = context.environment.scrollContentWindow, window.isAtOrigin(context.identity),
            let reply = window.reply, let origin = reply.sliceOriginY, let total = reply.sliceTotalHeight,
            total > baseBuffer.height
        else { return nil }
        var framed = layerContext
        framed.availableWidth = baseBuffer.width
        framed.availableHeight = total
        let size = measureChild(layer, proposal: ProposedViewSize(width: baseBuffer.width, height: total), context: framed)
        let fills = size.height >= total
        let height = fills ? baseBuffer.height : size.height
        let top = fills ? 0 : alignment.vertical.childOffset(childHeight: size.height, in: total) - origin
        guard top < baseBuffer.height, top + height > 0 else { return .baseOnly }
        framed.availableHeight = height
        let buffer = TUIView.renderToBuffer(layer, context: framed)
        guard !buffer.isEmpty || !buffer.overlays.isEmpty || !buffer.hitTestRegions.isEmpty else { return .baseOnly }
        let x = alignment.horizontal.childOffset(childWidth: buffer.width, in: baseBuffer.width)
        // What of it lies above the band is cut here; what lies below, by the
        // clamp to the base's box the composite makes.
        guard top < 0 else { return .placed(buffer, at: (x, top)) }
        return .placed(buffer.lines(in: -top..<buffer.height), at: (x, 0))
    }

    /// `composite` cut back to `baseBuffer`'s box.
    ///
    /// `composited` grows to fit a layer that reaches past the base, and a layer
    /// that resizes what it is laid over or under is a `ZStack` — the one thing
    /// `.overlay` and `.background` are not. Cut back to the base's box with the
    /// clamp every container already uses on content that came back larger than
    /// the space it was given; it keeps the free-floating layers (a badge
    /// `.offset()` off the corner still hangs there) and trims the in-flow hit and
    /// opacity regions to what survives.
    ///
    /// Per axis, and only where there is a frame to cut to: see `LayerComposite.place` for
    /// the base that has no in-flow lines.
    private static func clampedToBase(_ composite: FrameBuffer, _ baseBuffer: FrameBuffer) -> FrameBuffer {
        composite.clamped(
            toWidth: baseBuffer.width > 0 ? baseBuffer.width : composite.width,
            height: baseBuffer.height > 0 ? baseBuffer.height : composite.height)
    }

    /// The wake token for runs a layer shows the field of.
    ///
    /// Asked under the modifier's type as well as its identity, the key
    /// `AnimationStore` gives a modifier's animations: the base renders at this
    /// identity, so `.overlay { A }.overlay { B }` puts two overlays at one path,
    /// and a wake is kept per token. Under the path alone the outer's request
    /// replaced the inner's, and the inner's label held its field between the
    /// outer run's steps. The outer's `Base` holds the inner's type, so the two
    /// are never one type — unless each one's base is an `AnyView`, which draws
    /// its content at its own identity too. The type is spelled by its metadata
    /// pointer, which no two types share, not by a hash of it, which two could.
    private static func wakeToken(_ prefix: String, context: RenderContext, modifierType: Any.Type) -> String {
        "\(prefix)-\(context.identity.path)-\(UInt(bitPattern: ObjectIdentifier(modifierType)))"
    }

    /// `layer` laid out in `baseBuffer`'s frame, by `alignment`, and composited
    /// over it, cut back to the base's box.
    ///
    /// - Parameters:
    ///   - layer: The view to lay over the base.
    ///   - baseBuffer: The base, already rendered at `context`'s identity.
    ///   - alignment: Where the layer goes in the base's frame.
    ///   - context: The modifier's context.
    ///   - modifierType: The modifier's own type — see ``LayerComposite/layerContext(_:modifierType:)``.
    ///   - blanksCover: Whether the cells the layer leaves clear blank the base's.
    ///     `false`, SwiftUI's rule, unless the caller says otherwise: the base shows
    ///     through the layer's padding, a frame's room, a spacer and the gaps
    ///     between words.
    /// - Returns: The composite, the base's size.
    @MainActor
    static func composite<Layer: View>(
        _ layer: Layer, over baseBuffer: FrameBuffer, alignment: Alignment,
        context: RenderContext, modifierType: Any.Type, blanksCover: Bool = false
    ) -> FrameBuffer {
        let (overlayBuffer, offset): (FrameBuffer, (x: Int, y: Int))
        // Its texts filing their frames over a control (`filingTextFrames(over:)`).
        let filingContext = context.filingTextFrames(over: baseBuffer)
        switch place(layer, in: baseBuffer, alignment: alignment, context: filingContext, modifierType: modifierType) {
        case .baseOnly: return baseBuffer
        case .placed(let buffer, let at): (overlayBuffer, offset) = (buffer, at)
        }
        return compositeDrawn(
            overlayBuffer, at: offset, over: baseBuffer, context: context, modifierType: modifierType, blanksCover: blanksCover)
    }

    /// `overlayBuffer`, already drawn and placed at `offset` in `baseBuffer`'s
    /// frame, composited over the base, cut back to the base's box: the half of
    /// ``LayerComposite/composite(_:over:alignment:context:modifierType:)`` that follows the
    /// placement, for a layer that is not a view.
    ///
    /// - Parameters:
    ///   - overlayBuffer: The layer, inside the base's frame at `offset`.
    ///   - offset: Where the layer lands in the base's frame.
    ///   - baseBuffer: The base, already rendered at `context`'s identity.
    ///   - context: The modifier's context.
    ///   - modifierType: The modifier's own type — see ``LayerComposite/layerContext(_:modifierType:)``.
    ///   - blanksCover: Whether the cells the layer leaves clear blank the base's.
    ///     One answer for one `modifierType` at one place, since what is kept of the
    ///     composite is not told it.
    /// - Returns: The composite, the base's size.
    @MainActor
    static func compositeDrawn(
        _ overlayBuffer: FrameBuffer, at offset: (x: Int, y: Int), over baseBuffer: FrameBuffer,
        context: RenderContext, modifierType: Any.Type, blanksCover: Bool = true
    ) -> FrameBuffer {
        let composite = CompositeEnvironment(context.environment).withRowReuse(context: context, ownerType: modifierType)
        // Served from the last frame while a timeline is live, when nothing it is made of moved.
        var kept = KeptLayerComposite(.over, layer: overlayBuffer, at: offset, base: baseBuffer, composite, context, modifierType)
        if let served = kept?.served() { return served }
        // Composite the overlay onto the base, asking for a render at each step of a
        // run of the base whose field the overlay shows and whose frames turn it: the
        // composite punches the run there.
        //
        // Only where the layer draws, on a base with a frame on both axes. On one
        // without, there is nothing beneath on that axis, and the layer's own size,
        // blanks and all, is the composite's.
        let showsBase = !blanksCover && baseBuffer.width > 0 && baseBuffer.height > 0
        let showingThrough = baseBuffer.runsShowingThrough(overlayBuffer, at: offset, whereItDraws: showsBase)
        if !showingThrough.isEmpty {
            context.requestWake(
                token: wakeToken("overlay-base-run", context: context, modifierType: modifierType),
                forNextStepOf: showingThrough.map { ($0.clock, $0.frameTicks) })
        }
        // What the layer draws past the base's frame rides among its floating
        // layers, lifted after the base's: over whatever the base floats past it.
        let result = clampedToBase(
            showsBase
                ? baseBuffer.composited(withDrawnCellsOf: overlayBuffer, at: offset, in: composite)
                : baseBuffer.compositedCarryingClaimsOverNothing(with: overlayBuffer, at: offset, in: composite),
            baseBuffer)
        kept?.keep(result, askedForAWake: !showingThrough.isEmpty)
        return result
    }

    /// `layer` laid out in `baseBuffer`'s frame, by `alignment`, with the base
    /// composited over it, cut back to the base's box.
    ///
    /// "Behind" is exact here because compositing keeps two statements per cell:
    /// a base cell that names no field of its own keeps the layer's field under
    /// it, so `.background { Color.red }` colours every cell the base does not
    /// colour itself, translucent fields included. What a cell cannot hold is two
    /// glyphs, so a background GLYPH under any cell the base draws is covered. One
    /// under a cell the base leaves clear — its padding, a spacer, the gap between
    /// words — shows, as under a `ZStack`'s later child.
    ///
    /// - Parameters:
    ///   - layer: The view to lay under the base.
    ///   - baseBuffer: The base, already rendered at `context`'s identity.
    ///   - alignment: Where the layer goes in the base's frame.
    ///   - context: The modifier's context.
    ///   - modifierType: The modifier's own type — see ``LayerComposite/layerContext(_:modifierType:)``.
    /// - Returns: The composite, the base's size.
    @MainActor
    static func composite<Layer: View>(
        _ layer: Layer, under baseBuffer: FrameBuffer, alignment: Alignment,
        context: RenderContext, modifierType: Any.Type
    ) -> FrameBuffer {
        let (layerBuffer, offset): (FrameBuffer, (x: Int, y: Int))
        switch place(layer, in: baseBuffer, alignment: alignment, context: context, modifierType: modifierType) {
        case .baseOnly: return baseBuffer
        case .placed(let buffer, let at): (layerBuffer, offset) = (buffer, at)
        }
        return compositeDrawn(layerBuffer, at: offset, under: baseBuffer, context: context, modifierType: modifierType)
    }

    /// `layerBuffer`, already drawn and placed at `offset` in `baseBuffer`'s frame,
    /// with the base composited over it, cut back to the base's box: the half of
    /// ``LayerComposite/composite(_:under:alignment:context:modifierType:)`` that follows the
    /// placement, for a layer that is not a view.
    ///
    /// What the layer draws past the base's frame rides among its floating layers
    /// (`OverflowingPlacement.insideCarryingOverflow`), and `offset` is where the
    /// part inside the frame lands.
    ///
    /// - Parameters:
    ///   - layerBuffer: The layer, inside the base's frame at `offset`.
    ///   - offset: Where the layer lands in the base's frame.
    ///   - baseBuffer: The base, already rendered at `context`'s identity.
    ///   - context: The modifier's context.
    ///   - modifierType: The modifier's own type — see ``LayerComposite/layerContext(_:modifierType:)``.
    /// - Returns: The composite, the base's size.
    @MainActor
    static func compositeDrawn(
        _ layerBuffer: FrameBuffer, at offset: (x: Int, y: Int), under baseBuffer: FrameBuffer,
        context: RenderContext, modifierType: Any.Type
    ) -> FrameBuffer {
        // `_ZStackCore`'s sequence for two children: a blank canvas the base's
        // size, the layer onto it at its offset, then the base over both — asking
        // for a render at each step of a run of the layer whose field the base
        // shows and whose frames turn it.
        let composite = CompositeEnvironment(context.environment).withRowReuse(context: context, ownerType: modifierType)
        // Served from the last frame while a timeline is live, when nothing it is made of moved.
        var kept = KeptLayerComposite(.under, layer: layerBuffer, at: offset, base: baseBuffer, composite, context, modifierType)
        if let served = kept?.served() { return served }
        var result = FrameBuffer(emptyWithWidth: baseBuffer.width, height: baseBuffer.height)
        // What the layer draws past the base's frame rides among its floating
        // layers, lifted before the base's: under whatever the base floats past
        // it, and cut under the base's cells as the base lands.
        result.compositeCarryingClaimsOverNothing(with: layerBuffer, at: offset, in: composite)
        let showingThrough = result.runsShowingThrough(baseBuffer, at: (x: 0, y: 0), whereItDraws: true)
        if !showingThrough.isEmpty {
            context.requestWake(
                token: wakeToken("background-layer-run", context: context, modifierType: modifierType),
                forNextStepOf: showingThrough.map { ($0.clock, $0.frameTicks) })
        }
        result.composite(drawnCellsOf: baseBuffer, at: (x: 0, y: 0), in: composite)
        let clamped = clampedToBase(result, baseBuffer)
        kept?.keep(clamped, askedForAWake: !showingThrough.isEmpty)
        return clamped
    }

    /// The size of a base with `layer` laid in its frame: the base's, flexibility
    /// and all, except on an axis the base has no extent on.
    ///
    /// The layer is laid out inside the base and ``LayerComposite/composite(_:over:alignment:context:modifierType:)``
    /// cuts the composite back to it, so on an axis the base spans the layer cannot
    /// contribute a cell.
    ///
    /// - Parameters:
    ///   - layer: The view laid in the base's frame.
    ///   - baseSize: The base's measured size.
    ///   - proposal: The proposal the base was measured with.
    ///   - context: The modifier's context.
    ///   - modifierType: The modifier's own type — see ``LayerComposite/layerContext(_:modifierType:)``.
    /// - Returns: The modifier's size.
    @MainActor
    static func size<Layer: View>(
        _ layer: Layer, baseSize: ViewSize, proposal: ProposedViewSize,
        context: RenderContext, modifierType: Any.Type
    ) -> ViewSize {
        // Returned whole — `isNaturalSize` included, which this is entitled to
        // pass on because the answer IS the base's answer and consumes no other
        // measurement. The overlay is not measured at all here: it cannot move
        // the result, and a badge over a card is a subtree walked once per
        // enclosing measure pass for nothing.
        if baseSize.width > 0, baseSize.height > 0 { return baseSize }

        // No frame at all: nothing for the layer to be laid in, whether the base
        // draws nothing or only floats (see ``LayerComposite/place(_:in:alignment:context:modifierType:)``).
        if baseSize.width <= 0, baseSize.height <= 0 { return baseSize }

        // No frame on one axis, so on that axis the overlay is what
        // there is to draw — the measure half of the escape in
        // ``LayerComposite/composite(_:over:alignment:context:modifierType:)``, and it has to
        // agree with them.
        //
        // The same child identity the render uses, or the two passes resolve
        // different `@State` and measure a different view than they draw; and
        // the same frame on the axis that has one, or they disagree about how
        // much room the overlay was offered.
        var overlayContext = layerContext(context, modifierType: modifierType)
        var overlayProposal = proposal
        if baseSize.width > 0 {
            overlayContext.availableWidth = baseSize.width
            overlayProposal.width = baseSize.width
        }
        if baseSize.height > 0 {
            overlayContext.availableHeight = baseSize.height
            overlayProposal.height = baseSize.height
        }
        let overlaySize = measureChild(
            layer, proposal: overlayProposal, context: overlayContext)
        return ViewSize(
            width: baseSize.width > 0 ? baseSize.width : overlaySize.width,
            height: baseSize.height > 0 ? baseSize.height : overlaySize.height,
            isWidthFlexible: baseSize.width > 0
                ? baseSize.isWidthFlexible : overlaySize.isWidthFlexible,
            isHeightFlexible: baseSize.height > 0
                ? baseSize.isHeightFlexible : overlaySize.isHeightFlexible)
    }
}
