//  🖥️ TUI — A Terminal UI framework for Swift
//  HStack.swift
//
//  Created by LAYERED.work
//  License: MIT

// MARK: - HStack

/// A view that arranges its children horizontally.
///
/// `HStack` arranges its child views side by side, from left to right.
///
/// ## When to use
///
/// Use `HStack` for toolbars, status rows, label-value pairs and side-by-side
/// panes where flexible children share the offered width. Inside a horizontal
/// ``ScrollView`` with many columns, prefer ``LazyHStack`` so only visible
/// columns render each frame; for multi-row column alignment, see ``Grid``.
/// See <doc:LayoutSystem>.
///
/// # Example
///
/// ```swift
/// HStack {
///     Text("[OK]")
///     Text("[Cancel]")
/// }
/// ```
///
/// # Alignment
///
/// ```swift
/// HStack(alignment: .top) {
///     Text("Left")
///     Text("Right")
/// }
/// ```
nonisolated public struct HStack<Content: View>: View {
    /// The vertical alignment of the children.
    package let alignment: VerticalAlignment

    /// The blank columns between children — between two that state no
    /// spacing preference of their own, when the stack was given `nil`.
    package let spacing: Int

    /// The content of the stack.
    package let content: Content

    // Decisions B20: spacing resolved per pair.
    /// Whether the stack was given `spacing: nil`, so a gap beside a child
    /// that states a preference is what the pair asks for.
    /// After the content, so no byte is left undefined ahead of it.
    let resolvesSpacingPerPair: Bool

    // Deliberate deviation L21: a negative spacing pulls a child back no further
    // than the start of the stack.
    /// Creates a horizontal stack with the specified options.
    ///
    /// - Parameters:
    ///   - alignment: The vertical alignment of children (default: `.center`).
    ///   - spacing: The blank columns between children, or `nil` (the default)
    ///     for what each pair of neighbours prefers: one column between two
    ///     views, none beside a custom ``Layout`` whose
    ///     ``Layout/spacing(subviews:cache:)`` asks for none on that edge — the
    ///     horizontal half of ``ViewSpacing``.
    ///     A negative spacing overlaps neighbours, the later on top, as in
    ///     SwiftUI; it pulls a child back no further than the start of the
    ///     stack (Differs from SwiftUI: SwiftUI moves it past the stack's
    ///     edge; see <doc:DifferencesFromSwiftUI>).
    ///   - content: A ViewBuilder that defines the children.
    public init(
        alignment: VerticalAlignment = .center,
        spacing: Int? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.alignment = alignment
        self.spacing = spacing?.heldToStatedLength ?? ViewSpacing().distance(to: ViewSpacing(), along: .horizontal)
        self.content = content()
        self.resolvesSpacingPerPair = spacing == nil
    }

    @MainActor public var body: some View {
        _HStackCore(
            alignment: alignment, spacing: spacing, resolvesSpacingPerPair: resolvesSpacingPerPair,
            overflow: .clip, content: content)
    }
}

// MARK: - A row's resolved layout

/// What `_HStackCore.resolvedLayout` decided for a row: the widths to render
/// at, the row's own size and flexibility, and — per child — the height each
/// was measured at and whether it fills its height. Both passes read the same
/// answer, which is what keeps them from disagreeing.
///
/// At file scope, not nested in `_HStackCore`, whose `Content` it never reads:
/// nested, it was a generic type of its own, one per row type, and so would be
/// anything that holds one, its metadata looked up wherever the row is not
/// specialised.
struct ResolvedRowLayout {
    let widths: [Int]
    let totalWidth: Int
    let height: Int
    let fills: Bool
    let fillsHeight: Bool
    let childHeights: [Int]
    /// Bit `i` set when child `i` fills its height. A mask rather than a
    /// `[Bool]`: this routine runs once per row per walk, and one more
    /// array per call measured +1.9% on the `churn` stress page, where no
    /// row has a ramp and the answer is never read. A row of more than 64
    /// children reports every further child as filling, which only costs
    /// it a measure. See `fillsHeight(ofChildAt:)`.
    let childFillsHeightMask: UInt64
    let guideRun: AlignmentGuideRun?
    /// Whether every measured child reported a ``ViewSize/isNaturalSize``,
    /// so this row's size may claim one too — see `clipSizeThatFits`.
    let childrenAreNatural: Bool
    /// The tallest child answer this layout was built FROM, which is not
    /// always ``height``: a child squeezed narrower than its ideal is
    /// re-measured and can come back shorter, and the row's height is the
    /// max of the *final* heights. See `clipSizeThatFits` for why the
    /// difference matters.
    let tallestConsumedChild: Int

    /// The fewest rows the row is drawn in: one, unless it has none at all.
    /// ``height`` is 0 only for a row of spacers alone
    /// (`_HStackCore.drawsNoRows(spacersAlone:_:)`), whose floor
    /// `resolvedLayout` starts at 0; every other row's starts at 1, and a guide
    /// run is never shorter than its floor.
    var minimumRows: Int { height == 0 ? 0 : 1 }

    func fillsHeight(ofChildAt index: Int) -> Bool {
        index >= UInt64.bitWidth || childFillsHeightMask & (1 << UInt64(index)) != 0
    }
}

// MARK: - Internal HStack Core

/// Internal view that handles the actual rendering of both ``HStack`` and
/// ``LazyHStack``. The two differ only in their ``StackOverflow`` policy:
/// `HStack` is `.clip` (distribute + clip trailing columns at the cell),
/// `LazyHStack` is `.window` (append whole columns while they fit
/// `availableWidth`, stopping at the first that won't).
nonisolated package struct _HStackCore<Content: View>: View, Renderable, Layoutable {
    // The one-byte `overflow` after the content, not before it: before, it
    // left seven undefined bytes ahead of the word-aligned content, which the
    // per-pass memos' value hash read then and must skip now; with none, the
    // core is hashed as plain words (`ContainerLayoutPaddingTests`).
    let alignment: VerticalAlignment
    let spacing: Int
    let content: Content
    /// Trailing-overflow behaviour: `.clip` (eager `HStack`) or `.window`
    /// (lazy `LazyHStack`).
    let overflow: StackOverflow
    /// Whether a lazy row pins its sections' headers and footers to a
    /// horizontal scroll view's leading and trailing edges (`pinnedViews:`).
    /// Two flags rather than the option set, as `_VStackCore` keeps them.
    let pinsSectionHeaders: Bool
    let pinsSectionFooters: Bool
    /// Whether `spacing` came from `nil`, so a gap beside a child that states
    /// a spacing preference is the pair's (``StackGaps``).
    let resolvesSpacingPerPair: Bool
    /// Whether this is an app's ``LazyHStack``, not a row the framework
    /// windows: what a navigation stack's covered root draws no columns of
    /// (``RenderContext/drawsNoLazyRows()``).
    let isLazyContainer: Bool

    // Decisions B20: spacing resolved per pair.
    /// - Parameter resolvesSpacingPerPair: Whether `spacing` is the default a
    ///   stack was given `nil` for, so a gap beside a child that states a
    ///   spacing preference is what the pair asks for.
    package init(
        alignment: VerticalAlignment, spacing: Int, resolvesSpacingPerPair: Bool = false,
        overflow: StackOverflow, pinnedViews: PinnedScrollableViews = [], isLazyContainer: Bool = false,
        content: Content
    ) {
        self.alignment = alignment
        self.spacing = spacing
        self.content = content
        self.overflow = overflow
        self.pinsSectionHeaders = pinnedViews.contains(.sectionHeaders)
        self.pinsSectionFooters = pinnedViews.contains(.sectionFooters)
        self.resolvesSpacingPerPair = resolvesSpacingPerPair
        self.isLazyContainer = isLazyContainer
    }

    @MainActor package var body: Never {
        fatalError("_HStackCore renders via Renderable")
    }

    // Decisions B20: spacing resolved per pair.
    /// The gaps between `children`, this row's resolved for this walk: every
    /// one the row's `spacing`, unless the row was given `nil` and a child
    /// states a spacing preference — then each gap beside such a child is the
    /// distance the pair asks for.
    ///
    /// Asked of no child at all where the content's type holds nothing that
    /// can state one (``View/_statesSpacingPreference``, a compile-time
    /// chain), which is almost every row.
    @MainActor func gaps(between children: [ChildView], context: RenderContext) -> StackGaps {
        guard resolvesSpacingPerPair, Content._statesSpacingPreference else { return StackGaps(uniform: spacing) }
        return StackGaps(uniform: spacing, stating: children, along: .horizontal, context: context)
    }

    // Probe: `Tools/SwiftUIProbes/ViewThatFits widths and spacers across the axis
    // (H-62, H-64)/fits.out`. Hunt 11-20, LAYOUT-8: the one-row floor put a blank
    // line between them.
    /// Whether a row of `children` has no rows at all: every one a spacer, or
    /// a view that draws nothing (``drawsNothing(_:)``), and at least one a
    /// spacer. `spacersAlone` is the first half, which the caller has already
    /// answered off the sizes it measured.
    ///
    /// SwiftUI's `HStack { Spacer() }` is no rows tall and as wide as it is
    /// given (measured), so its idiom for a full-width column,
    /// `VStack(spacing: 0) { Text("a"); HStack { Spacer() }; Text("b") }`, puts
    /// "b" right under "a". Floored at one row, TUI put a blank line between
    /// them.
    ///
    /// Any other child keeps the one-row floor, a flexible one above all: a
    /// `Color`, a shape or a frame with no fixed height reports no height of
    /// its own, and `HStack { Color.red }` with nothing above it giving height
    /// is still one row, which a mask of colours relies on
    /// (`MaskModifierTests.nestedAlphas`). The probe does not measure that
    /// case; one row is TUI's answer, as it always was. Nor does a row with no
    /// spacer change: `HStack { EmptyView() }` keeps the answer it had.
    @MainActor static func drawsNoRows(spacersAlone: Bool, _ children: [ChildView]) -> Bool {
        spacersAlone && children.contains { $0.isSpacer }
    }

    /// Whether a child measured `size` draws nothing: no cells either way, and
    /// asking for none (`EmptyView`, or an `if` whose condition is false, which
    /// a stack still holds as a child). Not a `Color`: it has no height of its
    /// own either, but it takes what it is given.
    static func drawsNothing(_ size: ViewSize) -> Bool {
        size.width == 0 && size.height == 0 && !size.isWidthFlexible && !size.isHeightFlexible
    }

    /// The single sizing routine shared by `sizeThatFits` and `renderToBuffer`,
    /// so the two passes cannot disagree about widths or height — measuring each
    /// child once at its ideal, distributing, then re-measuring heights at the
    /// allocated widths. (Previously each pass had its own copy of this logic
    /// and measured children at a different proposal, which let the reported
    /// size drift from the rendered one — e.g. a nested row measured one row
    /// taller than it rendered.)
    ///
    /// - Parameter asksIdealWidth: Whether this is the ideal-width ask
    ///   (``RenderContext/asksIdealWidth`` under a nil width), which a row
    ///   answers with its children's ideal widths summed and nothing
    ///   distributed — see the comment at the distribution.
    @MainActor func resolvedLayout(
        _ children: [ChildView], gaps: StackGaps, availableWidth: Int, asksIdealWidth: Bool = false,
        context: RenderContext
    ) -> ResolvedRowLayout {
        var probedBelowIdeal = false
        return resolvedLayout(
            children, gaps: gaps, availableWidth: availableWidth, asksIdealWidth: asksIdealWidth, context: context,
            probedBelowIdeal: &probedBelowIdeal)
    }

    /// ``resolvedLayout(_:gaps:availableWidth:asksIdealWidth:context:)``,
    /// setting `probedBelowIdeal` when it measured a child at anything but its
    /// ideal: its minimum, or the width a squeeze offered it. Those answers are
    /// not seen by ``ResolvedRowLayout/childrenAreNatural`` (a minimum's never
    /// is), so a layout kept for the pass is served under another height only
    /// without them (`HStackRowComposition.swift`).
    @MainActor func resolvedLayout(
        _ children: [ChildView], gaps: StackGaps, availableWidth: Int, asksIdealWidth: Bool = false,
        context: RenderContext, probedBelowIdeal: inout Bool
    ) -> ResolvedRowLayout {
        let count = children.count

        var ideal = [Int](repeating: 0, count: count)
        var idealHeight = [Int](repeating: 0, count: count)
        var fills = [Bool](repeating: false, count: count)
        // Which children fill the width and gave a height that may be another
        // at another width (see the heights below).
        var mayGrowTaller = [Bool](repeating: false, count: count)
        // Whether any child would take more HEIGHT if it were offered. Measured
        // here beside the width flexibility rather than assumed: `clipSizeThatFits`
        // reported a hard-coded `false`, which is the same under-reporting
        // `VStack` had on its own axis and fixed — a row containing anything
        // that fills its height (a ScrollView, a Spacer-bearing column, a
        // bordered box asked to grow) told its parent it was rigid, and the
        // parent then distributed vertical space as though nothing wanted any.
        var fillsHeight = false
        // Per child as well as in aggregate: the render's ramp placement
        // (below) reuses a child's measured height only when THAT child is
        // rigid, and one flexible sibling must not send the whole row back to
        // the measure it was avoiding.
        var childFillsHeightMask: UInt64 = 0
        // A row's size is its children's, so its claim to be natural is theirs.
        // Spacers take no part: they are not measured, and what they contribute
        // (a minimum length and a fill flag) is the same at any budget.
        var childrenAreNatural = true
        var tallestConsumedChild = 0
        // Whether every child is a spacer or draws nothing at all, so the row
        // has no rows (``drawsNoRows(spacersAlone:_:)``).
        var spacersAlone = true
        for (index, child) in children.enumerated() {
            if child.isSpacer {
                ideal[index] = child.spacerLength(along: .horizontal)
                fills[index] = true
            } else {
                // Behaviour-preserving: feed the same ideal width + reported
                // flexibility the old renderToBuffer used. The change here is
                // only that sizeThatFits now goes through this SAME routine, so
                // measure and render can no longer disagree.
                let size = child.measure(proposal: .unspecified, context: context)
                if !size.isNaturalSize { childrenAreNatural = false }
                if !Self.drawsNothing(size) { spacersAlone = false }
                tallestConsumedChild = max(tallestConsumedChild, size.height)
                // A child that came back filling the limit has no ideal width
                // of its own to add to the row's (`ContentWidthAsk.wholeContentWidth(of:limit:)`).
                ideal[index] =
                    asksIdealWidth ? ContentWidthAsk.wholeContentWidth(of: size, limit: availableWidth) : size.width
                idealHeight[index] = size.height
                fills[index] = size.isWidthFlexible
                mayGrowTaller[index] = size.isWidthFlexible && !size.isHeightFlexible && !size.isNaturalSize
                    && !size.isAsTallAtAnyWidth
                if size.isHeightFlexible {
                    fillsHeight = true
                    if index < UInt64.bitWidth { childFillsHeightMask |= 1 << UInt64(index) }
                }
            }
        }

        // Full available width + spacing: the distribution charges each gap only
        // between columns it places, so an over-wide row clips its trailing
        // columns instead of collapsing every column to zero.
        //
        // Except under the ideal-width ask, where the row offers itself only
        // its children's ideal widths and their gaps — capped at the limit,
        // which still squeezes an over-wide row as above. The leftover a
        // filler takes when the row is DRAWN is the offer's width, not the
        // row's; distributed here, it made every row holding a `Spacer` or a
        // filling frame answer the ladder's rung. SwiftUI's `HStack` answers an
        // unspecified width with the sum, not an offer — measured,
        // `HStack { Text("a"); Spacer(); Text("b") }` reports 23.5 points.
        var distributable = availableWidth
        if asksIdealWidth {
            var idealTotal = 0
            for index in ideal.indices {
                idealTotal += max(0, ideal[index])
            }
            // Who occupies the axis, by `LinearSpace.distribute`'s own rule; a
            // gap by pair is never negative, and the one `spacing` is clamped.
            let gapTotal = max(
                0, gaps.total(count: ideal.count, occupies: { fills[$0] || ideal[$0] > 0 }, extent: { ideal[$0] }))
            distributable = min(availableWidth, idealTotal + gapTotal)
        }
        // A priority decides who is offered space first (`layoutPriority(_:)`).
        // A child's minimum is measured only where it may be offered less
        // than its ideal width.
        let priorities = ChildView.layoutPriorities(of: children)
        // What a child offered less than its ideal width answered, kept for
        // the height below when it is given just that.
        var squeezed: [Int: ViewSize] = [:]
        let widths = LinearSpace.distribute(
            naturalSizes: ideal, isFlexible: fills, available: distributable, gaps: gaps,
            isSpacer: { children[$0].isSpacer }, priorities: priorities,
            minimumSize: {
                probedBelowIdeal = true
                return children[$0].minimumLength(horizontally: true, across: nil, context: context)
            },
            statedMinimum: { children[$0].statedMinimumLength(horizontally: true) },
            sizeAt: { index, offer in
                probedBelowIdeal = true
                let size = children[index].measure(proposal: ProposedViewSize(width: offer, height: nil), context: context)
                squeezed[index] = size
                return size.width
            })

        // Heights at the widths children will actually be given. A child given
        // at least its ideal width wraps no further than it did at `.unspecified`
        // (its ideal width is where it wrapped, and the allocation never exceeds
        // the available width that ideal was measured against), so its height is
        // the one already measured — reuse it. Only a child squeezed *narrower*
        // than its ideal can grow taller, so only those are re-measured. This
        // halves the per-child measures in the common (un-squeezed) case.
        //
        // From 1, a row of one line however short its children, except a row
        // of spacers alone, which has none (``drawsNoRows(spacersAlone:_:)``).
        // A child that draws nothing is never squeezed (its ideal width is 0),
        // so its height stays the 0 it measured.
        //
        // And except a child that fills the width and answers for the budget
        // it was measured in, not for all of itself (`isNaturalSize`): a
        // vertical `TextField` answers its default width, and as many lines as
        // its text takes in the whole row's. Its neighbours leave it less, so
        // it is asked again at what they do leave.
        var height = Self.drawsNoRows(spacersAlone: spacersAlone, children) ? 0 : 1
        var finalHeight = [Int](repeating: 0, count: count)
        for (index, child) in children.enumerated() where !child.isSpacer {
            let isAskedAgain = mayGrowTaller[index] && widths[index] != context.availableWidth
            if widths[index] >= ideal[index], !isAskedAgain {
                finalHeight[index] = idealHeight[index]
            } else {
                probedBelowIdeal = true
                let size =
                    squeezed[index].flatMap { $0.width == widths[index] ? $0 : nil }
                    ?? child.measure(proposal: ProposedViewSize(width: widths[index], height: nil), context: context)
                if !size.isNaturalSize { childrenAreNatural = false }
                tallestConsumedChild = max(tallestConsumedChild, size.height)
                finalHeight[index] = size.height
            }
            height = max(height, finalHeight[index])
        }

        // Explicit vertical guides are resolved HERE, off the same measured
        // heights both passes share, rather than separately off the rendered
        // buffers — measure and render must not be able to disagree about the
        // row's height, which a guide can grow past the tallest child. Spacers
        // have no visual box and take no part.
        // Asked before the arrays are built: see ``AlignmentGuideQuery/mayBeExplicit(in:)``.
        // This routine runs once per row per walk, and the three arrays below
        // exist only to be thrown away by the guard inside the run builder.
        var guideRun: AlignmentGuideRun?
        if AlignmentGuideQuery.vertical(alignment).mayBeExplicit(in: children) {
            let placed = children.indices.filter { !children[$0].isSpacer }
            guideRun = AlignmentGuideRun.vertical(
                placed.map { children[$0] },
                sizes: placed.map { (width: widths[$0], height: finalHeight[$0]) },
                alignment: alignment,
                minimumExtent: height,
                context: context)
        }

        // Gaps between the columns the row actually PLACES, not one per child.
        // PASS 3 appends a zero-width child through
        // `FrameBuffer.appendHorizontally`'s contributes-nothing branch, which
        // charges no gap — so one gap per child made this report a `spacing` per
        // `EmptyView` the row never draws: `HStack(spacing: 2) { Text("A");
        // EmptyView(); Text("B") }` measured 6 and drew "A  B" (4). `widths` is
        // the array PASS 3 assembles from, so this is the render's own count and
        // not a second guess at it — a column allocated 0 cells is clipped to
        // empty lines (`ansiAwarePrefixWithWidth` returns "" at visibleCount 0)
        // and a 0-width spacer's `FrameBuffer(emptyWithWidth: 0, …)` is all "",
        // so both take that same branch.
        let totalWidth =
            widths.reduce(0, +)
            + gaps.total(count: widths.count, occupies: { widths[$0] > 0 }, extent: { widths[$0] })
        return ResolvedRowLayout(
            widths: widths,
            totalWidth: min(totalWidth, max(0, availableWidth)),
            height: guideRun?.extent ?? height,
            fills: fills.contains(true),
            fillsHeight: fillsHeight,
            childHeights: finalHeight,
            childFillsHeightMask: childFillsHeightMask,
            guideRun: guideRun,
            childrenAreNatural: childrenAreNatural,
            tallestConsumedChild: tallestConsumedChild)
    }

    /// The explicit-guide run over the columns a lazy row actually placed, or
    /// `nil` — the common answer, which is why the question is asked before the
    /// three arrays that would carry it are built. See ``AlignmentGuideQuery/mayBeExplicit(in:)``.
    @MainActor private func placedGuideRun(
        _ collected: [(FrameBuffer, Int, ChildView?)], minimumExtent: Int, context: RenderContext
    ) -> AlignmentGuideRun? {
        let query = AlignmentGuideQuery.vertical(alignment)
        guard collected.contains(where: { $0.2?.mayHaveExplicitGuide(query) == true }) else { return nil }
        let placed = collected.compactMap { entry in entry.2.map { ($0, entry.0) } }
        return AlignmentGuideRun.vertical(
            placed.map(\.0),
            sizes: placed.map { (width: $0.1.width, height: $0.1.height) },
            alignment: alignment,
            minimumExtent: minimumExtent,
            context: context)
    }

    /// Measures the HStack without rendering.
    @MainActor package func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        // In a navigation stack's covered root, no columns (A-NAVHIDDEN-1 (b)).
        if isLazyContainer, context.drawsNoLazyRows() { return .zero }
        // A `scrollTo` searching the rows of a stack above
        // (`StackNestedSeek.swift`) asks this row only to reach the tags in
        // its views.
        if overflow == .clip, let search = ScrollKeyLocate.search(in: context), !search.marksTarget {
            return locateSizeThatFits(search, proposal: proposal, context: context)
        }
        let context = context.publishingContainerAxis(.horizontal, passesNoWidthOn: true)
        switch overflow {
        case .clip: return clipSizeThatFits(proposal: proposal, context: context)
        case .window:
            let size = windowSizeThatFits(proposal: proposal, context: withPinnedSectionScope(context))
            // A lazy row is a `ScrollPlacing` type too (`HStackPulledRow.swift`).
            context.notePulledContainer(holding: {
                StackChildren.children(of: content, context: context).laidOut.map { $0.identity(under: context) }
            })
            return size
        }
    }

    /// `.clip` size: the shared `resolvedLayout` (measure → distribute → height),
    /// reported with its analytic total width clamped to the constraint.
    @MainActor private func clipSizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        // Its children are measured in the height the row is offered, which is
        // the height its draw gives them, as SwiftUI's row proposes them its
        // own height. Measured in the context's whole height, a child whose
        // width follows its height (a `ViewThatFits`) answered for a height a
        // column dealing the row fewer rows never draws it in.
        var context = context
        context.availableHeight = proposal.height ?? context.availableHeight
        // A view that has left takes no room (`StackGlide`).
        let children = StackChildren.children(of: content, context: context).laidOut
        guard !children.isEmpty else { return ViewSize.fixed(0, 0) }
        let widthLimit = proposal.width ?? context.availableWidth
        let asksIdealWidth = proposal.width == nil && context.asksIdealWidth
        // Kept for the pass where the draw lays out as this does
        // (`HStackRowComposition.swift`).
        let layout = measuredLayout(
            of: children, widthLimit: widthLimit, asksIdealWidth: asksIdealWidth, context: context
        ).layout
        // A pulled view among the children makes this row one a column hands
        // a request to (`HStackPulledRow.swift`).
        context.notePulledContainer(holding: { children.map { $0.identity(under: context) } })
        // Natural when its children are AND the row is at least as tall as the
        // tallest answer it was built from. A row reads the vertical budget
        // nowhere: it measures children at their ideal, distributes WIDTH, and
        // reports the tallest — unclamped, so a row taller than the space it was
        // given still says so. Its own width question is the effective width
        // (`proposal.width ?? context.availableWidth`), and its children are
        // measured against `context.availableWidth`; the memo keys on both.
        //
        // The height test is the part that is easy to miss. A child's natural
        // claim only reaches budgets down to its OWN height, and a child squeezed
        // narrower than its ideal is re-measured and can come back shorter — so
        // the row can end up shorter than an answer it consumed, and claiming
        // natural there would offer the row at budgets where one of the answers
        // underneath it had already lapsed.
        //
        // Under the ideal-width ask a CAPPED row is not flexible, as a column's
        // is not (`ContentWidthAsk.wholeContentFlexibility(_:width:limit:)`): the ladder stops
        // climbing at a flexible answer that reached its budget.
        return ViewSize(
            width: layout.totalWidth,
            height: layout.height,
            isWidthFlexible: asksIdealWidth
                ? ContentWidthAsk.wholeContentFlexibility(layout.fills, width: layout.totalWidth, limit: widthLimit)
                : layout.fills,
            isHeightFlexible: layout.fillsHeight
        ).declaringNaturalSize(layout.childrenAreNatural && layout.tallestConsumedChild <= layout.height)
    }

    /// `.window` size, computed analytically from the same append-while-fits
    /// walk `renderWindow` performs (Stage 3 of "Locating things without
    /// drawing them": measuring must not render). Children accumulate left to
    /// right at their `.unspecified` measures — exactly the fit-check the
    /// render uses — and the size stops at the first column that would
    /// overflow the width limit, so the width ends on a child boundary just
    /// as the render's does; the height is the tallest fitting column's.
    /// Flexibility mirrors the fill rules: a (horizontal) spacer fills the
    /// width, and any width/height-flexible child fills its axis.
    ///
    /// A stack WITH a spacer keeps the render-based measure: spacer widths
    /// come from distributing the leftover after every sibling has rendered,
    /// which is genuinely a property of the fill, not of any one child.
    /// (`renderWindow` forfeits laziness for spacers for the same reason.)
    @MainActor private func windowSizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        context.environment.volatileReadTracker?.recordWindowedMeasure()
        var measureContext = context
        measureContext.isMeasuring = true
        // In the height offered, as the eager row's (`clipSizeThatFits`).
        measureContext.availableHeight = proposal.height ?? context.availableHeight

        let children = resolveChildViews(from: content, context: measureContext)
        guard !children.isEmpty else { return ViewSize.fixed(0, 0) }
        let widthLimit = proposal.width ?? context.availableWidth

        var widthFlexible = false
        var heightFlexible = false
        var hasSpacer = false
        var sizes: [ViewSize] = []
        sizes.reserveCapacity(children.count)
        for child in children {
            if child.isSpacer {
                hasSpacer = true
                widthFlexible = true
                sizes.append(ViewSize.fixed(0, 0))
                continue
            }
            let size = child.measure(proposal: .unspecified, context: measureContext)
            if size.isWidthFlexible { widthFlexible = true }
            if size.isHeightFlexible { heightFlexible = true }
            sizes.append(size)
        }

        if hasSpacer {
            let size = MeasureWalk.measureFixedByRendering(self, proposal: proposal, context: context)
            return ViewSize(
                width: size.width, height: size.height,
                isWidthFlexible: widthFlexible, isHeightFlexible: heightFlexible)
        }

        var width = 0
        var height = 1
        var walk = StackGapWalk(gaps(between: children, context: measureContext))
        for (index, size) in sizes.enumerated() {
            // A gap only between columns that occupy cells, as `renderWindow`
            // assembles them: see `LinearSpace.spacing(before:placedExtent:spacing:)`.
            let next = width + walk.gap(before: index, extent: size.width) + size.width
            walk.place(index, extent: size.width)
            if next > widthLimit {
                // Saturated: content extends past the limit. Report the LIMIT
                // — see the identical break in _VStackCore.windowSizeThatFits:
                // a column-boundary report a few cells under the budget ended
                // NaturalExtent.measure's ladder on its first rung, truncating
                // horizontally-scrollable content at ~the starting budget.
                // The partially-shown column's height still counts.
                width = widthLimit
                height = max(height, size.height)
                break
            }
            width = next
            height = max(height, size.height)
        }
        // The vertical twin of the run `_VStackCore.windowSizeThatFits`
        // resolves, and here for the same reason: `renderWindow` computes
        // `placedGuideRun(collected, minimumExtent: maxHeight)`, whose extent
        // an explicit `.alignmentGuide` is allowed to push PAST the tallest
        // column, and places every buffer into the smaller of that extent and
        // the height the row was given, drawing what hangs below that height
        // past it (decisions B-GUIDE-1). Taking the tallest alone measured
        // shorter than the render drew. Costs nothing where no column sets a
        // guide — `AlignmentGuideQuery.mayBeExplicit` is asked first — which is almost always.
        let guideRun = AlignmentGuideQuery.vertical(alignment).mayBeExplicit(in: children)
            ? AlignmentGuideRun.vertical(
                children,
                sizes: sizes.map { (width: $0.width, height: $0.height) },
                alignment: alignment,
                minimumExtent: height,
                context: measureContext)
            : nil
        return ViewSize(
            width: width, height: guideRun?.extent ?? height,
            isWidthFlexible: widthFlexible, isHeightFlexible: heightFlexible)
    }

    @MainActor package func renderToBuffer(context: RenderContext) -> FrameBuffer {
        // In a navigation stack's covered root, no columns, their state kept
        // for the pop (A-NAVHIDDEN-1 (b)).
        if isLazyContainer, context.drawsNoLazyRows() { return FrameBuffer() }
        let context = context.publishingContainerAxis(.horizontal, passesNoWidthOn: true)
        // A row holding a pulled view draws the band a request asks for
        // (`HStackPulledRow.swift`).
        if let pulled = renderPulledRow(context: context) { return pulled }
        switch overflow {
        case .clip: return renderClip(context: context)
        case .window:
            let drawn = renderWindow(context: scopingPinnedSections(context))
            ScrollContentReply.journal(from: context)
            return drawn
        }
    }

    /// `.clip` render (eager `HStack`): the shared `resolvedLayout` distributes
    /// the width (clipping trailing columns at the cell), children render into the
    /// row height, are vertically aligned, and the row is clamped.
    @MainActor private func renderClip(context: RenderContext) -> FrameBuffer {
        // A view that has left takes no room, and is drawn where it was while
        // its removal plays (`StackGlide`). Resolved and laid out by this
        // row's measure, where this draw would resolve and lay out the same
        // (`HStackRowComposition.swift`).
        let drawn = drawnRow(context: context)
        let split = drawn.split
        let children = split.laidOut
        guard let layout = drawn.layout else {
            // Nothing laid out, and still what has left may be playing: the
            // slot an `if` keeps, or a column the change took out with a
            // transition of its own. Asked, too, so the record lasts for a
            // column that comes to fade in (`ChildFade`).
            return context.glidingStackBuffer(
                [], buffers: [], at: [], departing: split.departing, width: 0, height: 0) ?? FrameBuffer()
        }

        let gaps = drawn.gaps
        let finalWidths = layout.widths
        // What the columns are drawn in: no scroll window where none of them
        // is at its origin, as no column among several is (WINDOW-KEY-2).
        let rowsContext = context.withholdingScrollWindow(from: [children, split.departing].joined())

        // The row is as tall as the tallest child, bounded by the space the
        // stack itself was given. Children render into exactly this height
        // so a child squeezed narrow enough to wrap truncates (with an
        // ellipsis) instead of silently spilling an extra row that the
        // parent — which measured the stack as shorter — then clips.
        //
        // No rows at all for a row of spacers alone
        // (``drawsNoRows(spacersAlone:_:)``): the spacers below are then blocks
        // of no rows that still declare their widths, and `appendHorizontally`
        // adds those up, so the row comes out a buffer of no lines as wide as
        // it measured. A column keeps that width (`appendVertically`), and a
        // row stands it a column wide.
        let rowHeight = max(layout.minimumRows, min(layout.height, context.availableHeight))
        // Empty children (e.g. `if false { ChildView() }`, which
        // ViewBuilder lowers to `Optional<ChildView>.none`, and
        // `EmptyView()`) are filtered from layout entirely: they
        // contribute no width, and FrameBuffer.appendHorizontally
        // drops the spacing slot they would otherwise have claimed.
        // This matches SwiftUI's HStack semantics — a non-rendering
        // child is treated as if it weren't in the children list at
        // all. To reserve a column regardless, opt in with a sized
        // placeholder (Color.clear.frame(width: 1), Spacer with an
        // explicit width, etc.) — note that EmptyView() in an else
        // branch will also be filtered.
        // Children render before any of them is placed: an explicit
        // `.alignmentGuide` is resolved against the size a child actually
        // rendered at, and the row's height can grow past the tallest child
        // when a guide pushes one down.
        // A `.gradientExtent(.subtree)` ramp needs each child to know where it
        // sits in the rectangle the ramp spans. Horizontally that is exactly
        // what `resolvedLayout` just distributed — exact. Vertically it is not:
        // alignment is applied below, off the rendered heights, so it is taken
        // from the measured ones, which is what they are for.
        // The row's own content size, from the distribution above — the same
        // service `VStack` performs for an enclosing `.gradientExtent(.subtree)`.
        // Read from `resolvedLayout` rather than recomputed: this WAS a second
        // copy of the sum-and-clamp, spacing rule included, and `totalWidth` is
        // the same expression over the same widths (`min(sum + gaps,
        // availableWidth)`, and `resolvedLayout` was handed this very
        // `context.availableWidth`).
        let gradientFrame = context.gradientContentFrame(
            width: layout.totalWidth, height: rowHeight)
        var gradientX = 0
        var gradientWalk = StackGapWalk(gaps)
        var buffers: [FrameBuffer?] = []
        buffers.reserveCapacity(children.count)
        for (index, child) in children.enumerated() {
            // The ramp advances by what the row DRAWS. A column of no cells is
            // appended through `appendHorizontally`'s contributes-nothing branch
            // and earns no gap, so it must not push the ramp along by one
            // either. Nor does a column before any column has drawn cells,
            // because that same branch withholds the gap while nothing has been
            // placed yet (its `spacingApplied = priorWidth > 0 ? spacing : 0`),
            // so a LEADING empty child must not indent the ramp.
            gradientX += gradientWalk.gap(before: index, extent: finalWidths[index])
            gradientWalk.place(index, extent: finalWidths[index])
            var childContext = rowsContext
            // A spacer renders nothing and takes no ramp position: its context
            // is never used, so nothing is measured or built for it.
            if context.placesChildren, !child.isSpacer {
                // The height the child will stand in the row at. For a rigid
                // child it is the height `resolvedLayout` already measured —
                // at the width the child is about to be rendered at — because
                // a height proposal of `rowHeight` cannot change a rigid
                // answer: `rowHeight` is at least every measured height unless
                // the stack itself was clamped, and a clamped child reports
                // `rowHeight` either way, leaving no slack in both readings.
                // Only a child that FILLS its height answers a height proposal
                // differently (it takes it), so only that child is asked
                // again. Measuring every child here a second time was ~20% of
                // the row's render on the `gradients` stress page.
                let childHeight =
                    layout.fillsHeight(ofChildAt: index)
                    ? child.measure(
                        proposal: ProposedViewSize(width: finalWidths[index], height: rowHeight),
                        context: rowsContext
                    ).height
                    : layout.childHeights[index]
                let slack = max(0, rowHeight - childHeight)
                let y =
                    switch alignment {
                    case .top: 0
                    case .bottom: slack
                    default: slack / 2
                    }
                childContext = rowsContext.placingChild(gradient: gradientFrame, x: gradientX, y: y)
            }
            buffers.append(
                child.isSpacer
                    ? nil
                    : child.render(
                        width: finalWidths[index], height: rowHeight, context: childContext))
            gradientX += finalWidths[index]
        }

        // The guide run came from `resolvedLayout`, off the same measured
        // heights `sizeThatFits` reported — not off these buffers — so the two
        // passes cannot disagree about where a guided child sits.
        let guideRun = layout.guideRun

        // Where each child lands. While any of them is still on its way there
        // under an animation, or a view that has left is still leaving, the
        // row is drawn as each of them is (`StackGlide`).
        let row = rowPlacements(
            buffers: buffers, widths: finalWidths, gaps: gaps, rowHeight: rowHeight, guideRun: guideRun)
        // A child with a z-index of its own is drawn in its place in that
        // order, over the siblings below it wherever they overlap; and so is
        // every child of a row where a negative gap overlaps two.
        if let gliding = context.glidingStackBuffer(
            children, buffers: buffers, at: row.targets, departing: split.departing,
            width: row.width, height: row.height)
            ?? context.zOrderedStackBuffer(
                children, buffers: buffers, at: row.targets, width: row.width, height: row.height,
                overlapping: gaps.uniform < 0)
        {
            reportTargetLayout(buffers: buffers, spacerWidths: finalWidths, gaps: gaps, context: context)
            resolveColumnSeek(
                buffers: buffers, spacerWidths: finalWidths, gaps: gaps, children: children, context: context)
            reportColumnSample(buffers: buffers, spacerWidths: finalWidths, gaps: gaps, context: context)
            return gliding.clamped(toWidth: context.availableWidth, height: context.availableHeight)
        }

        var result = FrameBuffer()
        var placedIndex = 0
        // `appendHorizontally` charges the gap it is handed only between two
        // pieces that both draw cells; the walk names which gap that is.
        var walk = StackGapWalk(gaps)
        for index in children.indices {
            guard let buffer = buffers[index] else {
                let width = finalWidths[index]
                result.appendHorizontally(
                    FrameBuffer(emptyWithWidth: width, height: rowHeight),
                    spacing: walk.gap(before: index, extent: width))
                walk.place(index, extent: width)
                continue
            }
            defer { placedIndex += 1 }
            // A child shorter than the row is positioned within it by
            // `alignment` (top/center/bottom). Without this every child is
            // top-pinned, because `appendHorizontally` only top-aligns.
            // A guided run taller than the row keeps every guide on one line,
            // and what hangs below the row is drawn past it (decisions
            // B-GUIDE-1).
            let aligned =
                guideRun.map {
                    buffer.placedVerticallyDrawingOverhang(
                        inHeight: rowHeight, topPadding: $0.offsets[placedIndex], isMeasuring: context.isMeasuring)
                } ?? buffer.verticallyAligned(toHeight: rowHeight, alignment: alignment)
            result.appendHorizontally(aligned, spacing: walk.gap(before: index, extent: aligned.width))
            walk.place(index, extent: aligned.width)
        }

        reportTargetLayout(buffers: buffers, spacerWidths: finalWidths, gaps: gaps, context: context)
        resolveColumnSeek(buffers: buffers, spacerWidths: finalWidths, gaps: gaps, children: children, context: context)
        reportColumnSample(buffers: buffers, spacerWidths: finalWidths, gaps: gaps, context: context)

        // Final guard: the assembled row never exceeds the space we were given,
        // even when inter-child spacing alone would overflow a tiny terminal.
        return result.clamped(toWidth: context.availableWidth, height: context.availableHeight)
    }

    /// What a lazy row holding `spacerCount` spacers renders before its walk:
    /// every column (`nil` for a spacer), and each spacer's share of what they
    /// leave — the quotient, and the remainder handed out a column at a time.
    /// Nothing at all for a row with none, which keeps its laziness.
    @MainActor private func windowSpacerShares(
        _ children: [ChildView], spacerCount: Int, gaps: StackGaps, context: RenderContext,
        columnContext: (Int) -> RenderContext
    ) -> (eagerBuffers: [FrameBuffer?], spacerWidth: Int, spacerRemainder: Int) {
        guard spacerCount > 0 else { return ([], 0, 0) }
        let availableWidth = context.availableWidth
        let eagerBuffers = children.enumerated().map { index, child in
            child.isSpacer
                ? nil
                : child.render(
                    width: availableWidth, height: context.availableHeight,
                    context: columnContext(index))
        }
        let fixedWidth = eagerBuffers.compactMap { $0?.width }.reduce(0, +)
        // Gaps between the columns that will occupy cells — every spacer and
        // every column that drew some — the count `LinearSpace.distribute`
        // reserves for the eager row. One per child left a Spacer beside an
        // `EmptyView` a `spacing` short of flush.
        let totalSpacing = gaps.total(
            count: children.count,
            occupies: { children[$0].isSpacer || (eagerBuffers[$0]?.width ?? 0) > 0 },
            extent: { eagerBuffers[$0]?.width ?? 0 })
        let availableForSpacers = max(0, availableWidth - fixedWidth - totalSpacing)
        return (eagerBuffers, availableForSpacers / spacerCount, availableForSpacers % spacerCount)
    }

    /// `.window` render (lazy `LazyHStack`): append whole children left-to-right
    /// while they fit `availableWidth`, stopping at the first that won't. Columns
    /// beyond the available width are never rendered.
    /// `.window` render (lazy `LazyHStack`): append whole children left-to-right
    /// while they fit `availableWidth`, stopping at the first that won't.
    /// Children beyond that first overflow are never rendered (when no Spacer
    /// is present).
    ///
    /// Children resolve through the two-pass `ChildView` API — the same one the
    /// `.clip` path uses — so `ChildViewProvider` content (a `ForEach`, above
    /// all) expands to its individual columns with per-child identities. The
    /// legacy single-pass `ChildInfo.infos` used here before only expanded
    /// `ChildInfoProvider`s, which `ForEach` is not, so `LazyHStack { ForEach }`
    /// rendered nothing at all (issue #8).
    @MainActor private func renderWindow(context: RenderContext) -> FrameBuffer {
        let children = resolveChildViews(from: content, context: context)
        guard !children.isEmpty else { return FrameBuffer() }
        let availableWidth = context.availableWidth

        // A ramp spanning this row needs each column's place in it before the
        // column renders, and this path renders as it walks — so the placement
        // is measured up front, stopping at the same fold the walk will. Costs
        // nothing without a `.gradientExtent(.subtree)` above.
        let gaps = gaps(between: children, context: context)
        let (gradientFrame, gradientOffsets) = windowGradientPlacement(children, gaps: gaps, context: context)
        func columnContext(_ index: Int) -> RenderContext {
            guard index < gradientOffsets.count else { return context }
            return context.placingChild(
                gradient: gradientFrame, x: gradientOffsets[index].x, y: gradientOffsets[index].y)
        }

        // Spacer distribution (same as HStack) needs every non-spacer child's
        // rendered width up front, so the presence of a Spacer forfeits the
        // early-stop: pre-render everything, as the single-pass path always
        // did. The common spacer-less lazy stack keeps its laziness below.
        let spacerCount = children.count { $0.isSpacer }
        let (eagerBuffers, spacerWidth, spacerRemainder) = windowSpacerShares(
            children, spacerCount: spacerCount, gaps: gaps, context: context, columnContext: columnContext)

        // === PASS 1: Collect the children that fit (rendering on demand)
        //             and compute the max height ===
        // Each entry: (buffer, spacingBefore, isSpacer). The walk stops at the
        // first child that would overflow.
        var collected: [(FrameBuffer, Int, ChildView?)] = []
        // No rows for a row of spacers alone, as `resolvedLayout` decides it
        // for the eager row (``drawsNoRows(spacersAlone:_:)``): wherever there
        // is a spacer every other column was rendered above, so its buffer
        // answers whether it draws anything (no cells either way).
        let drawsSomething = eagerBuffers.contains { $0.map { $0.width > 0 || $0.height > 0 } ?? false }
        var maxHeight = spacerCount > 0 && !drawsSomething ? 0 : 1
        var currentWidth = 0
        var spacerIndex = 0

        // Every gap below is `LinearSpace.spacing(before:placedExtent:spacing:)`'s
        // rule, by pair (`StackGapWalk`), the rule PASS 2's
        // `appendHorizontally` applies: a column of no cells earns none.
        // Charged per index, the fit-check spent a gap per `EmptyView` that
        // PASS 2 never drew, and stopped before a column that fitted.
        var walk = StackGapWalk(gaps)
        for (index, child) in children.enumerated() {
            if child.isSpacer {
                let extraWidth = spacerIndex < spacerRemainder ? 1 : 0
                let width = max(child.spacerLength(along: .horizontal), spacerWidth + extraWidth)
                let spacingToApply = walk.gap(before: index, extent: width)
                if currentWidth + spacingToApply + width > availableWidth { break }
                // Spacer height is set to maxHeight in pass 2
                collected.append((FrameBuffer(emptyWithWidth: width, height: 1), spacingToApply, nil))
                currentWidth += spacingToApply + width
                walk.place(index, extent: width)
                spacerIndex += 1
            } else if spacerCount > 0 {
                let buffer = eagerBuffers[index]!
                let spacingToApply = walk.gap(before: index, extent: buffer.width)
                if currentWidth + spacingToApply + buffer.width > availableWidth { break }
                maxHeight = max(maxHeight, buffer.height)
                collected.append((buffer, spacingToApply, child))
                currentWidth += spacingToApply + buffer.width
                walk.place(index, extent: buffer.width)
            } else if !appendWindowColumn(
                child, index: index,
                walk: &walk, collected: &collected, currentWidth: &currentWidth,
                maxHeight: &maxHeight, context: context, columnContext: columnContext(index))
            {
                break
            }
        }

        reportTargetLayout(collected: collected, context: context)
        resolveColumnSeek(collected: collected, context: context)
        reportColumnSample(collected: collected, context: context)

        // === PASS 2: Apply vertical alignment and build result ===
        // Explicit guides resolve over the columns actually placed — a lazy row
        // stops at the first child that will not fit, so that is the run. A run
        // taller than the space the row was given is placed as the eager row
        // places it: every guide on one line, each column padded to that space,
        // not to the run, and what hangs below drawn past it (decisions
        // B-GUIDE-1) — padded to the run, a push of up to 2^20 rows built that
        // many lines for each column, every frame (decisions B-GUIDE-2).
        let guideRun = placedGuideRun(collected, minimumExtent: maxHeight, context: context)
        let finalHeight = guideRun.map { min($0.extent, max(0, context.availableHeight)) } ?? maxHeight

        // A column the change put in fades in; one with a removal of its own
        // plays it where it was (`WindowedRowFade`).
        var fade = WindowedRowFade(context: context)
        var zOrder = WindowedZOrder(horizontally: true)
        var result = FrameBuffer()
        var placedIndex = 0
        for (buffer, spacingToApply, child) in collected {
            guard let child else {
                result.appendHorizontally(
                    FrameBuffer(emptyWithWidth: buffer.width, height: finalHeight),
                    spacing: spacingToApply)
                continue
            }
            defer { placedIndex += 1 }
            let x = result.width + FrameBuffer.appliedGap(spacingToApply, after: result.width, before: buffer.width)
            let buffer = fade.drawn(
                buffer, WindowedRow(child, under: context.identity), x: x,
                y: guideRun?.offsets[placedIndex] ?? alignment.childOffset(childHeight: buffer.height, in: maxHeight))
            let aligned =
                guideRun.map {
                    buffer.placedVerticallyDrawingOverhang(
                        inHeight: finalHeight, topPadding: $0.offsets[placedIndex], isMeasuring: context.isMeasuring)
                } ?? buffer.verticallyAligned(toHeight: maxHeight, alignment: alignment)
            zOrder.append(aligned, of: child, to: &result, spacing: spacingToApply)
        }
        // Drawn again in ascending z-index where a drawn row has one of its own
        // (`WindowedZOrder`).
        return fade.finish(
            drawingOver: zOrder.finish(result, context: context),
            isRow: WindowedRow.isAmong(children, under: context.identity))
    }

    /// Measures and renders one non-spacer column in ``renderWindow(context:)``.
    /// Flexible children receive the remaining width after reserving their gap
    /// so zero-width fills or trailing frames neither drop nor clip away.
    @MainActor
    private func appendWindowColumn(
        _ child: ChildView, index: Int,
        walk: inout StackGapWalk, collected: inout [(FrameBuffer, Int, ChildView?)],
        currentWidth: inout Int, maxHeight: inout Int,
        context: RenderContext, columnContext: RenderContext
    ) -> Bool {
        let availableWidth = context.availableWidth
        let measured = child.measure(proposal: .unspecified, context: context)
        let gap = walk.gap(
            before: index, extent: measured.isWidthFlexible ? max(1, measured.width) : measured.width)
        let remaining = availableWidth - currentWidth - gap
        if remaining <= 0 || (!measured.isWidthFlexible && currentWidth + gap + measured.width > availableWidth) {
            if remaining > 0 {
                let buffer = child.render(
                    width: measured.isWidthFlexible ? remaining : measured.width,
                    height: columnContext.availableHeight, context: columnContext)
                let clipped = buffer.clamped(toWidth: remaining, height: buffer.height)
                maxHeight = max(maxHeight, clipped.height)
                collected.append((clipped, gap, child))
                currentWidth += gap + clipped.width
            } else if gap > 0, availableWidth - currentWidth > 0 {
                let spacingShown = min(gap, availableWidth - currentWidth)
                collected.append((FrameBuffer(emptyWithWidth: spacingShown, height: 1), 0, nil))
                currentWidth += spacingShown
            }
            return false
        }
        let offerWidth = measured.isWidthFlexible ? remaining : availableWidth
        let buffer = child.render(width: offerWidth, height: columnContext.availableHeight, context: columnContext)
        let renderedGap = walk.gap(before: index, extent: buffer.width)
        if currentWidth + renderedGap + buffer.width > availableWidth {
            let clipWidth = max(0, availableWidth - currentWidth - renderedGap)
            if measured.isWidthFlexible, clipWidth > 0 {
                let clipped = buffer.clamped(toWidth: clipWidth, height: buffer.height)
                maxHeight = max(maxHeight, clipped.height)
                collected.append((clipped, renderedGap, child))
                currentWidth += renderedGap + clipped.width
            }
            return false
        }
        maxHeight = max(maxHeight, buffer.height)
        collected.append((buffer, renderedGap, child))
        currentWidth += renderedGap + buffer.width
        walk.place(index, extent: buffer.width)
        return true
    }
}

// MARK: - Guides Through the Row

@MainActor extension HStack {
    /// Its content's answer: the row lays its content out as its own children,
    /// so a guide in any of them can be the row's to report.
    public static var _providesAlignmentGuide: Bool { Content._providesAlignmentGuide }
}

@MainActor extension _HStackCore {
    /// See ``HStack/_providesAlignmentGuide``.
    package static var _providesAlignmentGuide: Bool { Content._providesAlignmentGuide }
}

@MainActor extension _HStackCore: AlignmentGuideQuerying {
    /// The guide the row's children give, each moved by where the row puts
    /// it, merged by the guide's rule — SwiftUI's measured behaviour. An edge
    /// or centre guide only out of a row that is statically one view
    /// (``AlignmentGuideQuery/staysInside(contentOf:)``).
    ///
    /// The placement is `renderClip`'s, from the same `resolvedLayout` both of
    /// the row's passes share: widths distributed over `dimensions.width` and
    /// laid end to end (a column of no cells earns no gap), and the row's own
    /// guide run or its alignment down. A lazy row answers nothing, as a lazy
    /// column does not.
    package func explicitGuide(
        _ query: AlignmentGuideQuery, in dimensions: ViewDimensions, context: RenderContext
    ) -> Double? {
        guard overflow == .clip, !query.staysInside(contentOf: Content.self) else { return nil }
        let context = context.publishingContainerAxis(.horizontal, passesNoWidthOn: true)
        let children = StackChildren.children(of: content, context: context).laidOut
        guard query.mayBeExplicit(in: children) else { return nil }
        let gaps = gaps(between: children, context: context)
        let layout = resolvedLayout(children, gaps: gaps, availableWidth: dimensions.width, context: context)
        let rowHeight = max(layout.minimumRows, min(layout.height, dimensions.height))
        var frames: [(x: Int, y: Int, width: Int, height: Int)] = []
        frames.reserveCapacity(children.count)
        var x = 0
        var walk = StackGapWalk(gaps)
        var placedIndex = 0
        for (index, child) in children.enumerated() {
            let width = layout.widths[index]
            x += walk.gap(before: index, extent: width)
            walk.place(index, extent: width)
            if child.isSpacer {
                frames.append((x: x, y: 0, width: width, height: 0))
            } else {
                let height = layout.childHeights[index]
                let y =
                    layout.guideRun?.offsets[placedIndex]
                    ?? alignment.childOffset(childHeight: height, in: rowHeight)
                frames.append((x: x, y: y, width: width, height: height))
                placedIndex += 1
            }
            x += width
        }
        return query.mergedExplicitValue(of: children, frames: frames, context: context)
    }
}

// MARK: - Equatable

// `Stacks+RecheckedByParts.swift` compares its parts as this does: a stored property added here joins
// both. Synthesized, so it compares every stored property. Not a hand-written `static func ==`: a public one
// joins the overloads that every `==` in an app's code is checked against (TC3-API-COST).
extension HStack: Equatable where Content: Equatable {}
