//  🖥️ TUI — A Terminal UI framework for Swift
//  _ListCore.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUIFoundation
import TUIView

// MARK: - List Core (Internal Rendering)

/// `_ListCore`'s `StateStorage` slots, by name — the same two as `_TableCore`'s,
/// though not at the same indices.
///
/// Required of every `_*Core` ("never use bare integer literals for
/// `propertyIndex`"), and written out as `propertyIndex: 1  // focusID` at three
/// call sites until now, where a comment is the only thing saying which slot
/// that is and nothing checks it.
///
/// NEGATIVE — range -80 in ``StateStorage/StateKey``'s table — because a List
/// draws some of its caller's content at its OWN identity: a lone row that is
/// the whole content (`List { Counter() }`), and a lone `Section`'s content,
/// both through the single-row fallback of the row extraction; and a view of
/// the app's own whose body the list looks into for its rows
/// (`ListRowsBody.body(of:context:)`) is bound there too, exactly where drawing it
/// would bind it. A view of the app's own binds its `@State` from index 0, and
/// these were 0 and 1: the first `@State` and the handler replaced each
/// other's box on every frame, the types differing, so the row's state and the
/// list's cursor both came back at their defaults each time. (The rows of a `ForEach` do sit under
/// child identities, which is what this comment used to claim of every row.)
/// `_TableCore` keeps `0...`: a table draws no caller content at its own
/// identity. At file scope rather than nested, because `_ListCore` is generic
/// and a nested type inherits that generic context, where a `static let` is not
/// allowed (`_ImageCore` and `_UserResizableCore` do the same).
enum StateIndex {
    /// The persisted ``ItemListHandler`` — selection, cursor, scroll offset.
    static let handler = -80
    /// The focus id, persisted so it survives a frame where the declaration is
    /// momentarily absent (see `FocusRegistration.persistFocusID`).
    static let focusID = -81
    /// The row menu — the selection menu's — and what it was opened on
    /// (``RowMenuState``).
    static let rowMenu = -82
    // The pull is SCROLL-FIT's.
    /// Whether the rows were found taller than a line (``ListPulledPitch``),
    /// for a list a scroll view's pull draws a band of (`_ListCore+Pulled.swift`).
    static let pulledPitch = -83
    /// The rows' version (``DataVersion``), which the widest-row entry is
    /// compared by (`_ListCore.widestRowMemoKey`): kept here, where the writes
    /// that sweep that entry do not reach it.
    static let rowsVersion = -84
    /// Whether the list, sized to fit, is as wide as its rows and a
    /// scrollbar beside them (``ListHugBar``).
    static let hugBar = -85
}

/// Whether a list sized to fit keeps the cells a scrollbar beside its rows
/// takes: what its measure added to the widest row, for its drawing to add
/// the same, and for the frame that finds the rows have come to overflow, or
/// to fit, to change.
@MainActor
final class ListHugBar {
    var reserved: Bool

    init(reserved: Bool) { self.reserved = reserved }
}

/// Internal core view that handles list rendering inside a
/// ContainerView.
///
/// # Interaction model
///
/// Selection, focus, and scroll position are three independent
/// concepts:
///
/// - **Scroll position** is moved by the mouse wheel (3 lines per
///   tick by default — see ``ViewConstants/mouseWheelScrollLines``).
///   Wheel scrolling NEVER changes the selection or the focused
///   row; it can scroll either out of view. This matches every
///   major desktop list-view convention (Finder, Explorer, VS
///   Code, etc.). The previous "wheel = arrow key" implementation
///   made unfocused lists look unscrollable until the invisible
///   selection bumped the viewport edge — exactly the wrong UX.
///
/// - **Selection / focus** is moved by the arrow keys when the
///   list itself has focus, and by clicking a row. Pressing an
///   arrow on a focused list whose selection has been scrolled
///   off-screen scrolls the viewport back to the new selection,
///   via the usual ``ItemListHandler/ensureFocusedItemVisible``
///   path.
///
/// - **Selection visibility when unfocused** defaults to hidden
///   (a desaturated highlight is too noisy in many contexts).
///   Opt-in with ``View/unfocusedSelectionVisibility(_:)``.
struct _ListCore<SelectionValue: Hashable, Content: View>: View, Renderable, Layoutable {
    let title: String?
    let titleSource: LocalizedTextSource?
    let content: Content
    let footer: AnyView?
    let singleSelection: Binding<SelectionValue?>?
    let multiSelection: Binding<Set<SelectionValue>>?
    let selectionMode: SelectionMode
    let focusID: String?
    let isDisabled: Bool
    let showFooterSeparator: Bool

    /// The horizontal cells `renderPlainLine`/`renderLineWithBadge` add around a
    /// row's content: a 1-cell gutter on the left and at least 1 cell of padding on
    /// the right. Row-width proposals must subtract this so a width-greedy row
    /// still fits the interior after composition.
    static var rowGutter: Int { 2 }

    var body: Never {
        fatalError("_ListCore renders via Renderable")
    }

    /// The list's title resolved under `context`'s subtree `\.locale`.
    func resolvedTitle(in context: RenderContext) -> String? {
        title.map { titleSource?.relocalizedWords(in: context) ?? $0 }
    }

    /// The row menu's slot in this list's state storage, for the extension
    /// that keeps the menu (`_ListCore+RowMenu.swift`).
    static var rowMenuStateIndex: Int { StateIndex.rowMenu }

    /// The handler's and the pulled pitch's slots, for the pull
    /// (`_ListCore+Pulled.swift`).
    static var handlerStateIndex: Int { StateIndex.handler }
    static var pulledPitchStateIndex: Int { StateIndex.pulledPitch }

    /// The List is greedy on both axes: it fills the width it is offered and pads
    /// to fill the height. So its size is simply the offered space — and crucially
    /// no rows are built or measured here. Previously, being `Renderable`-only,
    /// the layout measure pass discovered the List's size by rendering the whole
    /// list (windowed, but still the visible rows) every frame; now the measure
    /// pass is O(1).
    ///
    /// Both axes are reported *flexible* (the offered extent is a minimum, per
    /// the ``ViewSize`` contract, which names `List` as the canonical
    /// height-filling view). Reporting the filled height as *fixed* — as this
    /// once did — made every unframed List an immovable full-height demand, so
    /// sibling Lists in a `VStack` starved: the distributor's overflow branch
    /// placed the first at full height and collapsed the rest to zero (issue
    /// #6). Flexible height instead lands in the weighted-share branch, which
    /// splits the column evenly. Hugging content is opt-in via
    /// `.fixedSize(horizontal:)`, which proposes an unbounded width.
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        // A list without a selection is measured as one keyed by `Int` (`_ListCore+Selectionless.swift`).
        if let keyed = keyedByIntWithoutSelection { return keyed.sizeThatFits(proposal: proposal, context: context) }
        // In a navigation stack's covered root, no rows: what it takes building
        // none (A-NAVHIDDEN-1 (b)).
        if context.drawsNoLazyRows() { return context.coveredCollectionSize(proposal: proposal) }
        // A `scrollTo` searching the rows of a column above (SCROLL-FIT)
        // asks only whether a row here carries its key.
        if let search = ScrollKeyLocate.search(in: context),
            !search.marksTarget
        {
            answerSearch(search, context: context)
            return .zero
        }
        // Pulled, its content's height, held (`_ListCore+Pulled.swift`).
        // Offered no height and not pulled, its content's (`naturalHeight`).
        // At the width proposed, grounded into the context as `Grid` grounds
        // its own: a row proposes a width and leaves the context at the whole
        // row's, where the rows' lines were counted at a width the list is
        // not drawn at, and a list sized to its rows scrolled inside itself.
        var grounded = context
        grounded.availableWidth = proposal.width ?? context.availableWidth
        let pulled = pulledHeight(context: grounded) ?? naturalHeight(proposal: proposal, context: grounded)
        let height = pulled ?? proposal.height ?? context.availableHeight
        // Default: greedy on both axes, no rows built — the O(1) measure that
        // makes the layout pass cheap.
        guard context.environment.fixedSizeWidth else {
            return ViewSize(
                width: context.fillingWidth(proposal: proposal), height: height,
                isWidthFlexible: true, isHeightFlexible: pulled == nil)
        }
        // `.fixedSize(horizontal:)`: hug content — the widest of ALL rows, stable
        // across scroll. Opt-in, so building the rows to measure them is fine, and
        // the reported width is fixed (not flexible) so a stack hugs around it.
        //
        // The height stays flexible: hugging is a statement about the width, and
        // the list still fills the height it is given, as it does unhugged. Fixed,
        // it was an immovable demand for the whole column, and a view stacked
        // below a hugging list — a sidebar's footer — was pushed off the bottom.
        return ViewSize(
            width: allRowsContentWidth(context: context.drawingListSectionChrome()), height: height,
            isWidthFlexible: false, isHeightFlexible: pulled == nil)
    }

    /// Tells the links in `source`'s rows, through `restrictions`, which rows
    /// are the list's to choose (a selection) or to follow from (none): a row
    /// of content, not a header, a footer, or a static row with no tag the
    /// selection can hold. A link in such a row is drawn as its label
    /// (``RowEditRestrictions/drawsLinkAsRowContent(measuring:followable:)``).
    /// The drawing's rows and the walk of a list sized to fit ask alike.
    ///
    /// Weak: the rows' thunks hold the collector, through their context, and
    /// the source holds them.
    func tellLinks(whichRowsAreContent source: RowSource<SelectionValue>, in restrictions: RowEditRestrictions) {
        let isContent: @MainActor (Int) -> Bool = { [weak source] row in
            if case .content? = source?.type(at: row) { return true }
            return false
        }
        if singleSelection != nil || multiSelection != nil {
            restrictions.rowIsSelectable = isContent
        } else {
            // Owner ruling PL-LINKFACE (a), 2026-11-30: a link row in a list
            // without a selection is drawn as its label too, the list
            // following the link on the row's Return or a click.
            restrictions.rowFollowsLinks = isContent
        }
    }

    /// The List's hugged width: the widest of every row (plus a title and the
    /// border), independent of the scroll position. Only used on the
    /// `.fixedSize(horizontal:)` path. Clears the fixed-size flag for the rows so
    /// the request doesn't leak into their own content.
    private func allRowsContentWidth(context: RenderContext) -> Int {
        let (rowContext, restrictions) = rowMeasuringContext(context, width: context.availableWidth, hugging: true)
        let widest: Int
        var rowCount: Int?
        if let signed = content as? any _ListRowsSigning, let signature = signed.rowsSignature,
            let served = servedWidestRow(signature: signature, context: rowContext)
        {
            // Rows that say what they draw, drawing what they did when the
            // width was kept: served without reading them (``_SignedListRows``).
            widest = served
        } else {
            let source = extractRows(from: content, context: rowContext)
            rowCount = source.count
            // And row by row, once the rows are known, as the drawing asks: a
            // row the list cannot choose, a static row with no tag its
            // selection can hold, draws its link as a button, and was measured
            // as its label (HUNT-FITWIDTH, 2026-12-01).
            tellLinks(whichRowsAreContent: source, in: restrictions)
            widest = widestRowWidth(source: source, context: rowContext)
        }
        let titleWidth = resolvedTitle(in: context).map { context.spelled($0).strippedLength + 2 } ?? 0
        // The widest row still gets its gutters when composed, so the hugged
        // width must include them or the row's trailing cells are clipped — and
        // the style's border and row padding around them, for the same reason.
        // And the cells a scrollbar beside the rows takes from them, where the
        // list draws one (``hugReservesBar(rowCount:context:)``).
        let barCells = Self.cellsForBar(hugReservesBar(rowCount: rowCount, context: context), in: context.environment)
        return max(widest + Self.rowGutter + barCells, titleWidth) + context.environment.listStyle.horizontalChrome
    }

    /// What the rows are measured in outside the drawing, `width` cells for
    /// each: their container's, as the drawing's rows are, and so as deep, and
    /// told what a list's rows are. With it, what they say of themselves,
    /// which knows a link in a row is its label, as it is drawn
    /// (``RowEditRestrictions/drawsLinkAsRowContent(measuring:followable:)``).
    private func rowMeasuringContext(
        _ context: RenderContext, width: Int, hugging: Bool
    ) -> (context: RenderContext, restrictions: RowEditRestrictions) {
        var rowContext = context
        rowContext.environment.fixedSizeWidth = false
        rowContext.availableWidth = width
        Self.claimRowText(in: &rowContext.environment)
        Self.tellRows(hugging: hugging, in: &rowContext.environment)
        rowContext = Self.publishingRowsContainer(
            rowContext, width: width, listHeight: context.availableHeight, noting: false)
        let restrictions = RowEditRestrictions()
        if singleSelection != nil || multiSelection != nil {
            restrictions.rowIsSelectable = { _ in true }
        } else {
            restrictions.rowFollowsLinks = { _ in true }
        }
        rowContext.environment.listRowEditRestrictions = restrictions
        return (rowContext, restrictions)
    }

    /// The lines the rows take together at the width the list draws them at:
    /// every row measured, up to ``rowsMeasuredForHeight`` of them. A longer
    /// list ends past the screen's foot whatever its rows are, and draws only
    /// what shows, so its first few are measured and the rest priced at their
    /// average.
    func measuredRowsHeight(context: RenderContext) -> Int {
        let context = context.drawingListSectionChrome()
        let width = context.environment.fixedSizeWidth
            ? context.availableWidth
            : max(1, context.availableWidth - context.environment.listStyle.horizontalChrome - Self.rowGutter)
        let (rowContext, restrictions) = rowMeasuringContext(
            context, width: width, hugging: context.environment.fixedSizeWidth)
        let source = extractRows(from: content, context: rowContext)
        tellLinks(whichRowsAreContent: source, in: restrictions)
        let sampled = source.count <= Self.rowsMeasuredForHeight ? source.count : Self.rowsSampledForHeight
        guard sampled > 0 else { return 0 }
        let height = (0..<sampled).reduce(0) { $0 + source.content(at: $1).heightWithoutRendering }
        guard sampled < source.count else { return height }
        return Int(cells: (Double(height) / Double(sampled) * Double(source.count)).rounded(.up))
    }

    /// The longest list ``measuredRowsHeight(context:)`` measures whole: about
    /// a screenful, so a list that shows whole is as tall as it draws.
    private static var rowsMeasuredForHeight: Int { 64 }

    /// How many rows it measures of a longer one.
    private static var rowsSampledForHeight: Int { 8 }

    /// Whether the list, sized to fit, is to be as wide as its rows and a
    /// scrollbar beside them.
    ///
    /// The widest row was all the hug counted. A list with more rows than
    /// lines then took the bar's cells out of that row: in a split view's
    /// column sized to fit, which draws its list filling the width it
    /// measured, the widest name wrapped or was cut, and under
    /// `.fixedSize(horizontal:)` a badged row lost a cell of its title.
    ///
    /// The answer is kept (``ListHugBar``), so that the drawing adds what the
    /// measure did, and changes only on a frame whose rows have come to
    /// overflow or to fit (``settleHugBar(_:context:)``). It is the bar
    /// beside the rows whether or not the list holds the focus
    /// (``ItemListHandler/showsScrollbarBesideContent``): a column that
    /// changed width as the focus came and went would move everything beside
    /// it. First asked, it is what the list last drew, or for a list not
    /// drawn yet, whether it has more rows than the lines it is offered,
    /// which a frame puts right if the rows are taller.
    private func hugReservesBar(rowCount: Int?, context: RenderContext) -> Bool {
        guard let storage = context.stateStorage else { return false }
        let key = StateStorage.StateKey(identity: context.identity, propertyIndex: StateIndex.hugBar)
        if let kept: StateBox<ListHugBar> = storage.existingStorage(for: key) { return kept.value.reserved }
        let handlerKey = StateStorage.StateKey(identity: context.identity, propertyIndex: StateIndex.handler)
        let handler: StateBox<ItemListHandler<SelectionValue>>? = storage.existingStorage(for: handlerKey)
        let overflows = (rowCount ?? 0) > context.availableHeight
        let reserved =
            handler?.value.showsScrollbarBesideContent
            ?? context.environment.verticalScrollIndicatorsBesideContent(overflowing: overflows).bar
        _ = storage.storage(for: key, default: ListHugBar(reserved: reserved))
        return reserved
    }

    /// Brings what a list sized to fit keeps for a scrollbar
    /// (``hugReservesBar(rowCount:context:)``) to what this frame draws, and
    /// asks for the next frame when the two differ: this frame was measured
    /// for the old answer, so it is drawn for it too, and the sizes measured
    /// above the list from it are dropped.
    ///
    /// It does not go back and forth: a list sized to fit lays its rows out
    /// at their own widths with the bar's cells or without, so they are no
    /// taller either way.
    ///
    /// - Returns: What this frame's measure kept, or `nil` for a list that
    ///   has not been sized to fit.
    func settleHugBar(_ drawn: Bool, context: RenderContext) -> Bool? {
        guard !context.isMeasuring, let storage = context.stateStorage else { return nil }
        let key = StateStorage.StateKey(identity: context.identity, propertyIndex: StateIndex.hugBar)
        guard let kept: StateBox<ListHugBar> = storage.existingStorage(for: key) else { return nil }
        let measured = kept.value.reserved
        guard measured != drawn else { return measured }
        kept.value.reserved = drawn
        context.renderCache?.clearAffected(by: context.identity, includingDescendants: false)
        context.requestWake(token: "list-hug-bar-\(context.identity.path)", afterSeconds: 0)
        return measured
    }

    /// The widest row's cells, badge included — the answer a hug needs, from
    /// every row, on every frame it hugs.
    ///
    /// Kept in the size memo under the list's own identity, checked against
    /// the rows' DATA: a `NavigationSplitView` asks its sidebar to hug on
    /// every frame, and walking two thousand rows to answer — a content box,
    /// a closure pair and an identity node per row, then a memo lookup each
    /// — was 62% of a frame whose rows had not changed. The data is the
    /// snapshot because it is what the rows are a function of, which is the
    /// assumption the row memo already makes (its "captured data" hole is
    /// this one's too), compared through their version (`widestRowMemoKey`)
    /// rather than element by element on every ask. The entry lives under the
    /// list's identity, so a `@State` write in any row clears it (the list is
    /// the row's ancestor), an environment change above the list clears it
    /// (the list is below the modifier), and a row that read a per-frame value
    /// declines it — the same three rules as a row's own memo. A fourth is
    /// this memo's and not the row's: a row holding a live `TimelineView`
    /// keeps it only until the timeline's next entry, and each serve says so
    /// to whatever measures above the list, which would otherwise keep it for
    /// good. Sources that cannot say what their data is (sections, eager
    /// fallbacks) walk every time, unless their builder says what they draw
    /// (``_SignedListRows``), when the width is kept against that, and asked
    /// for before they are read (``servedWidestRow(signature:context:)``).
    func widestRowWidth(source: RowSource<SelectionValue>, context: RenderContext) -> Int {
        if let signature = source.signature, let served = servedWidestRow(signature: signature, context: context) {
            return served
        }
        let key = widestRowKey(context: context)
        let memo: (cache: RenderCache, signature: AnyEquatableBox)? =
            if let cache = context.renderCache, let signature = source.signature {
                (cache, signature)
            } else {
                nil
            }
        // Compared by the rows' version rather than the rows: see `widestRowMemoKey`.
        let memoKey = memo.map { widestRowMemoKey(rows: $0.signature, context: context) }
        let existingTracker = context.environment.volatileReadTracker
        let tracker = existingTracker ?? VolatileReadTracker()
        var walkContext = context
        if existingTracker == nil {
            walkContext = context.withEnvironment(
                context.environment.setting(\.volatileReadTracker, to: tracker))
        }
        let mark = tracker.beginScope()
        defer { tracker.endScope(mark) }
        // What the rows' links note to the walk (`widestRow`), which no memo
        // below keeps and this one excuses: they are noted again whenever it
        // walks.
        let notesBefore = context.environment.listRowEditRestrictions?.measureNotes ?? 0
        // The walk's observation scopes — every row's, measured under the
        // hug's own context — live as long as the width they found is kept,
        // however the rows are drawn meanwhile (see `ObservationLeases`).
        let leaseMark = context.renderCache?.leases.beginComputation()
        let widest = RenderObservation.observingKeptResult(of: Self.self, kind: .keptMeasure, context: context) {
            walkForWidestRow(
                source, environment: context.environment, spelling: context.textSpelling,
                cache: context.renderCache)
        }
        let lease = context.renderCache?.leases.endComputation(leaseMark)
        // Kept until the clock next moves a row's timeline, when that is all
        // that stood in the way: refused, a list of "5 min ago" rows would walk
        // every row on every frame it hugged (`VolatileReadTracker.clockedReads`).
        let notes = (context.environment.listRowEditRestrictions?.measureNotes ?? 0) &- notesBefore
        if let memo, let memoKey, let hold = tracker.sizeHold(since: mark, excusing: notes),
            !walkContext.environment.hasUncomparableEnvironmentValue
        {
            memo.cache.storeSize(
                key: key, identity: context.identity, view: memoKey, size: ViewSize.fixed(widest, 0),
                lapsingAt: hold.lapsesAt, lease: lease)
        }
        return widest
    }

    /// Where ``widestRowWidth(source:context:)`` keeps its answer: under the
    /// list's own identity, at the width it is laid out at.
    private func widestRowKey(context: RenderContext) -> RenderCache.SizeKey {
        RenderCache.SizeKey(
            identityHash: context.identity.structuralHash,
            proposalWidth: context.availableWidth, proposalHeight: nil,
            // Height-independent on purpose: a row's width does not change
            // with the height the list was offered, and the measure and
            // render passes offer different ones.
            availableWidth: context.availableWidth, availableHeight: 0,
            hasExplicitWidth: context.hasExplicitWidth, hasExplicitHeight: context.hasExplicitHeight,
            // Zero for every List that exists today — nothing that bumps the
            // generation has a List below it — but the entry is cross-frame and
            // the key carries what the answer depended on, or the next container
            // that opts in gets a widest-row width from before it changed.
            measureGeneration: context.measureGeneration)
    }

    /// The width ``widestRowWidth(source:context:)`` kept for rows whose
    /// signature is `signature`, or `nil` where it kept none: asked before
    /// the rows are read where their builder says what they draw
    /// (``_SignedListRows``), so a kept width costs no reading of them.
    private func servedWidestRow(signature: AnyEquatableBox, context: RenderContext) -> Int? {
        guard let cache = context.renderCache else { return nil }
        // Compared by the rows' version rather than the rows: see `widestRowMemoKey`.
        let memoKey = widestRowMemoKey(rows: signature, context: context)
        // The list itself never marks: it is not a memoising view. Without
        // this the entry would be pruned at the end of the pass it was
        // stored in.
        cache.markActive(context.identity)
        guard let (cached, lapsesAt) = cache.lookupHeldSize(key: widestRowKey(context: context), view: memoKey)
        else { return nil }
        // Held only until a row's timeline moves, and what measures
        // above the list must not hold it longer.
        context.environment.volatileReadTracker?.recordServedHold(lapsingAt: lapsesAt)
        guard RenderCache.verifiesMeasureMemo else { return cached.width }
        // Walked again and compared, and the fresh width is the one
        // laid out: the same check the value memo's sizes get. Over
        // rows extracted afresh in the check's context, not the source
        // the caller may hold: those carry the live pass's tracker, and the
        // check runs on a throwaway one so that what it reads cannot decide
        // what the live pass stores.
        //
        // And extracted as the list extracts them, with the hug's
        // `fixedSizeWidth` cleared (`allRowsContentWidth`,
        // `buildPopulatedContent`). The render path asks with the
        // list's own context, where it is still set, and a row holding
        // a list of its own — the one reader of the flag — hugged in
        // the check and filled in every frame: a false "(cross-frame)"
        // report, and a fresh width, the one handed back, taken over
        // rows no frame draws.
        return ValueMemo.verifyServedSize(
            cached, label: "\(Self.self) widest row",
            proposal: ProposedViewSize(width: context.availableWidth, height: nil), context: context
        ) { checkContext in
            var rowContext = checkContext
            rowContext.environment.fixedSizeWidth = false
            Self.tellRows(hugging: true, in: &rowContext.environment)
            return ViewSize.fixed(
                walkForWidestRow(
                    extractRows(from: content, context: rowContext), environment: rowContext.environment,
                    spelling: rowContext.textSpelling, cache: rowContext.renderCache),
                0)
        }.width
    }

    /// What ``widestRowWidth(source:context:)``'s render-cache entry is
    /// compared by: the version of `rows` the list's ``DataVersion`` hands
    /// out, rather than `rows` themselves, where the list has state to keep
    /// one in — as `_TableCore.fitMemoKey` does for a table's `.fit` columns.
    ///
    /// Compared by the rows, every ask compared every row whenever the rows
    /// came in a new buffer — which they do every frame from a body that sorts
    /// or filters — and a hugging list is asked by the measure and again by
    /// the render. The version compares the rows once against the last ones
    /// seen, and any change to them is a new version, so a stale width still
    /// misses.
    private func widestRowMemoKey(rows: AnyEquatableBox, context: RenderContext) -> AnyEquatableBox {
        guard let storage = context.stateStorage else { return rows }
        let version = storage.storage(
            for: StateStorage.StateKey(identity: context.identity, propertyIndex: StateIndex.rowsVersion),
            default: DataVersion()
        ).value
        return AnyEquatableBox(version.token(for: rows))
    }

    /// The widest of `source`'s rows, badge included, from every row — the
    /// walk ``widestRowWidth(source:context:)`` keeps the answer of.
    ///
    /// A badge's capsule is the same in every row it is drawn in, but for a
    /// `.decreased` badge's, which has none (``ListBadgeCapsule``): asked once.
    ///
    /// The rows are measured only to be sized: an eager row among them keeps
    /// no layout for a draw (`RenderCache.sizingRowsItWillNotDraw(_:)`), as
    /// all but the window's few are never drawn.
    private func walkForWidestRow(
        _ source: RowSource<SelectionValue>, environment: EnvironmentValues, spelling: TextSpelling,
        cache: RenderCache?
    ) -> Int {
        guard let cache else { return widestRow(of: source, environment: environment, spelling: spelling) }
        return cache.sizingRowsItWillNotDraw {
            widestRow(of: source, environment: environment, spelling: spelling)
        }
    }

    /// ``walkForWidestRow(_:environment:spelling:cache:)``'s walk.
    private func widestRow(
        of source: RowSource<SelectionValue>, environment: EnvironmentValues, spelling: TextSpelling
    ) -> Int {
        let capsuleCells = ListBadgeCapsule.cells(prominence: .standard, environment: environment)
        let restrictions = environment.listRowEditRestrictions
        return (0..<source.count).map { index in
            // The content alone: a width needs no selection value, and the
            // row's type is asked below only of a row showing a badge.
            let content = source.content(at: index)
            // A badge is composed OUTSIDE the row's own buffer
            // (`renderLineWithBadge`: content, ≥1 fill, badge), so the hugged
            // width must reserve its cells too — in SwiftUI a badge is an
            // overlay outside layout, but a terminal cell grid has no
            // overlay: sizing a column to "fit" its rows must mean fitting
            // their badges, or the widest row always loses its badge.
            // Asked only of a row whose type can carry one — the rest say so
            // without rendering — and the width is measured, not rendered:
            // a `NavigationSplitView` asks its sidebar to hug on EVERY frame,
            // and rendering two thousand rows to answer was 93% of a frame,
            // in a measure pass the row memo cannot serve. The size memo can.
            // The badge is read off the row's view, as the width is measured:
            // asked through `badge`, a row that could carry one was drawn whole.
            let badgeCells: Int =
                if content.carriesBadge, let rowBadge = content.badgeWithoutRendering, !rowBadge.value.isHidden,
                    case .content = source.type(at: index)
                {
                    rowBadge.value.spelled(as: spelling, keepingEscapes: false).displayText.strippedLength + 1
                        + ((rowBadge.prominence ?? environment.badgeProminence) == .decreased ? 0 : capsuleCells)
                } else {
                    0
                }
            return rowWidth(of: content, row: index, restrictions: restrictions) + badgeCells
        }.max() ?? 0
    }

    // HUNT-FITWIDTH (2026-12-01): a row of two links measured again, as buttons.
    /// A row's width as the list draws it, for ``widestRow(of:environment:spelling:)``.
    ///
    /// Measured as row `row` of the walk's collector (``RowEditRestrictions/measuringRow``),
    /// where its links note themselves, and measured again if it holds two or more: such a
    /// row draws them as buttons, each its own Tab stop (`RowEditRestrictions.drawingRowLinksAsButtons`), where a
    /// row of one link draws it as its label. Measured once, as labels, a list sized to fit
    /// was narrower than the buttons it drew, and cut them. The
    /// first measure is kept by no memo, its links having noted themselves
    /// (`_NavigationLinkCore.noteToMeasuredRow`), so the second measures them afresh.
    func rowWidth(of content: LazyListRowContent, row: Int, restrictions: RowEditRestrictions?) -> Int {
        guard let restrictions else { return content.widthWithoutRendering ?? content.buffer.width }
        restrictions.measuringRow = row
        defer { restrictions.measuringRow = nil }
        let measured = content.widthWithoutRendering
        guard let measured else {
            restrictions.measuringRow = nil
            return content.buffer.width
        }
        guard restrictions.rowsOfSeveralLinks.contains(row) else { return measured }
        return content.widthWithoutRendering ?? measured
    }

    /// Captures the populated-state values that the mouse-
    /// handler attachment needs from the content rendering
    /// pass. `nil` in the empty-list case.
    struct PopulatedRenderState {
        let handler: ItemListHandler<SelectionValue>
        let focusID: String
        /// Where this frame was DRAWN from — the handler's raw scroll position
        /// with any absorbed top clip already resolved away (see
        /// ``ScrollWindowOrigin/absorbing(offset:topClip:firstRowHeight:)``). The
        /// click mapping must measure from this, not from the handler, or the
        /// absorbed frame puts every row a line off its hit band.
        let origin: WindowOrigin
        /// Where each entry the frame drew landed, top to bottom: its rows, its
        /// section headers, and a reorder's slot (row index `reorderSlotRowIndex`).
        /// An entry the frame took back off screen, at either end, has no range.
        let visibleRowYRanges: [VisibleRowRange]
        // Opacity as composition §67: a row cut through its top carried its payload a line low.
        /// The window's rows, the DRAWN ones first: `visibleRows[i]` is the row
        /// `visibleRowYRanges[i]` was drawn from, for every `i` the ranges have.
        /// That is what lets the `attach*` passes `zip` the two to carry each row's
        /// own hit regions, overlays and opacity claims into the list's buffer.
        ///
        /// NOT aligned because both come from one window walk. They do, but the
        /// composers then drop ranges and keep the rows, some off the FRONT; they
        /// are aligned because `putDrawnRowsFirst(_:pairedWith:)` puts them back in
        /// step before this is built. The rows after the paired ones were rendered
        /// and drew nothing, in no particular order, and stay for the dialogs they
        /// present.
        ///
        /// The pairing is by ROW; a row cut partway through its top — by the reorder
        /// clip or a slide — says so in its range's `linesCutAbove`, which every
        /// payload consumer adds to the scroll's own clip. Read from the row's own top
        /// instead, the payload sat as many lines low as were cut.
        let visibleRows: [(index: Int, row: SelectableListRow<SelectionValue>)]

        /// The rows' `.dropDestination(for:action:)` insertion action, if any —
        /// what makes this list a landing place for a drag from elsewhere.
        var dropInsertion: (accepts: (Any) -> Bool, perform: (Int, [Any]) -> Void)?
        /// The buffer column of the scrollbar and its line-height, when one is
        /// drawn (`nil` column = no bar). Drives the bar's mouse handler in
        /// `attachMouseHandlers`.
        var scrollbarColumn: Int?
        var scrollbarHeight = 0
        /// How many columns a row's own content occupies, past the gutter —
        /// the clip limit for anything positioned in the row's coordinates.
        var rowContentWidth = 0
        // Opacity as composition §69.4: where a dropped run degrades.
        /// What a row's CONTENT owes in opacity, where that is not simply its
        /// buffer's own regions — keyed by row index, in each row buffer's own
        /// coordinates, and empty on nearly every frame. A row listed here attaches
        /// these INSTEAD of its buffer's regions (`RenderedRow.contentClaims`): today,
        /// its buffer's own followed by what its dropped runs said about alpha.
        ///
        /// Apart from the list's own claims so the attach can put them down AFTER
        /// those: the resolver takes a cell's layer from the first region over it,
        /// and the list's claims go down before any row's.
        var contentClaims: [Int: [OpacityRegion]] = [:]
        /// The rows drawn past the frame under `scrollClipDisabled` — the lines
        /// of the row before the window and of the one after it, each ending
        /// or starting where the window cut it — and the column they start
        /// at; `nil` where the list clips, which nearly every list does.
        var overflow: (above: [String], below: [String])?
    }

    // Opacity as composition §67: a row cut through its top carried its payload a line low.
    /// Where an entry the frame drew landed, and how much of its own top went.
    ///
    /// `linesCutAbove` is the row's OWN lines cut from its top AFTER it was drawn:
    /// a reorder overrun clipped away from the slot, or a push past the bottom
    /// sliding it out. The scroll's `topClip` is not in it — that one belongs to the
    /// origin row alone, and every consumer adds it itself. Both move a row's payload
    /// the same way: the drawn lines start at row-local `topClip + linesCutAbove`, so
    /// a consumer reading from the row's own top lands its payload that many lines
    /// LOW.
    typealias VisibleRowRange = (
        rowIndex: Int, yStart: Int, height: Int, linesCutAbove: Int,
        type: ListRowType<SelectionValue>
    )

    /// The first row of the window and how many of its lines are scrolled off
    /// above it — the one position the whole render path measures from, settled by
    /// ``ScrollRowWindow``.
    /// Where this frame draws from, and which "N more" lines it draws.
    ///
    /// The two reservations travel WITH the origin because every consumer needs
    /// both together — the composer to draw the lines, the bands and the click
    /// map to know how far down the rows start — and a consumer that re-derived
    /// "is there an indicator" from the offset was how the table put every row a
    /// line off its band.
    ///
    /// `headerAbove`: a pulled list's section header is drawn ahead of the
    /// window covering none of its rows, for the scroll view to pin
    /// (`_ListCore+Pulled.swift`), where a list scrolling itself draws it over
    /// their top (``PinnedHeaderCover``).
    typealias WindowOrigin = (
        offset: Int, topClip: Int, reservesAbove: Bool, reservesBelow: Bool, headerAbove: Bool
    )

    // Decisions B-D5G-9: the list answers `.scrollView` for its rows.
    /// The list's frame, drawn as the owner of `.scrollView` for its rows, as
    /// SwiftUI's list is itself the scroll view its rows are in: a reader in a row asking `.scrollView` is answered in the
    /// list's content window, not by a scroll view around the list.
    ///
    /// A list whose style draws a border round it is marked as a box
    /// (``FrameBuffer/markDividerEdge(_:drawnIn:)``), so a split view's
    /// divider beside it is drawn into its edge, as beside a bordered table.
    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        // A list without a selection is drawn as one keyed by `Int` (`_ListCore+Selectionless.swift`).
        if let keyed = keyedByIntWithoutSelection { return keyed.renderToBuffer(context: context) }
        // In a navigation stack's covered root, no rows, their state, the
        // scroll position and the selection kept for the pop (A-NAVHIDDEN-1 (b)).
        if context.drawsNoLazyRows() { return FrameBuffer() }
        // Taken before any row is drawn: whether something inside the list does
        // what a kept buffer cannot, as its rows' live timelines do (see the
        // breath in `renderRow`). A pulled list's rows build their breath whole.
        let redraw = RedrawForecast(context)
        var buffer = context.drawingAsVerticalScroller {
            renderPulledFrame(context: context) ?? renderFrame(context: context, redraw: redraw)
        }
        if context.environment.listStyle.showsBorder { buffer.markDividerEdge(.box, drawnIn: context) }
        return buffer.drawnDisabled(if: isDisabled(in: context))
    }

    /// The container the list draws its rows in: its border, padding and
    /// footer rule, as its style draws them. Asked by the frame, and by the
    /// pull for the lines it keeps above and below the rows.
    func listContainerConfig(context: RenderContext) -> ContainerConfig {
        let style = context.environment.listStyle
        return ContainerConfig(
            borderStyle: context.environment.appearance.borderStyle,
            borderColor: context.environment.palette.border,
            titleColor: nil,
            padding: style.rowPadding,
            showFooterSeparator: showFooterSeparator,
            hasBorder: style.showsBorder, keepsSelectionInside: false  // the box is the list's
        )
    }

    /// The list's frame, and its content window within it: the rows' lines,
    /// inside the border and below a borderless title, as tall as the rows
    /// get (``renderToBuffer(context:)``). `pulled`, the rows a pulled list
    /// draws (`_ListCore+Pulled.swift`): from there, with no indicators of its
    /// own, as the scroll view around it scrolls it. `redraw`, taken as the list
    /// began, says whether the cursor row's breath is worth building whole.
    func renderFrame(
        context: RenderContext, pulled: ListPulledRows? = nil, redraw: RedrawForecast = .none
    ) -> (buffer: FrameBuffer, viewport: CellRect?) {
        // A section this list draws as one row keeps the list's styling; under
        // `.listStyle(.surface)` everything is drawn on the list's own surface,
        // and the finished buffer painted with it at the end.
        //
        // Under `.scrollIndicatorPlacement(.overContent)`, the list's indicators
        // go beside the rows while it holds the focus: decided here, before
        // the rows are laid out, and given back to the rows (`rowContext`).
        let (drawingContext, surface) = CollectionSurface.drawing(
            context.drawingListSectionChrome().placingScrollIndicators(
                explicitFocusID: focusID, focusIDIndex: StateIndex.focusID),
            when: context.environment.listStyle is SurfaceListStyle)
        // Framed below to the rows a pulled list of rows of varying height
        // draws, once they are at hand (`_ListCore+Pulled.swift`).
        var context = drawingContext
        let style = context.environment.listStyle
        let stateStorage = context.requiredStateStorage
        // Started as the rows are extracted (`armSelectionGathering`), ended
        // whatever the rows came to.
        defer { endSelectionGathering(context: context) }

        // Rows beyond the viewport are skipped, not gone: retain their state
        // (see StateStorage.retainSubtree). Render path only, per the
        // measure-side-effect rule.
        if !context.isMeasuring { stateStorage.retainSubtree(context.identity) }

        // `.fixedSize(horizontal:)` makes the List hug its content; clear the flag
        // before extracting so it doesn't leak into the rows' own content. The
        // List's own honouring of it reads `context.environment.fixedSizeWidth`
        // (still set) in `buildPopulatedContent`.
        //
        // On the ordinary fill path, propose each row the width it actually gets
        // on screen: the interior minus the row gutters that `renderPlainLine`
        // adds around it. Extracting rows at the List's own full width let a
        // width-greedy row (`HStack { … Spacer() … }`) fill all of it, only for
        // the gutter + border clamp to chop the trailing cells — silently hiding
        // a right-flushed trailing view (issue #5).
        //
        // Less, where the list draws a scrollbar, the cells it keeps clear of
        // the bar (`View.scrollbarSpacing(_:)`): the rows are laid out before
        // the list knows whether it overflows, so the bar is PREDICTED here
        // (``predictsScrollbar(stateStorage:context:)``) and the prediction
        // checked once the list knows (``settleScrollbarPrediction``).
        var rowContext = context
        rowContext.environment.restoreStatedScrollIndicatorPlacement()
        let predictsBar = pulled == nil && predictsScrollbar(stateStorage: stateStorage, context: context)
        if context.environment.fixedSizeWidth {
            rowContext.environment.fixedSizeWidth = false
        } else {
            rowContext.availableWidth = max(
                1,
                context.availableWidth - style.horizontalChrome - Self.rowGutter
                    - Self.cellsForBar(predictsBar, in: context.environment))
        }
        describeRows(in: &rowContext.environment, isSidebar: style is SidebarListStyle)
        Self.tellRows(hugging: context.environment.fixedSizeWidth, in: &rowContext.environment)
        yieldRowSecondaryClicks(in: &rowContext.environment)
        // The rows' `containerRelativeFrame` container: the width a row gets,
        // and the height inside the border. Published by every walk of the
        // rows, at the depth each walk's rows are noted at.
        rowContext = Self.publishingRowsContainer(
            rowContext, width: rowContext.availableWidth, listHeight: context.availableHeight, noting: true)
        // Where the rows state the edits they refuse, gathered as they render.
        // Installed BEFORE extraction because the row thunks capture this
        // context and the handler does not exist yet; the results are handed to
        // the handler once the visible rows have been materialised.
        let editRestrictions = RowEditRestrictions()
        rowContext.environment.listRowEditRestrictions = editRestrictions
        let source = extractRowsAfterOwnPlace(
            rowContext: rowContext, editRestrictions: editRestrictions, stateStorage: stateStorage, context: context)
        settleRowRamp(source, context: rowContext)
        // A pulled list of rows of varying height places its band now that its
        // rows are at hand, at the width they are drawn at, and is framed to
        // the rows the band holds.
        if let variable = pulled?.variable {
            context.availableHeight = variable.resolve(
                width: rowContext.availableWidth, pitch: { source.content(at: $0).buffer.height }, key: { source.scrollKey(at: $0) },
                ordinal: { source.index(ofScrollKey: $0) },
                sections: (header: { source.pinnedHeader(over: $0) }, end: { source.sectionEnd(after: $0) }))
        }

        // Vertical chrome around the scrollable content, as the container that
        // draws it charges for it — ASKED of the container (`ContainerConfig.bodyHeight`),
        // never re-derived here. The container clips the body from the bottom to
        // what it offers, and the rows fill exactly the budget they are given, so
        // a budget one line over loses the last content line (the bottom row, the
        // scrollbar's last cell, the "N more below" line) and one line under
        // leaves the box a line short of its slot. The flat "footer line +
        // separator" of 2 this used to charge was both: a footer that wraps, or a
        // column of two views, is taller than a line, and
        // `.listFooterSeparator(false)` draws no rule.
        let containerConfig = listContainerConfig(context: context)
        // A BORDERED container draws the title inside its top border row
        // (the container's chrome is its borders and the footer separator, and
        // nothing else), so it costs no line of its own — charging one
        // anyway showed a titled list one row fewer than fits, with a stray
        // blank line at the bottom of the slot. Borderless (`.plain`) does
        // render the title as its own row (`renderBorderless`), so there the
        // line is real — and every mapping from the finished buffer back to content
        // lines has to step over it too (`contentTop`, below).
        let resolvedTitle = resolvedTitle(in: context)
        let titleOverhead = (resolvedTitle != nil && !style.showsBorder) ? 1 : 0
        let targetContentHeight = max(
            1,
            containerConfig.bodyHeight(
                title: resolvedTitle, content: _ListContentView(lines: []), footer: footer, in: context) - titleOverhead
        )

        var content: _ListContentView
        let renderState: PopulatedRenderState?
        if source.isEmpty {
            content = emptyStateContent(height: targetContentHeight, context: context)
            // Empty is not inert. The list still occupies its frame, so it is
            // still somewhere a drag can be dropped — and everything that makes
            // that true (the container's hit region, the drop destination, the
            // auto-scroll zone) hangs off this state. Without it, emptying a
            // list made it permanently unfillable: nothing to hit-test, so a
            // drag over it resolved no target and flew home.
            renderState = emptyRenderState(
                source: source, editRestrictions: editRestrictions, context: context, stateStorage: stateStorage,
                targetContentHeight: targetContentHeight)
        } else {
            let result = buildPopulatedContent(
                source: source,
                editRestrictions: editRestrictions,
                context: context,
                stateStorage: stateStorage,
                style: style,
                targetContentHeight: targetContentHeight,
                predictedBar: predictsBar,
                pulled: pulled,
                redraw: redraw
            )
            content = _ListContentView(
                lines: result.lines, runs: result.runs, claims: result.claims, knownWidth: result.lineWidth)
            renderState = result.state
            gatherDraggedSelection(source: source, handler: result.state.handler, context: context)
        }

        // Pad content to fill the available height (SwiftUI
        // behavior: List is greedy).
        content.fill(toHeight: targetContentHeight)

        var buffer = containerConfig.render(
            title: resolvedTitle,
            content: content,
            footer: footer,
            context: context
        )
        // Borderless, so a title is the first line; the section headers took
        // the header tone as rows (`rowBackground`).
        buffer = surface?.painted(buffer, headerLines: 0..<titleOverhead, context: context) ?? buffer

        // Where content line 0 sits in the finished buffer: below the top
        // border row when there is one, below a borderless title's own row
        // (`renderBorderless` draws it above the body and shifts the body's
        // payloads down by it), and past the top padding. ONE value for every
        // pass that maps content lines to buffer rows — clicks, drags, drops,
        // the rows' hit regions, overlays and opacity. Each used to derive it
        // for itself from the border and the padding, and none counted the
        // title, so a titled `.plain` list put every click on the row below
        // the pointer: the title line selected the first row, and the last row
        // could not be clicked at all.
        let contentTop = (style.showsBorder ? 1 : 0) + titleOverhead + style.rowPadding.top
        let border = style.showsBorder ? 1 : 0
        let viewport = CellRect(
            x: border, y: contentTop, width: max(0, buffer.width - 2 * border), height: targetContentHeight)
        if let state = renderState {
            let registered = attachMouseHandlers(
                to: &buffer, context: context, state: state, topInset: contentTop, rowsHeight: targetContentHeight)
            // One walk for all three row payloads. Compositing is not click
            // handling, so the overlays and the opacity regions go up even when
            // the list is disabled or has no mouse dispatcher — which is what
            // `registered` is threaded through for.
            attachRowPayloads(
                to: &buffer, context: context, state: state, topInset: contentTop, mergesHitRegions: registered)
            // The pointer's coming and going, for indicators drawn over the
            // rows — in front of the rows' own regions, or a control in a row
            // would hide it, and the pointer over it would leave the list.
            if registered { buffer.observePointerForOverlaidIndicators(of: state.handler, context: context) }
            // A list is a scroll view to `onScrollVisibilityChange`, as it is
            // in SwiftUI: its rows' lines are the viewport.
            context.measureScrollVisibility(
                in: buffer,
                viewport: CellRect(x: 0, y: contentTop, width: buffer.width, height: targetContentHeight))
            presentRowMenu(
                over: &buffer, cursorRow: { cursorRowLines(state, contentTop: contentTop) },
                handler: state.handler, source: source, context: context)
            if let overflow = state.overflow {
                buffer.overlays += Self.overflowLayers(
                    overflow, over: buffer, contentLeft: (style.showsBorder ? 1 : 0) + style.rowPadding.leading)
            }
        }
        return (buffer, viewport)
    }

    /// The rows a list that does not clip draws past its frame
    /// (``overflowRows(_:_:_:_:_:_:_:)``),
    /// as floating layers just above and just below it, in the rows' column:
    /// what draws inside the frame — the title, the border, the indicators —
    /// stays as it is. Marked as overflow, so they draw at the list's place in
    /// the stacking order, as a scroll view's overflow does: over the views
    /// before the list, under those after it, as the cells they paint.
    ///
    /// Drawn, not clicked: the list's own click mapping covers its frame. A
    /// control in such a row is a Tab stop, as it is drawn.
    private static func overflowLayers(
        _ overflow: (above: [String], below: [String]), over buffer: FrameBuffer, contentLeft: Int
    ) -> [OverlayLayer] {
        var layers: [OverlayLayer] = []
        for (lines, y) in [(overflow.above, -overflow.above.count), (overflow.below, buffer.height)] where !lines.isEmpty {
            var layer = OverlayLayer(
                offsetX: contentLeft, offsetY: y, content: FrameBuffer(lines: lines),
                zIndex: OverlayLayer.displacedDrawingZIndex, clampsToScreen: false, isOpaque: false)
            layer.isOverflow = true
            layers += layer.drawnParts()
        }
        return layers
    }

    /// The cursor row's lines in the list's buffer — its top line and height —
    /// for a menu the keyboard opened to hang under: read off the rows as
    /// drawn, as the cursor marker is. `nil` when the row is not drawn.
    private func cursorRowLines(
        _ state: PopulatedRenderState, contentTop: Int
    ) -> (y: Int, height: Int)? {
        zip(state.visibleRowYRanges, state.visibleRows)
            .first { $0.1.index == state.handler.focusedIndex }
            .map { position, _ in (y: contentTop + position.yStart, height: position.height) }
    }

    /// Settles the ramp a `.gradientExtent(.subtree)` gradient runs down this
    /// list's rows. Does nothing at all when no gradient spans the list, which
    /// is almost always.
    ///
    /// The list has to know how tall a row is before it can decide what colour
    /// to render one in, and its rows render on demand — so the first row is
    /// MEASURED (never rendered twice) and answers for the rest, exactly as the
    /// uniform lazy-stack window seeds its pitch from row 0. Rows of one height
    /// — a list's ordinary shape — are then placed exactly, at any scroll
    /// offset, with nothing walked; mixed heights are an estimate, which is what
    /// the anchored stack window already lives with.
    ///
    /// The extent is the rows, not the viewport: a row keeps its colour as the
    /// list scrolls, and forty rows in a ten-row list show the first quarter of
    /// the ramp — the same rule the stacks follow.
    private func settleRowRamp(_ source: RowSource<SelectionValue>, context: RenderContext) {
        guard context.gradientFrame != nil, !source.isEmpty else { return }
        let pitch = max(1, source.content(at: 0).heightWithoutRendering)
        source.gradientRamp.pitch = pitch
        source.gradientRamp.frame = context.gradientContentFrame(
            width: context.availableWidth, height: source.count * pitch)
    }

    /// Raises the background prominence of the focused, selected row: the row
    /// under the cursor, while the list has the focus, when that row is also
    /// selected — the one whose fill is the accent's breath, over which its
    /// content renders with ``BackgroundProminence/increased``.
    ///
    /// The raise reaches the row's content through its environment, written by
    /// the row's render rather than by a modifier, so no memo below the row
    /// would notice it come or go. This is what notices instead: the frame the
    /// raised row changes — another row, or none — clears both rows' cached
    /// renders. Every row the list draws is drawn when it reads it — a
    /// hand-written row beside a loop, or a section's, as a looped row is
    /// — so each is raised; only a section's header and
    /// footer arrive drawn, and neither can be selected.
    ///
    /// Settles the guess ``raiseProvisionally(source:handler:focusID:context:)``
    /// made before the overflow walk: a row it raised that is not this one is
    /// lowered again, and so drawn again, which a frame on which the focus or
    /// the cursor moved can need and no other frame does.
    func raiseBackgroundProminence(
        source: RowSource<SelectionValue>, handler: ItemListHandler<SelectionValue>,
        listHasFocus: Bool, context: RenderContext
    ) {
        let raised = raisedRow(source: source, handler: handler, listHasFocus: listHasFocus)
        if let provisional = source.provisionallyRaised, provisional !== raised {
            provisional.backgroundProminence = .standard
        }
        raised?.backgroundProminence = .increased
        let identity = raised?.rowIdentity
        guard !context.isMeasuring, identity != handler.raisedProminenceRow else { return }
        let changed = [handler.raisedProminenceRow, identity].compactMap(\.self)
        if let cache = context.renderCache {
            for row in changed { cache.clearAffected(by: row) }
        }
        // The overflow check may already have read a row this frame, and been
        // served the render just cleared.
        source.discardRenders(of: changed)
        handler.raisedProminenceRow = identity
    }

    /// The row ``raiseBackgroundProminence(source:handler:listHasFocus:context:)``
    /// raises: the cursor's, while the list has the focus, where it is selected.
    ///
    /// `idFromSource` asks this frame's `source` for the row's id instead of
    /// the handler: before the list has wired the handler's ids to this
    /// frame's rows (``raiseProvisionally(source:handler:focusID:context:)``),
    /// its `idAt` still reads last frame's source while its `itemCount` is
    /// already this frame's, so a list that grew would ask the old source for
    /// a row past its end.
    private func raisedRow(
        source: RowSource<SelectionValue>, handler: ItemListHandler<SelectionValue>, listHasFocus: Bool,
        idFromSource: Bool = false
    ) -> LazyListRowContent? {
        let index = handler.focusedIndex
        guard listHasFocus, index < source.count, handler.isCursorRow(index) else { return nil }
        let isSelected: Bool
        if idFromSource {
            guard case .content(let id) = source.type(at: index) else { return nil }
            isSelected = handler.isSelected(id: id)
        } else {
            isSelected = handler.isSelected(at: index)
        }
        return isSelected ? source.content(at: index) : nil
    }

    /// Raises the row the raise will settle on BEFORE the overflow walk draws
    /// the rows, as far as the focus manager can say before the list has
    /// registered for this frame: the box keeps its render only while its
    /// prominence does not change, so a row drawn by the walk at the standard
    /// prominence and raised after it was drawn again — the focused, selected
    /// row twice on every frame on which it could not be served, a list of
    /// live previews' every frame (one row in eight of `app-shapes/timeline-list`,
    /// about 5% of its frame). The raise itself settles the guess
    /// (``raiseBackgroundProminence(source:handler:listHasFocus:context:)``).
    func raiseProvisionally(
        source: RowSource<SelectionValue>, handler: ItemListHandler<SelectionValue>, focusID: String,
        context: RenderContext
    ) {
        let hasFocus = context.indicatesFocus(FocusRegistration.isFocused(context: context, focusID: focusID))
        let raised = raisedRow(source: source, handler: handler, listHasFocus: hasFocus, idFromSource: true)
        raised?.backgroundProminence = .increased
        source.provisionallyRaised = raised
    }

    /// Drops the cached render of the row whose swipe actions were revealed
    /// and of the one now revealed, when the reveal moves: a row served from
    /// the render cache would not draw them, nor stop drawing them. Beside
    /// ``raiseBackgroundProminence(source:handler:listHasFocus:context:)``,
    /// and for its reason.
    func settleSwipeReveal(
        source: RowSource<SelectionValue>, editRestrictions: RowEditRestrictions,
        handler: ItemListHandler<SelectionValue>, context: RenderContext
    ) {
        let drawnRow = editRestrictions.swipeReveal?.row
        if !context.isMeasuring {
            tellRowsTheSwipeReveal(editRestrictions, handler: handler)
        }
        let currentRow = handler.revealedSwipe?.row
        let identity = currentRow.flatMap { $0 < source.count ? source.content(at: $0).rowIdentity : nil }
        guard !context.isMeasuring, identity != handler.swipeRevealedRowIdentity || drawnRow != currentRow else { return }
        let staleDrawn = (drawnRow != currentRow ? drawnRow : nil)
            .flatMap { $0 < source.count ? source.content(at: $0).rowIdentity : nil }
        let changed = [handler.swipeRevealedRowIdentity, staleDrawn, identity].compactMap(\.self)
        if let cache = context.renderCache {
            for row in changed { cache.clearAffected(by: row) }
        }
        source.discardRenders(of: changed)
        handler.swipeRevealedRowIdentity = identity
    }

    // MARK: - Empty-state placeholder

    // Owner #18 (2026-10-23): the placeholder past the gutter, in the secondary ink.
    /// Builds the empty-state content for a list with no rows. The
    /// placeholder is padded out to the available width so an empty list
    /// keeps its full size instead of collapsing to the title's width.
    ///
    /// It stands where a row's text would, past the gutter the rows keep for
    /// their selection mark, in the secondary ink: it says why the list is
    /// empty and is not a row, where flush against the border in the rows'
    /// ink it read as an accident.
    ///
    /// Too long for the list's width, it wraps onto as many of the list's
    /// `height` rows as it needs, as a `Text` would, the last ending in an
    /// ellipsis if even those are too few: a placeholder can say why a list is
    /// empty (a file panel's "The folder … can't be opened." and the file
    /// system's reason), and cut to one row it lost the why.
    func emptyStateContent(height: Int, context: RenderContext) -> _ListContentView {
        // Spelled as a `Text` is (``RenderContext/spelled(_:)``): it is drawn
        // here, not by one.
        // Set for a subtree by `View.listEmptyPlaceholder(_:)`; read here, as
        // `List` is nonisolated and can hold no `@Environment` of its own.
        let emptyPlaceholder = context.spelled(
            context.environment.listEmptyPlaceholder?.resolved(in: context)
                ?? ViewConstants.localizedEmptyListPlaceholder(in: context.environment.stringLanguage))
        let placeholderWidth = emptyPlaceholder.strippedLength
        // +2 for the "─ … ─" border decorations around the title.
        let titleWidth = resolvedTitle(in: context).map { context.spelled($0).strippedLength + 2 } ?? 0
        let intrinsicWidth = max(Self.rowGutter + placeholderWidth, titleWidth)
        // Subtract the two border columns only when the style draws a border,
        // and the style's row padding; a borderless (`.plain`) list fills the
        // full available width.
        let innerWidth = context.availableWidth - context.environment.listStyle.horizontalChrome
        let lineWidth = innerWidth - Self.rowGutter
        var lines = [emptyPlaceholder]
        let targetWidth: Int
        if placeholderWidth > lineWidth, lineWidth > 0 {
            lines = TextWrapping.fit(emptyPlaceholder, width: lineWidth, maxLines: max(1, height))
            targetWidth = max(titleWidth, innerWidth)
        } else if context.hasExplicitWidth {
            targetWidth = max(intrinsicWidth, innerWidth)
        } else {
            targetWidth = intrinsicWidth
        }
        // Opaque bytes and a claim for the ink's alpha, through the one type
        // that pairs them: a faded palette's secondary ink carries one.
        // The gutter is a cell each side of a row's text (`rowContentLeft`'s
        // `+ 1`, and the pad after a badge).
        var texts: [String] = []
        var claims: [OpacityRegion] = []
        for (index, line) in lines.enumerated() {
            var row = ClaimingRow()
            row.skip(cells: Self.rowGutter / 2)
            row.append(line, cells: line.strippedLength, ink: context.environment.palette.foregroundSecondary)
            row.skip(cells: targetWidth - row.cells)
            texts.append(row.text)
            for var claim in row.claims {
                claim.offsetY += index
                claims.append(claim)
            }
        }
        return _ListContentView(lines: texts, claims: claims)
    }
}

// MARK: - Disabled state

extension _ListCore {
    /// Whether this list is disabled, counting an ancestor's `.disabled(true)`.
    ///
    /// `List` has a concrete `disabled(_:) -> Self` overload, which wins
    /// overload resolution over `View.disabled(_:)` — so `List { … }
    /// .disabled(true)` sets ``isDisabled`` and never builds a
    /// `DisabledModifier`. That is fine on its own; what it hid is the OTHER
    /// direction. `VStack { List { … } }.disabled(true)` does build one, and
    /// nothing here read the `\.isEnabled` it publishes, so the list stayed
    /// focusable, scrollable and clickable inside a disabled subtree.
    ///
    /// SwiftUI: "The higher views in a view hierarchy can override the value
    /// you set on this view." Every other control in the framework already
    /// combines the two this way — `Button`, `TextField`, `_ToggleCore`,
    /// `Slider`, `Stepper`, `RadioButton`, `DatePicker`, `SecureField`,
    /// `TextEditor` and `_PickerMenuCore` all read
    /// `self.isDisabled || !context.environment.isEnabled`.
    func isDisabled(in context: RenderContext) -> Bool {
        isDisabled || !context.environment.isEnabled
    }
}
