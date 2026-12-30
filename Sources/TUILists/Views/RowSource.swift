//  🖥️ TUI — A Terminal UI framework for Swift
//  RowSource.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUIFoundation
import TUIView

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
/// The other paths (Sections, heterogeneous content) hand over spans of rows
/// (``ListRowSpans``) via ``spans(_:editOwners:outlines:)``: a section's loop
/// makes its rows' boxes as they are asked for, as the lone loop does, and the
/// rest are boxes built up front, each drawn when it is read, which
/// ``row(at:)`` simply hands back. A
/// looped row among them keeps its type ASKED FOR rather than resolved (see
/// ``EagerListRow``): what it is depends on its loop's rule, which can cost a
/// build of the row, and a frame that never asks — the hug measure, which
/// wants widths — pays nothing for it.
@MainActor
final class RowSource<SelectionValue: Hashable>: ListRowSeparatorDeciding {
    /// The number of rows. Known cheaply — O(1) for the windowed path
    /// (`ForEach.listRowCount`) and for a section's loop; the array length for
    /// the eager paths.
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
    let typeAt: (Int) -> ListRowType<SelectionValue>

    /// Builds the deferred content box for a row index.
    let make: (Int) -> LazyListRowContent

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
    /// rows was looked into (``ListRowsBody/body(of:context:)``) — `nil` only until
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

    /// Wraps the rows of a list whose content is not one loop: spans of rows
    /// already made, and of a section's loop whose rows are made as they are
    /// asked for. Asking a made row's type is an array read where it
    /// is known; for one still to be asked it is that row's answer
    /// (`EagerListRow.type`), which can build the row — see ``type(at:)``.
    /// Scanning the made rows for `allContent` is cheap where every type is
    /// known; where some row's is still to be asked for, the scan waits for
    /// someone to want the answer.
    static func spans(
        _ rows: ListRowSpans<SelectionValue>, editOwners: [ListRowEditOwner] = [],
        outlines: [any OutlineRowActivating] = []
    ) -> RowSource {
        let source = RowSource(
            count: rows.count, allContent: rows.allContent, editOwners: editOwners, sectionChrome: rows.sectionChrome,
            typeAt: { rows.type(at: $0) },
            make: { rows.content(at: $0) })
        source.sectionOutlines = outlines
        return source
    }

    /// ``spans(_:editOwners:outlines:)`` for rows all made, whose types are
    /// all known.
    static func eager(
        _ rows: [SelectableListRow<SelectionValue>], editOwners: [ListRowEditOwner] = []
    ) -> RowSource {
        spans(ListRowSpans(rows.map(EagerListRow.init)), editOwners: editOwners)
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
    /// identity keys are. Uses ``RowIDLookup`` probes before falling back to a
    /// linear scan — once, for a request, never on an ordinary frame.
    func index(ofScrollKey key: String) -> Int? {
        RowIDLookup.findIndex(of: key, count: count, idAt: scrollKey(at:))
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
    /// but where the request was made with an id of the rows' id type, its
    /// rows' ids are probed directly with ``RowIDLookup`` rather than spelling
    /// every row's key to compare with ``ScrollToRequest/key``.
    /// No two ids of one type share a key, so a row no id matches is one no
    /// key would have, and the search goes on to the rows' tags.
    func index(of request: ScrollToRequest) -> Int? {
        if let wanted = request.id?.value {
            if namesRowsByOwnID, let ownIDType, let firstRowWithOwnID,
                Swift.type(of: wanted.base) == ownIDType
            {
                return firstRowWithOwnID(wanted) ?? index(holdingTag: request.key)
            }
            if let sample = scrollID(at: 0),
                Swift.type(of: sample.base) == Swift.type(of: wanted.base)
            {
                return RowIDLookup.findIndex(of: wanted, count: count, idAt: scrollID(at:))
                    ?? index(holdingTag: request.key)
            }
        }
        return index(ofScrollTarget: request.key)
    }

    /// The first row whose view carries `key` as a `.id(_:)` tag: the second
    /// half of ``index(ofScrollTarget:)``.
    func index(holdingTag key: String) -> Int? {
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
        guard index >= 0, index < count else { return nil }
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
