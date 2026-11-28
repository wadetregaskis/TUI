//  🖥️ TUI — A Terminal UI framework for Swift
//  VStack.swift
//
//  Created by LAYERED.work
//  License: MIT

// MARK: - VStack

/// A view that arranges its children vertically.
///
/// `VStack` stacks its child views on top of each other, from top to bottom.
/// This corresponds to the default behavior in a terminal.
///
/// # Example
///
/// ```swift
/// VStack {
///     Text("Line 1")
///     Text("Line 2")
///     Text("Line 3")
/// }
/// ```
///
/// # Alignment
///
/// ```swift
/// VStack(alignment: .center) {
///     Text("Short")
///     Text("Longer text")
/// }
/// ```
nonisolated public struct VStack<Content: View>: View {
    /// The horizontal alignment of the children.
    public let alignment: HorizontalAlignment

    /// The vertical spacing between children.
    public let spacing: Int

    /// The content of the stack.
    public let content: Content

    /// Creates a vertical stack with the specified options.
    ///
    /// - Parameters:
    ///   - alignment: The horizontal alignment of children (default: .center, like SwiftUI).
    ///   - spacing: The blank lines between children, or `nil` (the default)
    ///     for what views prefer between them: none, the vertical half of
    ///     ``ViewSpacing``.
    ///     A negative spacing overlaps neighbours, the later on top, as in
    ///     SwiftUI; it pulls a child back no further than the start of the
    ///     stack (a deliberate deviation, L21: SwiftUI moves it past the
    ///     stack's edge).
    ///   - content: A ViewBuilder that defines the children.
    public init(
        alignment: HorizontalAlignment = .center,
        spacing: Int? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.alignment = alignment
        self.spacing = spacing?.heldToStatedLength ?? ViewSpacing().distance(to: ViewSpacing(), along: .vertical)
        self.content = content()
    }

    @MainActor public var body: some View {
        _VStackCore(alignment: alignment, spacing: spacing, overflow: .clip, content: content)
    }
}

// MARK: - Internal VStack Core

/// Internal view that handles the actual rendering of both ``VStack`` and
/// ``LazyVStack``. The two differ only in their ``StackOverflow`` policy:
/// `VStack` is `.clip` (distribute + clip trailing rows at the cell),
/// `LazyVStack` is `.window` (append whole rows while they fit `availableHeight`,
/// stopping at the first that won't).
nonisolated package struct _VStackCore<Content: View>: View, Renderable, Layoutable {
    // The one-byte `overflow` after the content, not before it: before, it
    // left seven undefined bytes ahead of the word-aligned content, which the
    // per-pass memos' value hash read then and must skip now; with none, the
    // core is hashed as plain words (`ContainerLayoutPaddingTests`).
    let alignment: HorizontalAlignment
    let spacing: Int
    let content: Content
    /// Trailing-overflow behaviour: `.clip` (eager `VStack`) or `.window`
    /// (lazy `LazyVStack`).
    let overflow: StackOverflow
    /// Whether a lazy stack pins its sections' headers and footers to a scroll
    /// view's edges (`pinnedViews:`). Two flags rather than the option set,
    /// whose four-byte alignment would leave a gap after a content of odd size.
    let pinsSectionHeaders: Bool
    let pinsSectionFooters: Bool
    /// Whether this lazy stack prices its rows by a sample and bands them
    /// however few there are, as one past the threshold does
    /// (``estimatesRows(count:context:)``): a section's loop in a lazy stack
    /// whose sections' rows together pass it (`ForEach.windowedColumn`).
    let estimatesWhateverItsCount: Bool

    package init(
        alignment: HorizontalAlignment, spacing: Int, overflow: StackOverflow,
        pinnedViews: PinnedScrollableViews = [], estimatesWhateverItsCount: Bool = false, content: Content
    ) {
        self.alignment = alignment
        self.spacing = spacing
        self.content = content
        self.overflow = overflow
        self.pinsSectionHeaders = pinnedViews.contains(.sectionHeaders)
        self.pinsSectionFooters = pinnedViews.contains(.sectionFooters)
        self.estimatesWhateverItsCount = estimatesWhateverItsCount
    }

    @MainActor package var body: Never {
        fatalError("_VStackCore renders via Renderable")
    }

    /// Measures the VStack without rendering.
    @MainActor package func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        // A lazy stack of a header and a long loop, drawn as a column of
        // several (`ImplicitColumnWindowing.swift`).
        if let several = lazyColumnOfSeveral(context: context) {
            return measureChild(several.column, proposal: proposal, context: several.context)
        }
        // A `scrollTo` searching below the rows of a stack above
        // (`StackNestedSeek.swift`) asks this one only whether the key lies
        // among or below its rows.
        if let search = ScrollKeyLocate.search(in: context), !search.marksTarget {
            return locateSizeThatFits(search, proposal: proposal, context: context)
        }
        let context = context.publishingContainerAxis(.vertical, passesNoWidthOn: isStaticallyOneView(Content.self))
        switch overflow {
        case .clip: return clipSizeThatFits(proposal: proposal, context: context)
        case .window: return windowSizeThatFits(proposal: proposal, context: withPinnedSectionScope(context))
        }
    }

    /// `.clip` size: analytic sum-and-clamp. Sums child heights, takes the widest
    /// child for the width, and clamps both to the constraint so the column never
    /// over-reports the space it was given.
    ///
    /// Asked only whether it overflows (`RenderContext.asksOverflow`), it may
    /// stop once its rows pass the budget: `overflowProbeSizeThatFits`, which
    /// asks this walk with a `stop` — the one walk, so a column that never
    /// reaches it answers from the rows it measured, as it does unasked.
    @MainActor func clipSizeThatFits(proposal: ProposedViewSize, context: RenderContext, stoppingAt stop: Int? = nil) -> ViewSize {
        if context.asksOverflow { return overflowProbeSizeThatFits(proposal: proposal, context: context) }
        // A view that has left takes no room (`StackGlide`).
        let children = stackChildren(of: content, context: context).laidOut
        guard !children.isEmpty else { return ViewSize.fixed(0, 0) }

        var totalHeight = 0
        var maxWidth = 0
        var hasFlexibleHeight = false
        var hasFlexibleWidth = false
        // Sized as the render sizes them, so a guide resolved here lands where
        // the render puts it: a spacer has no visual box, so it contributes
        // nothing (`renderClip` gives it no buffer either).
        //
        // Built only when a guide will ask for it. The test below already gates
        // the READ on `anyAlignmentGuide(in: children)`; asking it up here as
        // well means an ordinary column — which is nearly all of them — no
        // longer allocates and fills a tuple array per pass that nothing reads.
        let hasGuides = anyAlignmentGuide(in: children)
        var guideSizes: [(width: Int, height: Int)] = []
        if hasGuides { guideSizes.reserveCapacity(children.count) }

        // A column's size is its children's, so its claim to be natural is
        // theirs — plus the clamp below, which is the one place a column reads
        // the budget at all.
        var childrenAreNatural = true
        var tallestChild = 0
        // How many children will occupy a row, which is what `spacing` is
        // charged between — see `totalLinearSpacing(occupiedChildren:spacing:)`.
        // A spacer counts whatever it measures, and that is the one carve-out in
        // the codebase: this routine never distributes, so a spacer's measured
        // height is its MINIMUM (`Spacer.sizeThatFits` reports `minLength ?? 0`)
        // and not the rows the render will hand it. Reading a default spacer as
        // "occupies nothing" would drop one `spacing` from the reported minimum
        // of every column that has one. A negative `spacing` is charged as the
        // column draws it (`LinearGapTally`).
        var gaps = LinearGapTally(spacing: spacing)
        // The scroll views a deal may hand less than they asked, where that can move
        // their width: offered a width, one takes it at any height. Offered none, it
        // answers its ideal, which is the rows it shows and the bar it needs for them.
        var squeezable: [(index: Int, size: ViewSize)] = []
        let widthLimit = proposal.width ?? context.availableWidth
        // Asked for its ideal width — the horizontal probe, through a nil
        // proposal — a column counts its rows as the windowed twin's arms do:
        // a row that came back filling the limit has no width of its own, and
        // counted, it made the column as wide as the ladder's rung
        // (`wholeContentWidth(of:limit:)`).
        let asksIdealWidth = proposal.width == nil && context.asksIdealWidth
        for (index, child) in children.enumerated() {
            let size = child.measure(proposal: proposal, context: context)
            if !size.isNaturalSize { childrenAreNatural = false }
            if child.fillsItsOffer, !child.isSpacer, proposal.width == nil { squeezable.append((index, size)) }
            tallestChild = max(tallestChild, size.height)
            gaps.place(extent: size.height, occupies: child.isSpacer || size.height > 0)
            let width = asksIdealWidth ? wholeContentWidth(of: size, limit: widthLimit) : size.width
            if hasGuides {
                guideSizes.append(
                    child.isSpacer
                        ? (width: 0, height: 0) : (width: width, height: size.height))
            }
            totalHeight += size.height
            maxWidth = max(maxWidth, width)
            if child.isSpacer || size.isHeightFlexible {
                hasFlexibleHeight = true
            }
            // A VStack fills its width exactly when a child does — its
            // renderToBuffer fills `availableWidth` in that case (a width-flexible
            // child rendered at the full width makes maxChildWidth == available).
            // Spacers here are vertical, so they don't make the column
            // width-flexible — SwiftUI: a Spacer "expands along the major axis
            // of its containing stack layout", which for a column is the
            // vertical one. `Spacer` has no axis input and reports BOTH axes
            // flexible, so the exclusion has to happen here; `_HStackCore`
            // makes the mirror one by handling spacers in a branch of their
            // own. (Was hard-coded `false`, which under-reported the column to
            // its parent and mis-drove width distribution.)
            if !child.isSpacer, size.isWidthFlexible {
                hasFlexibleWidth = true
            }
            // Under the overflow probe only (`overflowProbeSizeThatFits`): the
            // rows so far and their gaps reach the budget, so the column does.
            if let stop, totalHeight + gaps.total >= stop {
                return ViewSize(
                    width: min(maxWidth, max(0, widthLimit)), height: stop,
                    isWidthFlexible: hasFlexibleWidth, isHeightFlexible: hasFlexibleHeight)
            }
        }
        notePulled(bandsRows: false, children: { children.map { $0.identity(under: context) } }, context: context)
        // One gap per occupied row, not per child: PASS 3 of `renderClip`
        // appends a zero-height child through `FrameBuffer.appendVertically`'s
        // contributes-nothing branch, which charges none — so the old count made
        // `VStack(spacing: 2) { Text("A"); EmptyView(); Text("B") }` claim 6 rows
        // for a column that draws 4.
        totalHeight += gaps.total

        // Never advertise a size larger than the constraint we were given —
        // an over-report would make the parent reserve space that does not
        // exist and let content overlap.
        let heightLimit = proposal.height ?? context.availableHeight
        // Rows past the budget, and a child that gives way: the render draws it in
        // its share, so that is the height its width has to be answered for. So
        // is a child whose width follows its height (an aspect ratio's), offered
        // a width or not: measured for the column's whole height under a title,
        // a square said 48 columns and drew 46. Looked for only here, past the
        // budget, so a column that fits pays nothing for it.
        if totalHeight > max(0, heightLimit), let widths = widthsInShares(
            of: children, squeezable: squeezable, proposal: proposal, limit: heightLimit, context: context) {
            maxWidth = 0
            for (index, measured) in widths.enumerated() {
                let width = asksIdealWidth ? wholeContentWidth(of: measured, limit: widthLimit) : measured.width
                maxWidth = max(maxWidth, width)
                if hasGuides {
                    guideSizes[index] =
                        children[index].isSpacer
                        ? (width: 0, height: 0) : (width: width, height: guideSizes[index].height)
                }
            }
        }
        // A guide can make the column wider than its widest child; the report
        // has to say so or the parent reserves too little and clips it. A
        // flexible child fills the limit when drawn — but not when the column
        // is asked its ideal width, where the limit is the ladder's rung and
        // fixing the run to it made every answer capped, and the ladder climb
        // after it to the edge of `Int`.
        if hasGuides,
            let run = horizontalGuideRun(
                children, sizes: guideSizes, alignment: alignment,
                fixedExtent: hasFlexibleWidth && !asksIdealWidth ? max(0, widthLimit) : nil,
                minimumExtent: maxWidth, context: context)
        {
            maxWidth = run.extent
        }
        // Natural when the children are AND the height clamp did not bite: the
        // column then reported the height it chose, which is the same height at
        // any budget that could hold it. When the clamp DID bite the answer is
        // the budget's, not the column's, and must not answer for another.
        // (The width clamp needs no such test: its limit is the effective width,
        // which the memo keys on.)
        //
        // The last term is the same rule the row states at length: a child's
        // claim reaches down only to its own height, so a column may not offer
        // itself below the tallest answer it consumed. A sum of non-negative
        // heights is already at least its own maximum — the test earns its keep
        // for a NEGATIVE `spacing`, which subtracts from the total and could
        // otherwise report a column shorter than a child inside it.
        //
        // Under the ideal-width ask a CAPPED width is not flexible, as the
        // windowed twin's is not (`wholeContentFlexibility(_:width:limit:)`):
        // the ladder stops climbing at a flexible answer that reached its
        // budget, and a row wider than the budget decided this one.
        let width = min(maxWidth, max(0, widthLimit))
        return ViewSize(
            width: width,
            height: min(totalHeight, max(0, heightLimit)),
            isWidthFlexible: asksIdealWidth
                ? wholeContentFlexibility(hasFlexibleWidth, width: width, limit: widthLimit)
                : hasFlexibleWidth,
            isHeightFlexible: hasFlexibleHeight
        ).declaringNaturalSize(
            childrenAreNatural && totalHeight <= max(0, heightLimit) && tallestChild <= totalHeight)
    }

    /// `.window` size, computed analytically from the same width-aware slot
    /// walk the render paths use (Stage 3 of "Locating things without drawing
    /// them": measuring must not render). The walk mirrors `renderWindow`'s
    /// append-while-fits exactly — children accumulate top-down and the size
    /// stops at the first child that would overflow `availableHeight`, so the
    /// height ends on a child boundary just as the render does. Flexibility
    /// mirrors the fill rules: a (vertical) spacer makes the stack fill its
    /// height and nothing else, and any width/height-flexible child fills its
    /// axis.
    ///
    /// A stack WITH a spacer keeps the render-based measure: spacer heights
    /// come from distributing the leftover after every sibling has rendered,
    /// which is genuinely a property of the fill, not of any one child.
    /// (`renderWindow` forfeits laziness for spacers for the same reason.)
    @MainActor private func windowSizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        context.environment.volatileReadTracker?.recordWindowedMeasure()
        var measureContext = context
        measureContext.isMeasuring = true
        // Children of a windowed stack are not at the scroll origin; the
        // window must not leak into their own measures, and a lazy stack
        // among them must measure what it will draw.
        measureContext.leaveScrollOrigin()

        // The seek ladder (mirroring the render): uniform arithmetic when
        // the hypothesis is live, else — for any LARGE keyed collection —
        // the sample-based anchored estimate. The latter needs no persisted
        // state, so it also covers the very first frame (seeding is a
        // render-path mutation): without it, frame 1's measures would
        // eagerly walk millions of rows before the render ever got the
        // chance to seed. Checked BEFORE the eager resolve, which would
        // build every row. (A large stack NESTED below other content in a
        // scroll view is never windowed, so it never seeds a hypothesis, and
        // `anchoredSizeThatFits` measures it over the rows its budget reaches
        // rather than estimating it: the render draws it whole, into the
        // height answered here.)
        let collection = resolveChildViewCollection(from: content, context: measureContext)
        if collection.isUniformlyKeyed {
            if let fast = uniformSeekSizeThatFits(collection, proposal: proposal, context: context) {
                return filingPulled(fast, collection, measureContext: measureContext, context: context)
            }
            if estimatesRows(count: collection.count, context: context) || pullsItsRows(context: context),
                let anchored = anchoredSizeThatFits(collection, proposal: proposal, context: context)
            {
                return filingPulled(anchored, collection, measureContext: measureContext, context: context)
            }
        }

        let widthLimit = proposal.width ?? context.availableWidth
        let heightLimit = proposal.height ?? context.availableHeight
        // Under the ideal-width ask each row is asked ITS ideal width, as the
        // exact walk asks it (`StackContentWidth.swift`), so a filling frame
        // answers with its content rather than the rung.
        let asksIdealWidth = proposal.width == nil && context.asksIdealWidth
        let slots = naturalRowSlots(
            width: asksIdealWidth ? nil : widthLimit, context: measureContext, keepsMeasuresLive: true)
        notePulled(bandsRows: bandsItsFewRows(context: context), children: { slots.map { $0.child.identity(under: measureContext) } }, context: context)

        var widthFlexible = false
        var heightFlexible = false
        var hasSpacer = false
        for slot in slots {
            if slot.child.isSpacer {
                hasSpacer = true
                // Vertical only, as in the eager path above — and that has to
                // hold for the spacer's OWN report too, so its slot skips the
                // tests below. `Spacer` answers both axes flexible (it cannot
                // know which stack it is in); let through the width test, that
                // undid this branch, and `LazyVStack { Text("hi"); Spacer() }`
                // claimed and painted the whole offer while `VStack` of the same
                // content hugged "hi". `_HStackCore` skips its spacers the same way.
                heightFlexible = true
                continue
            }
            if slot.size.isWidthFlexible { widthFlexible = true }
            if slot.size.isHeightFlexible { heightFlexible = true }
        }

        if hasSpacer {
            let size = measureFixedByRendering(self, proposal: proposal, context: context)
            return ViewSize(
                width: size.width, height: size.height,
                isWidthFlexible: widthFlexible, isHeightFlexible: heightFlexible)
        }

        // The ask a two-axis `ScrollView` makes for how far right it can
        // scroll. For rows of one height it is answered by the exact walk
        // (`StackContentWidth.swift`) from the second frame; for rows of
        // several, by this on every frame. The walk leaves out a row with no
        // width of its own and never calls a capped answer flexible — counted
        // the same way here, or the first frame answers the ladder's rung and
        // the second the rows (`wholeContentWidth(of:limit:)`).
        //
        // The scroll view's same question at a stated width (`contentWidthAsk`'s
        // `.serve`) the uniform arm answers with the walk once a render has
        // seeded its hypothesis, which asks each row its OWN width. Asked here
        // at the stack's width only, a row that fills that width answered it on
        // the first frames and its own from then on — a fixed-size scroll view
        // of filling rows laid out at one width and memoized at the other. So
        // a row that came back filling the width is asked its own, as the walk
        // asks it (`naturalWidthOfFiller`); one that did not is counted as it
        // was measured, which the walk would find the same, and costs nothing
        // more. Not asked of a stack nested in the content, which is drawn
        // whole, as `anchoredSizeThatFits` leaves it out.
        let servesWholeContent =
            !asksIdealWidth && !isNestedInScrollContent(context: context)
            && context.contentWidthAsk(proposal: proposal, widthLimit: widthLimit, heightLimit: heightLimit)
                == .serve
        func counted(_ slot: RowSlot) -> Int {
            if asksIdealWidth { return wholeContentWidth(of: slot.size, limit: widthLimit) }
            guard servesWholeContent, hasNoWidthOfItsOwn(slot.size, limit: widthLimit) else {
                return min(slot.width, widthLimit)
            }
            return wholeContentWidth(
                of: naturalWidthOfFiller(slot.child, widthLimit: widthLimit, context: measureContext), limit: widthLimit)
        }
        var height = 0
        var maxWidth = 0
        // Floored by the rows the last render drew, which the walk below may
        // not reach (see `renderViewportWindow`).
        for ordinal in uniformWindowState(context: context).drawnOrdinals.clamped(to: slots.indices) {
            maxWidth = max(maxWidth, counted(slots[ordinal]))
        }
        for slot in slots {
            let next = height + slot.spacingBefore + slot.height
            if next > heightLimit {
                // Saturated: content extends past the limit. Report the LIMIT
                // — the eager stack's own min(total, proposal) convention —
                // not the row boundary a few lines under it. A row-boundary
                // report is indistinguishable from a chosen natural size, and
                // it ended measureNaturalExtent's ladder on its first rung:
                // whenever the row pitch did not divide the budget, scrollable
                // content was silently truncated at ~the starting budget
                // (thousands of lines that existed, rendered nowhere, and
                // could not be scrolled to). The ladder still converges on the
                // exact total: on a later rung the walk exhausts every row
                // without breaking and reports the size the content CHOSE.
                // The partially-shown row's width still counts — the render
                // places its clipped buffer, so the column hugs it.
                height = heightLimit
                maxWidth = max(maxWidth, counted(slot))
                break
            }
            height = next
            maxWidth = max(maxWidth, counted(slot))
        }
        // An explicit `.alignmentGuide` can push a row off the alignment line,
        // and the run that resolves it is allowed to come out WIDER than the
        // widest row — `assembleWindow` places every buffer into the smaller
        // of `run.extent` and the width the column was given, and draws what
        // hangs past that width beyond it (decisions B-GUIDE-1). Measuring
        // `maxWidth` alone therefore reported narrower than the render drew,
        // and the parent clipped the difference. Resolved here with the same
        // `fixedExtent: nil` the render uses, and the measure's own widest row
        // as the floor (the render's floor is the widest buffer), then held to
        // `widthLimit` as the render holds it to its width. Costs nothing when
        // no row sets a guide, which is almost always: `anyAlignmentGuide` is
        // asked first.
        // The guide run counts rows as `counted` does. Given a filler's raw
        // width — the rung it was offered — it came out at the limit, the rule
        // above called that capped and inflexible, and the ladder climbed
        // every rung to the edge of `Int`, the filler reporting each new rung.
        let guideRun = slotGuideRun(
            slots, fixedExtent: nil, minimumExtent: maxWidth,
            idealWidthLimit: asksIdealWidth || servesWholeContent ? widthLimit : nil, context: context)
        let width = min(guideRun?.extent ?? maxWidth, widthLimit)
        return ViewSize(
            width: width, height: height,
            isWidthFlexible: asksIdealWidth || servesWholeContent
                ? wholeContentFlexibility(widthFlexible, width: width, limit: widthLimit)
                : widthFlexible,
            isHeightFlexible: heightFlexible)
    }

    @MainActor package func renderToBuffer(context: RenderContext) -> FrameBuffer {
        if let several = lazyColumnOfSeveral(context: context) {
            return TUIView.renderToBuffer(several.column, context: several.context)
        }
        // A container measured by drawing it, under a search's measure, draws
        // this stack only to search it (`StackNestedSeek.swift`).
        if let search = ScrollKeyLocate.search(in: context), !search.marksTarget {
            _ = locateSizeThatFits(search, proposal: ProposedViewSize(width: nil, height: nil), context: context)
            return FrameBuffer()
        }
        let context = context.publishingContainerAxis(.vertical, passesNoWidthOn: isStaticallyOneView(Content.self))
        switch overflow {
        case .clip: return renderClip(context: context)
        case .window:
            let drawn = renderWindow(context: scopingPinnedSections(context))
            ScrollContentReply.journal(from: context)
            return drawn
        }
    }

    /// `.clip` render (eager `VStack`): measure every child, distribute the
    /// available height (clipping trailing rows at the cell), render, align, and
    /// clamp.
    @MainActor private func renderClip(context: RenderContext) -> FrameBuffer {
        // A column holding a pulled child draws the band a request asks for,
        // every child still drawn (`StackPulledColumn.swift`).
        if let window = pulledColumnWindow(context: context),
            let pulled = renderPulledColumn(window: window, context: context)
        {
            return pulled
        }
        let window = resolveEagerSeek(context: context)
        // A view that has left takes no room, and is drawn where it was while
        // its removal plays (`StackGlide`).
        let split = stackChildren(of: content, context: context)
        let children = split.laidOut
        guard !children.isEmpty else {
            // Nothing laid out, and still what has left may be playing: the
            // slot an `if` keeps, or a row the change took out with a
            // transition of its own. Asked, too, so the record lasts for a
            // row that comes to fade in (`ChildFade`).
            return context.glidingStackBuffer(
                [], buffers: [], at: [], departing: split.departing, width: 0, height: 0) ?? FrameBuffer()
        }

        // === PASS 1: Measure every child's natural size ===
        let childSizes = naturalSizes(of: children, context: context)

        var naturalHeight = [Int](repeating: 0, count: children.count)
        var isFlexible = [Bool](repeating: false, count: children.count)
        // Whether the column fills its WIDTH — a separate question from
        // `isFlexible`, which is the vertical distribution's and nothing else.
        // A Spacer fills a column's height, never its width (`clipSizeThatFits`
        // leaves it out of the width vote for that reason), and a child that
        // only wants more rows says nothing about columns. The four width
        // decisions below used to read `isFlexible.contains(true)`, which every
        // Spacer sets: `VStack { Text("hi"); Spacer() }` measured 2 cells and
        // painted the whole offer with "hi" centred in it, so a parent that
        // renders at its full width (a column, a ZStack, a `.border()`, the
        // root) got a terminal-wide buffer from a child that said it was 2.
        var fillsWidth = false
        for (index, child) in children.enumerated() {
            if child.isSpacer {
                naturalHeight[index] = child.spacerLength(along: .vertical)
                isFlexible[index] = true
            } else {
                naturalHeight[index] = childSizes[index].height
                isFlexible[index] = childSizes[index].isHeightFlexible
                if childSizes[index].isWidthFlexible { fillsWidth = true }
            }
        }

        // Pass the full available height and the spacing: the distribution
        // charges each gap only between children it actually places, so an
        // over-tall stack clips its trailing rows instead of starving every row
        // to zero (which rendered the whole stack blank when the gaps alone
        // exceeded the height).
        // A priority decides who is offered space first (`layoutPriority(_:)`).
        // A child's minimum is measured only where it may be offered less
        // than its natural height.
        let finalHeights = dealtHeights(
            of: children, naturalHeight: naturalHeight, isFlexible: isFlexible, available: context.availableHeight,
            context: context)
        reportEagerTargetLayout(heights: finalHeights, children: children, window: window, context: context)
        reportEagerSample(heights: finalHeights, children: children, window: window, context: context)

        // === PASS 2: Render each child into its allocated height ===
        //
        // A `.gradientExtent(.subtree)` ramp needs each child to know where it
        // sits in the rectangle the ramp spans, and the vertical half of that
        // is exactly what PASS 1 just worked out. The horizontal half is not —
        // alignment needs the RENDERED widths, which is PASS 3 — so it is
        // predicted from the measured ones, which is what they are for.
        // The stack's own content size, from PASS 1 — which is what an enclosing
        // `.gradientExtent(.subtree)` needs and what it would otherwise have
        // paid a second measure pass to learn.
        let contentWidth = fillsWidth ? context.availableWidth : (childSizes.map(\.width).max() ?? 0)
        // The gaps PASS 3 will actually insert: a child allocated no rows is
        // appended through `appendVertically`'s contributes-nothing branch and
        // gets none, so the ramp's rectangle must not reserve one for it either.
        let contentHeight = min(
            context.availableHeight,
            finalHeights.reduce(0, +)
                + StackGaps(uniform: spacing).total(
                    count: finalHeights.count, occupies: { finalHeights[$0] > 0 }, extent: { finalHeights[$0] }))
        let gradientFrame = context.gradientContentFrame(
            width: contentWidth, height: contentHeight)
        // Where each child sits, for the ramp and for the carried geometry
        // origin alike (`RenderContext.placingChild(gradient:x:y:)`): worked
        // out only when one of them will be read.
        let gradientPlacement =
            context.placesChildren
            ? Self.gradientOffsets(
                heights: finalHeights, spacing: spacing, sizes: childSizes,
                alignment: alignment,
                extentWidth: fillsWidth ? context.availableWidth : nil)
            : nil
        var buffers: [FrameBuffer?] = []
        buffers.reserveCapacity(children.count)
        var maxChildWidth = 0
        for (index, child) in children.enumerated() {
            if child.isSpacer {
                buffers.append(nil)
            } else {
                var childContext = context
                if let placement = gradientPlacement {
                    childContext = context.placingChild(
                        gradient: gradientFrame, x: placement[index].x, y: placement[index].y)
                }
                let buffer = child.render(
                    width: context.availableWidth, height: finalHeights[index],
                    context: childContext)
                maxChildWidth = max(maxChildWidth, buffer.width)
                buffers.append(buffer)
            }
        }

        // With a width-flexible child present the stack fills the available
        // width; otherwise it shrinks to its widest child — Spacer or not (see
        // `fillsWidth`).
        let alignmentWidth = fillsWidth ? context.availableWidth : maxChildWidth

        // Explicit guides, when any child set one: the run's placement replaces
        // the per-child centring below, and can make the column WIDER than its
        // widest child (a child hanging left of the alignment line pushes every
        // other one right). Spacers have no visual box, so they place at the
        // leading edge and take no part in the run.
        //
        // A run wider than the column — a child that fills it, or the space the
        // column was given — keeps every guide on one line, and what hangs past
        // the column's trailing edge is drawn past it (decisions B-GUIDE-1).
        var guideRun: AlignmentGuideRun?
        if anyAlignmentGuide(in: children) {
            guideRun = horizontalGuideRun(
                children,
                sizes: buffers.map { (width: $0?.width ?? 0, height: $0?.height ?? 0) },
                alignment: alignment,
                fixedExtent: fillsWidth ? context.availableWidth : nil,
                minimumExtent: maxChildWidth, holdsChildrenInside: false, context: context)
        }

        return assembleColumn(
            children, departing: split.departing, buffers: buffers, heights: finalHeights,
            alignmentWidth: alignmentWidth, guideRun: guideRun, context: context)
    }

    /// `.window` render (lazy `LazyVStack`): append whole children top-down while
    /// they fit `availableHeight`, stopping at the first that won't. Items beyond
    /// that first overflow are never rendered (when no Spacer is present).
    ///
    /// Children resolve through the two-pass `ChildView` API — the same one the
    /// `.clip` path uses — so `ChildViewProvider` content (a `ForEach`, above
    /// all) expands to its individual rows with per-child identities. The legacy
    /// single-pass `resolveChildInfos` used here before only expanded
    /// `ChildInfoProvider`s, which `ForEach` is not, so `LazyVStack { ForEach }`
    /// pushed the whole `ForEach` through the universal `renderToBuffer` and
    /// rendered nothing at all (issue #8).
    @MainActor private func renderWindow(context: RenderContext) -> FrameBuffer {
        // The seek ladder, checked BEFORE the eager resolve below (which
        // would build every row of a huge ForEach just to count spacers): see
        // `renderWindowedLadder`.
        if let windowed = renderWindowedLadder(context: context) { return windowed }

        // A large keyed loop drawn from its first row is built only down to
        // the fold its walk stops at (`StackFoldPrefix.swift`).
        let prefix = foldPrefix(context: context)
        let children = prefix?.children ?? resolveChildViews(from: content, context: context)
        guard !children.isEmpty else { return FrameBuffer() }
        let availableHeight = context.availableHeight

        // True viewport windowing: when an enclosing vertical `ScrollView`
        // published the visible slice (and this isn't a measure pass, and there's
        // no Spacer forcing a full render), render ONLY the rows intersecting the
        // viewport into a full-height buffer — off-window rows never render, so
        // their `onAppear`/`.task` don't fire and their cost is skipped, while the
        // ScrollView's clip and content-height stay correct.
        if let window = consumableScrollWindow(context: context),
            !context.isMeasuring,
            children.allSatisfy({ !$0.isSpacer })
        {
            return renderViewportWindow(children: children, window: window, context: context)
        }

        // Below here this stack draws every row it reaches, whole, so none of
        // them is at the scroll content's origin: a lazy stack among them must
        // measure what it will draw (`RenderContext.leaveScrollOrigin()`), as
        // this stack's own measure asked it to.
        var rowsContext = context
        rowsContext.leaveScrollOrigin()

        // A ramp spanning this stack needs each row's place in it before the
        // row renders, and this path renders as it walks — so the placement is
        // measured up front, stopping at the same fold the walk will. Costs
        // nothing without a `.gradientExtent(.subtree)` above.
        let (gradientFrame, gradientOffsets) = windowGradientPlacement(children, context: rowsContext)
        func rowContext(_ index: Int) -> RenderContext {
            guard index < gradientOffsets.count else { return rowsContext }
            return rowsContext.placingChild(
                gradient: gradientFrame, x: gradientOffsets[index].x, y: gradientOffsets[index].y)
        }

        // Spacer distribution (same as VStack) needs every non-spacer child's
        // rendered height up front, so the presence of a Spacer forfeits the
        // early-stop: pre-render everything, as the single-pass path always did.
        // The common spacer-less lazy stack keeps its laziness below.
        let spacerCount = children.count { $0.isSpacer }
        var eagerBuffers: [FrameBuffer?] = []
        var spacerHeight = 0
        var spacerRemainder = 0
        if spacerCount > 0 {
            eagerBuffers = children.enumerated().map { index, child in
                child.isSpacer
                    ? nil
                    : child.render(
                        width: context.availableWidth, height: availableHeight,
                        context: rowContext(index))
            }
            let fixedHeight = eagerBuffers.compactMap { $0?.height }.reduce(0, +)
            // Gaps between the rows that will occupy lines — every spacer and
            // every row that drew some — the count `distributeLinearSpace`
            // reserves for the eager column. See HStack's `renderWindow`.
            let totalSpacing = StackGaps(uniform: spacing).total(
                count: children.count,
                occupies: { children[$0].isSpacer || (eagerBuffers[$0]?.height ?? 0) > 0 },
                extent: { eagerBuffers[$0]?.height ?? 0 })
            let availableForSpacers = max(0, availableHeight - fixedHeight - totalSpacing)
            spacerHeight = availableForSpacers / spacerCount
            spacerRemainder = availableForSpacers % spacerCount
        }

        // === PASS 1: Collect the children that fit, rendering on demand ===
        // The walk stops at the first child that would overflow.
        var collected: [(buffer: FrameBuffer, spacingBefore: Int, child: ChildView?)] = []
        var currentHeight = 0
        var spacerIndex = 0
        // Every gap below is `linearSpacing(before:placedExtent:spacing:)`, the
        // rule `assembleWindow`'s `appendVertically` applies: a row of no lines
        // earns none. Charged per index, the fit-check spent a gap per
        // `EmptyView` that was never drawn, and stopped before a row that fitted.
        for (index, child) in children.enumerated() {
            if child.isSpacer {
                let extraHeight = spacerIndex < spacerRemainder ? 1 : 0
                let height = max(child.spacerLength(along: .vertical), spacerHeight + extraHeight)
                let spacingToApply = linearSpacing(before: height, placedExtent: currentHeight, spacing: spacing)
                if currentHeight + spacingToApply + height > availableHeight {
                    break
                }
                collected.append((FrameBuffer(emptyWithHeight: height), spacingToApply, nil))
                currentHeight += spacingToApply + height
                spacerIndex += 1
            } else if spacerCount > 0 {
                let buffer = eagerBuffers[index]!
                let spacingToApply = linearSpacing(before: buffer.height, placedExtent: currentHeight, spacing: spacing)
                if currentHeight + spacingToApply + buffer.height > availableHeight {
                    break
                }
                collected.append((buffer, spacingToApply, child))
                currentHeight += spacingToApply + buffer.height
            } else {
                // Fit-check on a (side-effect-free) measure BEFORE rendering:
                // rendering-to-check would run the first overflowing child's
                // render every frame without ever displaying it — firing its
                // onAppear and keeping its .task alive for an invisible row.
                let measured = child.measure(proposal: .unspecified, context: rowsContext)
                let spacingToApply = linearSpacing(before: measured.height, placedExtent: currentHeight, spacing: spacing)
                if currentHeight + spacingToApply + measured.height > availableHeight {
                    appendSaturatedTail(
                        child, measuredHeight: measured.height,
                        spacingToApply: spacingToApply, currentHeight: currentHeight,
                        availableHeight: availableHeight, into: &collected,
                        context: rowContext(index))
                    break
                }
                let buffer = child.render(
                    width: context.availableWidth, height: availableHeight,
                    context: rowContext(index))
                let renderedGap = linearSpacing(before: buffer.height, placedExtent: currentHeight, spacing: spacing)
                if currentHeight + renderedGap + buffer.height > availableHeight {
                    break  // a child whose render exceeds its measure still can't overflow the window
                }
                collected.append((buffer, renderedGap, child))
                currentHeight += renderedGap + buffer.height
            }
        }

        return assembleWindow(
            collected, isRow: prefix?.isRow ?? WindowedRow.isAmong(children, under: context.identity),
            context: context)
    }

    /// The saturated tail of the classic append-while-fits walk: the first
    /// row that does not fit whole is rendered CLIPPED at the cell — the
    /// eager stack's convention, and the one the measure reports
    /// (`windowSizeThatFits` answers the LIMIT when it breaks there, so the
    /// two agree to the line). The row is partially VISIBLE, so its lifecycle
    /// firing is correct. When only (part of) the spacing shows, that space
    /// is accounted as an explicit blank block — `appendVertically` drops the
    /// spacing of an EMPTY buffer — and the row is NOT rendered: it would
    /// show zero lines, and rendering it would fire its lifecycle for an
    /// invisible row.
    @MainActor private func appendSaturatedTail(
        _ child: ChildView, measuredHeight: Int, spacingToApply: Int, currentHeight: Int,
        availableHeight: Int,
        into collected: inout [(buffer: FrameBuffer, spacingBefore: Int, child: ChildView?)],
        context: RenderContext
    ) {
        let remaining = availableHeight - currentHeight - spacingToApply
        if remaining > 0 {
            let buffer = child.render(
                width: context.availableWidth, height: measuredHeight, context: context)
            let clipped = buffer.clamped(toWidth: buffer.width, height: remaining)
            collected.append((clipped, spacingToApply, child))
        } else if spacingToApply > 0 {
            let spacingShown = min(spacingToApply, availableHeight - currentHeight)
            collected.append((FrameBuffer(emptyWithHeight: spacingShown), 0, nil))
        }
    }

    /// `.window` PASS 2: align the collected children and stack them.
    ///
    /// The column hugs its widest *placed* child, Spacer or not: a Spacer fills
    /// a column's height, never its width (as in the eager stack), and a
    /// width-flexible child has already rendered at the full width, so when one
    /// is present the widest buffer IS the fill. A `nil` child marks a spacer's
    /// blank slot, which is never aligned.
    /// The explicit-guide run over the rows a lazy column actually placed, or
    /// `nil` — the common answer, which is why the question is asked before the
    /// three arrays that would carry it are built. See ``anyAlignmentGuide(in:)``.
    @MainActor private func placedGuideRun(
        _ collected: [(buffer: FrameBuffer, spacingBefore: Int, child: ChildView?)],
        fixedExtent: Int?, minimumExtent: Int, context: RenderContext
    ) -> AlignmentGuideRun? {
        guard anyAlignmentGuide(in: collected.compactMap(\.child)) else { return nil }
        let placed = collected.compactMap { entry in entry.child.map { ($0, entry.buffer) } }
        return horizontalGuideRun(
            placed.map(\.0),
            sizes: placed.map { (width: $0.1.width, height: $0.1.height) },
            alignment: alignment,
            fixedExtent: fixedExtent,
            minimumExtent: minimumExtent,
            context: context)
    }

    @MainActor private func assembleWindow(
        _ collected: [(buffer: FrameBuffer, spacingBefore: Int, child: ChildView?)],
        isRow: @autoclosure () -> @MainActor (WindowedRow) -> Bool, context: RenderContext
    ) -> FrameBuffer {
        let maxWidth = collected.map(\.buffer.width).max() ?? 0

        // Explicit guides resolve over the children this stack actually PLACED.
        // A lazy stack stops at the first row that will not fit, so the run is
        // the realized rows, which is why a guide is best used on content whose
        // realized set is stable. (SwiftUI's lazy stacks ignore explicit guides
        // altogether, measured; decisions-GUIDE A-GUIDE-1.) A run wider than
        // the space the column was given is placed as the eager column places
        // it: every guide on one line, each row padded to that space, not to
        // the run, and what hangs past its edge drawn past it (decisions
        // B-GUIDE-1) — padded to the run, a push of up to 2^20 cells built a
        // line that long for each row, every frame (decisions B-GUIDE-2).
        let guideRun = placedGuideRun(
            collected, fixedExtent: nil, minimumExtent: maxWidth, context: context)

        // A row the change put in fades in; one with a removal of its own
        // plays it where it was (`WindowedRowFade`).
        var fade = WindowedRowFade(context: context)
        var zOrder = WindowedZOrder()
        var result = FrameBuffer()
        var placedIndex = 0
        for (buffer, spacingToApply, child) in collected {
            guard let child else {
                result.appendVertically(buffer, spacing: spacingToApply)
                continue
            }
            defer { placedIndex += 1 }
            let y = result.height + FrameBuffer.appliedGap(spacingToApply, after: result.height, before: buffer.height)
            let buffer = fade.drawn(
                buffer, WindowedRow(child, under: context.identity),
                x: guideRun?.offsets[placedIndex] ?? Self.gradientX(childWidth: buffer.width, extent: maxWidth, alignment: alignment), y: y)
            let alignedBuffer =
                guideRun.map {
                    buffer.placedHorizontallyDrawingOverhang(
                        inWidth: min($0.extent, max(0, context.availableWidth)), offset: $0.offsets[placedIndex],
                        isMeasuring: context.isMeasuring)
                } ?? buffer.horizontallyAligned(toWidth: maxWidth, alignment: alignment)
            zOrder.append(alignedBuffer, of: child, to: &result, spacing: spacingToApply)
        }
        // Drawn again in ascending z-index where a drawn row has one of its own
        // (`WindowedZOrder`).
        return fade.finish(drawingOver: zOrder.finish(result, context: context), isRow: isRow())
    }

    /// A pending scrollTo against EAGER (`.clip`) content: the stack renders
    /// in full regardless, so the seek only needs the target row's exact y —
    /// answered from the same slot walk `LayoutPlacing` uses — reported for
    /// the ScrollView to adopt this frame. Without this,
    /// `ScrollView { VStack { ForEach } }` (the most natural SwiftUI
    /// composition) silently ignored `scrollTo`.
    ///
    /// Returns the window this stack consumes, on a render pass, for the
    /// frame's other use of it (``reportEagerTargetLayout(heights:children:window:context:)``),
    /// so the environment is read for it once.
    @MainActor private func resolveEagerSeek(context: RenderContext) -> ScrollContentWindow? {
        guard !context.isMeasuring, let window = consumableScrollWindow(context: context) else { return nil }
        guard let seek = window.seek, let reply = window.reply else { return window }
        var childContext = context
        childContext.environment.scrollContentWindow = nil
        let slots = naturalRowSlots(width: context.availableWidth, context: childContext)
        let total = slots.last.map { $0.y + $0.height } ?? 0
        // A child the key names, or a row of a loop among a column of
        // several's views (`StackPulledColumn+LoopRows.swift`).
        if let row = slots.first(where: { $0.child.matchesSeekKey(seek.key) }).map({ (y: $0.y, height: $0.height) })
            ?? columnOfSeveralLoopRow(holding: seek.key, in: slots, context: childContext)
        {
            reply.seekResolvedOffset = window.offset(realising: seek, targetY: row.y, rowHeight: row.height, stackHeight: total)
        } else if seek.focusID == nil, let target = NestedSeek.target(
            holding: seek.key, count: slots.count, child: { slots[$0].child }, width: context.availableWidth,
            rowHeight: { slots[$0].height }, context: childContext)
        {
            // The key below a row (`StackNestedSeek.swift`), at its place there.
            reply.seekResolvedOffset = window.offset(
                realising: seek, targetY: slots[target.ordinal].y + target.y, rowHeight: target.height,
                stackHeight: total)
        }
        return window
    }

    /// Renders only the children intersecting an enclosing ScrollView's visible
    /// vertical slice, into a full-height buffer (off-window rows become blank
    /// placeholders of their measured height). Off-window children are measured
    /// (cheap, side-effect-free) to keep every row at its true `y`, but never
    /// rendered — so their `onAppear`/`.task` don't fire and their render cost is
    /// skipped. The full height + exact positions keep the ScrollView's clip and
    /// `contentHeight` correct. Only reached for a spacer-less lazy stack that is
    /// the direct content of a vertical ScrollView.
    /// The explicit-guide run over a windowed stack's slots, or `nil` — the
    /// common answer, which is why the question is asked before the two arrays
    /// that would carry it are built. See ``anyAlignmentGuide(in:)``.
    ///
    /// - Parameters:
    ///   - idealWidthLimit: The limit of an ideal-width ask, whose rows are
    ///     counted by ``wholeContentWidth(of:limit:)``; `nil` for any other,
    ///     whose rows count as drawn.
    ///   - holdsChildrenInside: See
    ///     ``horizontalGuideRun(_:sizes:alignment:fixedExtent:minimumExtent:holdsChildrenInside:context:)``.
    @MainActor private func slotGuideRun(
        _ slots: [RowSlot], fixedExtent: Int?, minimumExtent: Int = 0,
        idealWidthLimit: Int? = nil, holdsChildrenInside: Bool = true, context: RenderContext
    ) -> AlignmentGuideRun? {
        guard anyAlignmentGuide(in: slots.map(\.child)) else { return nil }
        return horizontalGuideRun(
            slots.map(\.child),
            sizes: slots.map { slot in
                (
                    width: idealWidthLimit.map { wholeContentWidth(of: slot.size, limit: $0) }
                        ?? slot.width,
                    height: slot.height
                )
            },
            alignment: alignment,
            fixedExtent: fixedExtent,
            minimumExtent: minimumExtent,
            holdsChildrenInside: holdsChildrenInside,
            context: context)
    }

    @MainActor private func renderViewportWindow(
        children: [ChildView], window: ScrollContentWindow, context: RenderContext
    ) -> FrameBuffer {
        // Off-window rows leave the WINDOW, not the tree: their @State (and
        // onChange baselines) must survive this frame's prune. Declared per
        // frame; lapses when this stack stops rendering, pruning the subtree.
        context.stateStorage?.retainSubtree(context.identity)

        // Descendants aren't at the scroll origin, so they must not re-window.
        var childContext = context
        childContext.leaveScrollOrigin()

        let width = context.availableWidth

        // The same slot walk LayoutPlacing answers from (one traversal, many
        // visitors): the window predicate below and any locate/enumerate
        // query agree on every row's y by construction. Width-aware, so a
        // wrapping row's slot is its wrapped height.
        let slots = naturalRowSlots(width: width, context: childContext, keepsMeasuresLive: true)

        // A pending scrollTo, a designated row, or else the row at the top
        // re-aims the window before the render set is chosen — exact on this
        // path, the slots carrying every row's true y (`placingExactWalk`).
        let topRows = TopRowGeometry(
            count: slots.count, key: { slots[$0].child.identityChildKey }, y: { slots[$0].y })
        let walkedTotal = slots.last.map { $0.y + $0.height } ?? 0
        let (window, verified) = placingExactWalk(Self.enteringPulledExactWalk(window, total: walkedTotal), slots: slots, rows: topRows, context: context)

        // The offset can be STALE beyond the walked content — the data
        // shrank this frame, and the ScrollView clamps only after this
        // render returns. An unclamped window then intersects no slot and
        // the whole buffer comes out as blank placeholders — which the
        // ScrollView could repair only by rendering again, from the drawn
        // band reported below. Clamp to the real extent so the tail rows
        // render at their true y the first time; the ScrollView's own clamp
        // then lands the clip exactly on them. Not a pulled stack's: the
        // column it is a child of places the viewport anywhere in its lines,
        // above its top or past its end (a title below it on screen).
        let top = window.isPulled ? window.offset : min(window.offset, max(0, walkedTotal - window.viewportHeight))
        let bottom = top + window.viewportHeight
        uniformWindowState(context: context).rememberTopRow(
            atLine: top, of: walkedTotal, hold: window.topRowHold,
            ordinal: { Self.slotIndex(at: $0, in: slots) }, in: topRows, verified: verified)

        // The sample is taken at the offset clamped to the scroll CONTENT's
        // extent instead, which a section's footer below the stack extends past
        // the stack's last screenful.
        reportExactWalkSample(
            slots: slots, window: window,
            top: min(window.offset, window.scrollableOffsets(stackHeight: walkedTotal).upperBound),
            walkedTotal: walkedTotal, context: childContext)

        // The enumerate visitor's row set (§5d/§6a): the rows meeting the
        // viewport, plus one margin row past each edge (so a directional
        // focus move can step just beyond the window — the ring only holds
        // what registers, and registration happens on render), plus the
        // focused row and any pending focus target with THEIR neighbours
        // (focus must keep registering wherever it is, or the end-of-pass
        // validation would steal it; the target must register once to
        // resolve the intent). Off-window renders land in the full-height
        // buffer where the ScrollView's clip hides them — invisible, but
        // registered.
        var rendersRow = Self.windowRows(of: slots, top: top, bottom: bottom)
        // The viewport's rows, for this stack's measure to count as the other
        // two paths' measures count their band (``StackWindowState/drawnOrdinals``):
        // a stack must not report itself narrower than the rows it is putting
        // on screen, and this path's measure otherwise walked only the rows its
        // budget reaches from the top — a list opened at its end, whose rows
        // there fill the width, stayed as narrow as its first rows.
        if let first = rendersRow.firstIndex(of: true), let last = rendersRow.lastIndex(of: true) {
            uniformWindowState(context: context).drawnOrdinals = first..<(last + 1)
        }
        // What the ScrollView may show of this canvas without drawing it again:
        // it moves its offset after this returns (the bottom re-glue, a focus
        // snap), and a move past this band lands on placeholders.
        window.reply?.drawnLines = Self.drawnLines(of: slots, renders: rendersRow)
        reportTargetLayout(slots: slots, window: window, context: context)
        // The rows drawn only for the ring, which nobody sees
        // (``RenderContext/withThrowawayLifecycle()``).
        var ringOnly: Set<Int> = []
        if let focusManager = context.environment.focusManager {
            for target in [focusManager.currentFocusedID, focusManager.pendingFocusID] {
                guard let index = rowIndex(addressedBy: target, slots: slots, context: childContext)
                else { continue }
                for neighbour in max(0, index - 1)...min(slots.count - 1, index + 1) {
                    rendersRow[neighbour] = true
                }
            }
            // Ring continuation, and the way in from an edge (see
            // StackFocusReach.swift). The sweep below renders ascending, so the
            // ring stays in data order.
            ringOnly = markRingStops(
                &rendersRow, slots: slots, focusedID: focusManager.currentFocusedID, window: window, width: width,
                context: context, childContext: childContext)
        }

        // Which rows this walk draws, for a live sheet docked over the page to
        // ask whether its presenter was left out (`StateStorage.noteWindowedRows`).
        if !context.isMeasuring, let stateStorage = context.stateStorage, stateStorage.notesWindowedRows {
            let drawnRows = rendersRow
            stateStorage.noteWindowedRows(
                WindowedRows(
                    root: context.identity,
                    row: { rowIndex(addressedBy: $0.path, slots: slots, context: childContext) },
                    isDrawn: { drawnRows[$0] }))
        }

        // Explicit guides, resolved from the slot walk's measured sizes so an
        // off-window row still contributes its guide — the alignment column
        // must not shift as rows scroll in and out. Costs nothing (one stored
        // `Bool` per row) unless a row actually set a guide. A run wider than
        // the window keeps every guide on one line, and what hangs past its
        // trailing edge is drawn past it (decisions B-GUIDE-1), where the
        // scroll view around it cuts it, as an eager column's is.
        let guideRun = slotGuideRun(slots, fixedExtent: width, holdsChildrenInside: false, context: context)

        // A ramp spanning this stack runs across the whole CONTENT, not the
        // viewport: a row keeps its colour as it scrolls, rather than the
        // column crawling under a stationary ramp. The walk above already
        // knows every row's true y and the content's full height, so this is
        // exact — including for the rows outside the window, which render into
        // the same coordinates.
        let gradientFrame = context.gradientContentFrame(width: width, height: walkedTotal)

        // A row the change put in fades in; one with a removal of its own
        // plays it where it was (`WindowedRowFade`).
        var fade = WindowedRowFade(context: context)
        var zOrder = WindowedZOrder()
        var result = FrameBuffer()
        // Pulled, the canvas is the band from the first row drawn to the last,
        // and the column that pulled it is told so (`answerPulledExactWalk`).
        let band = Self.answerPulledExactWalk(rendersRow, slots: slots, window: window, total: walkedTotal)
        for (index, slot) in slots.enumerated() {
            let slotHeight = slot.spacingBefore + slot.height

            if !rendersRow[index] {
                // Off-window: a blank placeholder of the same height; none
                // outside a pulled walk's band.
                if band?.contains(index) ?? true { result.appendVertically(FrameBuffer(emptyWithHeight: slotHeight), spacing: 0) }
                continue
            }

            let child = slot.child
            let spacingBefore = slot.spacingBefore
            // Render at the SLOT's height, not the viewport's: the slot walk
            // measured the row's natural height, and the canvas below pads to
            // exactly that — but the render used to be clamped to the
            // viewport, so any row TALLER than the viewport had its tail
            // permanently blanked (scrolling to the row's later lines showed
            // empty rows the content height and scrollbar accounted for).
            var rendered = child.render(
                width: width, height: slot.height,
                context: (ringOnly.contains(index) ? childContext.withThrowawayLifecycle() : childContext).placingChild(
                    gradient: gradientFrame,
                    x: guideRun.map { $0.offsets[index] }
                        ?? Self.gradientX(
                            childWidth: slot.width, extent: width, alignment: alignment),
                    y: slot.y))
            rendered = fade.drawn(
                rendered, WindowedRow(child, under: context.identity),
                x: guideRun?.offsets[index] ?? Self.gradientX(childWidth: rendered.width, extent: width, alignment: alignment),
                y: slot.y + spacingBefore)
            var slot = FrameBuffer()
            if spacingBefore > 0 {
                slot.appendVertically(FrameBuffer(emptyWithHeight: spacingBefore), spacing: 0)
            }
            let placed =
                guideRun.map {
                    rendered.placedHorizontallyDrawingOverhang(
                        inWidth: width, offset: $0.offsets[index], isMeasuring: context.isMeasuring)
                } ?? rendered.horizontallyAligned(toWidth: width, alignment: alignment)
            slot.appendVertically(placed, spacing: 0)
            // Keep the slot exactly `slotHeight` tall so later rows stay at their
            // true `y` even if a row rendered a different height than it measured.
            if slot.height < slotHeight {
                slot.appendVertically(FrameBuffer(emptyWithHeight: slotHeight - slot.height), spacing: 0)
            } else if slot.height > slotHeight {
                slot = slot.clamped(toWidth: max(width, slot.width), height: slotHeight)
            }
            zOrder.append(slot, of: child, to: &result, spacing: 0)
        }
        // Drawn again in ascending z-index where a drawn row has one of its own
        // (`WindowedZOrder`).
        return fade.finish(
            drawingOver: zOrder.finish(result, context: context),
            isRow: WindowedRow.isAmong(children, under: context.identity))
    }
}

// MARK: - Equatable

extension VStack: Equatable where Content: Equatable {
    public static func == (lhs: VStack<Content>, rhs: VStack<Content>) -> Bool {
        lhs.alignment == rhs.alignment && lhs.spacing == rhs.spacing && lhs.content == rhs.content
    }
}
