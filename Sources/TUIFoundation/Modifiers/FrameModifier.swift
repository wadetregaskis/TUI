//  🖥️ TUI — A Terminal UI framework for Swift
//  FrameModifier.swift
//
//  Created by LAYERED.work
//  License: MIT

// MARK: - Frame Dimension

// SwiftUI compatibility guide, §2.1.
/// Represents a frame dimension that can be a fixed value or infinity.
///
/// An integer literal is a fixed value, so SwiftUI's `.frame(maxWidth: 200)`
/// compiles as written — in cells.
public enum FrameDimension: Equatable, Sendable, ExpressibleByIntegerLiteral {
    /// A fixed size in characters/lines.
    case fixed(Int)

    /// Expand to fill all available space.
    case infinity

    /// The special infinity value for frame constraints.
    package static let max: FrameDimension = .infinity

    /// A fixed size of `value` cells.
    public init(integerLiteral value: Int) {
        self = .fixed(value)
    }
}

// MARK: - Flexible Frame View

/// A view that applies flexible frame constraints to its content.
///
/// This view handles min/max constraints and renders content with
/// the appropriate available space.
nonisolated package struct FlexibleFrameView<Content: View>: View {
    // The six constraints are stored one word each — `FrameWord` — rather than
    // as `Int?` / `FrameDimension?`, and declared before the content. An
    // optional word is nine bytes at eight-byte alignment, so each left seven
    // bytes of padding behind it, 41 in `.frame(width:)` over a `Text`, and the
    // per-pass memos key a view by its bytes: padding is whatever the memory
    // held before, so two equal frames could miss each other. The words, then
    // the alignment (48 bytes, word-aligned too), then the content LAST, so
    // no field follows it whatever its size, leaves no gap
    // (`FrameLayoutPaddingTests`), and the wrapper over a `Text` is 200 →
    // 151 bytes. The optional-typed properties below
    // are the API, and `var` so an animation can substitute them — see the
    // `Animatable` conformance.
    private var minWidthWord: Int
    private var idealWidthWord: Int
    private var maxWidthWord: Int
    private var minHeightWord: Int
    private var idealHeightWord: Int
    private var maxHeightWord: Int

    /// The alignment of the content within the frame.
    let alignment: Alignment

    /// The content view to constrain.
    let content: Content

    init(
        content: Content, minWidth: Int? = nil, idealWidth: Int? = nil, maxWidth: FrameDimension? = nil,
        minHeight: Int? = nil, idealHeight: Int? = nil, maxHeight: FrameDimension? = nil,
        alignment: Alignment
    ) {
        self.minWidthWord = FrameWord.pack(minWidth)
        self.idealWidthWord = FrameWord.pack(idealWidth)
        self.maxWidthWord = FrameWord.pack(maxWidth)
        self.minHeightWord = FrameWord.pack(minHeight)
        self.idealHeightWord = FrameWord.pack(idealHeight)
        self.maxHeightWord = FrameWord.pack(maxHeight)
        self.alignment = alignment
        self.content = content
    }

    /// The minimum width in characters, or nil for no minimum.
    nonisolated package var minWidth: Int? {
        get { FrameWord.unpack(minWidthWord) }
        set { minWidthWord = FrameWord.pack(newValue) }
    }

    /// The ideal width in characters, or nil to use intrinsic size.
    nonisolated package var idealWidth: Int? {
        get { FrameWord.unpack(idealWidthWord) }
        set { idealWidthWord = FrameWord.pack(newValue) }
    }

    /// The maximum width constraint, or nil for no maximum.
    nonisolated package var maxWidth: FrameDimension? {
        get { FrameWord.unpackDimension(maxWidthWord) }
        set { maxWidthWord = FrameWord.pack(newValue) }
    }

    /// The minimum height in lines, or nil for no minimum.
    nonisolated package var minHeight: Int? {
        get { FrameWord.unpack(minHeightWord) }
        set { minHeightWord = FrameWord.pack(newValue) }
    }

    /// The ideal height in lines, or nil to use intrinsic size.
    nonisolated package var idealHeight: Int? {
        get { FrameWord.unpack(idealHeightWord) }
        set { idealHeightWord = FrameWord.pack(newValue) }
    }

    /// The maximum height constraint, or nil for no maximum.
    nonisolated package var maxHeight: FrameDimension? {
        get { FrameWord.unpackDimension(maxHeightWord) }
        set { maxHeightWord = FrameWord.pack(newValue) }
    }

    @MainActor package var body: Never {
        fatalError("FlexibleFrameView renders via Renderable")
    }
}

/// A frame constraint in one word: `Int.min` is "none", `Int.min + 1` is
/// `.infinity`, and anything else is the size itself.
///
/// A size is stored held to ``Swift/Int/statedLengthLimit`` either way, which
/// keeps it clear of the two sentinels at `Int.min` and of overflow in the
/// sums that align content in the frame. Every use floors a constraint at
/// zero or takes the larger of it and a size, so a size that far below zero
/// means what zero does.
private enum FrameWord {
    static let none = Int.min
    static let infinity = Int.min + 1

    static func pack(_ size: Int?) -> Int {
        guard let size else { return none }
        return size.heldToStatedLength
    }

    static func pack(_ dimension: FrameDimension?) -> Int {
        switch dimension {
        case nil: none
        case .infinity: infinity
        case .fixed(let size): size.heldToStatedLength
        }
    }

    static func unpack(_ word: Int) -> Int? {
        word == none ? nil : word
    }

    static func unpackDimension(_ word: Int) -> FrameDimension? {
        switch word {
        case none: nil
        case infinity: .infinity
        default: .fixed(word)
        }
    }
}

// MARK: - Equatable Conformance

extension FlexibleFrameView: Equatable where Content: Equatable {
    package static func == (lhs: FlexibleFrameView<Content>, rhs: FlexibleFrameView<Content>) -> Bool {
        guard lhs.content == rhs.content, lhs.minWidth == rhs.minWidth, lhs.idealWidth == rhs.idealWidth,
            lhs.maxWidth == rhs.maxWidth, lhs.minHeight == rhs.minHeight, lhs.idealHeight == rhs.idealHeight,
            lhs.maxHeight == rhs.maxHeight
        else { return false }
        return lhs.alignment == rhs.alignment
    }
}

// MARK: - Renderable

@MainActor extension FlexibleFrameView {
    /// The frame's width constraints, in order (``FlexibleFrameAxis``).
    var widthAxis: FlexibleFrameAxis {
        FlexibleFrameAxis(minimum: minWidth, ideal: idealWidth, maximum: maxWidth)
    }

    /// The frame's height constraints, in order (``FlexibleFrameAxis``).
    var heightAxis: FlexibleFrameAxis {
        FlexibleFrameAxis(minimum: minHeight, ideal: idealHeight, maximum: maxHeight)
    }

    /// The width the content is offered for a given available width: that
    /// width, held to a finite maximum. An ideal width is not read — a frame
    /// offered a width offers its content that width, as SwiftUI's does —
    /// unless the frame was offered no width (`offeredNothing`), when its
    /// content is offered the ideal.
    ///
    /// Shared by ``renderToBuffer(context:)`` and ``sizeThatFits(proposal:context:)``
    /// so the measure and render passes can never disagree about how the
    /// frame constrains its content.
    func contentTargetWidth(availableWidth: Int, offeredNothing: Bool = false) -> Int {
        widthAxis.contentBudget(availableWidth, unspecified: offeredNothing)
    }

    // Measured: `Tools/SwiftUIProbes/Alignment guides/layout1.out`, case D2;
    // `Flexible frames/ideal-placed.out`.
    /// Whether this frame, laid out in `context`, was offered no width though
    /// the context carries one: it is laid out or drawn under `.fixedSize()`,
    /// which asked it its ideal width — SwiftUI's unspecified proposal — and
    /// hands it the width it answered, through nothing that offers it a width
    /// (``EnvironmentValues/offeredNoWidth``: a row passes the unspecified
    /// width on, a column of several does not). Only a frame with an ideal
    /// width tells the two apart: offered nothing it is exactly that ideal,
    /// where offered a width it is its content's (measured). Such a frame offers its content
    /// its ideal, a width, so the flag stops at it — `fixedSizeWidth` too, so
    /// a `List` inside it does not hug.
    func isOfferedNoWidth(in context: RenderContext) -> Bool {
        idealWidth != nil && context.environment.offeredNoWidth
    }

    /// `context` as this frame offers it to its content when it was offered no
    /// width (``isOfferedNoWidth(in:)``): offered its ideal, a width.
    func offeringItsIdeal(_ context: RenderContext) -> RenderContext {
        var offered = context
        offered.environment.fixedSizeWidth = false
        offered.environment.offeredNoWidth = false
        return offered
    }

    /// The frame's width around content `content` wide when it was offered
    /// `offer`, or nothing (``isOfferedNoWidth(in:)``).
    func finalWidth(content: Int, offer: Int, offeredNothing: Bool) -> Int {
        offeredNothing ? widthAxis.extentOfferedNothing(content: content) : widthAxis.extent(content: content, offer: offer)
    }

    /// The height the content is offered for a given available height, or
    /// `nil` to use the content's intrinsic height. Shared by the render and
    /// measure passes (see ``contentTargetWidth(availableWidth:)``).
    ///
    /// - Parameter fills: Whether the frame was offered a height. True when
    ///   rendering — the frame is being given concrete space, which a
    ///   maximum fills up to. False when the caller asked for an IDEAL height
    ///   (no height in the proposal): the content is offered the frame's
    ///   ideal height, or its own where the frame has none, and "as tall as
    ///   I'm given" has no answer when nothing was given, so the honest
    ///   report is the content's own height, flagged flexible. SwiftUI
    ///   resolves an unspecified proposal the same way, and the alternative
    ///   is a lie with visible consequences — inside a `ScrollView`, a frame
    ///   reporting the measure budget as its natural height invents thousands
    ///   of lines of scrollable emptiness under a one-line label.
    func contentTargetHeight(availableHeight: Int, fills: Bool = true) -> Int? {
        let axis = heightAxis
        if fills {
            return axis.maximum == nil ? nil : axis.contentBudget(availableHeight, unspecified: false)
        }
        // A finite maximum still holds a content asked its own height, as it
        // always has; the frame comes out the same, cut to that maximum.
        guard axis.ideal != nil else {
            return axis.finiteMaximum == nil ? nil : axis.contentBudget(availableHeight, unspecified: false)
        }
        return axis.contentBudget(availableHeight, unspecified: true)
    }
}

@MainActor extension FlexibleFrameView: Renderable {
    package func renderToBuffer(context: RenderContext) -> FrameBuffer {
        // Calculate the target width and height based on constraints (the same
        // computation the measure pass uses, see contentTargetWidth/Height).
        let offeredNoWidth = isOfferedNoWidth(in: context)
        let targetWidth = contentTargetWidth(availableWidth: context.availableWidth, offeredNothing: offeredNoWidth)
        let targetHeight = contentTargetHeight(availableHeight: context.availableHeight)

        // Create context for content with constrained width
        var contentContext = context
        contentContext.availableWidth = targetWidth
        if let height = targetHeight {
            contentContext.availableHeight = height
        }
        // Offered no width, this frame offers its content its ideal: a width.
        if offeredNoWidth { contentContext = offeringItsIdeal(contentContext) }

        // Mark that an explicit width constraint was set
        if minWidth != nil || idealWidth != nil || maxWidth != nil {
            contentContext.hasExplicitWidth = true
        }
        // …and the height half, which was missing. `hasExplicitHeight` is the flag
        // by which "child views (like List) know to expand to fill the available
        // height" (see `RenderContext.withAvailableHeight(_:)`), and a
        // `.frame(height:)` is precisely a container giving a height — but only
        // the width half was ever set, so a `Table` inside one hugged its rows and
        // left the rest of the frame blank.
        if minHeight != nil || idealHeight != nil || maxHeight != nil {
            contentContext.hasExplicitHeight = true
        }

        // Content drawn at its own size, larger than the frame (`.fixedSize()`,
        // an image at its natural size): offered that size, so it comes back
        // whole rather than cut to the frame, and placed past the frame's edge
        // by its alignment (`alignBuffer`; decisions B-GUIDE3-1).
        let drawsPast = content.ownSizePastOffer(
            width: contentContext.availableWidth, height: contentContext.availableHeight,
            context: contentContext)
        if let drawsPast {
            contentContext.availableWidth = drawsPast.width
            contentContext.availableHeight = drawsPast.height
        }

        // Where the frame will align the content, for a ramp spanning the frame
        // and the carried geometry origin — worked out only when one of them
        // will be read.
        if contentContext.placesChildren, !context.isMeasuring {
            contentContext = placingContent(in: contentContext, frame: context)
        }

        // Render content
        let buffer = TUIView.renderToBuffer(content, context: contentContext)

        // The frame around the content: raised to a minimum, and grown to
        // what it was offered up to a maximum (``FlexibleFrameAxis``).
        let finalWidth = finalWidth(content: buffer.width, offer: context.availableWidth, offeredNothing: offeredNoWidth)
        let finalHeight = heightAxis.extent(content: buffer.height, offer: context.availableHeight)

        // If size matches buffer, return as-is — unless the content's own
        // guide places it, which it does even in a frame its own size:
        // SwiftUI's 4-wide view whose leading guide is 3 sits 3 cells left of
        // a 4-wide frame (decisions B-GUIDE-3). A static question first, so
        // content whose type carries no guide pays nothing; content that may
        // (a `Subview`, a guide wrapper) is asked for the guide, and comes
        // back as it is unless one applies (``alignBuffer``).
        let fitsAsIs = finalWidth == buffer.width && finalHeight == buffer.height
        if fitsAsIs && !Content._providesAlignmentGuide {
            return buffer
        }

        // Otherwise, align content within the frame — in as much of it as
        // will be drawn.
        return alignBuffer(
            buffer, toWidth: finalWidth, height: finalHeight,
            placedIn: drawnRegion(
                frame: (finalWidth, finalHeight), content: (buffer.width, buffer.height), offer: context,
                offeredNoWidth: offeredNoWidth),
            fitsAsIs: fitsAsIs, drawsPast: drawsPast != nil, contentContext: contentContext)
    }

    /// The part of a `frame`-sized frame that is drawn, which its alignment
    /// places `content` in: the whole frame, unless the frame is larger than
    /// it was offered on an axis — a minimum or a pin past the offer — where
    /// only what the universal clamp keeps (`RenderWalk.renderResolved` cuts a buffer to
    /// its offer, keeping the leading columns and the top rows), and never
    /// less than the content.
    ///
    /// Aligned in the whole frame, content centred in a frame cut to its
    /// offer was drawn past the cut: `Text("Hello world").frame(minWidth: 20)`
    /// in 12 columns drew four blanks and "Hello wo", and the macOS idiom
    /// `.frame(minWidth: 400, minHeight: 300)` on an 80×24 screen drew it 160
    /// columns and 138 rows in, a blank screen. SwiftUI's frame larger than
    /// its space overflows it on both sides, its content still in sight;
    /// this keeps the content in sight. The frame's own size is unchanged — a
    /// caller that reads it before the clamp still gets the full minimum.
    /// Offered no width (``isOfferedNoWidth(in:)``), the frame is its ideal,
    /// and nothing cuts it to the context's width.
    private func drawnRegion(
        frame: (width: Int, height: Int), content: (width: Int, height: Int), offer context: RenderContext,
        offeredNoWidth: Bool
    ) -> (width: Int, height: Int) {
        (
            width: offeredNoWidth ? frame.width : min(frame.width, max(content.width, context.availableWidth)),
            height: min(frame.height, max(content.height, context.availableHeight))
        )
    }

    /// `contentContext` with the content placed where ``alignBuffer`` will put
    /// it: from the content's MEASURED size, which is the rendered one wherever
    /// measure and render agree (a disagreement moves a colour, or costs a
    /// reader's owner one correction — never a wrong drawing). The sizes are
    /// worked out as `renderToBuffer` works them out from the buffer.
    private func placingContent(in contentContext: RenderContext, frame context: RenderContext) -> RenderContext {
        let size = measureChild(
            content,
            proposal: ProposedViewSize(width: contentContext.availableWidth, height: contentContext.availableHeight),
            context: contentContext)
        let offeredNoWidth = isOfferedNoWidth(in: context)
        let finalWidth = finalWidth(content: size.width, offer: context.availableWidth, offeredNothing: offeredNoWidth)
        let finalHeight = heightAxis.extent(content: size.height, offer: context.availableHeight)
        let region = drawnRegion(
            frame: (finalWidth, finalHeight), content: (size.width, size.height), offer: context,
            offeredNoWidth: offeredNoWidth)
        return contentContext.placingChild(
            gradient: contentContext.gradientFrame,
            x: alignment.horizontal.childOffset(childWidth: size.width, in: region.width),
            y: alignment.vertical.childOffset(childHeight: size.height, in: region.height))
    }

    /// Aligns buffer content within the target frame size.
    ///
    /// - Parameters:
    ///   - drawn: The part of the frame that is drawn (``drawnRegion``),
    ///     which the frame's alignment places the content in; a guide places
    ///     it in the whole frame.
    ///   - fitsAsIs: Whether the content is the frame's size already, so that
    ///     it comes back untouched when its own guide places it on neither
    ///     axis.
    ///   - drawsPast: Whether the content is drawn at its own size
    ///     (``DrawsAtItsOwnSize``) and larger than the frame: on an axis it is
    ///     larger along, it is placed by the alignment past the frame's edge,
    ///     as a guide places it, and drawn there.
    private func alignBuffer(
        _ buffer: FrameBuffer, toWidth targetWidth: Int, height targetHeight: Int,
        placedIn drawn: (width: Int, height: Int), fitsAsIs: Bool, drawsPast: Bool = false,
        contentContext: RenderContext
    ) -> FrameBuffer {
        // The content's own explicit `.alignmentGuide`, when it set one. The
        // frame is a fixed region holding one child, so there is no run to
        // merge — the child's guide meets the frame's. The content is placed
        // as a BLOCK (one offset for every line) whatever places it
        // (`placeBuffer`). Content drawn at its own size and larger than the
        // frame is placed by the alignment past the frame's edge, as a guide
        // would place it.
        let contentSize = (width: buffer.width, height: buffer.height)
        let horizontalGuide =
            AlignmentGuideRun.horizontalPlacement(
                of: content, size: contentSize, alignment: alignment.horizontal, in: targetWidth,
                context: contentContext)
            ?? (drawsPast && buffer.width > targetWidth
                ? alignment.horizontal.offsetDrawingPast(childWidth: buffer.width, in: targetWidth) : nil)
        let verticalGuide =
            AlignmentGuideRun.verticalPlacement(
                of: content, size: contentSize, alignment: alignment.vertical, in: targetHeight,
                context: contentContext)
            ?? (drawsPast && buffer.height > targetHeight
                ? alignment.vertical.offsetDrawingPast(childHeight: buffer.height, in: targetHeight) : nil)
        let alignedOffset = alignment.horizontal.childOffset(childWidth: buffer.width, in: drawn.width)
        let verticalOffset =
            verticalGuide ?? alignment.vertical.childOffset(childHeight: buffer.height, in: drawn.height)
        guard horizontalGuide != nil || verticalGuide != nil else {
            if fitsAsIs { return buffer }
            return placeBuffer(
                buffer, toWidth: targetWidth, height: targetHeight, horizontalOffset: alignedOffset,
                verticalOffset: verticalOffset)
        }

        // A guide can put the content partly or wholly outside the frame,
        // where SwiftUI draws it (measured, `Tools/SwiftUIProbes/Alignment
        // guides/guide2.out`): the part the frame holds is drawn in it, the
        // rest past it, at this view's place in the stacking order. A measure
        // pass draws nothing, so it keeps the content inside, at the nearest
        // place, which sizes the same.
        //
        // Only along a placed axis — a guided one, or one content drawn at
        // its own size overhangs (``DrawsAtItsOwnSize``). Other content larger
        // than the frame on an axis its alignment places is handled as it
        // always was — its rows past the frame dropped here, its columns left
        // for a clamp to cut, as a `Text` taller than its frame is cut where
        // SwiftUI's truncates — so the region on that axis is taken to hold
        // all of it (decisions-GUIDE3 B-GUIDE3-1).
        var position = (x: horizontalGuide ?? alignedOffset, y: verticalOffset)
        let region = (
            width: horizontalGuide == nil ? max(targetWidth, position.x + buffer.width) : targetWidth,
            height: verticalGuide == nil ? max(targetHeight, position.y + buffer.height) : targetHeight)
        if buffer.fits(at: position, inWidth: region.width, height: region.height) {
            return placeBuffer(
                buffer, toWidth: targetWidth, height: targetHeight, horizontalOffset: position.x,
                verticalOffset: verticalOffset)
        }
        guard !contentContext.isMeasuring else {
            position.x = min(max(0, position.x), max(0, targetWidth - buffer.width))
            position.y = min(max(0, position.y), max(0, targetHeight - buffer.height))
            return placeBuffer(
                buffer, toWidth: targetWidth, height: targetHeight,
                horizontalOffset: position.x, verticalOffset: position.y)
        }
        // Past the top or bottom edge only: across, the content is placed as
        // it is inside the frame before the rows are split, so the rows drawn
        // past the frame line up with those in it.
        var source = buffer
        if horizontalGuide == nil {
            source = placeBuffer(
                buffer, toWidth: targetWidth, height: buffer.height, horizontalOffset: alignedOffset, verticalOffset: 0)
            position.x = 0
        }
        let placement = source.splitPlacing(
            at: position, inWidth: horizontalGuide == nil ? max(targetWidth, source.width) : targetWidth,
            height: region.height)
        return placeBuffer(
            placement.insideCarryingOverflow, toWidth: targetWidth, height: targetHeight,
            horizontalOffset: placement.insideOrigin.x, verticalOffset: placement.insideOrigin.y)
    }

    // Measured: `Tools/SwiftUIProbes/Ragged text in a larger frame/ragged.out`.
    /// `buffer` placed in a `targetWidth` × `targetHeight` frame `verticalOffset`
    /// rows down, and across as a block `horizontalOffset` columns in — where
    /// a guide or the frame's alignment put it (``alignBuffer``).
    ///
    /// A block, not each line by the alignment on its own width: SwiftUI
    /// places the content of a frame larger than it as one view, and a
    /// multi-line `Text` aligns its lines inside its own width by its
    /// `multilineTextAlignment` (measured: "aaaa" over "bb" in a 10-wide
    /// centred frame starts both lines 3 cells in). Placed line by line, every short line of
    /// a ragged buffer was centred on its own (" bb " under "aaaa"), and the
    /// buffer's layers, which move with the block, no longer lined up with it.
    private func placeBuffer(
        _ buffer: FrameBuffer, toWidth targetWidth: Int, height targetHeight: Int, horizontalOffset: Int,
        verticalOffset: Int
    ) -> FrameBuffer {
        var result: [String] = []
        result.reserveCapacity(targetHeight)
        var blankRow: String?
        let blankWidth = max(0, targetWidth)

        // Track the aligned result's width as we build it — `alignHorizontally`
        // measures each line for its padding decision anyway, so threading that
        // width out lets the final `replacingLines` skip re-measuring every line.
        var resultWidth = 0
        for row in 0..<targetHeight {
            let contentRow = row - verticalOffset
            if contentRow >= 0 && contentRow < buffer.height {
                let line = buffer.lines[contentRow]
                let lineWidth = buffer.knownWidth(ofRow: contentRow, line: line)
                let (aligned, alignedWidth) = alignHorizontally(
                    line, width: lineWidth, toWidth: targetWidth, offset: horizontalOffset)
                result.append(aligned)
                resultWidth = max(resultWidth, alignedWidth)
            } else {
                let blank: String
                if let cached = blankRow {
                    blank = cached
                } else {
                    let created = String(Substring.spaces(blankWidth))
                    blankRow = created
                    blank = created
                }
                result.append(blank)
                resultWidth = max(resultWidth, blankWidth)
            }
        }

        // The content shifted within the frame; carry overlay layers by the
        // same amount, the block's offset. Pass the now-known width so
        // `replacingLines` doesn't re-measure every padded line. When nothing
        // overflowed the frame, every line is exactly `targetWidth` — flag
        // that so the buffer can skip per-line work too.
        return buffer.replacingLines(
            result, width: resultWidth, uniformWidth: resultWidth == targetWidth,
            overlayShiftX: horizontalOffset, overlayShiftY: verticalOffset)
    }

    /// Places a single line of the block, `visibleWidth` cells wide (the
    /// buffer's known width for its row, measured only where it knows none),
    /// `offset` columns into the given width, returning the aligned line and
    /// its visible width — `max(targetWidth, the line's own width)` — so the
    /// caller can total the result width without a second `strippedLength` pass.
    private func alignHorizontally(
        _ line: String, width visibleWidth: Int, toWidth targetWidth: Int, offset: Int
    ) -> (line: String, width: Int) {
        if visibleWidth >= targetWidth {
            return (line, visibleWidth)
        }

        let padding = targetWidth - visibleWidth

        // Build the aligned line in place: reserve `line` plus its padding, then
        // append the leading spaces (if any), the line, and the trailing spaces
        // (if any) as borrowed runs from the shared spaces buffer. Byte-identical
        // to the former `String(repeating:) + line + String(repeating:)` forms,
        // without the per-line spaces temporaries or `+`-chain intermediates. This
        // runs once per line of every `.frame(...)` (e.g. the `modifiers`
        // scenario, two framed-and-padded chains per row).
        // Every line at the block's one offset (`placeBuffer`), a short line's
        // shortfall trailing it.
        let leftPad = min(offset, padding)
        let rightPad = padding - leftPad
        var aligned = ""
        aligned.reserveCapacity(line.utf8.count + padding)
        if leftPad > 0 { aligned += Substring.spaces(leftPad) }
        aligned += line
        if rightPad > 0 { aligned += Substring.spaces(rightPad) }
        return (aligned, targetWidth)
    }
}

// MARK: - Layoutable

@MainActor extension FlexibleFrameView: Layoutable {
    /// Measures the frame, skipping the render-to-measure fallback's double
    /// render for the common fill case.
    ///
    /// `FlexibleFrameView` is `Renderable`, so `measureChild` measured it
    /// through the render-to-measure fallback: render the whole subtree once for
    /// its natural size, then again 8 cells wider to probe width-flexibility
    /// (and the real render then made three passes in total).
    ///
    /// A `maxWidth: .infinity` frame always fills the width it is offered and is
    /// always width-flexible, so its size needs no flexibility probe — a single
    /// content measure (structural when the content is itself `Layoutable`, the
    /// common `VStack`/`HStack`/`Text` case) gives the height, and the width is
    /// the available width — or, asked for its ideal width, its content's. Every
    /// other constraint shape measures analytically
    /// too, by mirroring `renderToBuffer`'s sizing math around one content
    /// measure — see `measureAnalytically(proposal:context:)`.
    package func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        guard hasInfiniteMaxWidth else {
            return measureAnalytically(proposal: proposal, context: context)
        }

        let availableWidth = proposal.width ?? context.availableWidth
        let availableHeight = proposal.height ?? context.availableHeight
        // The ideal-width ask — a nil width under the horizontal probe's mark,
        // ``RenderContext/asksIdealWidth`` — is the width half of what
        // `contentTargetHeight(availableHeight:fills:)` says of heights: "as
        // wide as I'm given" has no answer when nothing was given, so the frame
        // answers with its content, as SwiftUI's does under an unspecified
        // proposal. Anywhere else a nil width means the available width, as it
        // always has in TUI, and the frame fills it.
        let asksIdealWidth = (proposal.width == nil && context.asksIdealWidth) || isOfferedNoWidth(in: context)

        // Measure the content once, in the same context renderToBuffer renders
        // it in (full width, optional fixed height, explicit-width flag), to get
        // the height the frame reports. The width is the available width: the
        // content's `max(_, availableWidth)` bump fills it and the outer clamp
        // caps it there.
        // An `.infinity` maximum only fills a height that was actually proposed
        // (see `contentTargetHeight(availableHeight:fills:)`).
        let fillsHeight = proposal.height != nil
        let targetHeight = contentTargetHeight(availableHeight: availableHeight, fills: fillsHeight)
        // Under the ideal-width ask the content is asked ITS ideal width, or
        // offered the frame's own ideal when it has one.
        let contentProposalWidth = widthAxis.contentProposal(availableWidth, unspecified: asksIdealWidth)
        var contentContext = context
        contentContext.availableWidth = contentProposalWidth ?? availableWidth
        if let targetHeight {
            contentContext.availableHeight = targetHeight
        }
        contentContext.hasExplicitWidth = true
        // As the render path: offered no width, the content is offered the ideal.
        if isOfferedNoWidth(in: context) { contentContext = offeringItsIdeal(contentContext) }
        // As the render path: a height constraint is an explicit height.
        if minHeight != nil || idealHeight != nil || maxHeight != nil {
            contentContext.hasExplicitHeight = true
        }
        let contentSize = measureChild(
            content,
            proposal: ProposedViewSize(width: contentProposalWidth, height: targetHeight),
            context: contentContext)

        // Flexible under the ideal-width ask too — it still fills whatever it
        // is later given — except where the answer is CAPPED: the ladder stops
        // climbing at a flexible answer that reached its budget, and a frame
        // whose content, minimum or ideal is wider than the budget has a real
        // width past it. Content that itself fills whatever it is given has
        // none, and says so.
        var width = availableWidth
        var isWidthFlexible = true
        if asksIdealWidth {
            let wanted = widthAxis.extentOfferedNothing(content: contentSize.width)
            width = max(0, min(wanted, availableWidth))
            isWidthFlexible =
                wanted < availableWidth
                || (idealWidth == nil && (minWidth ?? 0) < availableWidth
                    && contentSize.isWidthFlexible)
        }

        let wantedHeight = heightAxis.extent(
            content: contentSize.height, offer: fillsHeight ? availableHeight : nil)
        let height = min(wantedHeight, availableHeight)

        // The height half of the flexibility report. It used to be
        // unobservable — an `.infinity` maxHeight reported `availableHeight`,
        // so a parent offering more got the same answer whether or not it knew
        // the frame could grow. Now that the report is the content's own
        // height, "can grow" is the only thing distinguishing this from a
        // rigid frame, and the measure/render parity harness reads it.
        return ViewSize(
            width: width, height: height,
            isWidthFlexible: isWidthFlexible,
            isHeightFlexible: heightAxis.isFlexible(
                reported: height, wanted: wantedHeight, contentFlexible: contentSize.isHeightFlexible))
    }

    /// Whether the frame fills its available width (`maxWidth: .infinity`).
    private var hasInfiniteMaxWidth: Bool {
        if case .infinity? = maxWidth { return true }
        return false
    }

    /// An analytic measure for the general constraint shapes (fixed, ideal and
    /// min-only frames): one content *measure* through `measureChild`, with the
    /// frame's own sizing math mirrored from ``renderToBuffer(context:)`` so
    /// the two can never disagree.
    ///
    /// This replaces a render-and-probe measure (render the whole subtree for
    /// its natural size, then again 8 cells wider to detect width growth) that
    /// predated Layoutable-everywhere. Now that every view reports an honest
    /// size *and flexibility* structurally, rendering to measure was only cost:
    /// each `.frame(width:)`/`.frame(height:)` measure was two full subtree
    /// renders, and because ancestors measure a child both in their own
    /// `sizeThatFits` and again in their render pass, nested frames compounded
    /// those renders multiplicatively — the issue #7 layout (two nested framed
    /// columns of interactive rows) fully rendered its Card subtree 15 times
    /// per idle pulse frame.
    ///
    /// Two clamps mirror the render path exactly:
    /// - the *content's* report is capped at the width/height the frame offers
    ///   it, because the universal `renderToBuffer` clamps the content's buffer
    ///   to its available space (a Slider whose track floor exceeds a narrow
    ///   `.frame(width:)` still renders inside it);
    /// - the *frame's* report is capped at its own availability, because the
    ///   same clamp applies to the frame's buffer in its parent (a
    ///   `.frame(width: 20)` squeezed into 12 cells renders 12 wide).
    private func measureAnalytically(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        let availableWidth = proposal.width ?? context.availableWidth
        let availableHeight = proposal.height ?? context.availableHeight
        let (widthAxis, heightAxis) = (self.widthAxis, self.heightAxis)
        if let pinned = pinnedSize(widthAxis, heightAxis, availableWidth, availableHeight, context) { return pinned }

        // Offered no width — the ideal-width ask, ``RenderContext/asksIdealWidth``
        // — the frame offers its content its ideal width, or nothing; and
        // offered no height, its ideal height (see
        // `contentTargetHeight(availableHeight:fills:)`). The same shared
        // helpers renderToBuffer uses.
        let asksIdealWidth = (proposal.width == nil && context.asksIdealWidth) || isOfferedNoWidth(in: context)
        let fillsHeight = proposal.height != nil
        let targetWidth = widthAxis.contentBudget(availableWidth, unspecified: asksIdealWidth)
        let targetHeight = contentTargetHeight(availableHeight: availableHeight, fills: fillsHeight)

        var contentContext = context
        contentContext.availableWidth = targetWidth
        contentContext.availableHeight = targetHeight ?? availableHeight
        if minWidth != nil || idealWidth != nil || maxWidth != nil {
            contentContext.hasExplicitWidth = true
        }
        // As the render path: offered no width, the content is offered the ideal.
        if isOfferedNoWidth(in: context) { contentContext = offeringItsIdeal(contentContext) }
        // As the render path: a height constraint is an explicit height.
        if minHeight != nil || idealHeight != nil || maxHeight != nil {
            contentContext.hasExplicitHeight = true
        }
        let contentSize = measureChild(
            content,
            proposal: ProposedViewSize(
                width: widthAxis.contentProposal(availableWidth, unspecified: asksIdealWidth),
                height: targetHeight),
            context: contentContext)

        // Mirror renderToBuffer's final-size math: the content is capped at
        // what the frame offers it — the universal `renderToBuffer` clamps the
        // content's buffer there — and the frame is sized around it
        // (``FlexibleFrameAxis/extent(content:offer:)``).
        let wantedWidth = finalWidth(
            content: min(contentSize.width, targetWidth), offer: availableWidth, offeredNothing: asksIdealWidth)
        let wantedHeight = heightAxis.extent(
            content: targetHeight.map { min(contentSize.height, $0) } ?? contentSize.height,
            offer: fillsHeight ? availableHeight : nil)

        // The universal render clamp caps the frame's own buffer at its
        // availability, so the report must not exceed it either.
        let width = min(wantedWidth, availableWidth)
        let height = min(wantedHeight, availableHeight)

        // An axis is flexible iff offering more space would grow the rendered
        // frame (``FlexibleFrameAxis/isFlexible(reported:wanted:contentFlexible:)``):
        // a `.frame(width: 20)` in 12 cells reports (12, flexible), one at 20 is
        // rigid, and a `maxWidth: 60` frame in 40 cells still grows.
        return ViewSize(
            width: width,
            height: height,
            isWidthFlexible: widthAxis.isFlexible(
                reported: width, wanted: wantedWidth, contentFlexible: contentSize.isWidthFlexible),
            isHeightFlexible: heightAxis.isFlexible(
                reported: height, wanted: wantedHeight, contentFlexible: contentSize.isHeightFlexible))
    }
}

// MARK: - A frame pinned on both axes

@MainActor extension FlexibleFrameView {
    /// The size of a frame pinned on both axes (`.frame(width:height:)`): its
    /// pins, held to what it is offered, without measuring its content.
    /// ``measureAnalytically(proposal:context:)``'s arithmetic for two pinned
    /// axes reads nothing the content reports (``FlexibleFrameAxis/pinnedExtent``).
    /// `nil` for any other frame, and under a `scrollTo` search's measure
    /// (`ScrollKeyLocate`), which measures to find a view and must reach the
    /// content.
    ///
    /// Not only the content's measure saved. A measure of a live
    /// `TimelineView` declares the clock it reads
    /// (`VolatileReadTracker.recordClockedRead(movingAt:)`), and every measure
    /// memo that contains it declines: a tile launcher's preview, a timeline
    /// in a `.frame(width: 34, height: 8)`, made every tile, and the row and
    /// the stacks above them, measure again at each of its entries, though no
    /// size above the frame could move. The render still draws the content,
    /// and measures it there as it needs.
    fileprivate func pinnedSize(
        _ widthAxis: FlexibleFrameAxis, _ heightAxis: FlexibleFrameAxis, _ availableWidth: Int,
        _ availableHeight: Int, _ context: RenderContext
    ) -> ViewSize? {
        guard let pinnedWidth = widthAxis.pinnedExtent, let pinnedHeight = heightAxis.pinnedExtent,
            ScrollKeyLocate.search(in: context) == nil
        else { return nil }
        let width = min(pinnedWidth, availableWidth)
        let height = min(pinnedHeight, availableHeight)
        return ViewSize(
            width: width, height: height, isWidthFlexible: width < pinnedWidth, isHeightFlexible: height < pinnedHeight)
    }
}

// MARK: - Animating a fixed frame

extension FlexibleFrameView: Animatable {
    /// A **fixed** frame's width and height — what `.frame(width:height:)`
    /// pins — so growing or shrinking a box inside ``withAnimation(_:_:)``
    /// is a resize rather than a jump — except where
    /// ``EnvironmentValues/accessibilityReduceMotion`` is on, where it jumps:
    /// a resize moves what is in it and beside it.
    ///
    /// Only the fixed case. SwiftUI draws the same line by having two types
    /// (`_FrameLayout` is `Animatable`, `_FlexFrameLayout` is not); TUI has
    /// one, so the distinction is made here instead: a dimension is animated
    /// only where the view was built by pinning min, ideal and max to the same
    /// number. A genuinely flexible frame — `maxWidth: .infinity` — has no
    /// number to move between, and nor has a dimension going from
    /// unconstrained to fixed, which therefore snaps: there is no width it was
    /// previously at.
    ///
    /// So each dimension is two numbers: how long it is, and whether it is
    /// pinned, 1 or 0. Between two pinned lengths the second stays 1. On the
    /// way from one that was not, it is something else, and the length is left
    /// at the new one.
    package var animatableData: AnimatablePair<AnimatablePair<Double, Double>, AnimatablePair<Double, Double>> {
        get {
            AnimatablePair(
                Self.pinned(minWidth, idealWidth, maxWidth),
                Self.pinned(minHeight, idealHeight, maxHeight))
        }
        set {
            // Through locals: the six are computed over one-word storage, and
            // three `inout` accesses to `self` at once overlap.
            var (minW, idealW, maxW) = (minWidth, idealWidth, maxWidth)
            var (minH, idealH, maxH) = (minHeight, idealHeight, maxHeight)
            Self.repin(&minW, &idealW, &maxW, to: newValue.first)
            Self.repin(&minH, &idealH, &maxH, to: newValue.second)
            (minWidth, idealWidth, maxWidth) = (minW, idealW, maxW)
            (minHeight, idealHeight, maxHeight) = (minH, idealH, maxH)
        }
    }

    /// The number a dimension is pinned to and 1, or 0 and 0 when it is not
    /// pinned.
    private static func pinned(
        _ min: Int?, _ ideal: Int?, _ max: FrameDimension?
    ) -> AnimatablePair<Double, Double> {
        guard let ideal, min == ideal, max == .fixed(ideal) else { return AnimatablePair(0, 0) }
        return AnimatablePair(Double(ideal), 1)
    }

    /// Moves a pinned dimension between pinned lengths, leaving any other
    /// alone.
    private static func repin(
        _ min: inout Int?, _ ideal: inout Int?, _ max: inout FrameDimension?, to value: AnimatablePair<Double, Double>
    ) {
        guard value.second == 1, value.first >= 0, pinned(min, ideal, max).second == 1 else { return }
        let cells = Int(clamping: value.first.rounded())
        min = cells
        ideal = cells
        max = .fixed(cells)
    }
}

// Owner decision A-D3M-1.
/// Motion: a frame that grows or shrinks moves its content and what is beside
/// it, so under reduce motion it jumps to its end.
@MainActor extension FlexibleFrameView: SpatialAnimatable {}

// MARK: - Seeing Through the Wrapper

/// - Note: Each member gets its OWN frame, which is the measured SwiftUI
///   result rather than the convenient reading:
///   `HStack { Group { Text("AA"); Text("BB") }.frame(width: 80) }` lays the
///   two texts out at exactly the frames writing `.frame(width: 80)` on each
///   member separately produces. A `.frame(maxWidth: .infinity)` on a `Group`
///   therefore gives every member the greed, and they share the slack.
@MainActor extension FlexibleFrameView: ContentRewrapping {
    package var wrappedContent: Content { content }

    package func rewrapping<V: View>(_ view: V) -> any View {
        FlexibleFrameView<V>(
            content: view,
            minWidth: minWidth, idealWidth: idealWidth, maxWidth: maxWidth,
            minHeight: minHeight, idealHeight: idealHeight, maxHeight: maxHeight,
            alignment: alignment)
    }

    // Measured: `Tools/SwiftUIProbes/Layout priority/priority.out`, after-frame.
    /// A frame lays its content out anew, at the size it chooses, so a
    /// priority written inside it is not the frame's, as SwiftUI loses one
    /// under `.frame(minWidth: 0)` (measured): a layout modifier, as padding and a position are.
    package static var _providesLayoutValues: Bool { false }
}

/// Body deliberately empty: `ChildViewProvider` has the whole implementation
/// for a ``SingleContentWrapper``.
@MainActor extension FlexibleFrameView: ChildViewProvider where Content: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``SingleContentWrapper``.
@MainActor extension FlexibleFrameView: GridRowProviding where Content: GridRowProviding {}
