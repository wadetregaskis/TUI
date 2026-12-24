//  🖥️ TUI — A Terminal UI framework for Swift
//  _ListCore.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUIFoundation

// `_ListCore` is a single cohesive render core (the windowed row source, the
// list core, and the content view that draws it) whose pieces are tightly
// coupled through the row/selection/overflow model; splitting it across files
// purely to satisfy the length ceiling would scatter that model for no clarity
// gain — the same rationale by which `type_body_length` is disabled project-wide.
// swiftlint:disable file_length

/// The horizontal cells `renderPlainLine`/`renderLineWithBadge` add around a
/// row's content: a 1-cell gutter on the left and at least 1 cell of padding on
/// the right. Row-width proposals must subtract this so a width-greedy row
/// still fits the interior after composition.
private let listRowGutter = 2

// MARK: - Row Source (windowed materialisation)

/// A windowed view over a `List`'s rows.
///
/// Every row's ``ListRowType`` (and thus its id) can be asked for without
/// building the row's content — that's all the scroll/selection handler needs
/// for off-screen rows. Each row's content *buffer*, by contrast, is
/// materialised lazily and memoised, so only the rows the overflow check and
/// the visible window actually walk get built. For a large flat `List` that's
/// O(viewport) row boxes per frame instead of O(total) — the dominant idle cost
/// on long lists was allocating a content box for every row every frame even
/// though ~viewport are shown.
///
/// The eager paths (Sections, heterogeneous content) wrap their rows' boxes,
/// every one built up front and each drawn when it is read, via
/// ``eager(_:editOwners:)``; ``row(at:)`` simply hands those back. A
/// looped row among them keeps its type ASKED FOR rather than resolved (see
/// ``EagerListRow``): what it is depends on its loop's rule, which can cost a
/// build of the row, and a frame that never asks — the hug measure, which
/// wants widths — pays nothing for it.
@MainActor
final class RowSource<SelectionValue: Hashable>: ListRowSeparatorDeciding {
    /// The number of rows. Known cheaply — O(1) for the windowed path
    /// (`ForEach.listRowCount`); the array length for the eager paths.
    let count: Int

    /// Whether every row is selectable content — true for the windowed `ForEach`
    /// path and the all-content fallbacks, false only for a heterogeneous row set
    /// (Sections, which interleave non-selectable header/footer rows). The
    /// handler reads this to skip building a per-row id map and selectable-index
    /// set for the all-content case, which is what keeps a huge flat list O(1) to
    /// set up. See ``_ListCore/resolvePopulatedHandler``.
    ///
    /// Known at construction except where an eager source holds rows whose
    /// types are still to be asked for, which are asked — every one of them —
    /// the first time this is read.
    var allContent: Bool {
        if let knownAllContent { return knownAllContent }
        let resolved = (0..<count).allSatisfy { index in
            if case .content = typeAt(index) { return true }
            return false
        }
        knownAllContent = resolved
        return resolved
    }

    /// ``allContent`` once known — from construction, or from the first read.
    private var knownAllContent: Bool?

    /// ``allContent`` if it is known without asking any row its type, else
    /// `nil`.
    var allContentIfKnown: Bool? { knownAllContent }

    /// Whether the handler is to ask these rows' ids a row at a time though
    /// not every row is content: a windowed source whose rows are costly to
    /// name all at once, a section of an outline's open rows
    /// (`windowedSectionSource`). Its answers are handed over unsettled
    /// (``_ListCore/resolvePopulatedHandler``), as those of a source whose
    /// rows' types are still to be asked are.
    var answersRowsWhenAsked = false

    /// Resolves a row's type/id on demand — builds no content box (a
    /// `.tag(_:)`-carrying row's VIEW is built to read the tag), so the
    /// windowed path resolves ids only for the rows the handler / window
    /// actually touch (the visible window + the focused row), not all N.
    ///
    /// What a call costs: on the windowed path a key-path read or a cast, or
    /// that build. On an eager path an array read where the row's type is
    /// known; where it is still to be asked (a flattened container's row, see
    /// ``EagerListRow``), the first question places the container's loops, a
    /// looped row then costs what a windowed one does, and an untagged
    /// hand-written row's ordinal is checked against the answers of the looped
    /// rows beside it, in order up to the first that answers it — every one of
    /// them where none does, a build per tagged one
    /// (`FlattenedRowIDs.ordinalID`). The container keeps each answer, so
    /// asking a row twice costs nothing more.
    private let typeAt: (Int) -> ListRowType<SelectionValue>

    /// Builds the deferred content box for a row index.
    private let make: (Int) -> LazyListRowContent

    /// The rows' data, comparable, when the source can say what it is — the
    /// hug memo's snapshot (``_ListCore/widestRowWidth(source:context:)``).
    /// `nil` for the eager sources, whose rows are already built, unless
    /// their builder said what they draw (``_SignedListRows``), which
    /// `extractRows` sets here.
    var signature: AnyEquatableBox?

    /// The editable `ForEach`es behind these rows, each with the span of rows
    /// its elements occupy — what turns a row number back into an offset into
    /// the collection that row actually came from.
    ///
    /// Empty when nothing here is editable, which is the overwhelmingly common
    /// list. One entry for a flat `List { ForEach … }` spanning every row, so
    /// the lookup below is O(1) there however long the list; one per Section
    /// otherwise, and sections are few.
    let editOwners: [ListRowEditOwner]

    /// The view these rows were extracted from, once every wrapper that only
    /// passes its content's rows through was taken off (see
    /// ``ListRowsPassThrough``) and every view of the app's own whose body is
    /// rows was looked into (``listRowsBody(of:context:)``) — `nil` only until
    /// `extractRows` has landed.
    ///
    /// What the list asks, rather than its own content, which `ForEach` owns
    /// the rows' `dropDestination(for:action:)` and which `OutlineGroup` opens
    /// them. Recorded by the walk that produced the rows, so those questions
    /// are answered by the view the rows came from and cannot look through a
    /// different set of wrappers than the rows did.
    var rowsContent: (any View)?

    /// The outlines inside the sections these rows came from, each of which
    /// opens its own rows: a section's rows came from the section, which opens
    /// nothing, so ``rowsContent`` cannot answer for them. Empty for rows that
    /// came from no section.
    var sectionOutlines: [any OutlineRowActivating] = []

    /// Per-frame memo so a row touched by both the overflow check and the visible
    /// window (or re-read by the compose pass) is built — and rendered — once.
    private var materialized: [Int: SelectableListRow<SelectionValue>] = [:]

    /// The box ``_ListCore`` raised before its overflow walk, on its guess at
    /// the row the raise settles on, for the raise to lower again where the
    /// guess was wrong. `nil` where it raised none.
    var provisionallyRaised: LazyListRowContent?

    /// Content boxes ``content(at:)`` built for a question that needed no row
    /// type, until ``row(at:)`` promotes one into ``materialized``. Empty on
    /// every frame that asks no such question.
    private var materializedContent: [Int: LazyListRowContent] = [:]

    /// The ramp a `.gradientExtent(.subtree)` gradient runs down these rows —
    /// see ``ListRowRamp`` and ``_ListCore/settleRowRamp(_:context:)``. Inert
    /// (`frame` nil) unless a gradient actually spans this list.
    ///
    /// Handed to each row's content box as the box is built, which is the last
    /// moment before that row can render and the first at which its index is in
    /// hand. Its extent is settled after that, which is why it is a reference.
    let gradientRamp = ListRowRamp()

    /// - Parameter allContent: ``allContent``, or `nil` when it can only be
    ///   found by asking every row its type — which is then done the first
    ///   time it is read, and not before.
    init(
        count: Int,
        allContent: Bool?,
        signature: AnyEquatableBox? = nil,
        editOwners: [ListRowEditOwner] = [],
        sectionChrome: [(index: Int, isHeader: Bool)] = [],
        typeAt: @escaping (Int) -> ListRowType<SelectionValue>,
        make: @escaping (Int) -> LazyListRowContent
    ) {
        self.count = count
        self.knownAllContent = allContent
        self.signature = signature
        self.editOwners = editOwners
        self.sectionChrome = sectionChrome
        self.typeAt = typeAt
        self.make = make
    }

    /// The section headers and footers among the rows, by index, in order —
    /// `isHeader` false for a footer. Read off the extraction, where a header's
    /// or footer's type is always known (only a content row's can be still to
    /// be asked), so finding the header a row pins under asks no row anything
    /// (``pinnedHeader(over:)``). Empty for the windowed path, which has none.
    private let sectionChrome: [(index: Int, isHeader: Bool)]

    /// The `ForEach` that produced the row at `index`, or `nil` for a row no
    /// editable one did — a section header, a hand-written row, a row of a
    /// `ForEach` carrying neither action.
    func editOwner(at index: Int) -> ListRowEditOwner? {
        editOwners.first { $0.rows.contains(index) }
    }

    /// Wraps an already-built, materialised row array (the eager Section /
    /// fallback paths). Indexing it for `typeAt` is an array read for a row
    /// whose type is known; for one still to be asked it is that row's answer
    /// (`EagerListRow.type`), which can build the row — see ``type(at:)``.
    /// Scanning it for `allContent` is cheap where every type is known; where
    /// some row's is still to be asked for, the scan waits for someone to want
    /// the answer.
    fileprivate static func eager(
        _ rows: [EagerListRow<SelectionValue>], editOwners: [ListRowEditOwner] = [],
        outlines: [any OutlineRowActivating] = []
    ) -> RowSource {
        let source = RowSource(
            count: rows.count,
            allContent: rows.allSatisfy(\.isKnown) ? rows.allSatisfy(\.isSelectable) : nil,
            editOwners: editOwners,
            sectionChrome: rows.indices.compactMap { index in rows[index].sectionChrome.map { (index, $0) } },
            typeAt: { rows[$0].type },
            make: { rows[$0].content })
        source.sectionOutlines = outlines
        return source
    }

    /// ``eager(_:editOwners:)`` for rows whose types are all known.
    static func eager(
        _ rows: [SelectableListRow<SelectionValue>], editOwners: [ListRowEditOwner] = []
    ) -> RowSource {
        eager(rows.map(EagerListRow.init), editOwners: editOwners)
    }

    // `count` is the stored row count (an `Int`), not a Collection, so the
    // empty_count rule misfires — `isEmpty` is precisely what we're defining.
    // swiftlint:disable:next empty_count
    var isEmpty: Bool { count == 0 }

    /// The row's type/id at `index`. Materialises no content box (that is
    /// ``content(at:)`` / ``row(at:)``), but is not always cheap. A known type
    /// is an array read. Windowed, it is the loop's rule asked afresh on
    /// every call: a key-path read or a cast, except that a
    /// `.tag(_:)`-carrying row is BUILT to read its tag. A row whose type
    /// is still to be asked (a flattened child — of a list, or of a
    /// `Section` in one, whose content is several views: a hand-written row,
    /// a looped row beside one, or a row of two `ForEach`es side by side) is
    /// asked now. For a `.tag(_:)`-carrying looped row that BUILDS the row
    /// to read its tag; for an untagged hand-written row beside a loop, under
    /// a selection its ordinal casts into, it asks the looped rows their
    /// answers, in order, until one holds this row's ordinal — every one of
    /// them where none does, a build per tagged one. Each asked answer is
    /// kept once found.
    func type(at index: Int) -> ListRowType<SelectionValue> { typeAt(index) }

    /// Whether the rows are known by the ids they say they are
    /// (``LazyListRowContent/ownID``) rather than by the ids the selection
    /// names them by: in a list with no selection, whose selection type is
    /// `Int`, and so names a `ForEach` row over any other `id` by its place.
    /// Set by `extractRows`.
    var namesRowsByOwnID = false

    /// The id the row at `index` says it is, where the rows are known by
    /// theirs (``namesRowsByOwnID``); `nil` elsewhere, and for a row that
    /// says none. Builds the row's box, not its view.
    func ownID(at index: Int) -> AnyHashable? {
        guard namesRowsByOwnID, index >= 0, index < count else { return nil }
        if let ownIDAt { return ownIDAt(index) }
        return content(at: index).ownID
    }

    /// The id the row at `index` says it is, read off the rows' data without
    /// building its box, where the source can (a windowed `ForEach`): what
    /// ``ownID(at:)`` answers, so a `scrollTo` looking through ten thousand
    /// rows' ids builds none of them. `nil` elsewhere, where the box says.
    var ownIDAt: ((Int) -> AnyHashable)?

    /// ``ownIDAt``'s key, as ``scrollKey(at:)`` spells it from ``ownID(at:)``.
    var ownKeyAt: ((Int) -> String)?

    /// The type of the ids ``ownIDAt`` answers, where they are all of one
    /// (a windowed `ForEach`'s `ID`), and ``firstRowWithOwnID``, the first row
    /// whose own id equals one of that type: where a source sets both, a
    /// `scrollTo` made with such an id compares ids rather than every row's
    /// key (``index(of:)``).
    var ownIDType: Any.Type?
    var firstRowWithOwnID: ((AnyHashable) -> Int?)?

    /// The first row a ``ScrollViewProxy/scrollTo(_:anchor:)`` key names: a
    /// `ForEach` row by its element's id, which is its row id, stringified as
    /// identity keys are. Asks every row's type until it finds one — once, for
    /// a request, never on an ordinary frame.
    func index(ofScrollKey key: String) -> Int? {
        (0..<count).first { scrollKey(at: $0) == key }
    }

    /// ``index(ofScrollKey:)``, and where no row's id is the key, the first
    /// row whose view carries it as a `.id(_:)` tag, on its own view or inside
    /// it (``LazyListRowContent/tagProbe``): every row's view before it built
    /// and measured, and none of them kept — once, for a request, and only
    /// for a key no row's id matches.
    func index(ofScrollTarget key: String) -> Int? {
        if let index = index(ofScrollKey: key) { return index }
        return index(holdingTag: key)
    }

    // tablo's report, of a `Table`: ~1.1 s a `scrollTo` at a million rows
    // (debug); a `List` spelled its rows' keys alike.
    /// The row a scroll request names: ``index(ofScrollTarget:)`` by its key,
    /// but where the request was made with an id of exactly the rows' own id
    /// type (``ownIDType``), its rows' ids are compared with it instead, as a
    /// key of an id that is not a string, an integer or a UUID is its
    /// description and its hash, spelled for each row until the row turns up.
    /// No two ids of one type share a key, so a row no id matches is one no
    /// key would have, and the search goes on to the rows' tags.
    func index(of request: ScrollToRequest) -> Int? {
        if namesRowsByOwnID, let wanted = request.id?.value, let ownIDType, let firstRowWithOwnID,
            Swift.type(of: wanted.base) == ownIDType
        {
            return firstRowWithOwnID(wanted) ?? index(holdingTag: request.key)
        }
        return index(ofScrollTarget: request.key)
    }

    /// The first row whose view carries `key` as a `.id(_:)` tag: the second
    /// half of ``index(ofScrollTarget:)``.
    private func index(holdingTag key: String) -> Int? {
        if let firstRowHoldingTag { return firstRowHoldingTag(key) }
        return (0..<count).first { typeSelectContent(at: $0).tagProbe?(key) == true }
    }

    /// What ``index(ofScrollTarget:)`` asks each row's box after the ids,
    /// asked of the rows' source instead where it can answer without making
    /// the boxes (a windowed `ForEach`); `nil` elsewhere.
    var firstRowHoldingTag: ((String) -> Int?)?

    /// The key ``index(ofScrollKey:)`` finds the row at `index` by, or `nil`
    /// for a section's header or footer and past the rows: its own id
    /// (``ownID(at:)``) where the rows are known by theirs, else its row id.
    func scrollKey(at index: Int) -> String? {
        if namesRowsByOwnID, let ownKeyAt, index >= 0, index < count { return ownKeyAt(index) }
        if let own = ownID(at: index) { return identityKey(own) }
        guard index >= 0, index < count, case .content(let id) = typeAt(index) else { return nil }
        return identityKey(id)
    }

    /// The id a bound `.scrollPosition` is told for the row at `index`: the
    /// id ``index(ofScrollKey:)`` finds it by, or `nil` for a section's
    /// header or footer.
    func scrollID(at index: Int) -> AnyHashable? {
        if let own = ownID(at: index) { return own }
        guard case .content(let id) = typeAt(index) else { return nil }
        return AnyHashable(id)
    }

    // Decisions B-D6L-4; probe:
    // Tools/SwiftUIProbes/List pinned headers and row stripes/phase.swift.
    /// Where the row at `index` stands among the list's content rows — the
    /// index `ListStyle.alternatingRowColors` stripes by — counted exactly as the
    /// composers count: every row but a section's header and footer, on across
    /// the sections, as a macOS list counts them (measured).
    ///
    /// The composers walk only the visible window, so on their own they know a
    /// row's place in the WINDOW and nothing else. Their count used to start at
    /// 0 on the first drawn row, which is the row's real index only while the
    /// list sits at the top. Scrolled to an odd row, every stripe moved onto the
    /// row beside it, and each scroll step moved them all again. This is the
    /// seed that makes the count the row's own.
    ///
    /// No row is asked its type: the rows above `index` that are not counted
    /// are the headers and footers among them, and ``sectionChrome`` holds
    /// every one, so this is `index` less a binary search of it — O(1) for an
    /// all-content source (the windowed `ForEach` path, however long), which
    /// has none. It used to walk back over the rows above `index`, asking each
    /// its type until it met a header, which for a list whose rows' types were
    /// still to be asked was a build per tagged looped row above the window,
    /// every frame.
    func contentRowIndex(at index: Int) -> Int {
        guard knownAllContent != true, !sectionChrome.isEmpty else { return index }
        // The number of headers and footers above `index`.
        var low = 0
        var high = sectionChrome.count
        while low < high {
            let middle = (low + high) / 2
            if sectionChrome[middle].index < index { low = middle + 1 } else { high = middle }
        }
        return index - low
    }

    // Decisions A45: pinned section headers.
    /// The section header pinned over the top of the rows when the row at
    /// `index` is the first one drawn: the nearest header above
    /// it with no footer between them. `nil` for a header itself — it is drawn
    /// where it is — and for a row above every section or past a section's
    /// footer, which belongs to no header.
    ///
    /// A binary search of ``sectionChrome``: no row is asked its type, so a list
    /// whose rows' ids are still to be asked pays nothing for it (the cost
    /// `ListRowSelectionValueCostTests` guards). A section with no header of its
    /// own is invisible to it, so its rows pin the header of the section before
    /// it — the rows carry no section boundary but their headers and footers.
    func pinnedHeader(over index: Int) -> Int? {
        guard !sectionChrome.isEmpty, index > 0, index < count else { return nil }
        // The last header or footer at or above `index`.
        var low = 0
        var high = sectionChrome.count
        while low < high {
            let middle = (low + high) / 2
            if sectionChrome[middle].index <= index { low = middle + 1 } else { high = middle }
        }
        guard low > 0 else { return nil }
        let nearest = sectionChrome[low - 1]
        return nearest.isHeader && nearest.index < index ? nearest.index : nil
    }

    /// The row past the last of the section headed by the header at `index`:
    /// the next header or footer, or the end of the rows. A binary search of
    /// ``sectionChrome``, which asks no row anything.
    func sectionEnd(after index: Int) -> Int {
        var low = 0
        var high = sectionChrome.count
        while low < high {
            let middle = (low + high) / 2
            if sectionChrome[middle].index <= index { low = middle + 1 } else { high = middle }
        }
        return low < sectionChrome.count ? sectionChrome[low].index : count
    }

    /// The fully-formed row at `index`, materialising (and memoising) its content
    /// box on first access. Reading the row's `.buffer` renders it once (cached).
    ///
    /// This resolves the row's TYPE as well — its selection value, which for a
    /// tagged `ForEach` row means building the row to read the tag. A question
    /// about the content alone (a width, a height) asks ``content(at:)``.
    func row(at index: Int) -> SelectableListRow<SelectionValue> {
        if let existing = materialized[index] { return existing }
        // A box ``content(at:)`` already built is promoted rather than built
        // again: it may have rendered, and the render is what the box memoises.
        let content =
            (materializedContent.isEmpty ? nil : materializedContent.removeValue(forKey: index))
            ?? makeContent(at: index)
        let row = SelectableListRow(type: typeAt(index), content: content)
        materialized[index] = row
        return row
    }

    /// The content box of the row at `index`, WITHOUT its type — what a
    /// question about the row's cells asks, so it resolves no selection value.
    ///
    /// `row(at:)` resolves both, and the hug walk asks every row's width: a
    /// `NavigationSplitView` sidebar of tagged `ForEach` rows built every row a
    /// second time per frame to read a tag the width never looks at. Memoised
    /// with the rows, so a box built here is the box `row(at:)` hands out later.
    func content(at index: Int) -> LazyListRowContent {
        if let existing = materialized[index] { return existing.content }
        if let existing = materializedContent[index] { return existing }
        let content = makeContent(at: index)
        materializedContent[index] = content
        return content
    }

    // TYPESELECT-FAST: no box kept for a search.
    /// The content box of the row at `index` for type select to read: the box
    /// this frame built, else one made for the reading and not kept — so a
    /// search through ten thousand rows keeps none of them, as
    /// ``probeRefusals(at:)`` keeps none, and the frame does not hold and
    /// free a box a row.
    func typeSelectContent(at index: Int) -> LazyListRowContent {
        materialized[index]?.content ?? materializedContent[index] ?? makeContent(at: index)
    }

    /// Whether the row at `index` has drawn this frame, and so reported what
    /// it refuses to the frame's ``RowEditRestrictions``.
    func hasRendered(_ index: Int) -> Bool {
        (materialized[index]?.content ?? materializedContent[index])?.hasRendered == true
    }

    /// What the row at `index`'s refusals are kept under from frame to frame
    /// (``RowRefusalMemory``): its row id, read off the row already built
    /// where it is one, else its place.
    func refusalKey(at index: Int) -> RowRefusalKey {
        if case .content(let id) = materialized[index]?.type ?? typeAt(index) { return .id(AnyHashable(id)) }
        return .place(index)
    }

    /// Has the row at `index`, which has not drawn this frame, report what it
    /// refuses: drawn as a measure through its box's
    /// ``LazyListRowContent/measureProbe``, or drawn outright where its box
    /// has none. A box this frame did not build is made for the probe and not
    /// kept, so Select All over ten thousand rows keeps none of them.
    func probeRefusals(at index: Int) {
        let box = materialized[index]?.content ?? materializedContent[index] ?? make(index)
        guard !box.hasRendered else { return }
        if let probe = box.measureProbe { _ = probe(.refusals) } else { _ = box.buffer.height }
    }

    /// Drops this frame's render of any row already built whose content renders
    /// under one of `identities`, so the next read renders it again — for a row
    /// whose cached render the list has just cleared, which an earlier read this
    /// frame may already have been served (``LazyListRowContent/discardRender()``).
    func discardRenders(of identities: [ViewIdentity]) {
        guard !identities.isEmpty else { return }
        for content in materialized.values.map(\.content) + materializedContent.values
        where content.rowIdentity.map(identities.contains) == true {
            content.discardRender()
        }
    }

    /// The list's least row and header heights (`\.defaultMinListRowHeight`,
    /// `\.defaultMinListHeaderHeight`), handed to each box as it is built.
    var minimumRowHeight = 1
    var minimumHeaderHeight: Int?

    // Decisions A47: row separators.
    /// What a row's separator is decided from: the defaults
    /// written above the list, the collector its rows report to, whether the
    /// list's look draws hairlines, and whether `.automatic` shows a separator
    /// under that look and the list's style (`ListSeparatorStyle`). `nil`
    /// draws none, and asks nothing.
    var separators: (
        defaults: ListSeparatorDefaults, reports: RowEditRestrictions, hairline: Bool, automaticShows: Bool
    )?

    /// The blank lines between two adjacent rows (`listRowSpacing(_:)`), 0 for
    /// none.
    var rowSpacing = 0

    /// The blank lines below the row at `index`, drawn as `box`, after its
    /// separator: where the row is a section's last line, its section's
    /// spacing (`listSectionSpacing(_:)`); else, between two rows, neither of
    /// them a section's header or footer, ``rowSpacing``. None below the last
    /// row.
    ///
    /// Asks no row its type, for the reason ``separatorLine(at:of:)`` gives.
    func gapBelow(at index: Int, of box: LazyListRowContent) -> Int {
        guard index + 1 < count else { return 0 }
        if let section = box.sectionSpacingBelow { return section }
        guard rowSpacing > 0, !isSectionChrome(index), !isSectionChrome(index + 1) else { return 0 }
        return rowSpacing
    }

    // Decisions A47, A-D6L-2: `.automatic` follows the look.
    /// The separator the row at `index` — drawn as `box` — draws below itself,
    /// or `nil`. Never below the last row or a footer; a section's header or
    /// last row by its section's edge, every other row by its own `.bottom`
    /// over the list-wide default. `.automatic` is the look's: hidden under a
    /// rule, which costs a row, and SwiftUI's default under a hairline, which
    /// costs none.
    ///
    /// Asked of every row whose buffer is read — the hug walk's included — so it
    /// asks no row its TYPE, which for a tagged looped row is a build of the row
    /// (`ListRowSelectionValueCostTests`): a header or footer is found in
    /// ``sectionChrome``, which the extraction filled without asking.
    func separatorLine(at index: Int, of box: LazyListRowContent) -> ListRowSeparatorLine? {
        guard let separators, index + 1 < count else { return nil }
        let guides = separators.reports.separatorGuides[index]
        if let section = box.sectionSeparator {
            let defaults = separators.defaults.sections
            let visibility =
                section.visibility != .automatic
                ? section.visibility : (section.edge == .top ? defaults.top : defaults.bottom)
            guard shows(visibility, separators.automaticShows) else { return nil }
            return ListRowSeparatorLine(
                tint: section.tint ?? (section.edge == .top ? defaults.topTint : defaults.bottomTint),
                leading: guides?.leading ?? 0, trailing: guides?.trailing, isHairline: separators.hairline)
        }
        let preference =
            separators.reports.separators[index].map { separators.defaults.rows.overridden(by: $0) }
            ?? separators.defaults.rows
        guard shows(preference.bottom, separators.automaticShows), !isSectionChrome(index) else { return nil }
        return ListRowSeparatorLine(
            tint: preference.bottomTint, leading: guides?.leading ?? 0, trailing: guides?.trailing,
            isHairline: separators.hairline)
    }

    /// Whether a separator of `visibility` is drawn, `.automatic` being
    /// `automaticShows`.
    private func shows(_ visibility: Visibility, _ automaticShows: Bool) -> Bool {
        visibility == .visible || visibility == .automatic && automaticShows
    }

    /// Whether the row at `index` is a section's header or footer, by
    /// ``sectionChrome`` alone.
    private func isSectionChrome(_ index: Int) -> Bool {
        var low = 0
        var high = sectionChrome.count
        while low < high {
            let middle = (low + high) / 2
            if sectionChrome[middle].index < index { low = middle + 1 } else { high = middle }
        }
        return low < sectionChrome.count && sectionChrome[low].index == index
    }

    private func makeContent(at index: Int) -> LazyListRowContent {
        let content = make(index)
        content.gradientRamp = gradientRamp
        content.rowIndex = index
        if minimumRowHeight > 1 || minimumHeaderHeight != nil {
            switch typeAt(index) {
            case .header: content.minimumHeight = minimumHeaderHeight ?? 1
            case .footer: break
            case .content, .unselectable: content.minimumHeight = minimumRowHeight
            }
        }
        if separators != nil { content.separatorDecider = self }
        return content
    }
}

// MARK: - An eager row whose type may be asked later

/// A row of an eager source: its content, drawn when the list reads it (a
/// section's header and footer arrive drawn), and its type —
/// known, or a flattened child's selection value still to be asked of the
/// ``FlattenedRowIDs`` of the container it came from (``AskedRowID``).
///
/// A looped row's selection value is its loop's rule, and for a
/// `.tag(_:)`-carrying row that rule BUILDS the row to read the tag. The
/// child walk used to ask it of every child as it rendered them, so a frame
/// that wanted only the rows' widths — the measure a `NavigationSplitView`
/// takes of its sidebar every frame — built every tagged row once more for
/// nothing. Asked for here, the answer is found when the list asks for this
/// row's type, and ``FlattenedRowIDs`` keeps it once found.
@MainActor
private struct EagerListRow<SelectionValue: Hashable> {
    private enum Kind {
        case known(ListRowType<SelectionValue>)
        case asked(AskedRowID<SelectionValue>)
    }

    private let kind: Kind
    let content: LazyListRowContent

    /// A row whose type is known.
    init(_ row: SelectableListRow<SelectionValue>) {
        kind = .known(row.type)
        content = row.content
    }

    /// A content row of a `Section`, with its id still to be asked where the
    /// section's walk left it so (``ListRow/askedID``).
    init(_ row: ListRow<SelectionValue>) {
        if let askedID = row.askedID {
            kind = .asked(askedID)
        } else {
            kind = .known(row.id.map { .content(id: $0) } ?? .unselectable)
        }
        content = row.content
    }

    /// A flattened child, whose type is its selection value — content when it
    /// has one, unselectable when it has none — once someone asks.
    init(asked id: AskedRowID<SelectionValue>, content: LazyListRowContent) {
        kind = .asked(id)
        self.content = content
    }

    /// `true` for a section header, `false` for a footer, `nil` for any other
    /// row — answered without asking anything: a row still to be asked is a
    /// content row, never chrome.
    var sectionChrome: Bool? {
        guard case .known(let type) = kind else { return nil }
        switch type {
        case .header: return true
        case .footer: return false
        case .content, .unselectable: return nil
        }
    }

    /// Whether ``type`` is answered without asking anything.
    var isKnown: Bool {
        if case .known = kind { return true }
        return false
    }

    /// The row's type, asked for if it has to be.
    var type: ListRowType<SelectionValue> {
        switch kind {
        case .known(let type):
            return type
        case .asked(let id):
            return id.id.map { .content(id: $0) } ?? .unselectable
        }
    }

    /// Whether the row is selectable content, asked for if it has to be.
    var isSelectable: Bool {
        if case .content = type { return true }
        return false
    }
}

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
/// (`listRowsBody(of:context:)`) is bound there too, exactly where drawing it
/// would bind it. A view of the app's own binds its `@State` from index 0, and
/// these were 0 and 1: the first `@State` and the handler replaced each
/// other's box on every frame, the types differing, so the row's state and the
/// list's cursor both came back at their defaults each time. (The rows of a `ForEach` do sit under
/// child identities, which is what this comment used to claim of every row.)
/// `_TableCore` keeps `0...`: a table draws no caller content at its own
/// identity. At file scope rather than nested, because `_ListCore` is generic
/// and a nested type inherits that generic context, where a `static let` is not
/// allowed (`_ImageCore` and `_UserResizableCore` do the same).
private enum StateIndex {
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
        let pulled = pulledHeight(context: context) ?? naturalHeight(proposal: proposal, context: context)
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
    private func tellLinks(whichRowsAreContent source: RowSource<SelectionValue>, in restrictions: RowEditRestrictions) {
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
        return max(widest + listRowGutter + barCells, titleWidth) + context.environment.listStyle.horizontalChrome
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
            : max(1, context.availableWidth - context.environment.listStyle.horizontalChrome - listRowGutter)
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
    private func settleHugBar(_ drawn: Bool, context: RenderContext) -> Bool? {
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
    private func widestRowWidth(source: RowSource<SelectionValue>, context: RenderContext) -> Int {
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
        let widest = observingKeptResult(of: Self.self, kind: .keptMeasure, context: context) {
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
        return verifyServedSize(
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
    /// row draws them as buttons, each its own Tab stop (`drawingRowLinksAsButtons`), where a
    /// row of one link draws it as its label. Measured once, as labels, a list sized to fit
    /// was narrower than the buttons it drew, and cut them. The
    /// first measure is kept by no memo, its links having noted themselves
    /// (`_NavigationLinkCore.noteToMeasuredRow`), so the second measures them afresh.
    private func rowWidth(of content: LazyListRowContent, row: Int, restrictions: RowEditRestrictions?) -> Int {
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
    private struct PopulatedRenderState {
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
    private typealias VisibleRowRange = (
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
    private typealias WindowOrigin = (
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
        let stateStorage = context.stateStorage!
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
                context.availableWidth - style.horizontalChrome - listRowGutter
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
        // draws it charges for it — ASKED of the container (`containerBodyHeight`),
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
            containerBodyHeight(
                title: resolvedTitle, config: containerConfig, content: _ListContentView(lines: []),
                footer: footer, context: context) - titleOverhead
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

        var buffer = renderContainer(
            title: resolvedTitle,
            config: containerConfig,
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
    /// (since lane LISTS2) — so each is raised; only a section's header and
    /// footer arrive drawn, and neither can be selected.
    ///
    /// Settles the guess ``raiseProvisionally(source:handler:focusID:context:)``
    /// made before the overflow walk: a row it raised that is not this one is
    /// lowered again, and so drawn again, which a frame on which the focus or
    /// the cursor moved can need and no other frame does.
    private func raiseBackgroundProminence(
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
    private func raiseProvisionally(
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
    private func settleSwipeReveal(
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
        let intrinsicWidth = max(listRowGutter + placeholderWidth, titleWidth)
        // Subtract the two border columns only when the style draws a border,
        // and the style's row padding; a borderless (`.plain`) list fills the
        // full available width.
        let innerWidth = context.availableWidth - context.environment.listStyle.horizontalChrome
        let lineWidth = innerWidth - listRowGutter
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
            row.skip(cells: listRowGutter / 2)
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

    // MARK: - Populated content

    /// Renders the populated-state content lines and captures
    /// the state the mouse handler needs (the handler itself,
    /// the persisted focus ID, and the per-row y-ranges so
    /// clicks can be translated back to a row index).
    private func buildPopulatedContent(
        source: RowSource<SelectionValue>,
        /// Where the rows report the edits they refuse. Filled as they render,
        /// so it is only meaningful after the visible window is materialised.
        editRestrictions: RowEditRestrictions,
        context: RenderContext,
        stateStorage: StateStorage,
        style: any ListStyle,
        targetContentHeight: Int,
        predictedBar: Bool,
        pulled: ListPulledRows?,
        redraw: RedrawForecast = .none
    ) -> (
        lines: [String], lineWidth: Int?, runs: [AnimatedCellRun], claims: [OpacityRegion],
        state: PopulatedRenderState
    ) {
        let palette = context.environment.palette
        let persistedFocusID = FocusRegistration.persistFocusID(
            context: context,
            explicitFocusID: focusID,
            defaultPrefix: "list",
            propertyIndex: StateIndex.focusID
        )
        // Whether the rows overflow — and so whether a scrollbar or an
        // indicator line is wanted — cannot be settled before the handler is in
        // hand: a drag hovering this list borrows a row's worth of content for
        // its landing slot, and only the handler knows a drag is hovering.
        let (handler, wantsScrollbar) = resolvePopulatedHandler(
            source: source, persistedFocusID: persistedFocusID, stateStorage: stateStorage,
            context: context, contentHeight: targetContentHeight, pulled: pulled, editRestrictions: editRestrictions)
        settleScrollbarPrediction(predictedBar, wantsScrollbar, context: context)
        let hugBar = settleHugBar(handler.showsScrollbarBesideContent, context: context)
        // The slot is drawn among the rows and takes a line of the same content
        // area, so the rows get one less to walk. Reserved HERE, once, rather
        // than inside each window rule: the two rules disagree about indicator
        // lines but not about this.
        let rowBudget = max(1, targetContentHeight - handler.dropSlotLines)
        // Drawing only — see `RenderContext.indicatesFocus(_:)`. `engageFocus`
        // still runs with the true answer: it publishes the Escape claim and
        // the status bar's Return verb, and sets `isFocusEngaged`, none of
        // which are focus EFFECTS.
        let listHasFocus = context.indicatesFocus(handler.engageFocus(context: context, focusID: persistedFocusID))
        raiseBackgroundProminence(source: source, handler: handler, listHasFocus: listHasFocus, context: context)
        settleSwipeReveal(source: source, editRestrictions: editRestrictions, handler: handler, context: context)

        // Which rows are on screen — the shared rule, so this cannot drift from
        // the two `Table` composers again (`ScrollRowWindow`). It reserves a line
        // for each indicator actually present at this offset, so the rows plus
        // indicators fill the content area exactly: no wasted blank line at the
        // ends (which used to push the "N more below" indicator one row too high)
        // and no overflow in the middle.
        //
        // `handler.drawsScrollIndicators` is exactly what the rule's
        // `drawsTextIndicators` means — "does a line come out of the content
        // area" — on this view and on both of `Table`'s, which is what lets one
        // rule serve all three.
        let window = ScrollRowWindow.resolve(
            scrollOffset: handler.scrollOffset, count: source.count,
            contentHeight: rowBudget, topClip: handler.scrollTopClipLines,
            drawsTextIndicators: handler.drawsScrollIndicators,
            alwaysDrawsIndicators: context.environment.alwaysShowsVerticalTextIndicators,
            height: { source.content(at: $0).buffer.height })
        // Where this frame is DRAWN from: the window may have absorbed a top clip
        // (or a whole first row) an indicator would have cost more to announce
        // than it hides. Threaded through every consumer — the indicators, the
        // row clip, the published bands, the click mapping — because a renderer
        // drawing from the absorbed origin while the hit test measures from the
        // raw one puts every row a line off its band (exactly how the `Table`
        // broke before it did the same).
        let origin: WindowOrigin = (
            window.range.lowerBound, window.topClip, window.reservesAbove, window.reservesBelow,
            pulled?.variable?.pinnedHeader != nil)
        // Materialised from the range the rule settled. `source.row(at:)` builds
        // and renders the content box on demand and MEMOISES it, so the rows the
        // walk already touched cost a dictionary hit here.
        var visibleRows = window.range.map { (index: $0, row: source.row(at: $0)) }
        noteDrawnRows(window.range, of: source, stateStorage: stateStorage, context: context)
        // The rows a change moved glide (`RowGlide`), moved by the composers
        // before the overscroll slide, which moves all of them.
        let (glide, finishFade) = fadeAndGlideRows(
            visibleRows, of: source, origin: origin, gliding: handler.reorder == nil, context: context)
        // Sync the viewport to the DATA rows this window covers — BEFORE the
        // reorder decoration rewrites them. The dragged row and the drop slot
        // are drawing, not data: a row in the user's hand is still counted by
        // `itemCount` and is not hidden below, and a slot has no data behind it
        // at all. Counting either makes the indicator predicates disagree with
        // the extent and invent a "1 more row below".
        handler.viewportHeight = max(1, visibleRows.count)
        // …and the offset they were drawn FROM, which is the resolved origin,
        // not `scrollOffset`. See ``ItemListHandler/drawnOffset``.
        handler.drawnOffset = origin.offset
        // A `.dimmed` / `.cursor` drag rewrites the rows here, AFTER the
        // window walk: the drag shows an extra row that is not in the data, so
        // it must not take part in choosing which data rows are visible.
        // Not from a measure, whose rows report nothing: it would forget
        // what the drawn rows refused.
        if !context.isMeasuring { applyRowReports(editRestrictions, source: source, to: handler) }
        // This walk's, measured or not: a measure's rows report no colour, and
        // so draw none.
        handler.rowBackgroundReports = editRestrictions
        // The list's own Copy, where it offers it, ahead of the rows' drags
        // below: the key asks the latest registration first, so a draggable
        // cursor row's Copy wins, as in a table.
        registerCopyKey(handler: handler, source: source, context: context)
        // The rows' `.draggable`s, for the keyboard: Copy and the pick-up
        // chord on the cursor row (A53-KEYBOARD-DRAG).
        handler.offerRowDrags(editRestrictions.rowDrags, context: context)
        // After the viewport sync, which counts DATA rows: the header pinned over
        // the window's top, ahead of its rows (see `pinningSectionHeader`).
        visibleRows = decorateForReorder(visibleRows, handler: handler, context: context, palette: palette)
        visibleRows = pinningSectionHeader(
            over: visibleRows, source: source, origin: origin.offset, handler: handler, style: style, pulled: pulled)

        let rowWidth = rowWidth(
            source: source, visibleRows: visibleRows, style: style,
            hugsBar: hugBar ?? handler.showsScrollbarBesideContent, context: context)

        let lines: [String]
        let visibleRowYRanges: [VisibleRowRange]
        let animatedRuns: [AnimatedCellRun]
        /// The rows' own claims — the selection marks and the still backgrounds the
        /// LIST paints, as distinct from the rows' content, whose regions the attach
        /// carries up from each child buffer (`PopulatedRenderState.contentClaims`).
        let listRowClaims: [OpacityRegion]
        let contentClaims: [Int: [OpacityRegion]]
        var scrollbarColumn: Int?
        var scrollbarHeight = 0
        var rowContentWidth = 0
        /// Every line's width, where the composer made them all one: the bar
        /// path fits each row to the content column and adds the bar's cells.
        var lineWidth: Int?
        // Where the first drawn row stands among the list's content rows —
        // which only a striped list reads (`RowSource.contentRowIndex(at:)`).
        let firstContentRowIndex =
            stripesRows(style: style, environment: context.environment) ? source.contentRowIndex(at: origin.offset) : 0
        if wantsScrollbar || handler.overlaysScrollbar {
            let bar = listScrollbarCells(
                source: source,
                origin: origin,
                visibleRows: visibleRows,
                contentHeight: targetContentHeight,
                handler: handler,
                context: context,
                palette: palette
            )
            let contentRowWidth = max(1, rowWidth - bar.width)
            (lines, visibleRowYRanges, animatedRuns, listRowClaims, contentClaims) = composeScrollbarRowLines(
                visibleRows: visibleRows, handler: handler, origin: origin,
                firstContentRowIndex: firstContentRowIndex, listHasFocus: listHasFocus,
                // Over the rows, they are laid out at the whole width the
                // layout gave them, and the bar covers their last column.
                widths: (contentRowWidth, wantsScrollbar ? contentRowWidth : rowWidth), bar: bar, context: context,
                redraw: redraw, glide: glide)
            // The bar is the last interior column: the border's cell when the
            // style draws one — a `.plain` list has none, and a constant 1 here
            // registered the bar's hit region one column PAST the drawn bar, off
            // the buffer's edge — then the left padding, the content, and the bar
            // cell. Matches the content inset used for click mapping (see
            // attachMouseHandlers).
            scrollbarColumn = (style.showsBorder ? 1 : 0) + style.rowPadding.leading + contentRowWidth
            scrollbarHeight = bar.count
            rowContentWidth = max(0, contentRowWidth - 1)
            lineWidth = contentRowWidth + bar.width
        } else {
            (lines, visibleRowYRanges, animatedRuns, listRowClaims, contentClaims) = composeRowLines(
                handler: handler, origin: origin, firstContentRowIndex: firstContentRowIndex,
                visibleRows: visibleRows, listHasFocus: listHasFocus, rowWidth: rowWidth,
                contentHeight: targetContentHeight, context: context, redraw: redraw, glide: glide)
            rowContentWidth = max(0, rowWidth - 1)
        }
        finishFade()
        // Before anything pairs them: the composers can drop ranges ahead of rows
        // they still hold. See `putDrawnRowsFirst(_:pairedWith:)`.
        Self.putDrawnRowsFirst(&visibleRows, pairedWith: visibleRowYRanges)

        return (
            lines: lines,
            lineWidth: lineWidth,
            runs: animatedRuns,
            claims: listRowClaims,
            state: PopulatedRenderState(
                handler: handler,
                focusID: persistedFocusID,
                origin: origin,
                visibleRowYRanges: visibleRowYRanges,
                visibleRows: visibleRows,
                dropInsertion: Self.dropInsertionAction(of: source),
                scrollbarColumn: scrollbarColumn,
                scrollbarHeight: scrollbarHeight,
                rowContentWidth: rowContentWidth,
                contentClaims: contentClaims,
                // The rows' lines are composed one cell wider than their content.
                overflow: overflowRows(source, origin, visibleRowYRanges, handler, listHasFocus, rowContentWidth + 1, context)
            )
        )
    }

    // Decisions B-D2S-4: a band around the window, as a lazy stack draws.
    /// The lines a list that does not clip (`scrollClipDisabled`) draws past
    /// its frame: the row before the window's first and the one after its
    /// last, as a lazy stack draws a band around its viewport — each with the
    /// lines of the window's edge row the window cut, so the rows run on from
    /// the frame without a gap. Composed as the
    /// window's rows are, at `rowWidth`, the cursor's and the selection's
    /// looks included. `nil` where the list clips, which is nearly always, on
    /// a measure, and while a reorder is in hand.
    private func overflowRows(
        _ source: RowSource<SelectionValue>, _ origin: WindowOrigin, _ drawn: [VisibleRowRange],
        _ handler: ItemListHandler<SelectionValue>, _ listHasFocus: Bool, _ rowWidth: Int, _ context: RenderContext
    ) -> (above: [String], below: [String])? {
        guard context.environment.scrollClipDisabled, !context.isMeasuring, handler.reorder == nil else { return nil }
        let rows = drawn.filter { $0.rowIndex >= 0 }
        guard let first = rows.first, let last = rows.last else { return nil }
        let style = context.environment.listStyle
        let stripes = stripesRows(style: style, environment: context.environment)
        func lines(_ index: Int) -> [String] {
            guard index >= 0, index < source.count else { return [] }
            return renderRow(
                row: source.row(at: index), at: index,
                state: RowDrawState(
                    isFocused: handler.isCursorRow(index) && listHasFocus, isSelected: handler.isSelected(at: index),
                    isReturningHome: false, reports: handler.rowBackgroundReports),
                rowWidth: rowWidth, contentRowIndex: stripes ? source.contentRowIndex(at: index) : 0,
                style: style, context: context, palette: context.environment.palette
            ).lines
        }
        // The first row's lines scrolled off above the frame, and the last's cut
        // off below it.
        let topCut = first.linesCutAbove + (first.rowIndex == origin.offset ? origin.topClip : 0)
        // Not from a header pinned over the rows: it is drawn first, under its
        // own index, which is above the window's, so the row before it was
        // drawn above the frame, however far into its section the window
        // was. The row scrolled off just above is the one before the origin's
        // (the row the header covers whole is not among the drawn at all).
        let above =
            first.rowIndex < origin.offset
            ? lines(origin.offset - 1) + lines(origin.offset).prefix(origin.topClip)
            : lines(first.rowIndex - 1) + lines(first.rowIndex).prefix(topCut)
        let lastLines = lines(last.rowIndex)
        let lastShown = last.linesCutAbove + (last.rowIndex == origin.offset ? origin.topClip : 0) + last.height
        let below = Array(lastLines.dropFirst(lastShown)) + lines(last.rowIndex + 1)
        return (above, below)
    }

    /// The interaction state of a list with no rows: a real handler (its
    /// `itemCount` freshly zeroed, so the stale count from its last populated
    /// frame cannot leak into a drop index), no rows, no bands, and whatever
    /// drop action the content declared.
    ///
    /// Rows are the only thing missing. The bands the last populated frame
    /// published are cleared for us: this state carries no `visibleRowYRanges`,
    /// and the render path both branches share publishes whatever it finds
    /// there — an empty list, here. (`Table` clears them in its own empty
    /// branch instead, its populated paths not sharing one publisher. Both
    /// arrive at the same place; only this one gets it for free.) The drop
    /// destination then resolves index 0 through its own `?? itemCount`
    /// fallback, with no new arithmetic anywhere.
    ///
    /// It registers with the focus system exactly as the populated path does.
    /// An empty list is still a Tab stop, an enclosing `ScrollView` still has
    /// to be able to find it to reveal it — and, the case that bites, a list
    /// the user is *in* when its last row goes away must not take their focus
    /// with it: registration is per frame, so a frame that skips it drops the
    /// control out of the ring and leaves focus nowhere.
    private func emptyRenderState(
        source: RowSource<SelectionValue>,
        editRestrictions: RowEditRestrictions,
        context: RenderContext,
        stateStorage: StateStorage,
        targetContentHeight: Int
    ) -> PopulatedRenderState {
        let persistedFocusID = FocusRegistration.persistFocusID(
            context: context,
            explicitFocusID: focusID,
            defaultPrefix: "list",
            propertyIndex: StateIndex.focusID
        )
        let (handler, _) = resolvePopulatedHandler(
            source: source,
            persistedFocusID: persistedFocusID,
            stateStorage: stateStorage,
            context: context,
            contentHeight: targetContentHeight
        )
        // The empty path needs the registration and the escape claim, not the
        // answer — there are no rows for the focus to be on.
        handler.engageFocus(context: context, focusID: persistedFocusID)
        // A frame has drawn the delete that emptied the list. The populated
        // path says so where it reads the frame's inputs, which this one
        // does not. An empty list takes no Delete either way; this keeps
        // the flag meaning "no frame since the last delete" on both paths.
        handler.deletedSinceFrame = false
        if !context.isMeasuring {
            handler.revealedSwipe = nil
            settleSwipeReveal(source: source, editRestrictions: editRestrictions, handler: handler, context: context)
        }
        return PopulatedRenderState(
            handler: handler,
            focusID: persistedFocusID,
            origin: (0, 0, false, false, false),
            visibleRowYRanges: [],
            visibleRows: [],
            dropInsertion: Self.dropInsertionAction(of: source)
        )
    }

    /// Whether the rows can't all fit in `targetContentHeight` lines — i.e.
    /// whether the list scrolls and shows indicators.
    ///
    /// Exactly the old `totalRowLines > targetContentHeight` test, but it stops
    /// summing the moment the running total exceeds the area instead of first
    /// rendering *every* row. For the common case (rows are at least one line
    /// tall) that short-circuits after ~`targetContentHeight` rows, so a
    /// 2,000-row List in a 40-line area renders ~40 rows here, not 2,000 — and
    /// when the list isn't scrolled those are the very rows about to be shown,
    /// whose buffers ``LazyListRowContent`` memoises (no re-render downstream).
    /// It walks all rows only when their total height genuinely fits the area
    /// (a short list, which is rendered in full anyway).
    /// - Parameter plusLines: Lines the rows must share the area with — the
    ///   landing slot a hovering drag borrows (see
    ///   ``ItemListHandler/dropSlotLines``). Counted here rather than
    ///   subtracted from the height by each caller, so every consumer of
    ///   `overflowing` sees one answer.
    private func rowsOverflow(
        _ source: RowSource<SelectionValue>,
        targetContentHeight: Int,
        plusLines: Int = 0
    ) -> Bool {
        // More rows than target lines is overflow by counting alone — every
        // row renders at least its own line. This matters: the walk below
        // touches rows from the HEAD of the list, and touching a row's
        // `buffer` resolves (renders) it — so a deep-scrolled list resolved
        // ~a viewport of rows it wasn't even showing, every frame, just to
        // answer this predicate (~25% of a megalist frame).
        if source.count + plusLines > targetContentHeight { return true }
        var totalRowLines = plusLines
        for index in 0..<source.count {
            // Heights only: the rows' types are no part of the answer.
            totalRowLines += source.content(at: index).buffer.height
            if totalRowLines > targetContentHeight { return true }
        }
        return false
    }

    /// The lines of a landing slot a drag hovering this list is opening that no
    /// row of ours left to make room for — what
    /// ``ItemListHandler/dropSlotLines`` holds.
    ///
    /// Gated on a slot being OPEN here, not merely on a compatible drag being
    /// in flight somewhere. Granting the row for the whole drag would need no
    /// handler at all — and would not have forced the resolver to answer three
    /// things at once — but a list the pointer is nowhere near would then
    /// advertise "▼ 1 more row below" with nothing below it, which is the
    /// phantom indicator this renderer has already been fixed for once.
    private func borrowedDropLines(
        _ source: RowSource<SelectionValue>,
        handler: ItemListHandler<SelectionValue>, context: RenderContext
    ) -> Int {
        // A reorder of this list's OWN rows asks the same question about the
        // same line, and answers it the same way — see
        // ``ItemListHandler/reorderSlotNeedsALine``, which is the twin of the
        // paragraph below and is shared with `Table`.
        guard handler.externalDropSlot != nil else { return handler.reorderSlotNeedsALine ? 1 : 0 }
        let lines = handler.externalDropSlotLines
        // A drag that started HERE has already had its rows taken out of the
        // drawing (see `decorateForReorder`), so its slot replaces their lines
        // rather than adding its own.
        guard let session = context.environment.dragAndDropSession,
            session.isDragSource(within: context.identity)
        else { return lines }
        // …but only a row that is ON SCREEN can leave the drawing. `carriedRows`
        // looks for the sources among the VISIBLE rows and finds none once
        // the viewport has moved past them — auto-scrolling toward the end does
        // exactly that — so from there on nothing is freed and the slot needs
        // lines of its own, the same as a foreign drag's. Without this the
        // extent said the rows still fit, and the position after the last row
        // could not be reached: the furthest the pointer could aim was the
        // second-last line.
        return max(0, lines - sourceRowsOnScreen(source, session: session, handler: handler))
    }

    /// Notes which rows this walk draws (`drawn`), for a live sheet docked
    /// over the page to ask whether its presenter was left out
    /// (`StateStorage.noteWindowedRows`) — its row found among the rows'
    /// identities (``LazyListRowContent/rowIdentity``), which a section's
    /// header or footer, handed over already drawn, has none of: it is drawn
    /// whatever the window.
    private func noteDrawnRows(
        _ drawn: Range<Int>, of source: RowSource<SelectionValue>, stateStorage: StateStorage,
        context: RenderContext
    ) {
        guard !context.isMeasuring, stateStorage.notesWindowedRows else { return }
        stateStorage.noteWindowedRows(
            WindowedRows(
                root: context.identity, count: source.count,
                identity: { source.content(at: $0).rowIdentity },
                isDrawn: { drawn.contains($0) }))
    }

    /// Fades in the rows of `drawn` an animated change put in, as an eager
    /// stack fades its children in (`WindowedRowFade`): a row the window
    /// reaches by scrolling, or because rows above it went, was a row already
    /// and is drawn as it is. A row is found among the rows by its key, at
    /// its own index first (``WindowedRow/isKeyed(amongCount:keyAt:)``),
    /// asked only of one an animated change may have put in. A removal is
    /// not played here: the rows are composed as lines, past where a picture
    /// could be drawn over them.
    ///
    /// Answers what moves the rows a change moved among the others where
    /// their glides have got to (`RowGlide`, `nil` where nothing can glide —
    /// a measure, or unless `gliding`), for the composers to call, and what
    /// finishes the frame's fade once they have.
    private func fadeAndGlideRows(
        _ drawn: [(index: Int, row: SelectableListRow<SelectionValue>)], of source: RowSource<SelectionValue>,
        origin: WindowOrigin, gliding: Bool, context: RenderContext
    ) -> (glide: RowGlide?, finish: () -> Void) {
        guard var fade = WindowedRowFade(context: context) else { return (nil, {}) }
        for (index, row) in drawn {
            let content = row.content
            guard let identity = content.rowIdentity else { continue }
            // Its key only where it is asked: a tagged row builds itself to say.
            guard
                let presence = fade.presence(
                    of: WindowedRow(identity: identity, key: nil, type: nil, ordinal: index), x: 0, y: 0,
                    drawsSomething: content.buffer.height > 0, key: source.scrollKey(at: index))
            else { continue }
            content.transformRender { DefaultTransition.faded($0, by: presence) }
        }
        // Both close over the one fade: the glides move it on, the finish
        // ends its frame.
        let glide: RowGlide? =
            gliding
            ? { Self.glidingRows(&$0, &$1, &$2, &$3, room: $4, drawn: drawn, origin: origin, fade: &fade)
            } : nil
        return (glide, { _ = fade.finish { $0.isKeyed(amongCount: source.count, keyAt: source.scrollKey(at:)) } })
    }

    /// What moves the rows' lines, bands, runs and claims where their glides
    /// have got to (``glidingRows(_:_:_:_:room:drawn:origin:fade:)``), handed
    /// to the composers to call before the overscroll slide, with the lines
    /// the rows may take. `nil` where nothing glides this frame: a measure, or
    /// a reorder in hand.
    private typealias RowGlide = (
        inout [String], inout [VisibleRowRange], inout [RowRun], inout [OpacityRegion], Int
    ) -> Void

    // Owner's ruling WINDOWED-GLIDE b (2026-12-06): a list's rows glide as a lazy stack's do.
    /// Moves the rows an animated change moved among the others where their
    /// glides have got to, as a lazy stack's rows glide
    /// (``WindowedRowFade/lineGlides(of:)``):
    /// each one's lines drawn off its band, over the rows there, its band left
    /// blank, and its band, runs and claims moved with it — so a click lands
    /// on the row drawn under the pointer. Each row is placed by its first
    /// line among `lines`, the composed rows, the lines scrolled off above it
    /// counted, which a scroll moves for every row alike; a row may be drawn
    /// down to the `room` the rows may take, past the last of them.
    private static func glidingRows(
        _ lines: inout [String], _ ranges: inout [VisibleRowRange], _ runs: inout [RowRun],
        _ claims: inout [OpacityRegion], room: Int, drawn: [(index: Int, row: SelectableListRow<SelectionValue>)],
        origin: WindowOrigin, fade: inout WindowedRowFade
    ) {
        // The drawn rows are the window's, one per index from its first.
        func identity(of range: VisibleRowRange) -> ViewIdentity? {
            guard let first = drawn.first?.index else { return nil }
            let slot = range.rowIndex - first
            guard drawn.indices.contains(slot), drawn[slot].index == range.rowIndex else { return nil }
            return drawn[slot].row.rowIdentity
        }
        var rows: [(identity: ViewIdentity, top: Int)] = []
        rows.reserveCapacity(ranges.count)
        for range in ranges {
            guard let identity = identity(of: range) else { continue }
            let cut = range.linesCutAbove + (range.rowIndex == origin.offset ? origin.topClip : 0)
            rows.append((identity, range.yStart - cut))
        }
        guard let offsets = fade.lineGlides(of: rows) else { return }
        var glides = RowLineGlides(area: 0..<max(lines.count, room))
        var next = 0
        for range in ranges where identity(of: range) != nil {
            glides.add(range.yStart..<(range.yStart + range.height), by: offsets[next])
            next += 1
        }
        guard !glides.isEmpty, let first = lines.first else { return }
        lines = glides.moving(lines, blank: .spaces(first.strippedLength))
        ranges = ranges.compactMap { range in
            guard let moved = glides.lines(of: range.yStart..<(range.yStart + range.height)) else { return nil }
            return (
                rowIndex: range.rowIndex, yStart: moved.lines.lowerBound, height: moved.lines.count,
                linesCutAbove: range.linesCutAbove + moved.cutAbove, type: range.type)
        }
        runs = runs.compactMap { run in glides.line(run.y).map { run.moved(to: $0) } }
        claims = glides.moving(claims)
    }

    /// How many of the rows the in-flight drag came from are inside the window
    /// this frame will draw — the condition under which one leaves the drawing.
    ///
    /// Asked of ``ItemListHandler/visibleRange`` rather than the resolved
    /// window, because the answer feeds the row budget the window is computed
    /// from. The two agree except at the boundary, where being one row out
    /// costs one reserved line — a state the overflow machinery already
    /// expresses. Reading `rowIdentity` forces no row to render, and the walk
    /// covers a viewport's worth at most.
    private func sourceRowsOnScreen(
        _ source: RowSource<SelectionValue>,
        session: DragAndDropSession,
        handler: ItemListHandler<SelectionValue>
    ) -> Int {
        var count = 0
        for index in handler.visibleRange where index < source.count {
            if let identity = source.content(at: index).rowIdentity,
                session.isDragSource(within: identity)
            {
                count += 1
            }
        }
        return count
    }

    // It used to return `overflowing` as well. Commit f55a9f92 gave that answer its
    // one true home on the handler (`drawsScrollIndicators`, the conjunction with the
    // indicator style), which left the flag returned and read by nobody.
    /// Fetches (or creates) the persistent ``ItemListHandler``
    /// and syncs its per-frame inputs to match the current
    /// rows, selection bindings, focus state, and disabled
    /// state.
    ///
    /// Intentionally does NOT call
    /// ``ItemListHandler/ensureFocusedItemVisible()`` — wheel
    /// scrolling is independent of the focused row (matches
    /// Finder / Explorer / VS Code), and the focus-changing
    /// paths inside the handler already call it themselves.
    /// Also decides `showsScrollbar` — and, on the handler,
    /// `drawsScrollIndicators` — which it cannot be handed: both depend on
    /// ``ItemListHandler/dropSlotLines``, a question about the handler's own
    /// drag state. That ordering — box, row count, borrowed drop row, and only
    /// then "do the rows fit" — is the whole reason this returns more than the
    /// handler.
    /// Hands the handler what the rows reported as they rendered.
    private func applyRowReports(
        _ editRestrictions: RowEditRestrictions, source: RowSource<SelectionValue>,
        to handler: ItemListHandler<SelectionValue>
    ) {
        // The rows have rendered by now, so whatever the drawn ones refused is
        // known. Kept with what earlier frames' rows refused, by row id (owner
        // ruling O-04, 2026-11-21): the cursor row need not be on screen — the
        // wheel scrolls it away — and nor need the rows a bulk key takes.
        handler.rowRefusalMemory.settle(
            count: source.count, reports: editRestrictions.reports, keyAt: source.refusalKey(at:),
            hasRendered: source.hasRendered)
        Self.publishRowRefusals(to: handler)
        // What the keys that act on rows no frame has drawn ask them by was
        // installed over this frame's rows before they drew
        // (``installRefusalProbe(_:source:to:)``).
        // The sections whose actions the pointer shows (owner ruling
        // B78-VISIBILITY), as the next pointer move finds them.
        handler.sectionActionSpans = editRestrictions.sectionActionSpans
        // The edges the swipe keys can reveal, as the rows on screen reported
        // them: the cursor row is one of them.
        handler.swipeEdges = editRestrictions.swipeEdges
        handler.swipeFullSwipe = editRestrictions.swipeFullSwipe
        handler.rowLinks = editRestrictions.rowLinks
        handler.rowControls = editRestrictions.rowControls
        if handler.sectionActionSpans.isEmpty { handler.hoveredSectionRow = nil }
        // The rows' own context menus and their pictures, which the cursor
        // row's Shift+F10 opens (``keyboardMenuOpener(_:context:)``).
        handler.rowMenus = editRestrictions.rowMenus
        handler.rowPictures = editRestrictions.rowPictures
    }

    // HUNT-TYPESELECT (2026-11-30): installed before type select moves the cursor.
    /// Installs what the keys that act on rows no frame has drawn ask them by,
    /// over this frame's rows: a probe that draws each as a measure for what it
    /// refuses. Weak on the handler, which holds it.
    ///
    /// Installed as the frame resolves its handler, before type select moves
    /// the cursor. Type select moves it inside
    /// the render, and where the selection follows the cursor the row it lands
    /// on is probed: with the probe the last frame left, that was the last
    /// frame's rows, measured in the last walk's context, under its
    /// volatile-read tracker while the render cache mirrored this walk's (a
    /// trap in a debug build's `measureChild`; sizes kept as safe that nothing
    /// tracked, in a release build). A key between frames probes with the
    /// probe the last frame installed, as it did, over the rows on screen.
    private static func installRefusalProbe(
        _ editRestrictions: RowEditRestrictions, source: RowSource<SelectionValue>,
        to handler: ItemListHandler<SelectionValue>
    ) {
        handler.refusalProbe = { [weak handler, source, editRestrictions] rows, evenIfKept in
            guard let handler else { return }
            for row in rows where row < source.count {
                let key = source.refusalKey(at: row)
                if !evenIfKept, !source.hasRendered(row), handler.rowRefusalMemory.keeps(key) { continue }
                source.probeRefusals(at: row)
                handler.rowRefusalMemory.learn(editRestrictions.refusals(ofRow: row), key: key, row: row)
            }
            handler.rowRefusalMemory.publish()
            Self.publishRowRefusals(to: handler)
        }
    }

    /// Hands the handler the refusals its memory keeps. Selection is the one
    /// `moveFocus(by:wrap:)` also consults (see `ItemListHandler.isLandable(_:)`),
    /// so a row that reported `.selectionDisabled()` is routed around once it
    /// has drawn — not only refused as a commit target.
    private static func publishRowRefusals(to handler: ItemListHandler<SelectionValue>) {
        let memory = handler.rowRefusalMemory
        handler.deleteDisabledRows = memory.deleteDisabled
        handler.moveDisabledRows = memory.moveDisabled
        handler.selectionDisabledRows = memory.selectionDisabled
    }

    /// The list's rows, extracted as `rowContext` draws them, with the row and
    /// header minimums and the separators they are drawn with — after the
    /// list has reserved its own place in the focus ring
    /// (``registerOwnFocusStop(stateStorage:context:)``).
    private func extractRowsAfterOwnPlace(
        rowContext: RenderContext, editRestrictions: RowEditRestrictions, stateStorage: StateStorage,
        context: RenderContext
    ) -> RowSource<SelectionValue> {
        armSelectionGathering(context: context)
        if let (handler, focusID) = registerOwnFocusStop(stateStorage: stateStorage, context: context) {
            armSelectionCopy(handler: handler, context: context)
            editRestrictions.sectionsInUse = (
                cursorRow: FocusRegistration.isFocused(context: context, focusID: focusID)
                    ? handler.focusedIndex : nil,
                hoveredSectionRow: handler.hoveredSectionRow)
            tellRowsTheSwipeReveal(editRestrictions, handler: handler)
        }
        let source = extractRows(from: content, context: rowContext)
        tellLinks(whichRowsAreContent: source, in: editRestrictions)
        (source.minimumRowHeight, source.minimumHeaderHeight) =
            (context.environment.defaultMinListRowHeight, context.environment.defaultMinListHeaderHeight)
        source.separators = (
            context.environment.listSeparatorDefaults, editRestrictions,
            context.environment.listSeparatorStyle.drawsHairlines, context.environment.listSeparatorsShowByDefault)
        source.rowSpacing = context.environment.listRowSpacing ?? 0
        return source
    }

    /// What the wheel does over the list, at list row `row`: a sideways burst
    /// over a row with swipe actions reveals them (it scrolls nothing in a
    /// list); the rest scrolls the rows.
    private static func wheel(
        _ handler: ItemListHandler<SelectionValue>, row: Int?, _ dispatcher: MouseEventDispatcher
    ) -> (MouseEvent) -> Bool {
        { handler.handleSwipeWheel($0, row: row, now: dispatcher.nowNanos()) || handler.handleWheelEvent($0) }
    }

    /// Tells the rows, before they render, which of them has its swipe actions
    /// revealed and at which edge, and which keys reveal an edge. A reveal is
    /// good only while the cursor stays on its row.
    private func tellRowsTheSwipeReveal(_ restrictions: RowEditRestrictions, handler: ItemListHandler<SelectionValue>) {
        restrictions.swipeKeys = { [weak handler] in handler?.swipeEdge(for: $0) }
        guard let revealed = handler.revealedSwipe else {
            restrictions.swipeReveal = nil
            return
        }
        guard revealed.row == handler.focusedIndex else {
            handler.revealedSwipe = nil
            restrictions.swipeReveal = nil
            return
        }
        restrictions.swipeReveal = ListRowSwipeReveal(row: revealed.row, edge: revealed.edge) { [weak handler] in
            handler?.revealedSwipe = nil
        }
    }

    // Decisions B76: the list, not a fold, takes the initial focus.
    /// Reserves the list's own place in the focus ring before its rows are extracted, so it
    /// comes ahead of every control its section headers and eager rows draw as
    /// they are — a `Section(isExpanded:)` fold, a `.sectionActions` button —
    /// and the list, not a fold, takes the initial focus.
    ///
    /// The handler is the one ``resolvePopulatedHandler(source:persistedFocusID:stateStorage:context:contentHeight:)``
    /// goes on to configure, made here when it is new. A reservation
    /// (`FocusRegistration.reservePlace`) files it and nothing more — the
    /// registration `ItemListHandler.engageFocus` makes later in the frame fills
    /// the place, and does the rest — and holds the section's first focus for
    /// it, so a header's control drawn in between does not take it.
    ///
    /// - Returns: The handler and the list's focus id, or `nil` when measuring.
    private func registerOwnFocusStop(
        stateStorage: StateStorage, context: RenderContext
    ) -> (ItemListHandler<SelectionValue>, focusID: String)? {
        guard !context.isMeasuring else { return nil }
        let persistedFocusID = FocusRegistration.persistFocusID(
            context: context,
            explicitFocusID: focusID,
            defaultPrefix: "list",
            propertyIndex: StateIndex.focusID
        )
        let canBeFocused = !isDisabled(in: context)
        let handler = stateStorage.storage(
            for: StateStorage.StateKey(identity: context.identity, propertyIndex: StateIndex.handler),
            default: ItemListHandler<SelectionValue>(
                focusID: persistedFocusID, itemCount: 0, viewportHeight: 1, selectionMode: selectionMode,
                canBeFocused: canBeFocused)
        ).value
        handler.canBeFocused = canBeFocused
        FocusRegistration.reservePlace(context: context, handler: handler, focusID: persistedFocusID)
        return (handler, persistedFocusID)
    }

    /// Whether this frame's rows are laid out for a vertical scrollbar —
    /// asked before the rows are, which is before the list can know whether
    /// they overflow.
    ///
    /// The last frame's answer where there was one, which is this frame's but
    /// where the rows have just come to overflow or to fit; else the
    /// visibility's: a bar for `.visible`, none otherwise. No bar at all under
    /// the text indicators, nor drawn over the rows (`.overContent`, the list
    /// not holding the focus).
    ///
    /// The answer beside the rows (``ItemListHandler/showsScrollbarBesideContent``),
    /// not the one drawn: under `.overContent` the frame the focus arrives on
    /// moves the bar beside the rows, and the last frame, which drew it over
    /// them or not at all, reserved none. Predicted from that, the rows were
    /// laid out a frame late, at the whole width under the bar.
    private func predictsScrollbar(stateStorage: StateStorage, context: RenderContext) -> Bool {
        let environment = context.environment
        guard environment.scrollIndicatorStyle == .scrollbar, !environment.scrollIndicatorsOverlayContent
        else { return false }
        let key = StateStorage.StateKey(identity: context.identity, propertyIndex: StateIndex.handler)
        let stored: StateBox<ItemListHandler<SelectionValue>>? = stateStorage.existingStorage(for: key)
        if let handler = stored?.value { return handler.showsScrollbarBesideContent }
        return environment.verticalScrollIndicatorVisibility == .visible
    }

    /// The cells a bar takes from the rows' width, past the one cell of
    /// trailing gutter it is drawn in: the spacing kept clear of it
    /// (`View.scrollbarSpacing(_:)`), and the rest of a bar wider than a cell
    /// (`View.scrollbarWidth(_:)`). None without a bar.
    private static func cellsForBar(_ showsBar: Bool, in environment: EnvironmentValues) -> Int {
        guard showsBar else { return 0 }
        return environment.rowScrollbarSpacing(showsBar: true) + environment.scrollbarWidth - 1
    }

    /// Asks for the next frame when the rows were laid out for the wrong
    /// answer — for a bar the list then did not draw, or for none where it
    /// drew one — and so a spacing short or over (``predictsScrollbar(stateStorage:context:)``).
    ///
    /// The handler holds this frame's answer by then, so the next frame
    /// predicts it, and lays the rows out to it. It cannot flip back: rows
    /// laid out narrower are no shorter, so a list that overflowed at one
    /// width overflows at a narrower one.
    private func settleScrollbarPrediction(_ predicted: Bool, _ drawn: Bool, context: RenderContext) {
        guard predicted != drawn, !context.isMeasuring,
            Self.cellsForBar(true, in: context.environment) > 0
        else { return }
        context.requestWake(token: "list-scrollbar-\(context.identity.path)", afterSeconds: 0)
    }

    private func resolvePopulatedHandler(
        source: RowSource<SelectionValue>,
        persistedFocusID: String,
        stateStorage: StateStorage,
        context: RenderContext,
        contentHeight: Int,
        pulled: ListPulledRows? = nil,
        editRestrictions: RowEditRestrictions? = nil
    ) -> (handler: ItemListHandler<SelectionValue>, showsScrollbar: Bool) {
        let handlerKey = StateStorage.StateKey(
            identity: context.identity, propertyIndex: StateIndex.handler)
        let handlerBox: StateBox<ItemListHandler<SelectionValue>> = stateStorage.storage(
            for: handlerKey,
            default: ItemListHandler(
                focusID: persistedFocusID,
                itemCount: source.count,
                // Provisional twice over: replaced below once the real overflow
                // answer exists, and again by the window walk. A freshly created
                // list has no drag hovering it, so this can never be the value
                // anything decides on.
                viewportHeight: contentHeight,
                selectionMode: selectionMode,
                canBeFocused: !isDisabled(in: context)
            )
        )
        let handler = handlerBox.value
        handler.itemCount = source.count
        handler.drawing = HandlerDrawing(context)
        // A drag from elsewhere draws its landing slot as an extra line —
        // nothing left this list to make room for it — so while one is hovering
        // the list has that much content more than it has rows.
        handler.dropSlotLines = borrowedDropLines(source, handler: handler, context: context)
        handler.syncReturningRows(with: context.environment.dragAndDropSession)
        // BEFORE the rows are composed: the slot's position is decided down
        // there, and under auto-scroll the answer it would otherwise use was
        // resolved against the previous frame's rows.
        handler.carryReorderTargetThroughAutoScroll()
        // The row the raise will settle on, raised before the walk below can
        // draw it at the prominence it is not drawn at (see
        // `raiseProvisionally`).
        raiseProvisionally(source: source, handler: handler, focusID: persistedFocusID, context: context)
        // A list only scrolls (and shows indicators) when its rows — plus that
        // borrowed line — don't all fit in the content area.
        let overflowing = rowsOverflow(
            source, targetContentHeight: contentHeight,
            plusLines: handler.dropSlotLines)
        // Which indicator this list draws, if any: a bar down the trailing
        // edge (the default), the "N more" text lines, or — when the visibility
        // says so — nothing at all. Decided before the offset-1 snap below,
        // which only saves an indicator line a bar doesn't have.
        // `.fitting(contentHeight:)`: below three lines the "N more" pair would
        // take the whole content area and the rows would be unreachable at any
        // offset. Applied HERE, at the one point the list resolves them, so
        // every consumer downstream — the window origin, the row budget, the
        // max offset, the overscroll settle, the composers — agrees.
        let indicators = Self.indicators(overflowing: overflowing, contentHeight: contentHeight, pulled: pulled, context)
        let showsScrollbar = indicators.bar
        handler.showsScrollbarBesideContent =
            pulled == nil && context.environment.verticalScrollIndicatorsBesideContent(overflowing: overflowing).bar
        // Clamp the offset against the largest possible visible-row
        // count (one indicator, at an end); the exact viewport is
        // finalised by `ScrollRowWindow` once the offset is known.
        let provisionalViewport =
            overflowing ? max(1, contentHeight - 1) : contentHeight
        handler.contentHeight = contentHeight
        // A scrollbar draws no "N more" indicator line, so the scroll-bound
        // arithmetic must not reserve one (else the bottom over-scrolls, leaving
        // a blank row-height remainder).
        handler.showsScrollbar = showsScrollbar
        // …and neither does a list whose indicators are hidden outright, which
        // is why this is the resolved answer rather than `!showsScrollbar`.
        //
        // AND neither does a list whose rows all fit: the property means "this
        // frame's render spends content lines on the indicators", and a list with
        // nothing hidden draws none. `.automatic` visibility already folds
        // `overflowing` in — `ScrollIndicatorVisibility.showsIndicator` returns it
        // — but `.visible` does not, so an app that asked for the indicators
        // outright had this reading true on a list that reserved nothing. `Table`
        // has always folded it in on both its paths; this is the line that makes
        // the two views mean the same thing by the same flag.
        // `.visible` asks for the affordance, not for a hint: both lines are drawn
        // even where the rows all fit, so the overflow test does not gate them.
        handler.alwaysReservesIndicatorLines =
            indicators.text && context.environment.alwaysShowsVerticalTextIndicators
        handler.drawsScrollIndicators =
            indicators.text && (overflowing || handler.alwaysReservesIndicatorLines)
        handler.viewportHeight = provisionalViewport
        handler.canBeFocused = !isDisabled(in: context)
        // Everything the handler's EVENTS will read out of the environment, in
        // one shared call — see `ItemListHandler.syncFrameInputs`, which exists
        // because this block used to be hand-copied here and in Table's two
        // composers, and a capture added to one of the three was silently dead
        // on the other two.
        //
        // `keyboardMoveIsLive: false` — a List's composer draws a drop slot, so
        // the faint copy at it is the preview. Stated rather than left to the
        // default, which is what makes this the same statement Table's two paths
        // make and therefore comparable with them.
        //
        // `rowHeight` — List rows can be any height (the renderer already windows
        // by real line heights), so the focus-reveal AND offset-clamp arithmetic
        // must accumulate the same heights; otherwise a Down past the fold leaves
        // the focused multi-line row off screen ("selection disappears") and the
        // tail rows are unreachable. Set before the clamp below, so this frame's
        // clamp uses this frame's rows. Lazy and memoised: only a viewport's
        // worth is ever queried, so single-line lists pay nothing new and
        // windowed lists stay O(visible).
        handler.syncFrameInputs(
            environment: context.environment,
            reorderFeedback: context.environment.rowReorderFeedback,
            keyboardMoveIsLive: false,
            rowHeight: { source.content(at: $0).buffer.height })
        // The header pinned over a row, and its height: what the reveal keeps the
        // cursor below (`ItemListHandler.pinnedSectionHeader`) — by the rule the
        // draw pins by, asked when the key arrives. Every frame, nil included —
        // the handler persists across a style change. Weak, as the handler holds
        // the closure. None over a pulled list's rows, which pin none.
        let pinStyle = context.environment.listStyle
        handler.pinnedSectionHeader =
            pulled == nil && Self.pinsSectionHeaders(pinStyle)
            ? { [weak handler] index in
                handler.flatMap { Self.pinnedHeader(over: index, source: source, handler: $0, style: pinStyle) }
            }
            : nil
        // §1.5: how far past its edges this view may be pushed, re-resolved
        // every frame (a `.viewport`-relative allowance moves with the
        // terminal) and pulling any existing excursion back inside it.
        handler.resolveOverscroll(context: context, contentHeight: contentHeight)
        Self.handOverRowAnswers(of: source, to: handler)
        // `ScrollViewProxy.scrollTo` reaches a list as it does a scroll view:
        // registered each render with the reader around it, and the request it
        // parks placed against this frame's rows before the offset settles.
        // Not a pulled list's: the scroll view around it finds the row, and
        // hands the list the seek with its request.
        if !context.isMeasuring, pulled == nil {
            context.environment.scrollToRegistry?.register(
                handler: handler, identity: context.identity, renderCache: context.renderCache)
            // A glide in flight, then the request, then a bound position —
            // each gliding when made inside an animation.
            handler.resolveScrollRequests(
                rowIndex: { source.index(of: $0) }, rowKey: { source.scrollKey(at: $0) },
                context: context)
        }
        // Clamp, snap off the resting duplicate, apply the anchor — one sequence,
        // shared with `Table`'s two paths, along with the render-pass guard that
        // has to wrap it. The id wiring above is here rather than below because
        // the anchor step reads the resolver; nothing in the clamp does. See
        // `settleScrollPosition`.
        handler.settleScrollPosition(
            measuring: context.isMeasuring, overflowing: overflowing,
            drawsTextIndicators: indicators.text,
            firstRowHeight: source.content(at: 0).buffer.height, viewportWidth: context.availableWidth)
        if let pulled { pulled.pin(handler) }
        handler.reportScrollPosition(rowID: { source.scrollID(at: $0) }, context: context)
        handler.adoptSelectionMode(selectionMode)
        handler.singleSelection = singleSelection
        handler.multiSelection = multiSelection
        // Once the binding and the rows' ids are this frame's, as `Table`'s.
        if !context.isMeasuring { handler.followWrittenSelection() }
        handler.compactColumnAdvance = context.environment.compactColumnAdvance
        handler.rowForwardAction = context.environment.listRowForwardAction
        // A hierarchical list's rows come from an `OutlineGroup`, which is what
        // knows how to open one — reached the same way `.onMove` / `.onDelete`
        // are, by asking the view the rows were extracted from, so through the
        // same `Group`s and `if`/`else`s the rows came through.
        // A section's outline is reached through the section's own rows'
        // content (``RowSource/sectionOutlines``).
        let outline = source.rowsContent as? any OutlineRowActivating ?? SectionOutlines.make(source.sectionOutlines)
        handler.outlineActivation = outline
        handler.takesReadlineArrows = !context.environment.keyboardReporting.disambiguatesKeys
        // Return ACTIVATES the focused row, and for a branch with no other
        // action the activation is to disclose it. An app's own primary action
        // (`contextMenu(forSelectionType:menu:primaryAction:)`) still wins —
        // Left / Right keep the tree reachable when it does. A leaf has nothing
        // to disclose, so Return chooses it, as it does a flat list's row.
        handler.primaryAction =
            RowContextMenuHost.activation(for: handler, selection: selectionMenu(context.environment))
            ?? outline.map { activating in
                { [weak handler] id in
                    if !activating.setRowExpanded(AnyHashable(id), to: nil, includingDescendants: false) {
                        handler?.chooseFocusedRow()
                    }
                }
            }
        handler.openContextMenu = keyboardMenuOpener(handler, context: context)
        wireRowEditing(handler: handler, source: source, undoManager: context.environment.undoManager)
        // A prefix typed since the last frame moves the cursor to the row it
        // names — once the rows' landing set is known, and before the window is
        // chosen, so the window follows it. Where the selection follows, the
        // row it lands on is asked what it refuses by this frame's probe.
        if let editRestrictions, !context.isMeasuring {
            Self.installRefusalProbe(editRestrictions, source: source, to: handler)
        }
        handler.resolvePendingTypeSelect(
            measuring: context.isMeasuring, columns: [""], rows: source.signature, context: context,
            reading: { row, _ in source.typeSelectContent(at: row).typeSelectReading },
            whole: { row, _ in source.typeSelectContent(at: row).typeSelectText })
        // Drawn over the rows for the pointer, the bar reserves nothing above:
        // only the drawing below learns of it.
        handler.resolveOverlaidIndicators(
            overflowing: overflowing && pulled == nil, contentHeight: contentHeight, environment: context.environment)
        return (handler, showsScrollbar)
    }

    /// The `.dropDestination(for:action:)` insertion action of the `ForEach`
    /// that is the rows' whole content, when every row is its — `nil`
    /// otherwise.
    ///
    /// The cast first: only a `ForEach` carries one, and asking the source's
    /// `allContent` of a mixed container's rows first would ask every row its
    /// type, a build per tagged looped row, for an answer the cast then throws
    /// away.
    ///
    /// The index it performs with is an offset into the loop's collection, as
    /// `.onDelete`'s and `.onMove`'s are, and the slot the list hands it is a
    /// row. They are one number where every element draws one row. Where an
    /// element draws several (``dropOwner(of:)``) the row was handed on as it
    /// was: two elements of two rows each gave 4 for a drop past the last row,
    /// and the `insert(contentsOf:at:)` the modifier is documented with
    /// trapped.
    private static func dropInsertionAction(
        of source: RowSource<SelectionValue>
    ) -> (accepts: (Any) -> Bool, perform: (Int, [Any]) -> Void)? {
        guard let actions = source.rowsContent as? any DynamicViewContentActions,
            source.allContent,
            let insertion = actions.dropInsertionAction
        else { return nil }
        guard let owner = dropOwner(of: source) else { return insertion }
        return (
            accepts: insertion.accepts,
            perform: { slot, items in insertion.perform(owner.elementInsertionOffset(beforeRow: slot), items) }
        )
    }

    /// The record of the loop that is `source`'s whole content and takes drops
    /// between its rows, where its elements do not each draw one row: what
    /// turns the row a drop lands before into the element it lands before.
    /// `nil` where a row's number is its element's offset already.
    private static func dropOwner(of source: RowSource<SelectionValue>) -> ListRowEditOwner? {
        source.editOwners.first {
            !$0.isOneRowPerElement && $0.rows == 0..<source.count && $0.actions.dropInsertionAction != nil
        }
    }

    /// Hands `handler` this frame's row ids and the rows its cursor can land
    /// on, as `source` can answer them.
    private static func handOverRowAnswers(
        of source: RowSource<SelectionValue>, to handler: ItemListHandler<SelectionValue>
    ) {
        // Wire up id resolution + the selectable-index set. For an all-content
        // windowed list (the hot path) both are O(1): ids resolve lazily per
        // visible row through `idAt`, and an empty `selectableIndices` already
        // means "every row is selectable" (see ItemListHandler) — so we never
        // materialise a 50k-entry id array or a 50k-index Set per frame. The id
        // reads that remain are O(visible). A source whose every row's type
        // is known and not every row is content — a `Section` of one `ForEach`
        // (its header and footer name nothing), a `ForEach` whose ids the
        // selection cannot all hold — builds the explicit maps eagerly as
        // before; but a section of an outline's windowed rows, thousands of
        // them, hands them over unsettled, as below.
        //
        // A source that does not yet know whether its rows are all content —
        // one with a flattened row, a `Section`'s included: hand-written rows,
        // alone or beside a loop, whose types are still to be asked
        // (`EagerListRow`) — hands both answers over UNSETTLED: the ids, and
        // where a key may land, are asked a row at a time through `idAt`, as
        // the windowed path's are, and the whole set only when select-all or
        // a direct read of either map wants it. Deciding here would ask every
        // looped row its loop's rule, a build per tagged row, on every frame,
        // for the handful the frame draws.
        let idAt: (Int) -> SelectionValue? = { index in
            if case .content(let id) = source.type(at: index) { return id }
            return nil
        }
        switch source.allContentIfKnown {
        case true?:
            handler.idAt = idAt
            handler.answerRows(([], []))
        case false? where !source.answersRowsWhenAsked:
            handler.idAt = nil
            handler.answerRows(Self.rowAnswers(of: source))
        case false?, nil:
            handler.answerRowsWhenAsked(idAt: idAt) {
                source.allContent ? ([], []) : Self.rowAnswers(of: source)
            }
        }
        // What a list with no selection knows its rows by (`RowName`).
        handler.rowOwnIDAt = source.namesRowsByOwnID ? { source.ownID(at: $0) } : nil
    }

    /// Every row's id (`nil` for a row the selection cannot name) and the rows
    /// the cursor can land on — the handler's explicit maps, for a source whose
    /// rows are not all content.
    private static func rowAnswers(
        of source: RowSource<SelectionValue>
    ) -> ItemListHandler<SelectionValue>.RowAnswers {
        var selectableIndices = Set<Int>()
        var itemIDs: [SelectionValue?] = []
        itemIDs.reserveCapacity(source.count)
        for index in 0..<source.count {
            if case .content(let id) = source.type(at: index) {
                itemIDs.append(id)
                selectableIndices.insert(index)
            } else {
                itemIDs.append(nil)
            }
        }
        return (itemIDs, selectableIndices)
    }

    /// Hands the handler this frame's row-mutation actions.
    ///
    /// An editable `ForEach` (`.onDelete`) makes the focused row deletable via
    /// the Delete / Backspace key; `.onMove` makes a row draggable to reorder.
    ///
    /// A delete belongs to the `ForEach` that produced the ROW — SwiftUI's rule
    /// — and the offsets it takes are indices into THAT `ForEach`'s collection,
    /// which inside a `Section` is not the row's number: the header and every
    /// earlier section's rows sit in between. ``RowSource/editOwners`` is that
    /// mapping, and the subtraction happens at the one moment an action is
    /// called.
    private func wireRowEditing(
        handler: ItemListHandler<SelectionValue>,
        source: RowSource<SelectionValue>,
        undoManager: UndoManager?
    ) {
        let editOwners = source.editOwners
        handler.deletableRowSpan = { row in
            guard let owner = editOwners.first(where: { $0.rows.contains(row) }),
                owner.actions.deleteAction != nil
            else { return nil }
            return owner.rows
        }
        handler.onDelete =
            editOwners.contains(where: { $0.actions.deleteAction != nil })
            ? { rows in
                // One row per press, and a span is one `ForEach`'s rows, so the
                // first row names whose collection this addresses; anything
                // outside that span would be an offset into the wrong array and
                // is dropped rather than translated.
                guard let first = rows.first,
                    let owner = editOwners.first(where: { $0.rows.contains(first) }),
                    let delete = owner.actions.deleteAction
                else { return }
                // By element: a row of a loop whose rows are several views each
                // deletes the element it draws, every one of its rows with it.
                RowEditUndo.withScope(manager: undoManager) {
                    delete(owner.elementOffsets(ofRows: rows))
                }
            } : nil
        handler.movableRowSpan = { row in
            guard let owner = editOwners.first(where: { $0.rows.contains(row) }),
                owner.actions.moveAction != nil
            else { return nil }
            return owner.rows
        }
        // An element of several rows moves as one: the handler picks all of
        // them up and lands them only between elements.
        handler.reorderGroupSpan =
            editOwners.contains(where: { !$0.isOneRowPerElement })
            ? { row in
                guard let owner = editOwners.first(where: { $0.rows.contains(row) }) else {
                    return row..<(row + 1)
                }
                return owner.rowsOfElement(drawnAt: row)
            } : nil
        // A drop from another view lands between two elements too, before the
        // one the pointer is on: the gap opens there, and the index the app is
        // given is that element's (``dropInsertionAction(of:)``).
        handler.externalDropSettles = Self.dropOwner(of: source).map { owner in
            { slot in owner.rows.contains(slot) ? owner.rowsOfElement(drawnAt: slot).lowerBound : slot }
        }
        handler.onMove =
            editOwners.contains(where: { $0.actions.moveAction != nil })
            ? { [weak handler] rows, destination in
                // The rows in hand are one `ForEach`'s — `heldRows(grabbing:)`
                // gathers only from the grabbed row's span — so the first names
                // whose collection this addresses.
                guard let first = rows.first,
                    let owner = editOwners.first(where: { $0.rows.contains(first) }),
                    let move = owner.actions.moveAction
                else { return }
                // `toOffset` is measured against the collection BEFORE the
                // move, so one past the last element is the legal "append"
                // answer and anything beyond it is not: `reorderInsertionOffset`
                // answers with the list's row count when a slot runs off the
                // end, which for a section is well past its own last element.
                // By element: the rows in hand are whole elements, and the slot
                // is between two (`ItemListHandler.reorderGroupSpan`).
                RowEditUndo.withScope(manager: undoManager, liveDragMark: handler?.activeLiveReorderUndoMark) {
                    move(owner.elementOffsets(ofRows: rows), owner.elementInsertionOffset(beforeRow: destination))
                }
            } : nil
    }

    // Decisions A45 (pinned headers); SCROLL-FIT P6b (a pulled list's).
    /// `rows`, with the header of the section the window opens in ahead of them
    /// where it pins over their top. The composers draw it
    /// first and take the lines it drew from the top of the rows below
    /// (``PinnedHeaderCover``), so it is paired with a range like any row, its
    /// payloads land where it is drawn, and the lines it covers stop being the
    /// covered row's to click. Where it pins is ``pinnedHeader(over:source:handler:style:)``'s
    /// to say, which the reveal asks too.
    ///
    /// A pulled list's window opens where its band does, not at its own top,
    /// and the header pinned to the scroll view is pinned chrome's: the header
    /// its band placed (``PulledListHeader``), drawn ahead of the rows covering
    /// none of them (`WindowOrigin.headerAbove`), for the scroll view to pin,
    /// or none.
    private func pinningSectionHeader(
        over rows: [(index: Int, row: SelectableListRow<SelectionValue>)], source: RowSource<SelectionValue>,
        origin: Int, handler: ItemListHandler<SelectionValue>, style: any ListStyle, pulled: ListPulledRows?
    ) -> [(index: Int, row: SelectableListRow<SelectionValue>)] {
        if let pulled {
            guard let header = pulled.variable?.pinnedHeader else { return rows }
            return [(index: header.index, row: source.row(at: header.index))] + rows
        }
        guard let header = Self.pinnedHeader(over: origin, source: source, handler: handler, style: style)
        else { return rows }
        return [(index: header.index, row: source.row(at: header.index))] + rows
    }

    // Decisions A45: pinned section headers.
    /// The header pinned over the rows when the window opens at `origin`, and
    /// its height in lines — what the draw puts ahead of the
    /// window and what the keyboard reveal keeps the cursor below, one rule for
    /// both. `nil` where none pins:
    ///
    /// - under `.sidebar` (``pinsSectionHeaders(_:)``);
    /// - during a reorder HOLD, whose slot-aware clip owns the lines — a hold,
    ///   not a press: every press on a row of a reorderable list arms a
    ///   reorder that stays inactive until the pointer moves, and unpinning on
    ///   that unpinned the header for every click;
    /// - where the header would take every line the rows get, leaving nothing
    ///   of them — the cursor's row included — to see.
    private static func pinnedHeader(
        over origin: Int, source: RowSource<SelectionValue>, handler: ItemListHandler<SelectionValue>,
        style: any ListStyle
    ) -> (index: Int, height: Int)? {
        guard pinsSectionHeaders(style), handler.reorder?.active != true,
            let header = source.pinnedHeader(over: origin)
        else { return nil }
        let height = source.content(at: header).buffer.height
        return height < handler.rowLineBudget ? (header, height) : nil
    }

    /// Stitches together the row content with top / bottom
    /// scroll indicators and returns both the rendered lines
    /// and the y-ranges each visible row occupies inside that
    /// list (used by the click hit-test to find the row index
    /// for a given click position).
    private func composeRowLines(
        handler: ItemListHandler<SelectionValue>,
        origin: WindowOrigin,
        firstContentRowIndex: Int,
        visibleRows: [(Int, SelectableListRow<SelectionValue>)],
        listHasFocus: Bool,
        rowWidth: Int,
        contentHeight: Int,
        context: RenderContext,
        redraw: RedrawForecast = .none,
        glide: RowGlide? = nil
    ) -> (
        lines: [String], ranges: [VisibleRowRange], runs: [AnimatedCellRun],
        claims: [OpacityRegion], contentClaims: [Int: [OpacityRegion]]
    ) {
        let palette = context.environment.palette
        // Read here rather than passed in: a ninth parameter trips
        // function_parameter_count, and this is the same style `renderToBuffer`
        // read from the same context.
        let style = context.environment.listStyle
        // The indicator lines are chrome — they describe where the content sits —
        // so the rows are collected separately and an overscroll slide moves only
        // them (§1.5). `lines` is assembled from the three parts at the end.
        var rowLines: [String] = []
        var ranges: [VisibleRowRange] = []
        /// Every animated run among `rowLines` — the breathing rows' whole-line
        /// pulses and the rows' own narrower runs alike. Turned into
        /// ``AnimatedCellRun``s at the end, once the reorder clip and the
        /// overscroll slide have had their say about where those lines actually
        /// ended up.
        var pulseRuns: [RowRun] = []
        /// What the list itself painted on the rows and owes a blend for — the
        /// selection marks and the still backgrounds — travelling beside the runs
        /// because both are positioned by LINE and both take the same slide.
        var rowClaims: [OpacityRegion] = []
        /// What each row's content owes where it is not its buffer's own regions, by
        /// row index — NOT positioned among the lines, because the attach places them
        /// as it places the content's. See `PopulatedRenderState.contentClaims`.
        var contentClaims: [Int: [OpacityRegion]] = [:]
        var topIndicator: ScrollIndicatorLine?
        var bottomIndicator: ScrollIndicatorLine?

        // A focused list with no scrollbar pulses its "N more" indicators as
        // its focus cue (in addition to the pulsing cursor row) — the
        // scrollbar-less counterpart to the bar's own pulse.
        //
        // A CYCLE, not this tick's colour: the indicator hands its own cells to
        // the run loop and reads no clock, the way `ScrollView`'s already does.
        // Built ONLY when an indicator will actually be drawn — a list whose
        // indicators are hidden draws none of it, and this path also serves
        // `.scrollIndicators(.hidden)`, which reaches it precisely BECAUSE
        // there is no bar to send it down the other one.
        let drawsIndicator =
            handler.drawsScrollIndicators
            && (origin.offset > 0 || origin.topClip > 0 || handler.hasContentBelow)
        let indicatorCycle =
            drawsIndicator
            ? scrollIndicatorCycle(isFocused: listHasFocus, context: context) : nil
        // A flash (`scrollIndicatorsFlash`), asked only when a line is drawn.
        let indicatorFlash = drawsIndicator ? handler.indicatorFlash.strength(context: context) : nil
        let numberLocale = context.environment.locale
        let indicatorSurface = context.environment.enclosingSurface

        // Drawn iff a line was RESERVED for it — one answer, so the rows' budget
        // and the chrome cannot disagree. Under
        // `alwaysShowsVerticalTextIndicators` that is true at the top too, and
        // the count is then legitimately 0 ("0 more rows above").
        if origin.reservesAbove {
            // At least one whenever anything IS hidden: a top clip hides part of
            // row 0, so the whole-row count is 0 while a row is genuinely off
            // screen. Exactly 0 only where nothing is hidden at all, which is the
            // `always` case.
            topIndicator = renderScrollIndicator(
                direction: .up, count: (origin.offset > 0 || origin.topClip > 0) ? max(1, origin.offset) : 0,
                unit: .rows, width: rowWidth, palette: palette, cycle: indicatorCycle, flash: indicatorFlash,
                over: indicatorSurface, locale: numberLocale)
        }

        // The content area fills EXACTLY, under either granularity: the bottom
        // row may be partially clipped (as the top row already can be, via
        // `scrollTopClipLines`), so the list's height never changes with which
        // rows happen to be visible.
        let indicatorLines =
            (origin.reservesAbove ? 1 : 0) + (origin.reservesBelow ? 1 : 0)
        let rowLineBudget = max(1, contentHeight - indicatorLines)
        var rowLinesEmitted = 0

        // Seeded with the content rows scrolled away above the window, NOT 0.
        // `visibleRows` starts at the drawn origin, so a count started at 0
        // numbered rows by their place in the window, and every odd offset moved
        // `alternatingRowColors`' stripes onto the neighbouring rows. The seed is
        // taken at the DRAWN origin (`origin.offset`), not `scrollOffset`, for the
        // reason every other consumer of the origin does. See
        // `RowSource.contentRowIndex(at:)`.
        var contentRowIndex = firstContentRowIndex
        var pin = PinnedHeaderCover(origin: origin.offset, first: visibleRows.first, coversRows: !origin.headerAbove)
        // The hairline the row drawn last leaves along the top of the next.
        var hairlineAbove: ListRowSeparatorLine?
        for (rowIndex, row) in visibleRows {
            // The stripes count on across the sections, as a macOS list's do
            // (decisions B-D6L-4): a header starts no new count.
            let state = RowDrawState.of(row: rowIndex, in: handler, listHasFocus: listHasFocus)
            let rendered = renderRow(
                row: row, at: rowIndex, state: state,
                rowWidth: rowWidth, contentRowIndex: contentRowIndex,
                style: style, context: context, palette: palette,
                hairlineAbove: state.isHighlighted ? nil : hairlineAbove, redraw: redraw)
            hairlineAbove = Self.hairline(below: row, isHighlighted: state.isHighlighted)
            let scrollClip = rowIndex == origin.offset ? origin.topClip : 0
            let endsInRule = row.content.separatorLine?.takesRow == true && row.content.gapBelow == 0
            guard let covered = pin.cover(rowIndex, lines: rendered.lines.count - scrollClip, endsInRule: endsInRule) else {
                // Wholly under the pinned header: nothing of it is drawn, and it
                // has no range to be clicked through.
                if row.type.countsAsStripedRow { contentRowIndex += 1 }
                hairlineAbove = nil
                continue
            }
            if let claims = rendered.contentClaims {
                contentClaims[rowIndex] = claims
            }
            // The top visible row enters partially, its first `clip` lines
            // scrolled off above the viewport (clipped by the RESOLVED origin,
            // which is also what the window walk, the indicators, the bands and
            // the click mapping measure from), and the bottom row leaves
            // partially, clipped at the budget.
            //
            // During a reorder hold the budget clip is deferred to
            // `clipReorderOverrun` below, which knows not to clip THROUGH the
            // slot — a blind mid-loop clip took away the only thing on screen
            // saying where the rows would land when the slot was last.
            var budget: Int?
            if handler.reorder == nil {
                let remaining = rowLineBudget - rowLinesEmitted
                if remaining <= 0 { break }
                budget = remaining
            }
            let (styledLines, pulseFrames, childRuns, rowRegions) = clipRow(
                rendered, topClip: scrollClip + covered, budget: budget)
            pin.drew(rowIndex, lines: styledLines.count, endsInRule: endsInRule)
            let yStart = rowLines.count
            rowLines.append(contentsOf: styledLines)
            if let pulseFrames, let timing = rendered.pulseTiming {
                pulseRuns += pulseFrames.enumerated().map {
                    RowRun(
                        y: yStart + $0.offset, x: 0, width: rowWidth, frames: $0.element,
                        frameTicks: timing.frameTicks, clock: timing.clock)
                }
            }
            pulseRuns += childRuns.map { $0.moved(to: yStart + $0.y) }
            if !rowRegions.isEmpty {
                rowClaims += rowRegions.map { $0.shifted(byX: 0, y: yStart) }
            }
            rowLinesEmitted += styledLines.count
            ranges.append((
                rowIndex: rowIndex, yStart: yStart, height: styledLines.count,
                linesCutAbove: covered, type: row.type))
            if row.type.countsAsStripedRow { contentRowIndex += 1 }
        }

        // A drag never changes how much is on screen, so a reorder frame's
        // overrun is clipped here, slot-aware: the per-row clip above stands
        // down for a hold, and the window fit before the slot was added, so
        // held rows scrolled out of it overflow the content area by the slot's
        // height.
        if handler.reorder != nil {
            clipReorderOverrun(
                lines: &rowLines, ranges: &ranges, pulseRuns: &pulseRuns,
                claims: &rowClaims, budget: rowLineBudget)
        }

        if origin.reservesBelow {
            bottomIndicator = renderScrollIndicator(
                direction: .down, count: handler.rowsBelow, unit: .rows, width: rowWidth, palette: palette,
                cycle: indicatorCycle, flash: indicatorFlash, over: indicatorSurface, locale: numberLocale)
        }

        glide?(&rowLines, &ranges, &pulseRuns, &rowClaims, rowLineBudget)
        let wrapped = slideAndWrap(
            rowLines: rowLines, ranges: ranges, pulseRuns: pulseRuns, rowClaims: rowClaims,
            topIndicator: topIndicator, bottomIndicator: bottomIndicator,
            handler: handler, rowWidth: rowWidth)
        // Written over the rows' first and last lines for the pointer, as the bar
        // is drawn over their last column (`OverlaidScrollIndicators.swift`).
        var overlaid = (lines: wrapped.lines, runs: wrapped.runs, claims: wrapped.claims)
        if handler.overlaysTextIndicators {
            overlaid = overlayingScrollIndicatorLines(
                overlaid, hidden: (origin.offset > 0 || origin.topClip > 0 ? max(1, origin.offset) : 0,
                                   handler.hasContentBelow ? max(1, handler.rowsBelow) : 0),
                width: rowWidth, isFocused: listHasFocus, context: context)
        }
        return (overlaid.lines, wrapped.ranges, overlaid.runs, overlaid.claims, contentClaims)
    }

    /// Applies the overscroll slide to the rows, then wraps the (unmoved) "N
    /// more" indicators back around them.
    ///
    /// The rows' bands and their animated runs are relative to the assembled
    /// lines, so both take the slide AND the top indicator's offset. A row —
    /// or a run — slid off screen is dropped rather than left claiming cells
    /// that are no longer its own.
    private func slideAndWrap(
        rowLines: [String], ranges: [VisibleRowRange],
        pulseRuns: [RowRun], rowClaims: [OpacityRegion],
        topIndicator: ScrollIndicatorLine?,
        bottomIndicator: ScrollIndicatorLine?,
        handler: ItemListHandler<SelectionValue>, rowWidth: Int
    ) -> (
        lines: [String], ranges: [VisibleRowRange], runs: [AnimatedCellRun],
        claims: [OpacityRegion]
    ) {
        let blank = String.spaces(max(0, rowWidth))
        let slidRows = handler.overscrollState.slid(rowLines, blank: blank)
        let topOffset = topIndicator == nil ? 0 : 1
        let assembled = [topIndicator?.text].compactMap { $0 } + slidRows
            + [bottomIndicator?.text].compactMap { $0 }
        let moved = slidRanges(ranges, handler: handler, lineCount: slidRows.count)
            .map {
                (rowIndex: $0.rowIndex, yStart: $0.yStart + topOffset, height: $0.height,
                 linesCutAbove: $0.linesCutAbove, type: $0.type)
            }
        var runs = slidRuns(
            pulseRuns, handler: handler, lineCount: slidRows.count, topOffset: topOffset)
        // The indicators are chrome, not rows: the slide moves the rows past
        // them and leaves them where they are, so their runs sit at the first
        // and last assembled lines whatever the rows did.
        if let top = topIndicator?.animation { runs.append(top.shifted(byX: 0, y: 0)) }
        if let bottom = bottomIndicator?.animation {
            runs.append(bottom.shifted(byX: 0, y: assembled.count - 1))
        }
        var claims = slidClaims(
            rowClaims, handler: handler, lineCount: slidRows.count, topOffset: topOffset)
        // …and so do their claims: added after the slide, not fed through it (§43.3).
        if let top = topIndicator { claims += top.claims(atRow: 0) }
        if let bottom = bottomIndicator { claims += bottom.claims(atRow: assembled.count - 1) }
        return (assembled, moved, runs, claims)
    }

    /// The rows' own claims, moved exactly as ``slidRuns(_:handler:lineCount:topOffset:)``
    /// moves the runs — same slide, same indicator offset, same drop for a line that
    /// slid off screen. Beside that function rather than a second spelling of the
    /// arithmetic: a claim and the run on its own row disagreeing about where they are
    /// fades the wrong line, every frame.
    private func slidClaims(
        _ claims: [OpacityRegion], handler: ItemListHandler<SelectionValue>,
        lineCount: Int, topOffset: Int
    ) -> [OpacityRegion] {
        guard !claims.isEmpty else { return [] }
        return claims.compactMap { claim in
            var y = claim.offsetY
            if handler.overscrollState.excursion != 0 {
                guard let moved = handler.overscrollState.slidRange(
                    yStart: y, height: 1, lineCount: lineCount)
                else { return nil }
                y = moved.yStart
            }
            return claim.shifted(byX: 0, y: y + topOffset - claim.offsetY)
        }
    }

    /// One run per breathing line, moved by the overscroll slide the way
    /// ``slidRanges`` moves the row bands, and offset past the top indicator.
    private func slidRuns(
        _ pulseRuns: [RowRun], handler: ItemListHandler<SelectionValue>,
        lineCount: Int, topOffset: Int
    ) -> [AnimatedCellRun] {
        pulseRuns.compactMap { run in
            var y = run.y
            if handler.overscrollState.excursion != 0 {
                guard let moved = handler.overscrollState.slidRange(
                    yStart: y, height: 1, lineCount: lineCount)
                else { return nil }
                y = moved.yStart
            }
            guard !run.frames.isEmpty else { return nil }
            var placed = AnimatedCellRun(
                offsetX: run.x, offsetY: y + topOffset, width: run.width,
                frames: run.frames, frameTicks: run.frameTicks, clock: run.clock,
                alpha: run.alpha)
            placed.ground = run.ground
            placed.groundUnderStatedDefault = run.groundUnderStatedDefault
            return placed
        }
    }

    /// The vertical scrollbar cells for a list, one styled single-cell string per
    /// content line. Metrics are in *lines* (the user's spec — a five-line row
    /// scrolls as five units).
    ///
    /// Cost discipline: when every visible row is one line (the common case, and
    /// every windowed mega-list), line == row, so the extent is just the row count
    /// and nothing extra is materialised. Only a list actually showing a taller
    /// row sums the true line heights — and only because a bar is displayed; a
    /// `.hidden` list (the default) never reaches here at all.
    private func listScrollbarCells(
        source: RowSource<SelectionValue>,
        origin: WindowOrigin,
        visibleRows: [(index: Int, row: SelectableListRow<SelectionValue>)],
        contentHeight: Int,
        handler: ItemListHandler<SelectionValue>,
        context: RenderContext,
        palette: any Palette
    ) -> ClaimingColumn {
        let extentLines: Int
        let offsetLines: Int
        // The WINDOW's rows: every entry at or past the origin. Not the header
        // pinned over them (decisions A45), drawn ahead of the window under its
        // own index above the origin — taken for the window's first row, it put
        // the thumb's offset at the header, so the thumb sat still through a
        // section and jumped at the next, and the extent walk rendered every
        // row between the header and the window on every frame. Nor a reorder's
        // landing slot, whose sentinel index is below every row's.
        if visibleRows.allSatisfy({ $0.index < origin.offset || $0.row.buffer.height == 1 }) {
            extentLines = source.count
            offsetLines = origin.offset
        } else {
            // Reading an off-screen row's height means MATERIALISING and
            // rendering it — far dearer than the Table twin's wrap, and needed
            // only to place a thumb. So the visible rows (already rendered,
            // free to read) are exact and the rest follow
            // ``ScrollExtentPrecision``, each asked its height alone
            // (``LazyListRowContent/heightAlone``): one taller than the list
            // is not drawn a second time, at its own height, to be counted. A
            // line-granularity top clip adds its hidden lines to the offset,
            // so the thumb tracks fine wheel steps exactly at the top of the
            // travel.
            // DATA rows of the window only. A reorder decorates the window with a
            // landing slot carrying the sentinel index −1, and when that slot is
            // the last entry the upper bound came out `-1 + 1 == 0` against a
            // lower bound past it — an inverted Range, which traps. `Table`'s
            // twin takes its range from the handler for exactly this reason. And
            // a pinned header's index is above the window's (see above).
            let dataRows = visibleRows.filter { $0.index >= origin.offset }
            var onScreen: [Int: Int] = [:]
            onScreen.reserveCapacity(dataRows.count)
            for entry in dataRows { onScreen[entry.index] = entry.row.buffer.height }
            let visible =
                (dataRows.first?.index ?? origin.offset)
                ..< ((dataRows.last?.index).map { $0 + 1 } ?? origin.offset)
            // Everything that shapes an off-screen row's rendered height, so a
            // stale mean cannot outlive the layout that produced it (see
            // `extentProfileCache`). Content edits under an unchanged signature
            // are the documented estimate trade.
            var hasher = Hasher()
            hasher.combine(source.count)
            hasher.combine(context.availableWidth)
            hasher.combine(context.environment.scrollExtentPrecision)
            let signature = hasher.finalize()
            // Where every row's height is kept, the rows' data too (the
            // source's signature, already built): an off-screen row that grew
            // moves none of the above. An eager source has none, and keeps the
            // trade above.
            let precision = context.environment.scrollExtentPrecision
            let rows =
                ScrollExtentEstimator.keepsEveryHeight(count: source.count, precision: precision)
                ? source.signature : nil
            let cachedProfile =
                handler.extentProfileCache.flatMap { $0.signature == signature && $0.rows == rows ? $0.profile : nil }
            let metrics = ScrollExtentEstimator.lineMetrics(
                visible: visible, count: source.count, topClip: origin.topClip,
                precision: precision,
                cached: cachedProfile,
                height: { onScreen[$0] ?? source.content(at: $0).heightAlone })
            if !context.isMeasuring, let profile = metrics.profile {
                handler.extentProfileCache = (signature: signature, rows: rows, profile: profile)
            }
            (extentLines, offsetLines) = (metrics.extent, metrics.offset)
        }

        // Kept on the handler with everything the cells are a function of, as
        // `ScrollViewHandler.verticalScrollbarMemo` keeps a scroll view's: each cell
        // is a full SGR spelling, and the inputs rarely move between frames. The
        // colours are all the palette's (compared by value where it can be) and
        // the bytes the depth's and the terminal report's; a list's bar never
        // pulses and never lifts under the pointer, so those inputs are constants.
        let arrows = context.environment.scrollbarArrows
        let proportional = context.environment.scrollbarProportionalThumb
        // A flash (`scrollIndicatorsFlash`) lights the resting colours.
        let flash = handler.indicatorFlash.strength(context: context)
        let key = ScrollbarMemo<ClaimingColumn>.Key(
            length: contentHeight, extent: extentLines, viewport: contentHeight, offset: offsetLines,
            arrows: arrows, proportional: proportional,
            isFocused: false, isScrollEnabled: true, hoveredCell: nil,
            palette: ComparablePalette(palette), depth: ColorDepth.current,
            terminalColors: TerminalColors.current, cycle: nil, flash: flash,
            width: context.environment.scrollbarWidth, cornerTriangles: context.environment.cornerTrianglesFillTheCell)
        if let remembered = handler.verticalScrollbarMemo, remembered.key == key {
            handler.verticalScrollbarMemoHits &+= 1
            return remembered.bar
        }
        let bar = ScrollbarRenderer.verticalScrollbar(
            height: contentHeight, extent: extentLines, viewport: contentHeight, offset: offsetLines,
            arrows: arrows, proportional: proportional,
            colors: .resting(in: palette, flash: flash).spelled(context.textSpelling),
            width: context.environment.scrollbarWidth,
            cornerTriangles: context.environment.cornerTrianglesFillTheCell)
        handler.verticalScrollbarMemo = ScrollbarMemo(key: key, bar: bar, runs: [])
        return bar
    }

    /// Like ``composeRowLines`` but draws a vertical scrollbar (`bar`, one styled
    /// cell per content line) in the rightmost column instead of the "N more" text
    /// indicators. Each rendered line gets its own bar cell, so a tall row covers
    /// as many bar cells as it is lines tall.
    private func composeScrollbarRowLines(
        visibleRows: [(index: Int, row: SelectableListRow<SelectionValue>)],
        handler: ItemListHandler<SelectionValue>,
        origin: WindowOrigin,
        firstContentRowIndex: Int,
        listHasFocus: Bool,
        widths: (content: Int, rowLayout: Int),
        bar: ClaimingColumn,
        context: RenderContext,
        redraw: RedrawForecast = .none,
        glide: RowGlide? = nil
    ) -> (
        lines: [String], ranges: [VisibleRowRange], runs: [AnimatedCellRun],
        claims: [OpacityRegion], contentClaims: [Int: [OpacityRegion]]
    ) {
        let palette = context.environment.palette
        let style = context.environment.listStyle
        let contentHeight = bar.count
        let (contentRowWidth, rowLayoutWidth) = widths

        // Content-only row lines. The bar cell is merged in at the END, keyed by
        // absolute line index, so an overscroll slide moves the rows and leaves
        // the bar where it is.
        var lines: [String] = []
        var ranges: [VisibleRowRange] = []
        /// The breathing rows' lines and every frame of each, at their position
        /// among `lines` — turned into runs at the end, after the reorder clip
        /// and the overscroll slide (see composeRowLines).
        var pulseRuns: [RowRun] = []
        /// What the list itself painted on the rows and owes a blend for — the
        /// selection marks and the still backgrounds — travelling beside the runs
        /// because both are positioned by LINE and both take the same slide.
        var rowClaims: [OpacityRegion] = []
        /// By row index, placed by the attach — see `composeRowLines`.
        var contentClaims: [Int: [OpacityRegion]] = [:]
        // Seeded, not 0, or the stripes follow the window instead of the rows —
        // see `composeRowLines`.
        var contentRowIndex = firstContentRowIndex
        // A pinned header and the lines it covers — see `composeRowLines`.
        var pin = PinnedHeaderCover(origin: origin.offset, first: visibleRows.first, coversRows: !origin.headerAbove)
        // The hairline the row drawn last leaves — see `composeRowLines`.
        var hairlineAbove: ListRowSeparatorLine?
        for (rowIndex, row) in visibleRows {
            let state = RowDrawState.of(row: rowIndex, in: handler, listHasFocus: listHasFocus)
            let rendered = renderRow(
                row: row,
                at: rowIndex,
                state: state,
                rowWidth: rowLayoutWidth,
                contentRowIndex: contentRowIndex,
                style: style,
                context: context,
                palette: palette,
                hairlineAbove: state.isHighlighted ? nil : hairlineAbove,
                redraw: redraw
            )
            hairlineAbove = Self.hairline(below: row, isHighlighted: state.isHighlighted)
            let scrollClip = rowIndex == origin.offset ? origin.topClip : 0
            let endsInRule = row.content.separatorLine?.takesRow == true && row.content.gapBelow == 0
            guard let covered = pin.cover(rowIndex, lines: rendered.lines.count - scrollClip, endsInRule: endsInRule) else {
                if row.type.countsAsStripedRow { contentRowIndex += 1 }
                hairlineAbove = nil
                continue
            }
            if let claims = rendered.contentClaims {
                contentClaims[rowIndex] = claims
            }
            // The top visible row enters partially and the bottom leaves
            // partially — see `clipRow`, which both paths share. The bar area's
            // height is a hard budget here whatever the granularity, because a
            // bar spends no line on indicators (the same `showsBar ||` shape the
            // Table uses); during a reorder hold it defers to the slot-aware
            // `clipReorderOverrun`, as `composeRowLines` does.
            var budget: Int?
            if handler.reorder == nil {
                let remaining = contentHeight - lines.count
                if remaining <= 0 { break }
                budget = remaining
            }
            let (styledLines, pulseFrames, childRuns, rowRegions) = clipRow(
                rendered, topClip: scrollClip + covered, budget: budget)
            pin.drew(rowIndex, lines: styledLines.count, endsInRule: endsInRule)
            let yStart = lines.count
            // An intrinsically over-wide row must not push the bar cell past
            // the interior (where the container clamp would cut the bar off);
            // hard-clip it to the content column, matching the container's
            // own clipping of over-wide rows on the bar-less path. A run's
            // frames go through the same fit, or the run would claim more
            // cells than its line occupies and paint over the bar.
            // Each line's width, where the row knows it (a still row's lines
            // are all the row's width; ``RenderedRow/lineWidth``), checked
            // against the measure it saves in debug builds — every test.
            let knownWidth = rendered.lineWidth
            func fitted(_ rowLine: String) -> String {
                assert(knownWidth == nil || knownWidth == rowLine.strippedLength, "a row line is not \(knownWidth ?? 0) wide")
                let width = knownWidth ?? rowLine.strippedLength
                guard width > contentRowWidth else {
                    return rowLine + String.spaces(contentRowWidth - width)
                }
                let (cut, cutWidth) = rowLine.ansiAwarePrefixWithWidth(
                    visibleCount: contentRowWidth, knownVisibleWidth: width)
                return cut + String.spaces(max(0, contentRowWidth - cutWidth))
            }
            for (offset, rowLine) in styledLines.enumerated() {
                lines.append(fitted(rowLine))
                if let frames = pulseFrames?[offset], let timing = rendered.pulseTiming {
                    pulseRuns.append(
                        RowRun(
                            y: yStart + offset, x: 0, width: contentRowWidth,
                            frames: frames.map(fitted),
                            frameTicks: timing.frameTicks, clock: timing.clock))
                }
            }
            // The row's own runs need no `fitted` pass — they were already
            // rejected in `renderRow` if they reached past the content column,
            // which is the same boundary the hard clip above enforces.
            pulseRuns += childRuns.map { $0.moved(to: yStart + $0.y) }
            if !rowRegions.isEmpty {
                rowClaims += rowRegions.map { $0.shifted(byX: 0, y: yStart) }
            }
            ranges.append((
                rowIndex: rowIndex, yStart: yStart, height: styledLines.count,
                linesCutAbove: covered, type: row.type))
            if row.type.countsAsStripedRow { contentRowIndex += 1 }
        }
        // Slot-aware overrun clip for a reorder hold (see composeRowLines).
        if handler.reorder != nil {
            clipReorderOverrun(
                lines: &lines, ranges: &ranges, pulseRuns: &pulseRuns,
                claims: &rowClaims, budget: contentHeight)
        }

        // Fill the area below the last row so the bar spans the full height.
        let blank = String.spaces(contentRowWidth)
        while lines.count < contentHeight { lines.append(blank) }
        glide?(&lines, &ranges, &pulseRuns, &rowClaims, contentHeight)

        // §1.5: slide the rows within the bar's span, then pair each with its
        // bar cell by absolute line index — the bar itself never moves, and
        // neither do its claims. Plain track below a bar shorter than the lines.
        let slid = handler.overscrollState.slid(lines, blank: blank)
        var bar = bar
        bar.fit(toCount: slid.count, field: ScrollbarColors.track(in: palette))
        return (
            zip(slid, bar.lines).map { $0 + $1 },
            slidRanges(ranges, handler: handler, lineCount: slid.count),
            slidRuns(pulseRuns, handler: handler, lineCount: slid.count, topOffset: 0),
            slidClaims(rowClaims, handler: handler, lineCount: slid.count, topOffset: 0)
                + bar.claims(atColumn: contentRowWidth),
            contentClaims)
    }

    /// A row's lines, its pulse frames and its own runs, clipped TOGETHER.
    ///
    /// The three have to move as one: a run is spliced over cells by position,
    /// so `pulseFrames[i]` must stay the frames of `lines[i]` and a run whose
    /// line was scrolled away must go with it. An off-by-one here repaints the
    /// row above or below, every tick, forever — which is why both assembly
    /// paths call this rather than each doing it, and drifting.
    ///
    /// - Parameters:
    ///   - topClip: Lines scrolled off above the viewport (the top visible row
    ///     only). Never the whole row: one line always survives.
    ///   - budget: Lines still available below, or `nil` when the caller clips
    ///     elsewhere (a reorder hold defers to `clipReorderOverrun`, which knows
    ///     not to clip through the slot).
    private func clipRow(
        _ rendered: RenderedRow, topClip: Int, budget: Int?
    ) -> (
        lines: [String], pulseFrames: [[String]]?, childRuns: [RowRun], claims: [OpacityRegion]
    ) {
        var lines = rendered.lines
        var pulseFrames = rendered.pulseFrames
        var childRuns = rendered.childRuns
        // Clipped with the lines, by the same arithmetic: a claim names a line by
        // index, so lines taken off the FRONT move every survivor down by as many.
        var claims = rendered.claims
        if topClip > 0 {
            // `max(0, …)` for totality, not because a zero-line row reaches here:
            // `clampTopClip()` runs on every render pass with THIS frame's row heights,
            // before the window resolves, and holds the stored clip inside the origin
            // row's height — which is zero for a row that renders nothing, so the clip
            // goes with the lines it was measured against. Left as `lines.count - 1`
            // alone, such a row would call `removeFirst(-1)`, which traps in release as
            // well, so this is what keeps a future reordering of those two steps from
            // being a crash rather than a misdraw.
            let clipped = min(topClip, max(0, lines.count - 1))
            lines.removeFirst(clipped)
            pulseFrames?.removeFirst(clipped)
            childRuns = childRuns.compactMap {
                $0.y >= clipped ? $0.moved(to: $0.y - clipped) : nil
            }
            if !claims.isEmpty {
                claims = claims.compactMap {
                    $0.offsetY >= clipped ? $0.shifted(byX: 0, y: -clipped) : nil
                }
            }
        }
        if let budget, lines.count > budget {
            let dropped = lines.count - budget
            lines.removeLast(dropped)
            pulseFrames?.removeLast(dropped)
        }
        // `filter` on the claims only when there are any: this runs per row per
        // frame, and the overwhelming majority of rows have none.
        return (
            lines, pulseFrames, childRuns.filter { $0.y < lines.count },
            claims.isEmpty ? claims : claims.filter { $0.offsetY < lines.count })
    }

    // Opacity as composition §54: a back clip left the list's own claims past the rows.
    /// Clips a reorder frame's overrun — away from the SLOT, never through it.
    ///
    /// WHICH end gives way, and by how much, is
    /// ``ItemListHandler/reorderOverrun(lineCount:budget:endsWithSlot:)``,
    /// shared with `Table.clipOverrun`; see it for the rule and for why the
    /// `max(1, budget)` floor this used to carry is gone. What is left here is
    /// the application, which is the List's own: its ranges, pulse runs and
    /// claims travel with the lines they describe, and one clipped away above
    /// the viewport goes with it.
    ///
    /// The claims were the one that did not. A cursor row the clip cut through
    /// left the claims its fill had on the lines cut past the rows — on the "N
    /// more below" line and the border — because `slidClaims` drops nothing when
    /// nothing is overscrolled.
    private func clipReorderOverrun(
        lines: inout [String], ranges: inout [VisibleRowRange],
        pulseRuns: inout [RowRun], claims: inout [OpacityRegion], budget: Int
    ) {
        let clip = ItemListHandler<SelectionValue>.reorderOverrun(
            lineCount: lines.count, budget: budget,
            endsWithSlot: ranges.last?.rowIndex == Self.reorderSlotRowIndex)
        let overrun = max(clip.front, clip.back)
        guard overrun > 0 else { return }
        if clip.front > 0 {
            lines.removeFirst(overrun)
            // The runs move with the lines they describe, and one clipped away
            // above the viewport goes with it.
            pulseRuns = pulseRuns.compactMap {
                $0.y >= overrun ? $0.moved(to: $0.y - overrun) : nil
            }
            // So do the claims: moved up with their lines, and cut where one spanned
            // the lines clipped away. Asked first — nearly every hold has none.
            if !claims.isEmpty {
                claims = claims.compactMap {
                    $0.shifted(byX: 0, y: -overrun)
                        .clipped(toColumns: 0..<Int.max, rows: 0..<lines.count)
                }
            }
            ranges = ranges.compactMap { range in
                let end = range.yStart + range.height - overrun
                guard end > 0 else { return nil }
                let moved = range.yStart - overrun
                let start = max(0, moved)
                // The first survivor is cut THROUGH: `start` is 0 where `moved` is
                // negative, and the difference is its own lines gone from its top —
                // which its payload must move by as well (§67).
                return (
                    rowIndex: range.rowIndex, yStart: start, height: end - start,
                    linesCutAbove: range.linesCutAbove + (start - moved), type: range.type)
            }
        } else {
            lines.removeLast(overrun)
            let cap = lines.count
            pulseRuns = pulseRuns.filter { $0.y < cap }
            if !claims.isEmpty {
                claims = claims.compactMap { $0.clipped(toColumns: 0..<Int.max, rows: 0..<cap) }
            }
            ranges = ranges.compactMap { range in
                guard range.yStart < cap else { return nil }
                return (
                    rowIndex: range.rowIndex, yStart: range.yStart,
                    height: min(range.height, cap - range.yStart),
                    linesCutAbove: range.linesCutAbove, type: range.type)
            }
        }
    }

    /// The row ranges after an overscroll slide, dropping any pushed off screen.
    private func slidRanges(
        _ ranges: [VisibleRowRange], handler: ItemListHandler<SelectionValue>, lineCount: Int
    ) -> [VisibleRowRange] {
        guard handler.overscrollState.excursion != 0 else { return ranges }
        return ranges.compactMap { range in
            guard
                let moved = handler.overscrollState.slidRange(
                    yStart: range.yStart, height: range.height, lineCount: lineCount)
            else { return nil }
            return (
                rowIndex: range.rowIndex, yStart: moved.yStart, height: moved.height,
                linesCutAbove: range.linesCutAbove + moved.cutAbove, type: range.type)
        }
    }

    /// Moves the rows the frame DREW to the front of `rows`, in the order of
    /// `ranges`, so that `rows[i]` is the row `ranges[i]` was drawn from: the
    /// pairing every `zip` over ``PopulatedRenderState`` reads.
    ///
    /// NOT "both come from one window walk, so they already line up". Both do,
    /// one range per row, but the composers then drop ranges and keep the rows,
    /// and two of them drop off the FRONT: a reorder hold's overrun when the slot
    /// is last (``clipReorderOverrun(lines:ranges:pulseRuns:claims:budget:)``), and a
    /// push past the bottom (``slidRanges(_:handler:lineCount:)``). Zipped by
    /// position after either, each surviving row carried the hit regions,
    /// overlays and opacity claims of a row further up, and the last rows' went
    /// nowhere. A drop off the END misplaced nothing, because `zip` stops at the
    /// shorter array — a budget `break`, a pull past the top, the overrun's back
    /// trim — though it did lose those rows' dialogs (below).
    ///
    /// Leans on what every producer KEEPS rather than on what it drops, because a
    /// slide also drops a zero-line row's range from the MIDDLE. The ranges are an
    /// in-order subsequence of the rows — appended walking them, and from then on
    /// only `map`ped and `compactMap`ped — and an index names one row: the window
    /// is a `Range`, and the slot's -1 goes in once.
    ///
    /// The rows no range was kept for are KEPT, after the drawn ones, not trimmed.
    /// Each was rendered, so a dialog it presents has already taken the keyboard,
    /// and `attachRowOverlays` still owes it a place on screen: the positional
    /// pairing gave the rows dropped off the front one by accident, and never gave
    /// those dropped off the end one at all.
    ///
    /// In place, and allocation-free on every path: the rare frame that has to
    /// move anything swaps elements, and the common one compares two integers.
    private static func putDrawnRowsFirst(
        _ rows: inout [(index: Int, row: SelectableListRow<SelectionValue>)],
        pairedWith ranges: [VisibleRowRange]
    ) {
        // Debug builds check the whole pairing on every frame, so a producer that
        // one day reorders or invents a range fails the List suites instead of
        // quietly misplacing a row's payload. `assert` is not evaluated in release.
        defer {
            assert(
                rows.count >= ranges.count
                    && zip(ranges, rows).allSatisfy { $0.rowIndex == $1.index },
                "a row range is not beside the row it was drawn from")
        }
        // NOT a spot check that trusts the rest. The ranges are a subsequence of
        // the rows, so if the last range's row already sits at the last range's
        // position, they are the prefix and every row is beside its range. That is
        // every frame that dropped nothing ahead of a drawn row — one cut short at
        // the END included — and a frame with no range at all.
        guard let last = ranges.indices.last, last < rows.count,
            rows[last].index != ranges[last].rowIndex
        else { return }
        // NOT a stable partition: `swapAt` needs no scratch array, and all it gives
        // up is the order of the undrawn rows among themselves. The walk never
        // looks back — the next range's row can only lie after the last one matched.
        var drawn = 0
        for next in rows.indices where drawn < ranges.count && rows[next].index == ranges[drawn].rowIndex {
            rows.swapAt(next, drawn)
            drawn += 1
        }
    }

    // MARK: - Mouse handler wiring

    /// Registers the list's container-wide mouse handler and
    /// emits its hit-test region (inserted at the front of the
    /// regions array so interactive children inside rows still
    /// win their clicks — this region is the fallback).
    ///
    /// - Returns: whether it registered anything — see
    ///   ``attachRowPayloads(to:context:state:topInset:mergesHitRegions:)``,
    ///   which carries the ROWS' own regions up and needs to know.
    private func attachMouseHandlers(
        to buffer: inout FrameBuffer,
        context: RenderContext,
        state: PopulatedRenderState,
        topInset: Int,
        rowsHeight: Int
    ) -> Bool {
        guard !isDisabled(in: context), !context.isMeasuring,
            let mouseDispatcher = context.environment.mouseEventDispatcher
        else { return false }
        let focusManager = context.environment.focusManager
        // `topInset` is the buffer row of content line 0 — border, borderless
        // title and top padding, settled once in `renderToBuffer`. The captured
        // row y-ranges are already relative to the content (they include the
        // scroll-indicator's own row when present), so this inset is the entire
        // translation needed. (Hardcoding `1` here once shifted every borderless
        // click up a row — clicking row 2 selected row 1 — and leaving out a
        // borderless title shifted every titled one down a row.)

        publishRowBands(state: state)

        // The scrollbar's own handler goes in first so the container's later
        // insert(at: 0) pushes it to a higher index — hit-tested ahead of the
        // container (reverse iteration) for its single column. The bar's metrics
        // are in lines while its offset is in rows, so dragging is exact for
        // uniform 1-line rows and proportional for taller rows (arrows/track stay
        // exact). Its own repeat token lets it auto-repeat independently.
        let showsBorder = context.environment.listStyle.showsBorder
        if let barColumn = state.scrollbarColumn, state.scrollbarHeight > 0 {
            let barHandler = ScrollbarRenderer.verticalMouseHandler(
                for: state.handler, length: state.scrollbarHeight,
                arrows: context.environment.scrollbarArrows,
                proportional: context.environment.scrollbarProportionalThumb,
                behavior: context.environment.scrollbarClickBehavior)
            let barHandlerID = mouseDispatcher.register(
                in: context,
                ScrollbarRenderer.focusing(
                    barHandler, focusID: state.focusID,
                    focusManager: context.environment.focusManager))
            // A bordered list's bar sits against the right border: widen the
            // bar's region over that border column too — a click there is
            // almost certainly aimed at the bar, not at "select whatever row
            // shares this y" (the handler only reads y, so the extra column
            // costs nothing).
            buffer.hitTestRegions.insert(
                HitTestRegion(
                    offsetX: barColumn, offsetY: topInset,
                    width: context.environment.scrollbarWidth + (showsBorder ? 1 : 0),
                    height: state.scrollbarHeight, handlerID: barHandlerID),
                at: 0
            )
            ScrollbarRenderer.driveAutoRepeat(
                state: state.handler,
                token: "list-scrollbar-repeat-\(context.identity.path)", context: context)
        }

        // Selection needs a click on the CONTENT columns: the border is
        // chrome, and a click there (however row-aligned its y) must not
        // select — see the x-guard in the handler. Clamped: a degenerate
        // (sub-2-column) list still yields a valid, empty range.
        let borderInset = showsBorder ? 1 : 0
        let contentColumns = borderInset..<max(borderInset, buffer.width - borderInset)
        // The wheel scrolls a list that does not hold the focus, and nothing
        // about that is a `@State` write: reported, or the row around it is
        // served unscrolled. (The bar needs no report: it focuses the list on
        // the press that moves it, and draws no lift under the pointer.)
        let mouseHandlerID = mouseDispatcher.register(
            in: context, reportingChangesTo: { [handler = state.handler] in handler.drawnPosition },
            containerMouseHandler(
                state: state,
                context: context,
                focusManager: focusManager,
                dispatcher: mouseDispatcher,
                topInset: topInset,
                // Where a row's own content starts: past the border, the style's
                // leading padding, and `renderPlainLine`'s 1-cell gutter — the
                // same column the row's hit regions are translated by. A
                // `.cursor` drag measures its grab point from here, so the row
                // rides the cursor on the exact cell that was pressed.
                rowContentLeft: borderInset + context.environment.listStyle.rowPadding.leading + 1,
                contentColumns: contentColumns
            )
        )
        // Inside an enabled `textSelection(_:)`, a press on a row's text is the
        // text's (`PressRole.rows`). Filed only where one is in force: around
        // the list, or inside its rows — `Text(name).textSelection(.enabled)`,
        // whose scope its row filed while the rows were drawn above, and
        // whose environment never reaches the list. Which scope a press is
        // under is the dispatcher's to decide; a list in an app with no
        // enabled scope pays one read.
        if context.environment.textSelectionAllowed == true || mouseDispatcher.hasEnabledSelectionScope {
            mouseDispatcher.filePressRole(
                .rows(
                    rowArea: { [handler = state.handler] localY in
                        handler.contentRowLines(atContentY: localY - topInset).map {
                            (contentColumns, ($0.lowerBound + topInset)..<($0.upperBound + topInset))
                        }
                    }),
                for: mouseHandlerID, in: context)
        }
        observeSectionHover(over: &buffer, handler: state.handler, dispatcher: mouseDispatcher, topInset: topInset, context: context)
        // The rows are a landing place for drags from elsewhere. It borrows the
        // container's region: same rectangle, and the drop target only needs
        // the geometry — clicks still go to the container's own closure.
        registerRowTargets(
            zoneID: mouseHandlerID, state: state, context: context,
            topInset: topInset, linesBelowRows: buffer.height - topInset - rowsHeight,
            contentColumns: contentColumns, insertion: state.dropInsertion)
        // Insert at index 0 so any interactive child inside a
        // row (Button, TextField, Stepper) still wins the
        // dispatcher's reverse-iteration match. This region is
        // the fallback — it fires only when nothing more
        // specific matched.
        // The list's focusID rides on this region: it is how an enclosing
        // ScrollView locates the focused list to scroll it into view
        // (`snapViewportToFocusedControl` scans regions by focusID).
        buffer.hitTestRegions.insert(
            HitTestRegion(
                offsetX: 0,
                offsetY: 0,
                width: buffer.width,
                height: buffer.height,
                handlerID: mouseHandlerID,
                focusID: state.focusID
            ),
            at: 0
        )
        followPointerWithCursor(
            for: mouseHandlerID, handler: state.handler, dispatcher: mouseDispatcher,
            rowAt: Self.rowLookup(state.visibleRowYRanges, topInset: topInset, contentColumns: contentColumns),
            context: context)

        // A one-row region at the keyboard cursor's on-screen line, stamped
        // with the SAME focusID and inserted ahead of the container region:
        // `snapViewportToFocusedControl` takes the FIRST region matching the
        // focused ID, so an enclosing ScrollView follows the cursor row — not
        // the list's top — as the selection moves through a list taller than
        // the outer viewport, and its indicator-aware fire condition keeps
        // the row from resting hidden under "▲ N more above". At index 0 the
        // dispatcher's reverse iteration never routes a click here before the
        // container region, so reusing its handler is inert.
        if let (position, _) = zip(state.visibleRowYRanges, state.visibleRows)
            .first(where: { $0.1.index == state.handler.focusedIndex })
        {
            buffer.hitTestRegions.insert(
                HitTestRegion(
                    offsetX: 0,
                    offsetY: topInset + position.yStart,
                    width: buffer.width,
                    height: max(1, position.height),
                    handlerID: mouseHandlerID,
                    focusID: state.focusID
                ),
                at: 0
            )
        }

        return true
    }

    /// While the focus follows the pointer, the list's cursor row follows it
    /// too: a move onto another cell of a content row, with the list holding
    /// the focus after it, puts the cursor on that row
    /// (``ItemListHandler/followPointer(toRow:drawing:)``). A section's header
    /// or footer is no content row, and moves nothing.
    ///
    /// Only a move of the pointer counts — the dispatcher offers nothing when
    /// the rows move under a pointer at rest, as the wheel moves them — so the
    /// keys and the wheel keep the cursor until the pointer moves again.
    private func followPointerWithCursor(
        for id: HitTestRegion.HandlerID, handler: ItemListHandler<SelectionValue>, dispatcher: MouseEventDispatcher,
        rowAt: @escaping (_ x: Int, _ y: Int) -> (rowIndex: Int, type: ListRowType<SelectionValue>)?,
        context: RenderContext
    ) {
        guard context.environment.focusFollowsPointer == true else { return }
        let drawing = HandlerDrawing(context)
        dispatcher.filePointerFocusFollower(for: id, in: context) { [handler] event in
            handler.followPointer(toRow: Self.contentRow(rowAt(event.x, event.y)), drawing: drawing)
        }
    }

    // Owner's ruling B78-VISIBILITY: section actions shown under the pointer.
    /// A hover observer over the list, where a section has actions: they are
    /// drawn while the pointer is over their section, as macOS shows them. A move asks for a frame only when
    /// it crosses into another section. An observer, not an ordinary region,
    /// so the clicks and the wheel still reach the list and the rows beneath
    /// it (`MouseEventDispatcher.registerHoverObserver(in:_:)`). A list with
    /// no section actions registers nothing, and asks for no motion.
    private func observeSectionHover(
        over buffer: inout FrameBuffer, handler: ItemListHandler<SelectionValue>,
        dispatcher: MouseEventDispatcher, topInset: Int, context: RenderContext
    ) {
        guard !handler.sectionActionSpans.isEmpty else { return }
        dispatcher.requestFeature(.motion, in: context)
        let drawing = HandlerDrawing(context)
        let observerID = dispatcher.registerHoverObserver(in: context) { [handler] event in
            let line: Int?
            switch event.phase {
            case .entered, .moved: line = event.y - topInset
            case .exited: line = nil
            default: return false
            }
            guard handler.hoverSections(atContentY: line) else { return false }
            drawing.changed()
            return true
        }
        buffer.hitTestRegions.append(
            HitTestRegion(offsetX: 0, offsetY: 0, width: buffer.width, height: buffer.height, handlerID: observerID))
    }

    // The 11.3% of a `megalist` frame was blamed leaf-by-leaf on 2026-09-22.
    /// One walk over the drawn rows, carrying up everything a row's own buffer
    /// owes the list: its hit-test regions, its overlay layers, its opacity
    /// regions.
    ///
    /// Three walks until now, one per payload — each re-reading the list style
    /// out of the environment, re-deriving the same content column, and
    /// re-copying the same row out of the same two arrays. On a `megalist`
    /// frame, whose plain `Text` rows have none of the three, they were 11.3%
    /// of the frame between them to walk 36
    /// rows three times and find nothing each time. The per-payload bodies
    /// below are unchanged and still carry their own reasoning; only the walk
    /// is shared.
    ///
    /// Order survives the merge exactly, because the three payloads append to
    /// three DIFFERENT arrays: interleaving them cannot change the order within
    /// any one of them. The hit regions' relationship to the container's
    /// `insert(at: 0)` is unchanged too — that insert has already happened, in
    /// ``attachMouseHandlers``, before this is called.
    ///
    /// - Parameter mergesHitRegions: whether ``attachMouseHandlers`` registered
    ///   anything this frame. It declines for a disabled list, a measure pass
    ///   and a frame with no mouse dispatcher, and a row's regions would then
    ///   name a handler that does not exist. Compositing is not click handling
    ///   though — `List { row.sheet(…) }.disabled(true)` must still show its
    ///   sheet — so the other two payloads run regardless, which is why this is
    ///   a parameter rather than another guard.
    private func attachRowPayloads(
        to buffer: inout FrameBuffer,
        context: RenderContext,
        state: PopulatedRenderState,
        topInset: Int,
        mergesHitRegions: Bool
    ) {
        guard !context.isMeasuring else { return }
        let style = context.environment.listStyle
        // Border column (when drawn) + the leading space `renderPlainLine`
        // prefixes to every row line.
        let rowContentX = (style.showsBorder ? 1 : 0) + style.rowPadding.leading + 1
        let bounds = (width: buffer.width, height: buffer.height)
        // By index rather than `zip`, which pairs the same two arrays: the zip
        // iterator is generic over a tuple element and was instantiating type
        // metadata on every step (1.5% of the frame, in a walk that mostly
        // finds nothing to do). `min` is what zip's own truncation did.
        let paired = min(state.visibleRowYRanges.count, state.visibleRows.count)
        for index in 0..<paired {
            let position = state.visibleRowYRanges[index]
            let visible = state.visibleRows[index]
            // Line granularity: the top row's first `clip` lines are scrolled
            // off above the viewport, so its row-local coordinates shift up
            // by that much. Every other row has no clip. Measured from the
            // RESOLVED origin — the same one the rows were drawn from.
            let clip =
                (visible.index == state.origin.offset ? state.origin.topClip : 0)
                + position.linesCutAbove

            // Rows render into standalone (per-frame memoised) buffers, so their
            // own hit-test regions — per-row `.onMouseEvent`, Buttons and other
            // interactive children — must be carried into the list's buffer
            // explicitly, translated to each row's on-screen position. Without
            // this merge the container fallback is the ONLY region that ever
            // sees a click, and the "children win" contract is vacuously false.
            // Rows re-render every frame (the row memo lives on the per-frame
            // RowSource), so the handler ids are current. Appended after the
            // container's insert(at: 0) — higher indices, which the dispatcher's
            // reverse iteration matches first.
            //
            // A list that registered nothing still merges its rows' geometry
            // markers and text frames: they name no handler, and a disabled
            // row is still drawn where it is (`HitTestRegion.geometryMarker(_:)`,
            // `HitTestRegion.HandlerID.textFrame`).
            if !visible.row.buffer.hitTestRegions.isEmpty {
                for region in visible.row.buffer.hitTestRegions
                where mergesHitRegions || region.isGeometryMarker || region.isTextFrame {
                    // Rows can be partially visible — the top row clipped above
                    // (line granularity), the last row clipped below: intersect
                    // each region with the row-local window of lines actually
                    // shown, [clip, clip + position.height).
                    //
                    // Through the SHARED trim, because a clip is not merely an
                    // absence: `clipped(toColumns:rows:)` RECORDS the lines it cut
                    // away in `topClip`, and the dispatcher measures a handler's
                    // local coordinates from `localOriginY` — the region's top
                    // moved back up past the cut. Rebuilt by hand here, every
                    // merged region claimed `topClip: 0`, so a click inside a
                    // control spanning a clipped top row arrived short by the clip:
                    // on a 5-line row scrolled 3 lines up, a click on its last
                    // visible line reached the control as its line 1 instead of its
                    // line 4. `leftClip` and the reveal outsets went the same way,
                    // for the same reason — the plain initializer takes neither.
                    //
                    // Only the Y axis is trimmed: the column range spans the region
                    // and so cuts nothing. A row's HORIZONTAL clip is applied to its
                    // drawing (`fitted`), and whether the regions should follow it
                    // is a separate question this merge has never answered.
                    //
                    // Clip THEN shift: a translation records nothing, so the two
                    // orders agree on both clips — see `HitTestRegion.shifted(byX:y:)`.
                    let columns = region.offsetX..<(region.offsetX + region.width)
                    let visibleLines = clip..<(clip + position.height)
                    guard let trimmed = region.clipped(toColumns: columns, rows: visibleLines)
                    else { continue }
                    buffer.hitTestRegions.append(
                        trimmed.shifted(byX: rowContentX, y: topInset + position.yStart - clip))
                }
            }

            for layer in visible.row.buffer.shiftedOverlays(
                byX: rowContentX, y: topInset + position.yStart - clip)
            {
                // `centered` as well as `isOpaque`, though today every centred
                // layer is a modal and so opaque: a centred layer's offset is a
                // post-centre delta rather than a position, so clipping one
                // against these bounds would be arithmetic on the wrong number.
                guard !layer.isOpaque, !layer.centered else {
                    buffer.overlays.append(layer)
                    continue
                }
                // What a placement drew past its region (`OverlayLayer.isOverflow`:
                // a view a guide put outside its frame, a transition's overshoot)
                // stays inside the list's border, which it would otherwise
                // overwrite: the list keeps its content inside its box, as a
                // scroll view does, and draws a row's overflow over the rows
                // beside it within that box, as it always has.
                if layer.isOverflow {
                    let border = style.showsBorder ? 1 : 0
                    if let kept = layer.cropped(
                        x: border, y: border, width: bounds.width - 2 * border, height: bounds.height - 2 * border)
                    {
                        buffer.overlays.append(kept)
                    }
                } else if let clipped = layer.clipped(toWidth: bounds.width, height: bounds.height) {
                    buffer.overlays.append(clipped)
                }
            }

            /// The shared trim, so this is not a third spelling of it: the rows the
            /// window kept of this row, and the columns the row has. (The ScrollView
            /// copy was the one that drifted, clipping rows and letting columns run
            /// past the scrollbar.)
            func attach(_ region: OpacityRegion) {
                guard
                    let clipped = region.clipped(
                        toColumns: 0..<state.rowContentWidth,
                        rows: clip..<(clip + position.height))
                else { return }
                buffer.opacityRegions.append(
                    clipped.shifted(byX: rowContentX, y: topInset + position.yStart - clip))
            }
            // The row's content's regions, or what the row said its content owes in
            // their place: its own, then what its dropped runs left behind — and only
            // then, because the resolver takes a cell's LAYER from the first region
            // over it, so an `.opacity(_:)` inside the row must already be down (§69.4).
            for region in state.contentClaims[visible.index] ?? visible.row.buffer.opacityRegions {
                attach(region)
            }
        }
        // The rows after the paired ones were rendered but drew nothing (see
        // `putDrawnRowsFirst(_:pairedWith:)`). NOT skipped with the rest of their
        // payload: an anchored layer has no line left to hang from, but a centred
        // one never needed one, and dropping it would leave its dialog holding the
        // keyboard unseen. Empty unless the frame dropped a row it had rendered.
        for visible in state.visibleRows.dropFirst(state.visibleRowYRanges.count) {
            for layer in visible.row.buffer.overlays where layer.centered {
                buffer.overlays.append(layer)
            }
        }
    }

    /// Rewrites the visible rows for an in-flight `.dimmed` / `.cursor` reorder.
    ///
    /// The dragged row LEAVES its place: the list closes up behind it and a slot
    /// opens where it would land, holding a faint copy of it under `.dimmed` and
    /// nothing at all under `.cursor`. So the list keeps its length, and what is
    /// on screen is exactly the order a drop would produce — the preview IS the
    /// result, rather than the result plus a leftover.
    ///
    /// What "no slot" means differs by mode, and that is what the two guards
    /// below say. `.dimmed` draws the row only at the slot, so with nowhere to
    /// drop it there is nothing to draw and the list is left untouched.
    /// `.cursor` has the row on the pointer for the whole drag, so it must be
    /// out of the list for the whole drag too — drawn in both places at once it
    /// would read as a duplicate — and the missing gap is what says releasing
    /// here would put it back.
    ///
    /// The slot is typed as a footer, not as content: it carries no id, so
    /// selection ignores it, and it is not a row the keyboard cursor can sit on.
    /// It IS a drop target though — `publishRowBands` gives it a `dropIndex` —
    /// because after every step of the drag the pointer is resting on it.
    private func decorateForReorder(
        _ visibleRows: [(index: Int, row: SelectableListRow<SelectionValue>)],
        handler: ItemListHandler<SelectionValue>,
        context: RenderContext,
        palette: any Palette
    ) -> [(index: Int, row: SelectableListRow<SelectionValue>)] {
        // The overwhelmingly common frame has nothing in hand and no external
        // drag hovering: the decoration is the identity, and building the
        // by-index dictionary plus the drawn-rows walk just to reproduce the
        // input was ~11% of a plain List frame's render (session-list.trace,
        // 2026-07-31). Bail before any of it.
        guard !handler.reorderRemovedRows.isEmpty || handler.externalDropSlot != nil else {
            return visibleRows
        }
        // EVERY row in hand, stacked: they land as one block, so the slot is
        // one gap the size of all of them. Showing only the grabbed row made a
        // multi-row drag look like the rest had been deleted. A drag from
        // elsewhere has none of ours in hand, and its slot is as tall as what it
        // carries (``ItemListHandler/externalDropSlotLines``).
        let byIndex = Dictionary(
            visibleRows.map { ($0.index, $0.row) }, uniquingKeysWith: { first, _ in first })
        let held = handler.reorderRemovedRows.compactMap { index in
            byIndex[index].map { (index: index, buffer: $0.buffer) }
        }
        // Within a block, the row the cursor is on stays at full strength while
        // its travelling companions go faint — otherwise the slot's pulse is on
        // every one of them and marks none. See `reorderPrimaryHeldRow`; `nil`
        // for one row and for every mouse drag, which keep the old rendering.
        let primary = handler.reorderPrimaryHeldRow
        var body: FrameBuffer
        switch handler.effectiveReorderFeedback {
        case .dimmed:
            body =
                stacked(held.map { $0.index == primary ? $0.buffer : dimmed($0.buffer) })
                ?? blankRow(like: nil)
        case .cursor, .live: body = blankRow(like: stacked(held.map(\.buffer)))
        }
        // Held rows that have scrolled out of the window were never rendered,
        // so there is no buffer to show for them — but the slot must still be
        // the size of the whole block (the drop moves ALL of it; a Table
        // renders its lines straight from `data` and never has this gap, a
        // List row is an arbitrary view that only exists rendered inside the
        // window). Pad with one blank line per unseen row — their true height
        // is unknowable unrendered, and single-line is the overwhelming case.
        let removedCount = handler.reorderRemovedRows.count
        let slotLines = removedCount > 0 ? removedCount : handler.externalDropSlotLines
        if body.height < slotLines {
            let width = max(1, body.width)
            // The pad goes BELOW the rows that were rendered, so their claims still
            // name their own cells and come across unchanged.
            let claims = body.opacityRegions
            body = FrameBuffer(
                lines: body.lines
                    + Array(
                        repeating: String.spaces(width),
                        count: slotLines - body.height))
            body.opacityRegions = claims
        }
        // A keyboard move has no pointer to say where the row is, so the slot
        // says it: the row you are steering is emphasised, not a gap. Carried as
        // a background the ROW renderer paints — baked into the buffer it began
        // one cell late, because the selection gutter is added around the
        // buffer, leaving the slot's first cell at the terminal default.
        let heldBackground = heldSlotBackground(
            handler: handler, context: context, palette: palette)
        // Which rows to draw, and where the slot goes among them, is the shared
        // arithmetic — `Table` asks the same question of the same handler.
        return handler.reorderDrawnRows(
            visibleRows.map(\.index), excluding: carriedRows(visibleRows, context: context)
        ).compactMap { drawn in
            switch drawn {
            case .row(let index):
                return byIndex[index].map { (index: index, row: $0) }
            case .slot:
                var slot = SelectableListRow<SelectionValue>(type: .footer, buffer: body)
                slot.backgroundOverride = heldBackground
                return (Self.reorderSlotRowIndex, slot)
            }
        }
    }

    /// The visible rows a `.draggable` drag took out of THIS list: the one it
    /// started in and the rest of a selection it carries. None when the drag
    /// started anywhere else.
    ///
    /// Such a row is in the user's hand: `DraggableModifier` already renders it
    /// blank, because a view that is floating at the cursor must not also be
    /// sitting in place. That is right for a chip in a plain container, and one
    /// line too many in a list that is ALSO opening a landing slot for the same
    /// drag — the blank and the gap are both "where the row would go". So the
    /// rows are dropped from the drawing entirely and the slot is the only gap,
    /// exactly as `.onMove`'s own reorder has always drawn it.
    ///
    /// Matched by IDENTITY rather than by the rendered path: the drag names the
    /// `.draggable` view, which lives INSIDE the row, so the row is an ancestor
    /// of it — and comparing path strings by prefix would let row 1 answer for
    /// row 11.
    private func carriedRows(
        _ visibleRows: [(index: Int, row: SelectableListRow<SelectionValue>)],
        context: RenderContext
    ) -> IndexSet {
        guard let session = context.environment.dragAndDropSession else { return IndexSet() }
        var carried = IndexSet()
        for entry in visibleRows {
            if let identity = entry.row.rowIdentity, session.isDragSource(within: identity) {
                carried.insert(entry.index)
            }
        }
        return carried
    }

    /// The colour that marks the slot as the row you are steering — the same
    /// pulse a focused, selected row uses, so "in hand" reads as emphasis
    /// rather than as a hole in the list. Only for a keyboard move: a mouse
    /// drag has the pointer itself to say where the row is.
    private func heldSlotBackground(
        handler: ItemListHandler<SelectionValue>, context: RenderContext, palette: any Palette
    ) -> RowBackground {
        guard handler.isKeyboardMove else { return .none }
        // Literally the same pulse, from the same place: the sentence above is
        // a claim the code now cannot break.
        return .focusedSelection(in: context, palette: palette)
    }

    /// The same buffer with every line drawn faint — `.dimmed`'s preview of the
    /// row, shown at the slot it would land in.
    ///
    /// Persistent, not a bare wrapper: a row of several styled runs carries a
    /// reset per run, and each one would otherwise end the dim early.
    /// What the rows are told about being a list's: each written only where it
    /// changes.
    private func describeRows(in environment: inout EnvironmentValues, isSidebar: Bool) {
        // A sidebar list draws its rows' label icons in the list item tint
        // (`SidebarListStyle`). So a list nested in a sidebar's row does not
        // pass the sidebar on to its own rows.
        if environment.isSidebarListRow != isSidebar {
            environment.isSidebarListRow = isSidebar
        }
        // A `LabeledContent` in a row spreads across it, as SwiftUI's does in a
        // list of any style: the label leading, a fixed value trailing.
        if environment.labeledContentPlacement != .listRow {
            environment.labeledContentPlacement = .listRow
        }
        Self.claimRowText(in: &environment)
    }

    /// Claims the rows' text for `.control(.list)`: a `.style(.control(.list))
    /// { … }` entry names the text of the list's rows, as `.control(.toggle)`
    /// names a toggle's label — unless the list sits inside a control that has
    /// claimed its text already (a `Picker`), whose kind it keeps. For the hug
    /// measure too, so a cascaded `textCase` is measured as it is drawn.
    private static func claimRowText(in environment: inout EnvironmentValues) {
        if environment.controlKind == nil { environment.controlKind = .list }
    }

    /// Tells the rows whether this list hugs them
    /// (``EnvironmentValues/listRowsHug``) — a list nested in a hugging list's
    /// row fills, and says so — written only where it changes.
    private static func tellRows(hugging hugs: Bool, in environment: inout EnvironmentValues) {
        if environment.listRowsHug != hugs { environment.listRowsHug = hugs }
    }

    private func dimmed(_ buffer: FrameBuffer) -> FrameBuffer {
        var faint = FrameBuffer(lines: buffer.lines.map { ANSIRenderer.applyPersistentDim($0) })
        // The claims come too, and nothing else does. The dim moves no cell, so a
        // claim still names the cells it named; dropped, a translucent row showed at
        // its opaque spelling for as long as it was held (§52). NOT the runs:
        // replaying the undimmed frames would un-dim the copy on the first tick. Nor
        // the hit regions, which would make a row in hand clickable, nor the
        // overlays, whose drawing the dim never reached.
        faint.opacityRegions = buffer.opacityRegions
        // What the runs said about ALPHA does come, as regions, after the claims. The
        // runs are the only statement a several-alpha border makes about its cells
        // (§69.3), so leaving them behind whole drew a held row's border at full
        // strength for as long as it was held (§69.4).
        faint.opacityRegions += buffer.animatedCells.flatMap(\.alphaLeftBehind)
        return faint
    }

    /// The rows in hand as one buffer, in data order — what travels together,
    /// and so what the slot has to make room for. `nil` for no rows at all (an
    /// external drag hovering, which has no rows of ours to show).
    private func stacked(_ buffers: [FrameBuffer]) -> FrameBuffer? {
        guard !buffers.isEmpty else { return nil }
        var block = FrameBuffer(lines: buffers.flatMap(\.lines))
        // Each row's claims, moved down past the rows stacked above it — and only
        // its claims, for `dimmed(_:)`'s reasons. The row the cursor is on is not
        // dimmed, so this is the only place its claims survive. Asked per row:
        // nearly every row is opaque and has none.
        var top = 0
        for buffer in buffers {
            if !buffer.opacityRegions.isEmpty {
                block.opacityRegions += buffer.opacityRegions.map { $0.shifted(byX: 0, y: top) }
            }
            // And, after them, what its runs said about alpha — for `dimmed(_:)`'s
            // reasons. A dimmed buffer has no runs left, so nothing is counted twice.
            if !buffer.animatedCells.isEmpty {
                block.opacityRegions += buffer.animatedCells.flatMap(\.alphaLeftBehind)
                    .map { $0.shifted(byX: 0, y: top) }
            }
            top += buffer.lines.count
        }
        return block
    }

    /// A gap the size of the dragged rows — `.cursor`'s "they land here".
    private func blankRow(like buffer: FrameBuffer?) -> FrameBuffer {
        let height = max(1, buffer?.height ?? 1)
        let width = max(1, buffer?.width ?? 1)
        return FrameBuffer(
            lines: Array(repeating: String.spaces(width), count: height))
    }

    /// Hands this frame's row geometry to the handler for the reorder drag to
    /// hit-test against.
    ///
    /// It has to come from the handler rather than the mouse closure's captured
    /// copy: a ``RowReorderFeedback/live`` drag reorders the rows underneath the
    /// cursor, so press-frame bands would describe an order that no longer
    /// exists (and a wheel tick can scroll them out from under any mode).
    private func publishRowBands(state: PopulatedRenderState) {
        typealias Handler = ItemListHandler<SelectionValue>
        state.handler.publishRowBands(state.visibleRowYRanges.map { range in
            let entry: Handler.DrawnBand.Content
            if case .content = range.type {
                entry = .row(range.rowIndex)
            } else if range.rowIndex == Self.reorderSlotRowIndex {
                entry = .slot
            } else {
                entry = .chrome(rowIndex: range.rowIndex)
            }
            return Handler.DrawnBand(entry: entry, yStart: range.yStart, height: range.height)
        })
    }

    /// The sentinel row index the reorder drop slot is decorated with — it has
    /// no data behind it, so it cannot carry a real offset. Shared with `Table`.
    private static var reorderSlotRowIndex: Int {
        ItemListHandler<SelectionValue>.reorderSlotRowIndex
    }

    /// Registers everything this frame's rows can receive: a reorder of their
    /// own, and a drop from elsewhere.
    ///
    /// Both borrow the container's region — same rectangle, and both only need
    /// the geometry; clicks still go to the container's own closure. Neither is
    /// conditional on `isScrollEnabled` (the auto-scroll zone is): a drop is not
    /// a scroll, and a list that did not register is one a gesture cannot land
    /// in.
    ///
    /// The drop destination reports WHERE — the
    /// `ForEach.dropDestination(for:action:)` half of the drag-and-drop story.
    /// While a compatible drag hovers, the pointer's row becomes a landing slot
    /// (the same gap a `.cursor` reorder opens, drawn by the same code). On
    /// release the app is told the index it was pointing at.
    private func registerRowTargets(
        zoneID: HitTestRegion.HandlerID,
        state: PopulatedRenderState,
        context: RenderContext,
        topInset: Int,
        linesBelowRows: Int,
        contentColumns: Range<Int>,
        insertion: (accepts: (Any) -> Bool, perform: (Int, [Any]) -> Void)?
    ) {
        let handler = state.handler
        // A drag hovering near an edge scrolls the rows to reveal an off-screen
        // drop target. Auto-scroll IS a scroll, so `.scrollDisabled` withholds
        // this one — unlike the two registrations below it.
        if context.environment.isScrollEnabled {
            context.environment.dragAndDropSession?.registerAutoScrollZone(
                DragAndDropSession.AutoScrollZone(
                    handlerID: zoneID, vertical: handler, horizontal: nil,
                    delayNanos: context.environment.dragAutoScrollDelay.clampedNanoseconds,
                    // A title sits above the rows, and a footer (with its
                    // separator) below them — chrome the rows never occupy. Left
                    // in, they eat the hot margin at that edge: a footered list
                    // only scrolled downward once the cursor was over the footer,
                    // the same defect a Table's header caused at the top.
                    //
                    // The footer's lines as the box holds them, not a rule and
                    // one line: a footer that wraps, or a column of two views,
                    // is taller, and counted as two lines it put the last row
                    // outside the margin again. All that is under the rows but
                    // the border, which a list with no footer keeps in its
                    // margin too.
                    topInset: title != nil ? 1 : 0,
                    bottomInset: footer != nil
                        ? max(0, linesBelowRows - (context.environment.listStyle.showsBorder ? 1 : 0)) : 0,
                    shiftStep: context.environment.shiftStepMultiplier),
                in: context)
        }
        if handler.onMove != nil {
            context.environment.dragAndDropSession?.registerReorderHost(
                DragAndDropSession.ReorderHost(
                    focusID: state.focusID, handlerID: zoneID, topInset: topInset,
                    contentColumns: contentColumns, handler: handler),
                in: context)
        }
        guard let insertion, let session = context.environment.dragAndDropSession else {
            handler.externalDropSlot = nil
            return
        }
        // The gap is drawn from the handler's slot, which the drag moves from
        // outside this render: every move of it is reported, or the row around
        // a list that does not hold the focus is served with no gap in it.
        let drawing = HandlerDrawing(context)
        let slot = { handler.externalDropSlot }
        session.registerTarget(
            DragAndDropSession.Target(
                handlerID: zoneID,
                accepts: insertion.accepts,
                perform: { payload, _ in
                    drawing.reportingChanges(to: slot) {
                        insertion.perform(handler.takeExternalDropSlot(), DragAndDropSession.items(of: payload))
                    }
                    return true
                },
                setTargeted: { targeted in
                    guard !targeted else { return }
                    drawing.reportingChanges(to: slot) { handler.externalDropSlot = nil }
                },
                hovering: { _, y in
                    // The band under the pointer names the row it would land
                    // BEFORE; past the last row it appends. Through the handler
                    // so the line is remembered — an auto-scroll tick has to ask
                    // the same question again with no pointer event to go on.
                    drawing.reportingChanges(to: slot) {
                        handler.hoverExternalDrop(atContentY: y - topInset)
                    }
                },
                landingPosition: slot,
                identity: context.identity),
            in: context)
    }
    /// What a click on a row DOES: activate it, disclose it, or select it.
    ///
    /// Extracted from the mouse closure because the closure had grown past what
    /// the lint budget allows — and because the three-way choice reads better with
    /// a name than as the tail of a gesture state machine.
    ///
    /// - Parameters:
    ///   - handler: The list's handler.
    ///   - rowIndex: The row the click landed on.
    ///   - id: That row's selection id.
    ///   - event: The release event, for its click count and modifiers.
    ///   - dispatcher: The mouse dispatcher, to spend a completed multi-click.
    ///   - primaryAction: The app's primary action, if it has one — not the
    ///     outline's disclosure, which a double-click does not perform.
    ///   - clickDiscloses: Whether this list has no selection binding, so a plain
    ///     click has nothing to select and an outline row can disclose instead.
    private static func resolveRowClick(
        handler: ItemListHandler<SelectionValue>,
        rowIndex: Int,
        id: SelectionValue,
        event: MouseEvent,
        dispatcher: MouseEventDispatcher,
        primaryAction: ((SelectionValue) -> Void)?,
        clickDiscloses: Bool
    ) {
        // A double-click fires the row's activation ("open"); a single click
        // selects with macOS semantics (plain = sole selection, shift = range,
        // ctrl/option = toggle).
        if handler.completesMultiClick(on: rowIndex, clickCount: event.clickCount),
            let primaryAction
        {
            handler.focusedIndex = rowIndex
            // This gesture is spent: the next press begins a new count, so a
            // second double-click opens once more rather than once per click.
            dispatcher.endMultiClickSequence()
            AmbientApp.renderState?.noteControlActivated()
            primaryAction(id)
            return
        }
        // No selection to make, so a single click on an outline row does what the
        // row's only other verb is: open or close it. A leaf answers `false`, and
        // the click is a flat list's row's: it follows the leaf's link, which
        // the row draws as its label (owner ruling OUTLINE-LINKFACE (a),
        // 2026-12-01). Before, a leaf's click was spent on focus alone.
        //
        // A child view with a click handler of its own still wins — its hit region
        // is registered inside the row and is found first — so a row carrying a
        // Button behaves as it always did. That is why this is on the LIST's
        // fall-through handler rather than on the row.
        if clickDiscloses, let outline = handler.outlineActivation {
            handler.focusedIndex = rowIndex
            if outline.setRowExpanded(AnyHashable(id), to: nil, includingDescendants: false) { return }
        }
        handler.handleClickSelection(at: rowIndex, event: event)
    }

    /// The row at a cell (content columns only), from the press-frame bands.
    ///
    /// Those are exact for the CLICK path — a press and its release describe
    /// one unchanging layout — and it is the only path that needs a row's type,
    /// and so its selection id. The reorder path deliberately reads the
    /// handler's freshly published bands instead: `.live` feedback moves the
    /// rows out from under this captured copy as the drag goes.
    private static func rowLookup(
        _ rowRanges: [VisibleRowRange], topInset: Int, contentColumns: Range<Int>
    ) -> (_ x: Int, _ y: Int) -> (rowIndex: Int, type: ListRowType<SelectionValue>)? {
        { x, y in
            let yInLines = y - topInset
            guard contentColumns.contains(x),
                let hit = rowRanges.first(where: {
                    yInLines >= $0.yStart && yInLines < $0.yStart + $0.height
                })
            else { return nil }
            return (hit.rowIndex, hit.type)
        }
    }

    /// The CONTENT row of a hit, for the selection menu: a section header or
    /// footer is the list's empty space.
    private static func contentRow(
        _ hit: (rowIndex: Int, type: ListRowType<SelectionValue>)?
    ) -> Int? {
        guard let hit, case .content = hit.type else { return nil }
        return hit.rowIndex
    }

    // Census D-13: a block of rows held a line high.
    /// The line of row `rowIndex` that a press at `lineY` (a line of the
    /// list's content) holds the row by: the press's offset into the row's
    /// band, kept to the row's content lines. A row's separator is its last
    /// line, and the floating copy carries no rule, so a press on the rule
    /// holds the row by its last line of content. Measured past it, a block of
    /// several rows — whose preview is tall enough for the point to stay in
    /// it — hung a line high.
    private static func grabLine(
        of rowIndex: Int, pressedAt lineY: Int, in handler: ItemListHandler<SelectionValue>,
        rows: [(index: Int, row: SelectableListRow<SelectionValue>)]
    ) -> Int {
        let band = handler.visibleRowBands.first { $0.rowIndex == rowIndex }
        let contentLines = rows.first { $0.index == rowIndex }?.row.content.bufferWithoutSeparator.height
        return min(max(0, lineY - (band?.yStart ?? 0)), max(1, contentLines ?? .max) - 1)
    }

    /// Builds the closure that the container-wide hit-test
    /// region invokes. Routes wheel to the handler's scroll
    /// position (never the selection), left-release to row hit-
    /// testing + focus, and rejects everything else.
    private func containerMouseHandler(
        state: PopulatedRenderState,
        context: RenderContext,
        focusManager: FocusManager?,
        dispatcher: MouseEventDispatcher,
        topInset: Int,
        rowContentLeft: Int,
        contentColumns: Range<Int>
    ) -> @MainActor (MouseEvent) -> Bool {
        let captureHandler = state.handler
        let captureFocusID = state.focusID
        let rowRanges = state.visibleRowYRanges
        let dragSession = context.environment.dragAndDropSession
        // The app's primary action alone: a double-click does not disclose an
        // outline row the way Return does.
        let capturedPrimaryAction = RowContextMenuHost.activation(
            for: captureHandler, selection: selectionMenu(context.environment))
        // The selection menu, when there is one — `nil` leaves a secondary
        // click to the rows and to whatever is around the list. A press that
        // opens it takes the focus for the list.
        let menu = pointerMenu(
            handler: captureHandler, context: context, dispatcher: dispatcher,
            contentColumns: contentColumns, opened: { focusManager?.focus(id: captureFocusID) })
        // A list with no selection binding has nothing for a row click to do, and
        // an outline row is the one case where there IS something: disclose it.
        // Captured rather than asked of the handler inside the closure, because
        // "does this list select" is a property of the VIEW and does not change
        // between the press and the release.
        let clickDiscloses = singleSelection == nil && multiSelection == nil
        let capturedRows = state.visibleRows
        // Where inside the grabbed row the press landed — the cell a `.cursor`
        // drag keeps under the pointer. Held in the closure because the closure
        // IS the gesture: the dispatcher captures it at press and routes the
        // whole drag back here, however many renders intervene.
        let grab = RowReorderGrabPoint()
        let rowAt = Self.rowLookup(rowRanges, topInset: topInset, contentColumns: contentColumns)
        return { event in
            // Wheel scrolling moves the viewport, NEVER the selection — same
            // model as Finder / Explorer / VS Code; arrow keys handle
            // selection — through the shared ScrollableOffsetState helper so
            // the math lives in one place. A secondary click opens the
            // selection menu: on the content row under it, or on none for the
            // list's empty space and its section headers (the border is
            // neither). The rest of the gesture is the menu's.
            let spent = RowContextMenuHost.preflight(
                event, wheel: Self.wheel(captureHandler, row: Self.contentRow(rowAt(event.x, event.y)), dispatcher),
                menu: menu, row: { Self.contentRow(rowAt(event.x, event.y)) })
            if let spent { return spent }

            if event.button == .left {
                /// The drag's position in the handler's content-line space, or
                /// `nil` once the cursor leaves the rows, in either axis. The
                /// session path asks the same two questions of the same shared
                /// rule, having localised the cursor itself.
                var dragContentY: Int? {
                    captureHandler.rowSpaceContentY(
                        x: event.x, y: event.y, contentColumns: contentColumns,
                        topInset: topInset)
                }

                switch event.phase {
                case .pressed:
                    // Pick up the row for a possible reorder (only when the
                    // ForEach is reorderable). Claim the press either way so the
                    // matching drag / release routes back here.
                    if captureHandler.onMove != nil, let hit = rowAt(event.x, event.y),
                        case .content = hit.type
                    {
                        captureHandler.beginReorder(grabbing: hit.rowIndex)
                        // Which control the gesture belongs to is the session's
                        // to know from here on: every event after this one is
                        // answered by whichever list is on screen under that
                        // focus identity, not by the one this closure captured.
                        captureHandler.armReorderSession(
                            dragSession, focusID: captureFocusID)
                        // Focus follows the gesture, so the keyboard reaches
                        // this list for the length of it — that is what lets the
                        // navigators scroll a list that was not focused before
                        // the drag began.
                        focusManager?.focus(id: captureFocusID)
                        grab.x = max(0, event.x - rowContentLeft)
                        grab.y = Self.grabLine(
                            of: hit.rowIndex, pressedAt: event.y - topInset, in: captureHandler, rows: capturedRows)
                    }
                    return true

                case .dragged:
                    // Edge auto-scroll applies to reordering too, and the two
                    // feedback modes that open no drag session (`.live`,
                    // `.dimmed`) have to say so explicitly. Armed on the first
                    // MOTION rather than at the press: arming a motionless
                    // long-press near an edge started scrolling the list out
                    // from under a click once the dwell elapsed, with nothing
                    // in hand. Gated on the grab actually having begun — this
                    // closure claims every press, including ones that missed
                    // the reorderable rows.
                    dragSession?.armReorderAutoScrollOnMotion(owner: captureHandler)
                    // Any motion during a grab is a reorder, not a click. What
                    // that looks like is the feedback mode's business — and
                    // `.cursor`'s business reaches outside the list: its row is
                    // carried on the pointer, above every other view, which only
                    // the drag session can draw.
                    // Tracked through the session, which resolves the gesture
                    // against the list rendering NOW and localises the cursor
                    // by that list's rectangle — the captured coordinates
                    // describe the press frame, which is a different place the
                    // moment anything moves. Without a session (a headless
                    // harness) there is only ever one list, so the captured
                    // handler and coordinates are the same answer.
                    let held = dragSession?.reorderHandler ?? captureHandler
                    let wasActive = held.isReordering
                    if let dragSession {
                        dragSession.trackReorder()
                    } else {
                        captureHandler.dragReorder(toContentY: dragContentY)
                    }
                    let current = dragSession?.reorderHandler ?? captureHandler
                    let floating = current.reorderFloatingRows
                    if let dragSession, !floating.isEmpty {
                        // Without their separators' lines: a floating copy has no
                        // row below it to be separated from.
                        let carried = floating.compactMap { index in
                            capturedRows.first { $0.index == index }?.row.content.bufferWithoutSeparator
                        }
                        if !wasActive, !carried.isEmpty {
                            // Hand the rows' own buffers to the session, which
                            // floats them at the cursor above everything else —
                            // what they draw, their fades included: the lines
                            // alone lifted a faded label at full strength (§106).
                            // Their hit regions go — a copy of a row riding the
                            // pointer must not also be clickable — and so do their
                            // layers and runs, which a floating copy does not
                            // replay; what a run said about alpha stays behind
                            // (§69.4).
                            var preview = carried.reduce(into: FrameBuffer()) { $0.appendVertically($1) }
                            preview.opacityRegions += preview.animatedCells.flatMap(\.alphaLeftBehind)
                            preview.animatedCells = []
                            preview.overlays = []
                            preview.hitTestRegions = []
                            // The whole block travels, so the grab point moves
                            // down it by however much of the block was above the
                            // row the pointer took hold of — otherwise a block
                            // grabbed by its last row hangs from its first.
                            let above = current.reorderHeldRowsAboveGrab.reduce(0) { sum, index in
                                sum + (capturedRows.first { $0.index == index }?.row.content.bufferWithoutSeparator.height ?? 1)
                            }
                            // `begin` trims the preview's padding and clamps
                            // the grab point into what survives, so a press
                            // past the end of a short row still anchors the
                            // floating copy under the pointer.
                            dragSession.begin(
                                payload: RowReorderPayload(), preview: preview,
                                grabX: grab.x, grabY: grab.y + above, allowedOperations: [.move])
                        } else {
                            // …and advance it on every later movement. `begin`
                            // samples the cursor once; only `dragMoved` tracks
                            // it, and a reorder drag reaches this closure rather
                            // than the `.draggable` modifier that normally calls
                            // it — which is why the row once sat at the position
                            // the drag began for the whole gesture.
                            dragSession.dragMoved()
                        }
                    }
                    return true

                case .released:
                    // Whatever this turns out to be — a drop, or a click that
                    // never moved — the gesture is over, so let go of the edge
                    // auto-scroll. (`end()` below only runs for a real drop.)
                    dragSession?.disarmAutoScroll()
                    // A cancel already put the rows back and ended the drag; the
                    // release that follows is the tail of a cancelled gesture,
                    // not a click on whatever is under the pointer. The SESSION
                    // is asked first: after a page round-trip the handler latch
                    // sits on the adopted replacement, which the fallback below
                    // is not (see `DragAndDropSession.cancelReorder`).
                    if dragSession?.consumeReorderCancellation() == true { return true }
                    let releasing = dragSession?.reorderHandler ?? captureHandler
                    if releasing.reorderCancelled {
                        releasing.noteReorderCancelled(false)
                        return true
                    }
                    // A reorder drop, if this gesture was one. `.live` has
                    // already moved the rows; the other modes move them exactly
                    // there. Committed through the session for the same reason
                    // the drag is tracked through it — and it is the same shape
                    // as `performDrop`, deliberately.
                    if dragSession?.performReorderDrop()
                        ?? captureHandler.dropReorder(atContentY: dragContentY)
                    {
                        focusManager?.focus(id: captureFocusID)
                        return true
                    }

                    // Not a reorder — the original click / selection path.
                    // Translate event.y → row index by walking the captured
                    // y-ranges. Clicks on a row's CONTENT columns select it and
                    // focus the list; clicks on chrome — the border columns,
                    // empty area — just focus (the border shares a y with some
                    // row, but nobody clicking a frame means "select that row").
                    if let hit = rowAt(event.x, event.y), case .content(let id) = hit.type {
                        Self.resolveRowClick(
                            handler: captureHandler, rowIndex: hit.rowIndex, id: id,
                            event: event, dispatcher: dispatcher,
                            primaryAction: capturedPrimaryAction,
                            clickDiscloses: clickDiscloses)
                    }
                    focusManager?.focus(id: captureFocusID)
                    return true

                default:
                    return false
                }
            }
            return false
        }
    }

    // MARK: - Row Extraction

    func extractRows<V: View>(from content: V, context: RenderContext) -> RowSource<SelectionValue> {
        // A `Group` or an `if`/`else` contributes exactly its content's rows, so
        // it is taken off before anything is asked (see ``ListRowsPassThrough``).
        // Left on, every question below was answered by the wrapper: a `ForEach`
        // inside it came out of the child walk, keyed by position rather than by
        // element, with its `.onDelete` / `.onMove` owning none of its rows. No
        // identity moves: the content is extracted under the step the child
        // walk took through the wrapper — none for a `Group`, the branch for an
        // `if`/`else` — so the rows land where the walk put them.
        if let passThrough = content as? any ListRowsPassThrough {
            passThrough.noteLookedThrough(in: context)
            let source = extractRows(
                from: passThrough.listRowsContent, context: passThrough.listRowsContext(context))
            // Rows whose builder said what they draw: kept against that, as a
            // loop's are against its data (``_SignedListRows``).
            if source.signature == nil, let signed = content as? any _ListRowsSigning {
                source.signature = signed.rowsSignature
            }
            return source
        }
        // A view of the app's own whose `body` is rows — `List { Rows() }` —
        // contributes its body's rows, looked through the same way: every
        // question below is asked of the body, evaluated as a render would
        // and extracted one identity step in, where drawing the view would
        // have put its rows (see `listRowsBody(of:context:)`). Anything else
        // is `nil` here, decided from its type, and draws as one row below.
        if let body = listRowsBody(of: content, context: context) {
            return extractRows(from: body.content, context: body.context)
        }
        let source = extractRows(ofUnwrapped: content, context: context)
        source.rowsContent = content
        source.namesRowsByOwnID = singleSelection == nil && multiSelection == nil
        return source
    }

    /// ``extractRows(from:context:)`` once the wrappers are off: `content` is
    /// the view whose rows these are.
    private func extractRows<V: View>(
        ofUnwrapped content: V, context: RenderContext
    ) -> RowSource<SelectionValue> {
        // Section first (it conforms to both Section- and List-RowExtractor, and
        // its row set — header/content/footer — is small and built eagerly).
        if let section = sectionRows(ofView: content) {
            let info = section.extractSectionInfo(context: context)
            let items = sectionItems(of: section, info: info, context: context, firstRowIndex: 0)
            // An outline that is the section's whole content: windowed, as the
            // outline alone is (`windowedSectionSource`).
            if let windowed = items.windowed {
                return windowedSectionSource(info: info, rows: windowed, rowsContent: items.rowsContent, context: context)
            }
            let extracted = extractSectionRows(info: info, items: items, context: context, firstRowIndex: 0)
            return .eager(extracted.rows, editOwners: extracted.editOwners, outlines: extracted.outlines)
        }

        // A `ForEach` whose rows are themselves `Section`s — Apple's own
        // multidimensional-list example — is not a flat row set, so neither the
        // windowed path below nor the eager `ListRowExtractor` one can describe
        // it: both key one row per ELEMENT. Routed instead to the child walk,
        // where each Section splices in its header, items and footer. Decided
        // from the row type (``WindowedListRowExtractor/listRowsAreSections``),
        // so a large flat `ForEach` pays one `is` check and nothing else.
        // `ForEach` is the only conformer and is also a `ChildViewProvider`, so
        // `extractFromChildren` sees the per-element children it needs.
        // So is one whose rows make a number of list rows only each row knows
        // — a loop in a row, an `if` whose arms differ — which the windowed
        // path, counting rows from the data, cannot describe either. The row
        // type's shape is asked here once, and handed to every per-row
        // question below rather than asked again by each.
        let windowed = content as? WindowedListRowExtractor
        let rowsPerElement = windowed?.listRowsPerElement
        if let windowed, windowed.listRowsAreSections || rowsPerElement == nil {
            let extracted = extractFromChildren(of: content, context: context)
            // A loop of sections hands its sections' loops the editing; one
            // whose rows vary owns its rows itself, each element the run of
            // rows its key names.
            let loopOwner =
                windowed.listRowsAreSections
                ? nil : Self.varyingLoopEditOwner(of: content, rowKeys: extracted.rowKeys)
            return .eager(
                extracted.rows, editOwners: extracted.editOwners + (loopOwner.map { [$0] } ?? []),
                outlines: extracted.outlines)
        }

        // Windowed path (ForEach): the row count is known in O(1) and each row's
        // id is resolved lazily, so the handler/window touch only ~viewport ids
        // (plus the focused row) instead of all N. A row's content box is still
        // built only when the overflow check or the visible window walks to it.
        // This is the hot path for a large flat List and what makes per-frame
        // cost O(visible), not O(total). Falls through to the eager path when the
        // ids can't be expressed as SelectionValue.
        if let windowed, let rowsPerElement {
            let count = windowed.listRowCount
            // Row 0's resolvability decides the whole list (see
            // WindowedListRowExtractor): probe it once rather than resolving all
            // N ids up front. An empty list windows trivially.
            if count == 0 || (windowed.listRowID(at: 0, rowsPerElement: rowsPerElement) as SelectionValue?) != nil {
                let source = RowSource(
                    count: count,
                    allContent: true,
                    signature: windowed.listRowsSignature,
                    editOwners: Self.editOwner(of: content, rows: 0..<count, rowsPerElement: rowsPerElement)
                        .map { [$0] } ?? [],
                    typeAt: { index in
                        // A row can decline after row 0 answered: a tag or a
                        // link's value is the row's to choose, and a link's
                        // can be nil. It stays a row the cursor lands on, and
                        // selects nothing, as SwiftUI's does.
                        let id: SelectionValue? = windowed.listRowID(at: index, rowsPerElement: rowsPerElement)
                        return id.map { .content(id: $0) } ?? .unselectable
                    },
                    make: { index in
                        windowed.makeListRowContent(at: index, rowsPerElement: rowsPerElement, context: context)
                    })
                source.ownIDAt = { windowed.listRowOwnID(at: $0, rowsPerElement: rowsPerElement) }
                source.ownKeyAt = { windowed.listRowOwnKey(at: $0, rowsPerElement: rowsPerElement) }
                source.ownIDType = windowed.listRowIDType
                source.firstRowWithOwnID = { windowed.listRow(withOwnID: $0, rowsPerElement: rowsPerElement) }
                source.firstRowHoldingTag = {
                    windowed.listRow(holdingTag: $0, rowsPerElement: rowsPerElement, context: context)
                }
                return source
            }
            #if DEBUG
                warnSelectionNamesNoRow(identifiedBy: windowed.listRowIDType)
            #endif
        }

        // An outline (`List(_:children:)`): windowed as a `ForEach` is, over the
        // nodes its open branches show, which it counts and keeps itself. Each
        // row's box is made only when the overflow check or the window walks
        // to it, so a tree of thousands of open rows costs a screenful of rows
        // a frame (finding G1). Rows the selection cannot name are drawn and
        // select nothing, as a `ForEach`'s are, and a debug build says so.
        if let outline = content as? any WindowedOutlineListRows,
            let rows: OutlineListRows<SelectionValue> = outline.windowedListRows(context: context) {
            #if DEBUG
                warnIfSelectionNamesNoRow(of: outline)
            #endif
            return RowSource(
                count: rows.count, allContent: true,
                typeAt: { index in rows.rowID(index).map { .content(id: $0) } ?? .unselectable },
                make: rows.make)
        }

        // Eager ListRowExtractor (e.g. a ForEach whose ids couldn't all resolve).
        if let extractor = content as? ListRowExtractor {
            let rows: [ListRow<SelectionValue>] = extractor.extractListRows(context: context)
            return .eager(
                rows.map {
                    SelectableListRow(
                        type: $0.id.map { .content(id: $0) } ?? .unselectable, content: $0.content)
                },
                // One row per element here too (or the same number of each
                // element's views): `extractListRows` keeps a row whose id will
                // not cast, as an unselectable one.
                editOwners: Self.editOwner(of: content, rows: 0..<rows.count, rowsPerElement: rowsPerElement ?? 1)
                    .map { [$0] } ?? [])
        }

        // ChildViewProvider (TupleView with multiple children). The *view*
        // provider, not the buffer-only ChildInfoProvider: each row's original
        // view is needed to peel off its `.badge(_:)`, and a `ForEach` spliced
        // between static rows only flattens on this path. So is a view of the
        // app's own whose body is several views, which the walk takes apart
        // into them (`compositeMembers(of:context:)`), each a row as SwiftUI's
        // are (decisions D1S, B-D1S-6).
        if content is ChildViewProvider || isTakenApartAsComposite(V.self) {
            let extracted = extractFromChildren(of: content, context: context)
            return .eager(extracted.rows, editOwners: extracted.editOwners, outlines: extracted.outlines)
        }

        // Fallback: a single content row, carrying its badge
        // (`List { Text("Notifications").badge(5) }`), drawn when the list
        // reads it (`loneListRow(of:context:)`). An `EmptyView` is not a row.
        // This used to fall out of the id cast failing, which meant it
        // depended on the SELECTION type: a list of `EmptyView` was empty with
        // a `String?` selection and a blank row with an `Int?` one.
        let listRow = context.environment.listRowEditRestrictions?.rowIndexBase ?? 0
        guard let lone = loneListRow(of: content, listRow: listRow, context: context) else {
            return .eager([SelectableListRow<SelectionValue>]())
        }
        // A static row's own `.tag(_:)` names it; failing that its index, which
        // cannot be expressed when the selection is a String, a UUID or a Set
        // of either. It is still a row either way: it draws, it just cannot be
        // selected — SwiftUI's own treatment of a row carrying no `tag(_:)`.
        // This used to return NO rows, so such a list rendered as the empty
        // placeholder.
        return .eager([
            SelectableListRow(
                type: staticListRowID(of: content, ordinal: 0, as: SelectionValue.self)
                    .map { .content(id: $0) } ?? .unselectable,
                content: lone)
        ])
    }

    /// Extracts one row per flattened child (TupleView content), each carrying
    /// the badge of its `.badge(_:)` wrapper, if any — except a `Section`
    /// child, which splices in the rows of its own header, items and footer.
    ///
    /// Takes the content rather than the provider cast out of it, so the
    /// children come from `resolveChildViews`, which gives an `if`/`else` among
    /// them its branch step. Asking the provider directly skipped it, and
    /// `List { if a { Row("1") } else { Row("2") } }` drew both branches' rows
    /// at the list's own identity, one `@State` between them. (That lone
    /// `if`/`else` no longer comes here: `extractRows` takes it off first,
    /// under the same step — see ``ListRowsPassThrough``.)
    private func extractFromChildren<V: View>(
        of content: V,
        context: RenderContext
    ) -> ExtractedRows {
        var result: [EagerListRow<SelectionValue>] = []
        var editOwners: [ListRowEditOwner] = []
        var outlines: [any OutlineRowActivating] = []
        var outlineRows: [ListedOutlineRow<SelectionValue>] = []
        var rowKeys: [String?] = []
        // A ramp spanning the list places these rows here, where the walk has
        // every child in hand: unlike the windowed path it can measure them all
        // and place every row exactly — no pitch, no estimate — before any is
        // drawn. Measured only when a ramp is in force.
        // A `Section` among them whole, as one child: it is spliced below as
        // rows of this list — header, items and footer — where the walk would
        // otherwise hand over its parts as anonymous rows
        // (`RenderContext.keepsSectionsWhole`). Only the walk: the rows draw in
        // the list's own context, so a stack inside one takes its sections apart.
        let resolved = resolveChildViews(from: content, context: context.keepingSectionsWhole())
        // Asked by each child's place among ALL the children, spacers
        // included: the place is what matches a looped row to its `ForEach`.
        let rowIDs = FlattenedRowIDs<SelectionValue>(content: content, children: resolved, sectionsWhole: true)
        let childIndices = resolved.indices.filter { !resolved[$0].isSpacer }
        let children = childIndices.map { resolved[$0] }
        var gradientFrame: GradientFrame?
        var gradientTops: [Int] = []
        if context.gradientFrame != nil {
            var top = 0
            for child in children {
                gradientTops.append(top)
                top += child.measure(
                    proposal: ProposedViewSize(width: context.availableWidth, height: nil),
                    context: context
                ).height
            }
            gradientFrame = context.gradientContentFrame(
                width: context.availableWidth, height: max(1, top))
        }

        // The ramp index is the CHILD's, not `result.count`: a `Section` child
        // contributes several rows, so the two stopped being the same number
        // the moment sections could be spliced.
        for (childIndex, child) in children.enumerated() {
            let childContext = context.placingChild(
                gradient: gradientFrame, x: 0,
                y: childIndex < gradientTops.count ? gradientTops[childIndex] : 0)

            // A `Section` beside other children is not one row: its header, its
            // items and its footer are rows of THIS list, each item keyed by
            // its own id — exactly the array `extractSectionRows` already
            // produces for a list whose entire content is one Section. Two
            // Sections make a `TupleView`, whose walk above keeps each section
            // whole, so without this splice each whole Section collapsed into
            // a single ordinal-keyed row: the
            // header was selectable, Down jumped a section at a time, and a
            // selection binding got an ordinal rather than an item's id.
            // Asked under the CHILD's context — the identity step is the whole
            // reason this method resolves children instead of asking the
            // provider — so two Sections keep their `@State` and focus apart.
            if let section = sectionRow(of: child) {
                let extracted = extractSectionRows(
                    from: section, context: child.renderContext(under: childContext),
                    firstRowIndex: result.count)
                result.append(contentsOf: extracted.rows)
                editOwners.append(contentsOf: extracted.editOwners)
                outlines += extracted.outlines
                rowKeys += repeatElement(nil, count: extracted.rows.count)
                continue
            }

            // Drawn when the list reads it, as a looped row of a lone `ForEach`
            // is: a row out of the window is not drawn at all, so it does not
            // appear, present or take a place in the focus ring, and the row
            // under the cursor is drawn after the list knows it is there, so
            // its raised background reaches it (decisions B73, B-LISTS-2).
            // Placed exactly by `childContext` where a ramp spans the list:
            // these rows were all measured above. Its badge, through the
            // row-level reader, which sees past `ForEach`'s value memo — the
            // opacity `sectionRow(of:)` above goes through `_ValueMemoWrapping`
            // for — and its refusals and separator guides, stamped as THIS
            // row's, all as it draws.
            let rowContent = deferredListRow(
                of: child, listRow: result.count, context: childContext, placedByRamp: false)
            // A looped row — a `ForEach`'s, spliced in among other rows — by
            // its own loop's rule, the row's tag or its element's id (see
            // `FlattenedRowIDs`). Any other row as in `extractRows`: its own
            // `.tag(_:)` first, then its index — and an index-identified row
            // is unselectable rather than absent when the selection type
            // cannot hold an index, or when a looped row here already answers
            // to it. The count advances over every row, tagged, looped or
            // neither, so the ordinals stay 0, 1, 2 … for the Int case they
            // exist for. ASKED when the list wants the row's type, not here:
            // a looped row's answer can cost a build of the row, and the hug
            // measure walks every row for its width alone.
            let askedID = rowIDs.askedID(ofChildAt: childIndices[childIndex], ordinal: result.count)
            // An outline's row, taken apart among the others: the list opens
            // and closes it as it does an outline that is its whole content
            // (``ListedOutlines``, OUTLINE-MIXED).
            if let outlineRow = listedOutlineRow(child) {
                outlineRows.append(ListedOutlineRow(place: result.count, row: outlineRow, id: askedID))
            }
            result.append(EagerListRow(asked: askedID, content: rowContent))
            rowKeys.append(child.identityChildKey)
        }
        if let listed = ListedOutlines.make(outlineRows) { outlines.append(listed) }

        return ExtractedRows(rows: result, editOwners: editOwners, rowKeys: rowKeys, outlines: outlines)
    }

    /// A list's eagerly-extracted rows together with the editable `ForEach`es
    /// behind them.
    ///
    /// The two are produced by one walk and are meaningless apart: a span is
    /// only a span of THESE rows, so returning the rows alone and deriving the
    /// spans afterwards would mean walking the content twice and agreeing about
    /// it twice.
    private struct ExtractedRows {
        var rows: [EagerListRow<SelectionValue>] = []
        var editOwners: [ListRowEditOwner] = []
        /// Each row's identity key — `nil` for a row with none, and for every
        /// row a `Section` among the children spliced in — which is how a loop
        /// whose rows vary attributes its rows to its elements
        /// (``ListRowElements/listed(rowKeys:of:)``).
        var rowKeys: [String?] = []
        /// The outlines among the sections these rows came from, which open
        /// their own rows (``RowSource/sectionOutlines``).
        var outlines: [any OutlineRowActivating] = []
    }

    // Decisions B15: a row of several views per element.
    /// The owner record for a `ForEach` that IS a list's whole content, or
    /// `nil` when it carries neither action.
    ///
    /// `nil` rather than an owner with two `nil` actions so the common list —
    /// which is not editable at all — carries an empty array and every lookup
    /// against it answers immediately.
    ///
    /// - Parameter rowsPerElement: The list rows each element draws — one, or
    ///   a row's several views — as the caller already asked
    ///   the loop.
    private static func editOwner<V: View>(
        of content: V, rows: Range<Int>, rowsPerElement: Int
    ) -> ListRowEditOwner? {
        // A loop that only takes drops needs its record where an element
        // draws several rows, to turn the row a drop lands before into an
        // element (``dropOwner(of:)``); with one row each the two are one
        // number, and the common droppable list carries no record.
        guard let actions = content as? any DynamicViewContentActions,
            actions.deleteAction != nil || actions.moveAction != nil
                || (rowsPerElement != 1 && actions.dropInsertionAction != nil)
        else { return nil }
        return ListRowEditOwner(
            actions: actions, rows: rows,
            elements: rowsPerElement == 1 ? .onePerRow : .perElement(rowsPerElement))
    }

    /// The owner record for a `ForEach` that is a list's whole content and
    /// whose rows make a number of list rows only each row knows: each element
    /// owns the run of rows carrying its key. `nil` when it carries neither
    /// action, or when a row cannot be attributed (one a `Section` in a row
    /// spliced in), which refuses the gestures rather than guess.
    private static func varyingLoopEditOwner<V: View>(of content: V, rowKeys: [String?]) -> ListRowEditOwner? {
        guard let actions = content as? any DynamicViewContentActions,
            actions.deleteAction != nil || actions.moveAction != nil || actions.dropInsertionAction != nil,
            let loop = content as? any KeyedLoop,
            let elements = ListRowElements.listed(rowKeys: rowKeys, of: loop)
        else { return nil }
        return ListRowEditOwner(actions: actions, rows: 0..<rowKeys.count, elements: elements)
    }

    /// The `Section` this child is, or `nil` — seeing past `ForEach`'s value
    /// memo, which wraps each row in a `Renderable` (and therefore opaque)
    /// `_MemoizedRow` and so hides from a plain cast what the row IS.
    ///
    /// The memo is asked for its row TYPE before it is asked for the row, so
    /// an ordinary row is never built here and keeps the memo's saving; only a
    /// `Section` is built, and only because its own rows are about to be read
    /// out of it.
    private func sectionRow(of child: ChildView) -> SectionRowExtractor? {
        sectionRows(of: child)
    }

    /// Extracts typed rows from a Section (header + content + footer).
    ///
    /// - Parameter firstRowIndex: Where this section's first row sits in the
    ///   enclosing list's own row numbering — 0 when the Section IS the whole
    ///   content, and the rows already emitted when it is one child among
    ///   several. It is what the returned ``ListRowEditOwner`` span is measured
    ///   from, and what a row inside the section stamps its `.deleteDisabled()`
    ///   / `.moveDisabled()` refusals against: both of those questions are
    ///   asked by list row, while the section's own `ForEach` counts from 0.
    private func extractSectionRows(
        from section: SectionRowExtractor,
        context: RenderContext,
        firstRowIndex: Int
    ) -> ExtractedRows {
        let info = section.extractSectionInfo(context: context)
        let items = sectionItems(of: section, info: info, context: context, firstRowIndex: firstRowIndex)
        return extractSectionRows(info: info, items: items, context: context, firstRowIndex: firstRowIndex)
    }

    /// The rows a section's content contributes, with the actions of the
    /// `ForEach` that produced them — one walk, so the loop the actions belong
    /// to is the loop that produced the rows. The list row this section's
    /// first ITEM draws at (after its header) is set before the rows are
    /// extracted because their content boxes are built during that call and
    /// each captures the base as it is built; cleared after, so the next child
    /// (or the windowed path, which never sets it) counts from zero again. An
    /// outline's windowed rows make their boxes later, and capture no base.
    private func sectionItems(
        of section: SectionRowExtractor, info: SectionInfo, context: RenderContext, firstRowIndex: Int
    ) -> SectionContentRows<SelectionValue> {
        let restrictions = context.environment.listRowEditRestrictions
        restrictions?.rowIndexBase = firstRowIndex + (info.headerBuffer == nil ? 0 : 1)
        defer { restrictions?.rowIndexBase = 0 }
        let items: SectionContentRows<SelectionValue> = section.extractSectionContentRows(context: context)
        #if DEBUG
            // A section's rows never reach the flat `ForEach`'s windowed path,
            // which asks its ids, so a section's `ForEach` or outline is asked
            // here: a `ForEach` of `Section`s, or sections written out.
            if let rowsContent = items.rowsContent { warnIfSelectionNamesNoRow(of: rowsContent) }
        #endif
        return items
    }

    /// ``extractSectionRows(from:context:firstRowIndex:)`` once the section's
    /// parts are in hand: every row at once.
    private func extractSectionRows(
        info: SectionInfo, items: SectionContentRows<SelectionValue>, context: RenderContext, firstRowIndex: Int
    ) -> ExtractedRows {
        var rows: [EagerListRow<SelectionValue>] = []
        var editOwners: [ListRowEditOwner] = []

        // Header (non-selectable). Drawn with its actions on it, where it has
        // them, once the section's extent is known and with it whether the
        // section is in use (``sectionHeader(_:actions:span:context:)``).
        func headerRow(_ buffer: FrameBuffer) -> EagerListRow<SelectionValue> {
            let header = SelectableListRow<SelectionValue>(type: .header, buffer: buffer)
            header.content.sectionSeparator = (.top, info.separator.top, info.separator.topTint)
            return EagerListRow(header)
        }
        if let headerBuffer = info.headerBuffer { rows.append(headerRow(headerBuffer)) }
        let headerRows = rows.count

        // Content rows (selectable), extracted by `sectionItems`. Read once: an
        // outline's windowed rows make a box each time they are read whole.
        let itemRows = items.rows
        let firstItemRow = firstRowIndex + headerRows
        for row in itemRows {
            // Thread the lazy box through — don't force `.buffer` / `.badge` —
            // and the id too, where the section's walk left it to be asked.
            rows.append(EagerListRow(row))
        }
        // The line under the section's last row is the section's, not the row's.
        itemRows.last?.content.sectionSeparator = (.bottom, info.separator.bottom, info.separator.bottomTint)
        // The section's own `ForEach` owns exactly the rows it just
        // produced, and its `.onDelete` / `.onMove` offsets are indices
        // into ITS collection — element 0 is the row at `firstItemRow`.
        if let actions = items.actions,
            actions.deleteAction != nil || actions.moveAction != nil
        {
            editOwners.append(
                ListRowEditOwner(
                    actions: actions,
                    rows: firstItemRow..<(firstRowIndex + rows.count),
                    elements: items.elements))
        }

        // Footer (non-selectable)
        if let footerBuffer = info.footerBuffer {
            rows.append(EagerListRow(SelectableListRow(type: .footer, buffer: footerBuffer)))
        }

        if let actions = info.headerActions, headerRows == 1,
            let drawn = Self.sectionHeader(
                actions: actions, span: firstRowIndex..<(firstRowIndex + rows.count), context: context)
        {
            rows[0] = headerRow(drawn)
        }
        // The gap after the section is under its last line, whichever that is:
        // and its being set is what tells the list the section ends there.
        rows.last?.content.sectionSpacingBelow = info.spacingBelow

        // The section's outline opens its own rows: the list asks the section,
        // which opens nothing (``RowSource/sectionOutlines``). So do the rows
        // of an outline among its other rows (``ListedOutlines``).
        var outlines = (items.rowsContent as? any OutlineRowActivating).map { [$0] } ?? []
        if let listed = ListedOutlines.make(items.outlineRows) { outlines.append(listed) }
        return ExtractedRows(rows: rows, editOwners: editOwners, outlines: outlines)
    }

    // Owner's ruling B78-VISIBILITY: when a section's actions show.
    /// A section's header line, with its actions drawn on it while the section
    /// is in use: the focused list's cursor is on
    /// one of its rows (`span`, header to footer), the pointer is over it, or
    /// the focus is on one of the actions themselves — which is how Tab from
    /// the list reaches them and keeps them while it is there. A keyboard user
    /// reaches a section's actions by moving into the section; the mouse finds
    /// them where macOS shows them, under the pointer. Not in use, the header
    /// keeps their cells blank (``SectionInfo/headerActions``), and this is
    /// `nil`.
    static func sectionHeader(
        actions: SectionHeaderActions, span: Range<Int>, context: RenderContext
    ) -> FrameBuffer? {
        guard !context.isMeasuring, let restrictions = context.environment.listRowEditRestrictions
        else { return nil }
        restrictions.reportSectionActions(rows: span)
        let inUse = restrictions.sectionsInUse
        let holdsCursor = inUse.cursorRow.map(span.contains) ?? false
        let holdsFocus =
            context.environment.focusManager?.focusedIdentity.map(actions.identity.isAncestor(of:)) ?? false
        guard holdsCursor || holdsFocus || inUse.hoveredSectionRow == span.lowerBound else { return nil }
        return actions.draw()
    }

    // MARK: - Visible Row Calculation

    /// Determines which rows are visible, reserving a line for each
    /// scroll indicator that is actually present at the current
    /// offset.
    ///
    /// The reservation is dynamic: at the top or bottom only one
    /// indicator shows, so one more row fits than in the middle
    /// (where both show). This is what keeps the rows-plus-indicators
    /// height equal to ``contentHeight`` everywhere — eliminating the
    /// wasted blank line at the ends that used to bump the "N more
    /// below" indicator one row too high.
    /// The width the rows are laid out at. The List is greedy on width (SwiftUI
    /// parity): fill the available interior, growing past it only when a row is
    /// itself wider than the space offered. Sizing to the widest *visible* row
    /// (the old non-explicit path) made the List's box jump width as you
    /// scrolled past wider/narrower rows; filling keeps it stable.
    ///
    /// `.fixedSize(horizontal:)` instead hugs content: the widest of ALL rows
    /// (not just the visible ones — that's what keeps it stable), so the box is
    /// content-sized and constant.
    private func rowWidth(
        source: RowSource<SelectionValue>,
        visibleRows: [(index: Int, row: SelectableListRow<SelectionValue>)],
        style: any ListStyle,
        hugsBar: Bool,
        context: RenderContext
    ) -> Int {
        if context.environment.fixedSizeWidth {
            // The same question `allRowsContentWidth` answers on the measure
            // side, from the same memo; a badge's cells are outside the row
            // buffer, which is what this width sizes. With the row gutters, as
            // the hug measured it and as the fill path's interior has them: a
            // badged line fits its content to this width less the gutters and
            // the badge, so without them a badged row narrower than the widest
            // lost two cells of its title to an ellipsis it had room for.
            // And with the cells a bar beside the rows takes, as the hug
            // measured them (`hugsBar`): the composer takes the bar out of
            // this width, which left the widest row a cell short.
            let barCells = Self.cellsForBar(hugsBar, in: context.environment)
            return widestRowWidth(source: source, context: context) + listRowGutter + barCells
        }
        // Fill the interior: full available width when borderless (`.plain`),
        // minus the two border columns when bordered, and minus the style's row
        // padding, which the container puts either side of these rows.
        let maxRowWidth = visibleRows.map { $0.row.buffer.width }.max() ?? 0
        return max(maxRowWidth, context.availableWidth - style.horizontalChrome)
    }

    // MARK: - Row Rendering

    /// What this frame knows about one row that changes how it is drawn.
    ///
    /// Three booleans travelling together rather than three parameters: they
    /// are all "the state of THIS row right now", they are all read from the
    /// handler at the same moment, and both assembly paths have to ask for the
    /// same three or drift.
    private struct RowDrawState {
        let isFocused: Bool
        let isSelected: Bool
        /// The row's picture is still walking home to it, so it keeps its space
        /// and draws nothing in it — see ``ItemListHandler/returningRows``.
        let isReturningHome: Bool
        /// Where the rows report the colour they ask to be filled with
        /// (``ItemListHandler/rowBackgroundReports``).
        let reports: RowEditRestrictions?

        /// Whether the row is painted in the focus or the selection fill.
        var isHighlighted: Bool { isFocused || isSelected }

        /// The state of the row at `index` this frame, as the window's two
        /// assembly paths ask it.
        static func of(
            row index: Int, in handler: ItemListHandler<SelectionValue>, listHasFocus: Bool
        ) -> Self {
            Self(
                isFocused: handler.isCursorRow(index) && listHasFocus, isSelected: handler.isSelected(at: index),
                isReturningHome: handler.returningRows.contains(index), reports: handler.rowBackgroundReports)
        }

        // Q18 (a), owner, 2026-12-13: the list paints the colour, under its highlights.
        /// The colour `row`, list row `index`, asks to be filled with by
        /// `.listRowBackground(_:)`, which it reports as it renders, so it is
        /// rendered first: it draws no fill of its own
        /// (`ListRowBackgroundReporter`).
        @MainActor
        func tint(of row: SelectableListRow<SelectionValue>, at index: Int) -> Color? {
            guard let reports else { return nil }
            _ = row.buffer
            return reports.rowBackgrounds[index]
        }
    }

    // Decisions A-D6L-2: the hairline next to a highlight is a look call left to the owner.
    /// The hairline `row`, just drawn, leaves along the top of the row drawn
    /// after it: its separator, where that is a hairline and the terminal
    /// draws one. None from a row painted in the focus or selection fill, nor
    /// into one (at the call): a line across a highlight reads as a seam in
    /// it. Whether macOS draws one there is unmeasured, so this is TUI's own
    /// choice. None at ``ColorDepth/noColor``
    /// either: the line would be a picture in the border's colour.
    private static func hairline(
        below row: SelectableListRow<SelectionValue>, isHighlighted: Bool
    ) -> ListRowSeparatorLine? {
        guard KittyGraphics.isHairlineSupported, ColorDepth.current > .noColor, !isHighlighted,
            let line = row.content.separatorLine, line.isHairline
        else { return nil }
        return line
    }

    /// A row's `lines` with the first one's cells marked for `hairline`, the
    /// separator of the row above (`HairlineMarker`): across the content the
    /// rule would have run across, for the writer to place the line on.
    private static func marking(
        _ lines: [String], for hairline: ListRowSeparatorLine?, rowWidth: Int, palette: any Palette,
        surface: Color
    ) -> [String] {
        guard let hairline, !lines.isEmpty else { return lines }
        var marked = lines
        marked[0] = hairline.markingHairline(
            on: lines[0], offset: listRowGutter / 2, width: max(0, rowWidth - listRowGutter), palette: palette,
            surface: surface)
        return marked
    }

    /// The background `row`, list row `index`, is drawn on: its own, where it
    /// names one (the reorder slot), else the one its type, its state and its
    /// colour ask for.
    private func background(
        of row: SelectableListRow<SelectionValue>, at index: Int, state: RowDrawState, contentRowIndex: Int,
        style: any ListStyle, context: RenderContext, palette: any Palette
    ) -> RowBackground {
        guard case .none = row.backgroundOverride else { return row.backgroundOverride }
        return rowBackground(
            rowType: row.type, isFocused: state.isFocused, isSelected: state.isSelected,
            tint: state.tint(of: row, at: index),
            contentRowIndex: contentRowIndex, style: style, context: context, palette: palette)
    }

    /// The line `offset` lines into `row`'s lines on the list's own ground,
    /// with the width of what it draws: the separator's rule first, where it
    /// takes a line, then the blank gap before the next row
    /// (`listRowSpacing(_:)`, `listSectionSpacing(_:)`).
    ///
    /// On the list's own ground, whatever the row's fill: a separator and a gap
    /// are between rows, not part of one. Painted in the row's fill, a selected
    /// or focused row's highlight ran on over the rule under it, and read as a
    /// row a line taller than its content.
    private func groundLine(
        _ offset: Int, of row: SelectableListRow<SelectionValue>, rowWidth: Int, context: RenderContext
    ) -> (line: String, width: Int) {
        guard offset == 0, let separator = row.content.separatorLine, separator.takesRow else {
            return (renderPlainLine(line: "", lineLength: 0, rowWidth: rowWidth, backgroundColor: nil, gutter: " "), 0)
        }
        let rule = separator.drawn(
            width: max(0, rowWidth - listRowGutter), palette: context.environment.palette,
            surface: context.environment.enclosingSurface)
        let line = renderPlainLine(
            line: rule, lineLength: rule.strippedLength, rowWidth: rowWidth, backgroundColor: nil, gutter: " ")
        return (line, rule.strippedLength)
    }

    private func renderRow(
        row: SelectableListRow<SelectionValue>,
        at rowIndex: Int,
        state: RowDrawState,
        rowWidth: Int,
        contentRowIndex: Int,
        style: any ListStyle,
        context: RenderContext,
        palette: any Palette,
        hairlineAbove: ListRowSeparatorLine? = nil,
        redraw: RedrawForecast = .none
    ) -> RenderedRow {
        let background = background(
            of: row, at: rowIndex, state: state, contentRowIndex: contentRowIndex, style: style, context: context, palette: palette)

        // The mark for the one-cell gutter every row already reserves — the
        // same answer the `Table` puts in its own, from the same place, because
        // an empty gutter beside a filled one was the whole of the
        // inconsistency. On the FIRST line only, as the badge is: a tall row is
        // one entry in the list, and one entry earns one mark.
        let indicator =
            row.isSelectable
            ? RowSelectionIndicator.forRow(
                isFocused: state.isFocused, isSelected: state.isSelected,
                context: context, palette: palette)
            : RowSelectionIndicator(glyph: " ", color: palette.foregroundTertiary)
        let gutter =
            indicator.isBlank
            ? " " : ANSIRenderer.colorize(indicator.glyph, foreground: indicator.color.opaqueSpelling)

        // Check for badge on the row (only for content rows, on first line only)
        let (badge, badgeInk) = drawnBadge(of: row, context: context, palette: palette)
        // Where its glyphs land, worked out once: the claim below and the bytes in
        // `renderLineWithBadge` have to name the same cells, and a badge is the one
        // text a list row draws ITSELF rather than taking from its content buffer.
        let badgeColumns =
            if let badge, !badgeInk.isOpaque {
                badgePlacement(line: row.buffer.lines.first ?? "", badge: badge, rowWidth: rowWidth, gutterCells: 1)
                    .columns
            } else {
                0..<0
            }

        /// The mark, the badge and the fill this row owes, per line (``rowClaims(over:lines:rowWidth:indicator:badgeColumns:badgeInk:)``).
        /// Over every line but a separator's and the gap's after it, which are
        /// drawn on the list's own ground (below).
        func claims(over backgroundColor: Color?) -> [OpacityRegion] {
            Self.rowClaims(
                over: backgroundColor, lines: row.buffer.lines.count - row.content.groundLines,
                rowWidth: rowWidth, indicator: indicator, badgeColumns: badgeColumns, badgeInk: badgeInk)
        }

        // Opacity as composition §96.1: a list row's own fill.
        /// The row's content, with its fades spent against the fill the row paints
        /// under it: once for a still fill, per colour for a breath.
        let content = ListRowContent(row.buffer, background: background, palette: palette)

        /// The widest content line laid in this row, read as the lines are made:
        /// where it leaves the gutter and a cell of padding, every line is the
        /// row's width exactly (``RenderedRow/lineWidth``).
        var widestContent = 0

        /// Where the lines on the list's own ground start: the separator's
        /// rule, if it takes one, then the gap before the next row.
        let groundStart = row.buffer.lines.count - row.content.groundLines

        /// The row's lines over a given background — the ONE description of what
        /// this row looks like, called once for the frame on screen and once per
        /// point of a pulse for the runs that replay it.
        func lines(over backgroundColor: Color?) -> [String] {
            let drawn = content.lines(over: backgroundColor).enumerated().map { lineIndex, line in
                if lineIndex >= groundStart {
                    let ground = groundLine(lineIndex - groundStart, of: row, rowWidth: rowWidth, context: context)
                    widestContent = max(widestContent, ground.width)
                    return ground.line
                }
                if let badge, lineIndex == 0 {
                    return renderLineWithBadge(
                        line: line, badge: badge, rowWidth: rowWidth, backgroundColor: backgroundColor,
                        ink: badgeInk, gutter: gutter, bold: context.environment.legibilityWeight.drawsPlainBold)
                } else {
                    // Its width from the content's buffer, which mostly knows it:
                    // `line` is that buffer's row, or the same cells spent on a fill.
                    let lineLength = row.buffer.knownWidth(ofRow: lineIndex, line: line)
                    widestContent = max(widestContent, lineLength)
                    return renderPlainLine(
                        line: line, lineLength: lineLength, rowWidth: rowWidth, backgroundColor: backgroundColor,
                        gutter: lineIndex == 0 ? gutter : " ")
                }
            }
            // The hairline of the row above, along this row's top — here, in
            // the one description of the row, so every point of a pulse
            // carries the mark the frame on screen does; a drag's copy is
            // drawn from the row's own buffer and carries none.
            return Self.marking(drawn, for: hairlineAbove, rowWidth: rowWidth, palette: palette, surface: context.environment.enclosingSurface)
        }

        // Opacity as composition §69.4: where a dropped run degrades.
        /// The row content's own runs, moved past the leading pad this renderer
        /// adds, as far as the row keeps the cells they were drawn over:
        ///
        /// - **Short of the row's width.** A run that would extend beyond the cells
        ///   the row occupies paints over the scrollbar or the border.
        /// - **Short of the badge, on a badged line**, whose content is truncated to
        ///   make room — after which a column no longer means what the child said
        ///   it meant.
        ///
        /// What is cut off is dropped, and a dropped run is a FROZEN animation: a
        /// producer that leaves a run behind stops asking to be re-rendered. What it
        /// said about ALPHA is left behind.
        ///
        /// The badged line is fitted only for a row with a run on it: the fit is a
        /// second derivation beside the one the line is drawn through, and nearly no
        /// badged row carries a run.
        let carried = Self.carriedChildRuns(
            of: content.drawn, rowWidth: rowWidth,
            badgedLine: badge.map { badge in
                { badgedLineFit(content.drawn.lines.first ?? "", badge: badge, rowWidth: rowWidth) }
            })
        let childRuns = carried.runs
        // A run cut short of an ellipsis its frames move asks for a render at each of
        // its steps, which draws the ellipsis where that frame puts it. Under a token of
        // the row's own: the context is the list's, and a wake is kept per token, so one
        // token for the list kept only the last row's steps, and a row stepping apart
        // from it held its ellipsis between them.
        if !carried.stepping.isEmpty {
            context.requestWake(
                token: "list-truncated-run-\(context.identity.path)-\(rowIndex)",
                forNextStepOf: carried.stepping.map { ($0.clock, $0.frameTicks) })
        }
        let droppedRunClaims = cutToBadgedContent(
            carried.droppedClaims, of: row, badge: badge, rowWidth: rowWidth)

        // A row whose picture is still walking back to it keeps its space and
        // draws nothing in it — see ``ItemListHandler/returningRows``. Blanked
        // from the FINISHED lines rather than short-circuited above, so the
        // blank is exactly as wide as the row it stands in for, gutter and
        // badge column included, whatever this renderer did to get there.
        // Nothing animates: a run would paint over the blank on its next tick.
        guard !state.isReturningHome else {
            return RenderedRow(
                lines: lines(over: nil).map { String.spaces($0.strippedLength) },
                pulseFrames: nil, childRuns: [])
        }
        // Two equal ends are a still row, however many frames the cycle has — see
        // `RowBackground.pulseColors`.
        guard let paints = background.framePaints, let timing = background.pulseTiming else {
            let fill = background.claimableFill
            // A reversal states its own pair and closes itself, so its lines are painted
            // rather than handed a colour to persist under their resets; everything else
            // takes the colour (``RowBackground/stillLines(_:)``).
            return spentOnReversal(
                RenderedRow(
                    lines: background.stillLines { lines(over: $0) },
                    pulseFrames: nil, childRuns: Self.grounding(childRuns, on: background),
                    claims: Self.cuttingTranslucentFill(claims(over: fill), fill: fill, rowWidth: rowWidth) { lines(over: nil) },
                    // After the lines, which set the widest; a badged line is laid out apart.
                    contentClaims: content.claims(leaving: droppedRunClaims),
                    lineWidth: badge == nil && widestContent <= rowWidth - 2 ? rowWidth : nil),
                of: background, row: row, badge: badge, rowWidth: rowWidth, palette: palette)
        }
        // A breathing row repaints its WHOLE line every tick, so a narrower run
        // on the same line would be overwritten by it — two animations claiming
        // one cell, and the wider one wins. The row's own runs are dropped for
        // the duration, which is the cursor row only.
        //
        // And then something has to move them, because a producer that left a
        // run behind is no longer asking to be re-rendered — that is the whole
        // point of leaving one. So the list takes over the asking on the
        // dropped runs' behalf: one render at the soonest of their next steps,
        // each on the clock it would have advanced on, and the frame that render
        // produces asks for the step after. A spinner on the cursor row costs a
        // render per step it takes, and only while the cursor is on its row.
        //
        // It used to ask for a 20 Hz grid instead: a whole-screen render twenty
        // times a second for a 7-tick spinner that changes under nine times, on a phase
        // anchored at whichever frame first asked rather than at the run's steps.
        context.requestWake(
            token: "list-dropped-run-\(context.identity.path)",
            forNextStepOf: childRuns.map { ($0.clock, $0.frameTicks) })
        let step = background.stepNow % max(1, paints.count)
        /// One frame of the breath, over its fill, or reversed (a 16-colour breath's
        /// other end, or without colour, by weight) with the content's fades spent
        /// against it.
        func frame(_ paint: RowBackground.Paint) -> [String] {
            spentOnReversedFrame(
                paint.lines { lines(over: $0) }, of: paint, row: row, badge: badge, rowWidth: rowWidth,
                palette: palette)
        }
        // A list drawn again before the breath next steps would never have one of
        // its runs replayed: that render draws the row afresh, at whatever step the
        // breath has reached by then (`RedrawForecast`). So only the frame on screen
        // is built, and the row is that frame with no run — the lines and the claims
        // exactly as the breathing row's. A row with a live preview in it draws its
        // list every tick, and the breath's other fifteen frames, each its lines
        // rebuilt and its content's fades spent again, were a tenth of such a list's
        // frame (`app-shapes/timeline-list`).
        //
        // Not for a row whose content animates — a spinner, any run of its own, kept
        // or cut short of an ellipsis. Its runs are dropped under the breath, and the
        // breath's run is what carries their line between renders. And the wake the
        // row asks for them would satisfy the forecast by itself, so the row would
        // leave no run at all on the strength of its own spinner's steps rather than
        // of anything else drawing the list. Such a row builds its breath whole, as
        // it did before the forecast.
        if !paints.isEmpty, childRuns.isEmpty, carried.stepping.isEmpty,
            redraw.outruns(nextStepOf: [(timing.clock, timing.frameTicks)], in: context)
        {
            return RenderedRow(
                lines: frame(paints[step]), pulseFrames: nil, claims: claims(over: nil),
                contentClaims: content.claims(leaving: droppedRunClaims))
        }
        // Each paint drawn once (``drawingEachPaintOnce(_:_:)``). Transposed to
        // line-major below, because that is how the runs are asked for: one run per
        // LINE, carrying that line at every point of the cycle.
        let perStep = Self.drawingEachPaintOnce(paints, frame)
        // A breathing fill claims nothing and needs to: `accentFillPulse` spends a
        // translucent tint's alpha against the page at both ends (§29), so every
        // frame states a concrete colour. The MARK still claims — it is drawn into
        // the line the run replaces, and `resolvingOpacity` re-blends a covered run's
        // frames through the claim.
        //
        // And the runs it drops leave what they said about alpha, as a run dropped on
        // geometry does (§69.4). A run stating its alpha per frame — a
        // `.border(AnimatedColor)` at several alphas — is the only statement about its
        // cells, and these lines are its drawn frame at the opaque spelling: without
        // this the cursor row's border drew at full strength while every other row's
        // faded.
        return RenderedRow(
            lines: perStep[step],
            pulseFrames: (0..<row.buffer.lines.count).map { line in perStep.map { $0[line] } },
            pulseTiming: timing,
            claims: claims(over: nil),
            contentClaims: content.claims(leaving: droppedRunClaims + childRuns.flatMap(\.leftBehind)))
    }

    /// `frame` of each of a breath's `paints`, in cycle order, drawn once a paint.
    ///
    /// A breath comes back down through the colours it went up through, so about
    /// half its frames repeat one before them; every step showing a paint shares the
    /// lines drawn for it, as the content's fades are spent once a colour
    /// (`ListRowContent`). A pulse between ends a 256-colour terminal rounds together
    /// repeats more.
    private static func drawingEachPaintOnce(
        _ paints: [RowBackground.Paint], _ frame: (RowBackground.Paint) -> [String]
    ) -> [[String]] {
        var drawn: [(paint: RowBackground.Paint, lines: [String])] = []
        return paints.map { paint in
            if let known = drawn.first(where: { $0.paint == paint }) { return known.lines }
            let lines = frame(paint)
            drawn.append((paint, lines))
            return lines
        }
    }

    /// A row's rendered lines, plus — when its background breathes — every frame
    /// of each line, ready to become an ``AnimatedCellRun`` once the caller
    /// knows where on screen the line ended up.
    private struct RenderedRow {
        let lines: [String]
        /// `pulseFrames[line][step]`, or `nil` for a row that does not animate.
        let pulseFrames: [[String]]?
        /// The frame duration and clock `pulseFrames` step on: the cycle's, carried
        /// to where the runs are built rather than assumed there.
        var pulseTiming: IndicatorCycleTiming?
        /// Runs the row's OWN content left behind — a spinner, a blinking
        /// cursor, a pulsing badge — with `line` an index into ``lines`` and `x`
        /// already past the row's leading pad. Empty for the overwhelming
        /// majority of rows.
        var childRuns: [RowRun] = []

        /// What the LIST itself painted on these lines and owes a blend for: the
        /// selection mark, and a still background. `offsetY` indexes ``lines``.
        ///
        /// Not the row's content — that is a child buffer with its own regions, which
        /// the attach already carries up (``contentClaims``). These are the two things the list
        /// draws around it, from the same derivation `Table` calls.
        var claims: [OpacityRegion] = []

        // Opacity as composition §69.4: where a dropped run degrades.
        /// What the row's CONTENT owes in opacity, in the ROW BUFFER's coordinates,
        /// where that is not simply its buffer's own regions — `nil` for nearly every
        /// row, which is exactly those. Attached in their place: today, the buffer's
        /// own followed by what its child runs said about ALPHA for the ones this row
        /// kept the lines of and dropped, the order the resolver needs.
        var contentClaims: [OpacityRegion]?

        /// The visible width of every line in ``lines`` and every frame of
        /// ``pulseFrames``, where the row knows them all to be one — so the list
        /// need not measure each again to fit it to its column — or `nil`.
        var lineWidth: Int?
    }

    // A run that did not fit was dropped whole until 2026-09-26.
    // Opacity as composition §69.4: where a dropped run degrades.
    /// One animated run positioned within the lines being assembled: `y` is the
    /// index of the line it sits on, and everything else is what the run will
    /// carry once that line's final position is known.
    ///
    /// Both kinds of run travel as this — a whole-line pulse (`x == 0`, `width`
    /// the row's width) and a row's own narrow run — because every clip, the
    /// reorder overrun and the overscroll slide all key on `y` alone. One
    /// pipeline rather than two that have to be kept in step.
    /// A child buffer's runs as this row can carry them, and what the parts it cannot
    /// leave behind.
    ///
    /// A run is dropped for two different reasons and they want different answers. Not
    /// ANIMATING is the same filter `RenderLoop` applies before keeping a frame's runs:
    /// a still run holds the animation clock open forever to repaint a picture that
    /// cannot change, and it has nothing to leave. Not FITTING is geometry — past the
    /// row's width, or past what a badged row's first line keeps of the content — and
    /// there the run is CUT to the cells that fit, as a clipping container cuts one: the
    /// columns it keeps mean what the child said they meant. Dropped whole, a spinner
    /// on a badged row would freeze at the glyph it was drawn with,
    /// since a producer that leaves a run stops asking to be rendered.
    ///
    /// The row's lines are carried through where the cut-off cells' runs are not, so a
    /// run stating its alpha per frame would take the only statement about those cells
    /// with it, and they would render at full strength. That part degrades to what a
    /// static claim would have said: right at the frame the render drew, frozen
    /// after. A badged line's regions leave here whole, and `renderRow` cuts them to the
    /// content the badge kept, being the only one that knows where that ends.
    ///
    /// A truncated badged line ends in an ellipsis the child never drew, in the state
    /// its cut leaves open, after the trailing blanks the cut drops. A run whose cells
    /// are at the cut can move it from frame to frame: its ink, where the cut falls
    /// inside the run, and its column, where a frame leaves a blank there. So each run
    /// that reaches the cut is asked what each of its frames makes of the ellipsis, the
    /// line cut as the row cuts it with that frame in it
    /// (``BadgedLineFit/ellipsis(following:)``). Where the ellipsis only changes its
    /// state, the run is carried over it too, each frame ending in its own; cut short
    /// of it, the run moved and the ellipsis kept the drawn frame's ink. Where it
    /// changes its column, no run can draw it, and the run is cut short of the
    /// leftmost and asks for a render at each of its steps (`stepping`), which draws
    /// the ellipsis where that frame puts it.
    ///
    /// - Parameter badgedLine: How a badged first line is fitted, asked for the first
    ///   time a run sits on it; `nil` for a row with no badge.
    private static func carriedChildRuns(
        of buffer: FrameBuffer, rowWidth: Int, badgedLine: (() -> BadgedLineFit)?
    ) -> (runs: [RowRun], droppedClaims: [OpacityRegion], stepping: [AnimatedCellRun]) {
        var runs: [RowRun] = []
        var droppedClaims: [OpacityRegion] = []
        var stepping: [AnimatedCellRun] = []
        // Fitted the first time a run sits on the badged line, and only then.
        var fitted: BadgedLineFit?
        for run in buffer.animatedCells where run.offsetY < buffer.lines.count {
            guard run.isAnimating else { continue }
            // Short of the row's edge past its one-cell gutter, and on a badged line
            // short of what the badge keeps.
            var fits = max(0, rowWidth - 1)
            var carried = run
            if run.offsetY == 0, let badgedLine {
                let line = fitted ?? badgedLine()
                fitted = line
                fits = min(fits, line.kept)
                switch line.ellipsis(following: run) {
                case .still:
                    break
                case .restyled(let frames, let ellipsis):
                    // Over the ellipsis too, each frame ending in its own.
                    if let upTo = run.clipped(toColumns: 0..<(ellipsis + 1)) {
                        fits = ellipsis + 1
                        carried = upTo.replacingFrames(frames, alpha: upTo.alpha)
                    }
                case .moved(let leftmost):
                    fits = min(fits, leftmost)
                    stepping.append(run)
                }
            }
            let end = run.offsetX + run.width
            guard run.width > 0, end > fits else {
                if run.width > 0 { runs.append(.placed(carried, pastTheGutter: 1)) }
                continue
            }
            // The part that fits, where it still animates; what is cut off leaves what
            // it said about its cells' alpha. A run with no part that fits leaves it all.
            let kept = carried.clipped(toColumns: 0..<fits).flatMap { $0.isAnimating ? $0 : nil }
            if let kept { runs.append(.placed(kept, pastTheGutter: 1)) }
            if let cutOff = kept == nil ? run : run.clipped(toColumns: fits..<end), let alpha = cutOff.alpha {
                droppedClaims += alpha.drawnRegions(forRunAt: cutOff.offsetX, offsetY: cutOff.offsetY)
            }
        }
        return (runs, droppedClaims, stepping)
    }

    /// A badged first line as the row fits it beside the badge (`badgePlacement`), for
    /// the runs on it.
    private struct BadgedLineFit {
        /// The content's line, as the row draws it.
        let line: String
        /// The line fitted beside the badge: truncated to `budget`, or as it is.
        let fitted: String
        /// The width a line too wide for the row is truncated to: the columns it keeps
        /// before the ellipsis, and the ellipsis.
        let budget: Int

        /// What a run's frames make of the ellipsis a truncated line ends in.
        enum Ellipsis {
            /// Nothing: every frame leaves it where and as the line draws it.
            case still
            /// Its state, in the column `ellipsis`: each frame of the run, from its first
            /// cell up to and including the ellipsis, as the line is cut with it in.
            case restyled(frames: [String], ellipsis: Int)
            /// Its column: a frame ends on a blank the cut drops, and the ellipsis moves
            /// left over it, as far as `leftmost`.
            case moved(leftmost: Int)
        }

        /// The column of the ellipsis a truncated line ends in, or `nil` where the line
        /// fits whole.
        var ellipsis: Int? { fitted == line ? nil : max(0, fitted.strippedLength - 1) }

        /// How many of the line's columns keep the cells the child drew there: the
        /// content fitted, short of the ellipsis, which the child never drew.
        var kept: Int { ellipsis ?? fitted.strippedLength }

        /// What `run`'s frames make of the ellipsis. Asked only of a run at the cut: one
        /// that ends before the ellipsis the line draws has a cell of the line's own
        /// after it, which no frame moves, and one that starts past the ellipsis's
        /// column has nothing of its own kept. One that starts IN that column has none
        /// of its cells kept, but the cut keeps every escape before the cell it stops
        /// at, the frame's opening one among them, and the ellipsis is drawn in the
        /// state they leave: taken for a run the cut leaves alone, it was dropped, and
        /// the ellipsis held the drawn frame's colour while a render gave it each
        /// frame's.
        ///
        /// A run the cut falls inside is cut as the line is, with each frame in it —
        /// verbatim, since the cut is inside the frame's own bytes — and its frames say
        /// the ellipsis's state, or its column where one leaves a blank at the cut. A
        /// run that ENDS inside what the cut keeps moves the ellipsis only where a frame
        /// ends on a blank with nothing after it, which the cut drops with whatever
        /// blanks the line has before it; how far depends on bytes past the frame that
        /// a splice of it restates, so every such run is taken to move it. A frame that
        /// ends in an escape after its blank — every styled one, closed by its reset —
        /// keeps the blank: the cut keeps the escape, and the escape shields it.
        func ellipsis(following run: AnimatedCellRun) -> Ellipsis {
            let end = run.offsetX + run.width
            guard let ellipsis, run.offsetX < budget, end >= ellipsis else { return .still }
            guard end > budget - 1 else {
                return run.frames.contains { $0.last == " " } ? .moved(leftmost: run.offsetX) : .still
            }
            var cuts: [String] = []
            cuts.reserveCapacity(run.frames.count)
            var leftmost = ellipsis
            for frame in run.frames {
                let cut = FrameBuffer.splicing(frame, into: line, atColumn: run.offsetX).truncatedToWidth(max(1, budget))
                leftmost = min(leftmost, max(0, cut.strippedLength - 1))
                cuts.append(cut)
            }
            guard leftmost == ellipsis, cuts.allSatisfy({ $0.strippedLength == ellipsis + 1 }) else {
                return .moved(leftmost: leftmost)
            }
            let cells = ellipsis + 1 - run.offsetX
            return .restyled(
                frames: cuts.map { $0.ansiAwareSlice(visibleStart: run.offsetX, visibleCount: cells) },
                ellipsis: ellipsis)
        }
    }

    // Decisions B72: the badge's prominence, as measured.
    /// The badge `row` draws on its first line, in its capsule (``ListBadgeCapsule``),
    /// and the ink its text is drawn in — `nil` for a row with none to show (only a
    /// content row draws one). Both by the prominence written around the row's own
    /// `.badge(_:)`, else the one in the list's environment — the environment the
    /// badge is written in, as measured: the claim and the bytes both
    /// draw in it.
    private func drawnBadge(
        of row: SelectableListRow<SelectionValue>, context: RenderContext, palette: any Palette
    ) -> (badge: DrawnBadge?, ink: Color) {
        guard let value = row.badge, !value.isHidden, row.isSelectable else {
            return (nil, context.environment.badgeProminence.badgeInk(in: palette))
        }
        let prominence = row.badgeProminence ?? context.environment.badgeProminence
        let capsule = ListBadgeCapsule(prominence: prominence, environment: context.environment)
        return (
            DrawnBadge(
                value: value.spelled(as: context.textSpelling, keepingEscapes: context.environment.textKeepsEscapeSequences), capsule: capsule,
                isIncreased: prominence == .increased),
            capsule.textInk(prominence.badgeInk(in: palette))
        )
    }

    /// How a badged first line, `line`, is fitted beside `badge`, for its runs: by the
    /// derivation the line is drawn through (`badgePlacement`).
    private func badgedLineFit(_ line: String, badge: DrawnBadge, rowWidth: Int) -> BadgedLineFit {
        let placement = badgePlacement(line: line, badge: badge, rowWidth: rowWidth, gutterCells: 1)
        return BadgedLineFit(line: line, fitted: placement.fitted, budget: placement.budget)
    }

    // The hole in the cursor row: `Opacity as composition.md` §86.1.
    /// `rendered` — a still row, drawn — with its content's fades spent against the
    /// row's REVERSAL where the row reverses (`FrameBuffer.resolvingOpacity(onReversal:
    /// palette:)`), over the finished lines and the runs grounded on them, and so
    /// claiming nothing more for its content; any other row as it is.
    ///
    /// The reversal is behind every fade inside the row, and it is spent after the
    /// row is drawn because the row restates its reversal after every reset of every
    /// line it paints: spent before the painting, the row would reverse the spent
    /// cells a second time. Carried up past it instead, a label faded below one half
    /// met the reversal's field at the root as its own and lost it to the page — a
    /// hole in the cursor row.
    private func spentOnReversal(
        _ rendered: RenderedRow, of background: RowBackground, row: SelectableListRow<SelectionValue>,
        badge: DrawnBadge?, rowWidth: Int, palette: any Palette
    ) -> RenderedRow {
        // The content's claims as the attach would carry them: its own, then what its
        // dropped runs left. Asked first, so a reversed row with nothing fading in it —
        // nearly every one — builds nothing.
        let claims = rendered.contentClaims ?? row.buffer.opacityRegions
        guard case .reversed(let ink, _) = background,
            FrameBuffer.fadesOnWhatIsBehind(claims, runAlphas: rendered.childRuns.lazy.map { $0.alpha })
        else { return rendered }
        // Past the gutter every row line opens with.
        var painted = FrameBuffer(lines: rendered.lines)
        painted.opacityRegions = cutToBadgedContent(claims, of: row, badge: badge, rowWidth: rowWidth)
            .map { $0.shifted(byX: 1, y: 0) }
        painted.animatedCells = rendered.childRuns.map { $0.cellRun }
        let spent = painted.resolvingOpacity(onReversal: ink.opaqueSpelling, palette: palette)
        return RenderedRow(
            lines: spent.lines, pulseFrames: nil, childRuns: spent.animatedCells.map { .placed($0) },
            claims: rendered.claims, contentClaims: [])
    }

    /// `drawn`, a frame of a breathing row, with the content's fades spent against it
    /// where it is reversed, as ``spentOnReversal(_:of:row:badge:rowWidth:palette:)``
    /// spends a still reversal's; a filled frame as it is, the content having spent
    /// its fades over the fill itself.
    ///
    /// The row's OWN claims, not the content's: the content spent its fades against
    /// the fill of the frame drawn now and kept none, and a reversed frame drops the
    /// colours they were spent into anyway — the claims are all it needs.
    private func spentOnReversedFrame(
        _ drawn: [String], of paint: RowBackground.Paint, row: SelectableListRow<SelectionValue>, badge: DrawnBadge?,
        rowWidth: Int, palette: any Palette
    ) -> [String] {
        guard case .reversed(let ink, _, _) = paint else { return drawn }
        let claims = row.buffer.opacityRegions
        guard FrameBuffer.fadesOnWhatIsBehind(claims, runAlphas: []) else { return drawn }
        var painted = FrameBuffer(lines: drawn)
        painted.opacityRegions = cutToBadgedContent(claims, of: row, badge: badge, rowWidth: rowWidth)
            .map { $0.shifted(byX: 1, y: 0) }
        return painted.resolvingOpacity(onReversal: ink.opaqueSpelling, palette: palette).lines
    }

    /// The mark, the badge and the fill a row of `lines` lines owes, per line, from the
    /// one derivation `Table` also calls. `badgeColumns` is the BADGE's columns and
    /// nothing else: the rest of a list row's content is a child buffer that claims for
    /// itself, and the attach carries those up (`PopulatedRenderState.contentClaims`).
    /// `badgeInk` is what the badge is drawn in (``BadgeProminence``).
    private static func rowClaims(
        over backgroundColor: Color?, lines: Int, rowWidth: Int, indicator: RowSelectionIndicator,
        badgeColumns: Range<Int>, badgeInk: Color
    ) -> [OpacityRegion] {
        // Asked before the walk, so a row with nothing translucent — every row of
        // nearly every list — allocates nothing at all. The `flatMap` below built
        // an empty array per row per frame without this, which `megalist` is
        // precisely the shape to notice.
        guard (!indicator.isBlank && !indicator.color.isOpaque)
            || backgroundColor?.isOpaque == false
            || !badgeColumns.isEmpty
        else { return [] }
        return (0..<lines).flatMap { line -> [OpacityRegion] in
            // Named and typed one at a time, not written inline as arguments.
            // Inline, three ternaries whose arms are `0..<0` and `nil` left
            // Swift 6.2's type checker to solve them together, and it gave up
            // ("unable to type-check this expression in reasonable time"). 6.3
            // manages it, but the package has to build on 6.2.
            let isFirst = line == 0
            let cells: Range<Int> = isFirst ? badgeColumns : 0..<0
            let ink: Color? = isFirst && !badgeColumns.isEmpty ? badgeInk : nil
            let mark: Color? = isFirst && !indicator.isBlank ? indicator.color : nil
            return SelectableRowClaims.claims(
                line: line, width: rowWidth, cells: cells, ink: ink, mark: mark,
                fill: backgroundColor)
        }
    }

    // `Opacity as composition.md` §105.
    /// `claims` — a still row's own, from ``SelectableRowClaims`` — with those it owes
    /// for a TRANSLUCENT `fill` said of the fill alone, cell by cell, over the row's
    /// lines as it paints them (`unpainted`, asked only for such a fill): the fill the
    /// cell shows where the row leaves it the field, beneath the content's own field
    /// where it states one. One claim over both, the
    /// row's fill — attached before its content's claims — gave a label faded in the
    /// row its own layer, full strength, and faded a field the content stated.
    private static func cuttingTranslucentFill(
        _ claims: [OpacityRegion], fill: Color?, rowWidth: Int, unpainted: () -> [String]
    ) -> [OpacityRegion] {
        guard let fill, !fill.isOpaque else { return claims }
        let lines = unpainted()
        // The fill's own, as the one derivation made them among the rest.
        let fills = lines.indices.flatMap { line in
            SelectableRowClaims.claims(line: line, width: rowWidth, cells: 0..<0, ink: nil, mark: nil, fill: fill)
        }
        return claims.filter { !fills.contains($0) }
            + FrameBuffer(lines: lines).claimingPainterField(
                fills, spelled: ANSIRenderer.backgroundCode(for: fill.opaqueSpelling))
    }

    /// `runs`, the row's own content's, with their grounds painted as a still row
    /// painted the line under them.
    ///
    /// The row's fill is under those runs' cells too, wherever their frames leave a
    /// cell bare, and a replay has no line to read it off (``AnimatedCellRun/ground``).
    /// ``RowBackground/painting(_:)`` is ``RowBackground/stillLines(_:)``'s own paint,
    /// less the closing reset `terminatedBackground` adds after the last cell; a row
    /// with no background paints nothing, and its runs keep what they had.
    @MainActor
    private static func grounding(_ runs: [RowRun], on background: RowBackground) -> [RowRun] {
        if case .none = background { return runs }
        return runs.map { run in run.paintingGround { background.painting($0) } }
    }

    private struct RowRun {
        var y: Int
        var x: Int
        var width: Int
        var frames: [String]
        /// The rate the run asked for, and the clock it asked on.
        ///
        /// Carried rather than assumed. Rebuilding a child's run with the
        /// defaults silently retimed it: a spinner that asks for more than 0.05 s
        /// a frame (`.dots` then asked for 0.110 s) got the clock's own 0.05 s, so
        /// a spinner inside a List ran 2.2x too fast — and looked, in a
        /// screenshot, exactly right.
        var frameTicks: Int
        var clock: AnimationClock

        /// What the run's cells owe per frame, carried for the same reason
        /// `frameTicks` is: rebuilding a child's run without it silently drops the
        /// alpha, so a `TextField`'s caret over a faded well inside a List row would
        /// render at full strength while the same field outside one did not.
        var alpha: AnimatedRunAlpha?

        /// What the row's content painted beneath the run's cells, carried for the
        /// reason `alpha` is — and then painted with the row's own fill, which
        /// is beneath them too (``AnimatedCellRun/ground``).
        var ground: String?

        /// The same, under a cell whose frame states the terminal's own field
        /// (``AnimatedCellRun/groundUnderStatedDefault``).
        var groundUnderStatedDefault: String?

        /// `run`, placed as the row's lines have it — `pastTheGutter` columns right of
        /// where its own buffer has it.
        static func placed(_ run: AnimatedCellRun, pastTheGutter gutter: Int = 0) -> Self {
            Self(
                y: run.offsetY, x: gutter + run.offsetX, width: run.width, frames: run.frames,
                frameTicks: run.frameTicks, clock: run.clock, alpha: run.alpha, ground: run.ground,
                groundUnderStatedDefault: run.groundUnderStatedDefault)
        }

        /// This run as a buffer carries it, for a pass over the row's own lines.
        var cellRun: AnimatedCellRun {
            var run = AnimatedCellRun(
                offsetX: x, offsetY: y, width: width, frames: frames, frameTicks: frameTicks, clock: clock,
                alpha: alpha)
            run.ground = ground
            run.groundUnderStatedDefault = groundUnderStatedDefault
            return run
        }

        /// The same run with both records painted by `paint`, as the row painted
        /// the line under it.
        func paintingGround(_ paint: (String) -> String) -> Self {
            var copy = self
            (copy.ground, copy.groundUnderStatedDefault) = AnimatedCellRun.painted(
                (ground, groundUnderStatedDefault), width: width, by: paint)
            return copy
        }

        /// What this run said about ALPHA at its drawn frame, in the ROW BUFFER's
        /// coordinates — for a run the row carried this far and then drops. `x` counts
        /// the one-cell selection gutter `carriedChildRuns` moves every run past; the
        /// content's own regions do not.
        var leftBehind: [OpacityRegion] {
            alpha?.drawnRegions(forRunAt: x - 1, offsetY: y) ?? []
        }

        /// The same run on line `y`. Every clip and slide moves runs vertically
        /// and nothing else, so this is the only motion any of them needs.
        func moved(to y: Int) -> Self {
            var copy = self
            copy.y = y
            return copy
        }
    }

    /// The background a row shows for its type and visual state — a fixed
    /// colour, or (for the cursor row of a focused list) a whole pulse.
    ///
    /// - Parameter tint: The colour the row asks to be filled with
    ///   (`.listRowBackground(_:)`), or `nil` for none: under the selection and
    ///   the focus, and over the stripe, as a table's row's colour is
    ///   (`Table.rowVisualState`).
    private func rowBackground(
        rowType: ListRowType<SelectionValue>,
        isFocused: Bool,
        isSelected: Bool,
        tint: Color?,
        contentRowIndex: Int,
        style: any ListStyle,
        context: RenderContext,
        palette: any Palette
    ) -> RowBackground {
        switch rowType {
        case .header where tint == nil && style is SurfaceListStyle:
            // A section header under `.listStyle(.surface)` sits on the header
            // tone, as the list's title does (``CollectionSurface``), which the
            // list's own context carries.
            guard let header = context.environment.collectionHeaderSurface else { return .none }
            return .fixed(header)
        case .header, .footer, .unselectable:
            // Never highlighted: the row's own colour, where it asks for one.
            return tint.map(RowBackground.fixed) ?? .none

        case .content:
            if isFocused && isSelected {
                // The cursor row on a focused list breathes. As a CYCLE, not a
                // live phase: the phase read marks the frame as having consulted
                // the clock, so the whole page was re-rendered on every tick to
                // recolour one row. The caller turns the cycle into
                // ``AnimatedCellRun``s over the row's own lines.
                return .focusedSelection(in: context, palette: palette)
            } else if isFocused {
                // The cursor on a row the selection does not include breathes too,
                // in the neutral focus wash rather than the accent: a list that has
                // the keys says where they go wherever its cursor is. A reversal
                // where the wash cannot be measured — the same answer `Table` takes
                // for the same row, from the same place.
                return .focused(in: context, palette: palette)
            } else if isSelected {
                // Selected row while the list itself doesn't have
                // focus. Controlled by the
                // `unfocusedSelectionVisibility` environment value
                // (default `.automatic` → visible). Setting
                // `.hidden` suppresses the desaturated highlight
                // and falls through to the alternating-row /
                // no-background path — useful for transient lists
                // (pop-up pickers, quick-pick palettes) where the
                // ambient highlight is more noise than signal.
                if context.environment.unfocusedSelectionVisibility == .hidden {
                    // The row's own colour where it asks for one, as an
                    // unselected row shows it.
                    return tint.map(RowBackground.fixed)
                        ?? alternatingBackgroundIfAny(
                            contentRowIndex: contentRowIndex,
                            style: style,
                            context: context,
                            palette: palette)
                }
                // A tint of the accent, and nothing at all where that tint cannot be
                // measured: the ● beside the row says it is selected. `Table` asks the
                // same for the same row.
                return .tint(palette.selectedRowFill())
            } else if let tint {
                // The row's own colour, across the whole row as the stripe is,
                // and in its place.
                return .fixed(tint)
            } else {
                return alternatingBackgroundIfAny(
                    contentRowIndex: contentRowIndex,
                    style: style,
                    context: context,
                    palette: palette)
            }
        }
    }

    /// Returns the alternating-row tint when this row qualifies
    /// for it, and `.none` otherwise. Extracted so the unfocused-
    /// selection-hidden path and the unselected-row path can both
    /// fall back to it without duplicating the condition.
    ///
    /// Nothing, too, where the tint cannot be measured: a band of
    /// reverse video down every other row would read as a screen
    /// full of cursors (``RowBackground/tint(_:)``).
    ///
    /// The second row and every other after it, the first left plain — a macOS
    /// list's phase, as a table's (the `stripe` of ``Table``'s `RowPaint`, in
    /// Table.swift, says where it was measured).
    private func alternatingBackgroundIfAny(
        contentRowIndex: Int,
        style: any ListStyle,
        context: RenderContext,
        palette: any Palette
    ) -> RowBackground {
        guard stripesRows(style: style, environment: context.environment),
            !contentRowIndex.isMultiple(of: 2)
        else { return .none }
        return .alternatingStripe(palette: palette, over: context.environment.enclosingSurface)
    }

    // Decisions A45; probe: Tools/SwiftUIProbes/List pinned headers and row stripes/pin.swift.
    /// Whether a list in `style` pins its section headers over the top of its
    /// rows as they scroll: every style but `.sidebar`, as on
    /// macOS, where the table view under `.automatic`, `.plain`, `.inset` and
    /// `.bordered` floats its group rows and under `.sidebar` does not
    /// (measured, macOS 15.8: `NSTableView.floatsGroupRows`).
    /// Footers pin under none.
    static func pinsSectionHeaders(_ style: any ListStyle) -> Bool {
        !(style is SidebarListStyle)
    }

    /// Whether this list stripes its rows: as `.alternatingRowBackgrounds(_:)`
    /// says, and as the style says when that is `.automatic`.
    private func stripesRows(style: any ListStyle, environment: EnvironmentValues) -> Bool {
        environment.alternatingRowBackgrounds.stripes(byDefault: style.alternatingRowColors)
    }

    /// How a badged line is laid out: the content fitted to leave room, the fill
    /// between them, and the columns the badge itself occupies.
    ///
    /// One derivation because two things need it — the bytes, and the claim the
    /// badge's colour owes when a palette fades `foregroundTertiary`. Deriving the
    /// columns a second time beside the claim is the shape that keeps going wrong
    /// here: `max(1, …)` on the fill means a row too narrow for both does NOT put
    /// the badge where `rowWidth − badgeWidth − 1` says it is.
    ///
    /// `columns` are the badge's TEXT, inside its capsule (``ListBadgeCapsule``):
    /// the capsule's own cells are opaque and owe nothing.
    private func badgePlacement(
        line: String, badge: DrawnBadge, rowWidth: Int, gutterCells: Int
    ) -> (fitted: String, fillPadding: Int, columns: Range<Int>, budget: Int) {
        let badgeWidth = badge.width
        // When the row is too narrow for both, the CONTENT truncates and the
        // badge survives (as in SwiftUI, where the label truncates first) —
        // overflowing instead put the badge in the cells the container
        // clips, silently hiding it.
        let contentBudget = rowWidth - badgeWidth - 3
        let fitted =
            line.strippedLength > contentBudget
            ? line.truncatedToWidth(max(1, contentBudget)) : line
        let usedWidth = gutterCells + fitted.strippedLength + badgeWidth + 1
        let fillPadding = max(1, rowWidth - usedWidth)
        let start = gutterCells + fitted.strippedLength + fillPadding + badge.capsule.cells / 2
        return (fitted, fillPadding, start..<(start + badge.value.displayText.strippedLength), contentBudget)
    }

    /// `claims` — what a row's dropped child runs left behind, in the row buffer's
    /// coordinates — with the ones on a badged first line cut to the content the badge
    /// kept.
    ///
    /// That line keeps the child's drawn bytes only as far as `badgePlacement` let it;
    /// past them are the fill and the badge, which the child never drew, so a region
    /// reaching them would fade cells it says nothing about. Cut by the same derivation
    /// `renderLineWithBadge` draws through, so the claim and the bytes cannot disagree
    /// about where the content ends — the ellipsis of a truncated line included, which
    /// the cut body's still-open SGR draws in the run's own colour. Answered before any
    /// work for the two overwhelming cases, no badge and nothing dropped.
    private func cutToBadgedContent(
        _ claims: [OpacityRegion], of row: SelectableListRow<SelectionValue>, badge: DrawnBadge?,
        rowWidth: Int
    ) -> [OpacityRegion] {
        guard let badge, !claims.isEmpty else { return claims }
        let kept = badgePlacement(
            line: row.buffer.lines.first ?? "", badge: badge, rowWidth: rowWidth, gutterCells: 1
        ).fitted.strippedLength
        return claims.compactMap { region -> OpacityRegion? in
            guard region.offsetY == 0 else { return region }
            return region.clipped(toColumns: 0..<kept, rows: 0..<1)
        }
    }

    /// Renders a line with a right-aligned badge, in `ink` (``BadgeProminence``),
    /// in its capsule (``ListBadgeCapsule``).
    /// Layout: [1 pad][content][fill padding][badge][1 pad]
    private func renderLineWithBadge(
        line: String,
        badge: DrawnBadge,
        rowWidth: Int,
        backgroundColor: Color?,
        ink: Color,
        gutter: String,
        bold: Bool
    ) -> String {
        let placement = badgePlacement(
            line: line, badge: badge, rowWidth: rowWidth, gutterCells: 1)
        // Opaque bytes: a faded `foregroundTertiary` reached the emitter here and
        // trapped (§68.2). Its alpha is claimed by `renderRow`, over the columns
        // `placement` names, so both come from the one arithmetic.
        // `bold` under a bold legibility weight: the badge is text, a tier
        // heavier as the row's own is. An increased badge is always: a terminal
        // has no fill to give it that the standard one lacks.
        let styledBadge = badge.capsule.drawn(badge.value.displayText, ink: ink, bold: bold || badge.isIncreased)
        let paddedLine =
            gutter + placement.fitted
            + String.spaces(placement.fillPadding) + styledBadge + " "

        return terminatedBackground(paddedLine, backgroundColor)
    }

    /// Renders a plain line without badge.
    /// Layout: [1 pad][content][right padding]
    ///
    /// `lineLength` is `line`'s visible width, which the caller knows.
    private func renderPlainLine(
        line: String,
        lineLength: Int,
        rowWidth: Int,
        backgroundColor: Color?,
        gutter: String
    ) -> String {
        let usedWidth = 1 + lineLength
        let rightPadding = max(1, rowWidth - usedWidth)
        let paddedLine = gutter + line + String.spaces(rightPadding)

        return terminatedBackground(paddedLine, backgroundColor)
    }

    /// Applies `backgroundColor` as a persistent row background and TERMINATES
    /// it with a reset at the row's right edge.
    ///
    /// The reset matters: `withPersistentBackground` leaves the background
    /// active at the end of the string, and a borderless list has no right
    /// border to cap it — so a selected row's highlight bled rightward into
    /// whatever was composited beside the list (in the styles demo, across
    /// the whole screen / into the neighbouring list's border). A bordered
    /// list's own right border happened to reset it, masking the bug there.
    /// Matches the self-contained pattern `BackgroundModifier` already uses.
    private func terminatedBackground(_ line: String, _ backgroundColor: Color?) -> String {
        guard backgroundColor != nil else { return line }
        return line.withPersistentBackground(backgroundColor) + ANSIRenderer.reset
    }
}

// MARK: - Pinned section header

// Decisions A45 (pinned headers); SCROLL-FIT P6b (a pulled list's).
/// A section header pinned over the top of a list's rows, as
/// the composers meet it: drawn FIRST, ahead of the window — it is the one
/// entry whose index is below the window's origin — and every line it drew a
/// line taken off the top of the rows after it, a row it covers wholly drawing
/// nothing at all. What is left of a covered row says how much went in its
/// range's `linesCutAbove`, which every payload consumer already adds to the
/// scroll's own clip, so its controls stay on their lines and the lines under
/// the header are the header's to click.
///
/// A header that ends in a rule is not followed by another: a row the cover
/// (or the scroll) leaves only the rule of is covered whole, its rule too, or
/// the list would draw the header's rule and then a row's, the line under it.
///
/// A pulled list's header covers nothing (`coversRows` false): drawn above
/// the rows, it is copied and pinned by the scroll view around the list,
/// which covers what it lands on.
struct PinnedHeaderCover {
    /// The pinned header's row index, when the first entry drawn is one.
    let pinned: Int?
    /// Lines of the rows still under the header.
    private var remaining = 0
    /// Whether the header's last line is a rule (a separator).
    private var headerEndsInRule = false

    /// The cover for a frame whose window opens at `origin` and whose first
    /// entry is `first`: a header with an index above the window's is the
    /// pinned one. Asked of its TYPE as well as its index — the reorder slot
    /// is drawn under a sentinel index below every row's.
    init<SelectionValue: Hashable>(
        origin: Int, first: (Int, SelectableListRow<SelectionValue>)?, coversRows: Bool = true
    ) {
        if coversRows, let first, first.0 < origin, case .header = first.1.type {
            pinned = first.0
        } else {
            pinned = nil
        }
    }

    /// Whether the entry at `index` is the pinned header.
    func isPinned(_ index: Int) -> Bool { index == pinned }

    /// How many of the `lines` a row has left after the scroll's own clip the
    /// header covers — 0 for the header itself and every row below its lines —
    /// or `nil` where it covers them all and the row draws nothing.
    ///
    /// - Parameter endsInRule: Whether the row's last line is its separator.
    ///   Cut down to that line alone, under a header that ends in a rule, a
    ///   row is covered whole.
    mutating func cover(_ index: Int, lines: Int, endsInRule: Bool = false) -> Int? {
        guard !isPinned(index), remaining > 0 else { return 0 }
        // The lines that must be covered for the row to be: all of them, or all
        // but its rule under a header that ends in one.
        let mustCover = headerEndsInRule && endsInRule ? lines - 1 : lines
        guard remaining < mustCover else {
            remaining = max(0, remaining - max(0, lines))
            return nil
        }
        defer { remaining = 0 }
        return remaining
    }

    /// Notes the lines the entry at `index` drew: as many as the pinned header
    /// drew are taken from the rows after it.
    mutating func drew(_ index: Int, lines: Int, endsInRule: Bool = false) {
        guard isPinned(index) else { return }
        remaining = lines
        headerEndsInRule = endsInRule
    }
}

// MARK: - List Content View

/// Simple view that renders pre-computed lines.
struct _ListContentView: View, Renderable {
    var lines: [String]

    /// The breathing rows' cells, already positioned among `lines` — the
    /// container shifts them past its border along with the lines themselves.
    var runs: [AnimatedCellRun] = []

    /// The rows' own claims — the selection marks and the still backgrounds the
    /// list paints, positioned and travelling the same way. The rows' CONTENT
    /// claims for itself and arrives separately (`PopulatedRenderState.contentClaims`).
    var claims: [OpacityRegion] = []

    /// Every line's width but the filler's, where the composer made them all
    /// one, so the buffer is built without measuring them again.
    var knownWidth: Int?

    /// How many empty lines at the end only fill the list's height.
    var fillerLines = 0

    var body: Never {
        fatalError("_ListContentView renders via Renderable")
    }

    /// Empty lines added up to `height`.
    mutating func fill(toHeight height: Int) {
        guard lines.count < height else { return }
        fillerLines += height - lines.count
        lines.append(contentsOf: repeatElement("", count: height - lines.count))
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        var buffer = knownWidth.map { width in
            let known = lines.count - fillerLines
            return FrameBuffer(
                lines: lines, width: known > 0 ? width : 0, uniformWidth: fillerLines == 0 || known == 0,
                lineWidths: Array(repeating: width, count: known) + Array(repeating: 0, count: fillerLines))
        } ?? FrameBuffer(lines: lines)
        // A measure pass draws nothing, so a run left on it would describe
        // cells that were never on screen — and keep the clock alive from a
        // pass that produced no frame.
        guard !context.isMeasuring else { return buffer }
        buffer.animatedCells = runs
        buffer.opacityRegions = claims
        return buffer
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
