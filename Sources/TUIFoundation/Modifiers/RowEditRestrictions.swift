//  🖥️ TUI — A Terminal UI framework for Swift
//  RowEditRestrictions.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

// Owner ruling O-04, 2026-11-21: a row remembers its refusals. `@usableFromInline` since module
// split step A3.
/// Which edits — and whether selection — a row has refused, gathered as the
/// rows render.
///
/// A collector rather than a value on the row because the flag is stated INSIDE
/// the row's subtree — `Text(…).deleteDisabled(true).padding()` puts the
/// padding outermost — so reading it structurally would depend on modifier
/// order. Reporting on render does not.
///
/// One per `List` per frame. Absence means allowed. The list keeps what its
/// rows reported here from frame to frame, by row id (`RowRefusalMemory`), so
/// a row that drew once and scrolled away
/// still refuses; a row no frame has drawn has had no chance to report, so
/// the keys that act on rows out of sight first draw them as a measure that
/// reports here and registers nothing (``probingRefusals(ofRow:_:)``): Delete
/// and the move keys their cursor row and held rows, Select All and a Shift
/// span every row they take, and the arrow and page keys the rows they would
/// land on; see ``ItemListHandler/selectionDisabledRows``.
/// `@usableFromInline`: the type of an `@inlinable` environment accessor.
@MainActor
@usableFromInline
package final class RowEditRestrictions {
    /// LIST ROWS that refused deletion this frame.
    package var deleteDisabled: Set<Int> { _deleteDisabled }

    /// List rows that refused to be moved this frame.
    package var moveDisabled: Set<Int> { _moveDisabled }

    /// List rows that refused to be selected this frame.
    package var selectionDisabled: Set<Int> { _selectionDisabled }

    /// The LIST ROW currently rendering, stamped by the List's row
    /// materialisation just before each row renders — the only code that knows
    /// it, since the modifier is written on the row's content and has no idea
    /// where in the list it sits.
    ///
    /// A list row, not the row's offset in its own `ForEach`'s collection: the
    /// handler compares these sets against the focused row and the grabbed
    /// row, and both of those are list rows. The two are the same number only
    /// in a flat `List { ForEach … }`. Inside a `Section` they differ by
    /// ``rowIndexBase``, and with two Sections the offsets COLLIDE — each
    /// section counts its own rows from 0, so `.deleteDisabled()` on the
    /// second section's second row named the first section's second row as
    /// well as (in fact, instead of) its own.
    ///
    /// A field on this (per-List, per-frame) collector rather than an
    /// environment value because the environment is a copy-on-write
    /// dictionary: stamping a per-row Int into it copied the WHOLE dictionary
    /// — every environment entry rehashed, reboxed and retained — once per
    /// visible row per frame, which a windowed List pays for every row it
    /// shows. Writing a property on the already-installed collector is free,
    /// and rows render strictly one at a time, so the single slot cannot be
    /// observed with a neighbour's value. A nested List installs its own
    /// collector for its subtree, so the inner rows stamp the inner one and
    /// the outer row's stamp stays good for the rest of its own render.
    package var currentRowIndex: Int? { get { _currentRowIndex } set { _currentRowIndex = newValue } }

    /// The list row at which the `ForEach` now being extracted draws its first
    /// element — what its per-element index is counted from to reach
    /// ``currentRowIndex``.
    ///
    /// Zero for a flat `List { ForEach … }`, where the two numberings coincide.
    /// Set by `_ListCore` around each `Section`'s extraction, and READ when a
    /// row's deferred content box is built (which for a Section's rows is
    /// during that same extraction), not when the box later renders — by then
    /// another section may have moved it.
    package var rowIndexBase: Int { get { _rowIndexBase } set { _rowIndexBase = newValue } }

    // Decisions A47.
    /// Each list row's separator preference, as `.listRowSeparator(_:edges:)`
    /// and `.listRowSeparatorTint(_:edges:)` reported it while the row
    /// rendered — the same collector, stamped the same way,
    /// since a separator is one more thing a row tells its list about itself.
    package var separators: [Int: ListSeparatorPreference] { _separators }

    /// Each list row's own separator guides
    /// (``HorizontalAlignment/listRowSeparatorLeading`` and `…Trailing`), where
    /// its view sets either, in cells from its content's leading edge.
    package var separatorGuides: [Int: (leading: Int?, trailing: Int?)] { _separatorGuides }

    // The storage under the `package` accessors: private (CONTRIBUTING.md,
    // "Crossing a module boundary"). The sets and tables are written here
    // only, through the methods below.
    private var _deleteDisabled: Set<Int> = []
    private var _moveDisabled: Set<Int> = []
    private var _selectionDisabled: Set<Int> = []
    private var _currentRowIndex: Int?
    private var _rowIndexBase = 0
    private var _separators: [Int: ListSeparatorPreference] = [:]
    private var _separatorGuides: [Int: (leading: Int?, trailing: Int?)] = [:]
    private var _rowMenus: [Int: @MainActor () -> Void] = [:]

    /// What opens each list row's own `.contextMenu`, by list row, as the menus
    /// reported while their rows rendered: what the list's Shift+F10 opens on
    /// the cursor row. A context menu in a list row is no focus stop of its
    /// own — the row is reached through the list, as SwiftUI's is.
    package var rowMenus: [Int: @MainActor () -> Void] { _rowMenus }

    /// Reports that list row `row` carries a context menu, opened by `open`.
    package func reportRowMenu(row: Int, open: @escaping @MainActor () -> Void) {
        _rowMenus[row] = open
    }

    /// A list row's one picture, as it reported itself while its row rendered.
    package struct RowPicture {
        /// Opens the picture's own Copy Image menu: what the list's Shift+F10
        /// opens on the cursor row when the row has no menu of its own and
        /// the list has none for it.
        package let open: @MainActor () -> Void

        /// Copies the picture, as its menu's Copy Image does: what a list's
        /// own row menu offers beside Copy (`listCopyCommands(_:)`).
        package let copy: @MainActor () -> Void
    }

    /// Each list row's one picture, by list row: none for a row with none, or
    /// with two pictures or more, since the keyboard cannot say which.
    package var rowPictures: [Int: RowPicture] { _rowPictures.compactMapValues { $0 } }
    private var _rowPictures: [Int: RowPicture?] = [:]

    /// Reports that list row `row` draws a picture whose Copy Image menu
    /// `open` opens and whose Copy Image is `copy`: the row's only one so
    /// far, or one of several.
    package func reportRowPicture(
        row: Int, open: @escaping @MainActor () -> Void, copy: @escaping @MainActor () -> Void
    ) {
        _rowPictures[row] = _rowPictures[row] == nil ? .some(RowPicture(open: open, copy: copy)) : .some(nil)
    }

    /// What following each list row's `NavigationLink` does, by list row, as
    /// the links reported it while their rows rendered: what the list does on
    /// the cursor row's Return, and when choosing a row selects it. A link in a
    /// row is reached through the list, as SwiftUI's is.
    package var rowLinks: [Int: @MainActor () -> Void] { _rowLinks }
    private var _rowLinks: [Int: @MainActor () -> Void] = [:]

    /// Reports that list row `row` holds the link at `link` (its identity's
    /// structural hash), which `follow` follows. The first link of a row is the
    /// one the row follows.
    ///
    /// Nothing from a row whose links are its own controls, an outline's
    /// branch (``drawingRowWithOwnLinks(_:)``): the row's Return and Space
    /// disclose or select it, and a click on its link presses the link.
    package func reportRowLink(row: Int, link: Int, follow: @escaping @MainActor () -> Void) {
        guard !_rowLinksAreOwn else { return }
        if _rowLinks[row] == nil {
            _rowLinks[row] = follow
            _rowLinkIdentity[row] = link
        } else if _rowLinkIdentity[row] != link {
            _rowsOfSeveralLinks.insert(row)
        }
    }

    /// The identity of each row's first reported link: a second link, not the
    /// first one drawn again, makes the row one of ``rowsOfSeveralLinks``.
    private var _rowLinkIdentity: [Int: Int] = [:]

    /// The list rows that reported two links or more this frame. Such a row
    /// draws its links as buttons, each its own Tab stop and its own click,
    /// where a row of one draws it as its label and is reached through the
    /// list (``drawingRowLinksAsButtons(_:row:identity:in:)``).
    package var rowsOfSeveralLinks: Set<Int> { _rowsOfSeveralLinks }
    private var _rowsOfSeveralLinks: Set<Int> = []

    // HUNT-FITWIDTH, 2026-12-01.
    /// The list row a list sized to fit its rows is measuring, in its walk
    /// over every row (`_ListCore.widestRow(of:environment:spelling:)`), on
    /// that walk's own collector: `nil` everywhere else. A measure draws
    /// nothing, so its links cannot report as a drawing's do
    /// (``reportRowLink(row:link:follow:)``); they note themselves here
    /// instead (``noteMeasuredRowLink(_:)``), and a row that notes two is
    /// measured again with them as the buttons it draws
    /// (``drawsLinkAsRowContent(measuring:followable:)``). Measured as labels,
    /// a list sized to fit was narrower than such a row's buttons, and cut
    /// them.
    ///
    /// Not ``currentRowIndex``, which the modifiers that report a drawn row's
    /// refusals, menus and drags read: the walk asks the rows their widths and
    /// nothing else.
    package var measuringRow: Int? {
        get { _measuringRow }
        set { _measuringRow = newValue }
    }
    private var _measuringRow: Int?

    /// Notes that the row ``measuringRow`` names holds the link at `link` (its
    /// identity's structural hash), as ``reportRowLink(row:link:follow:)``
    /// reports a drawn one: a second link, not the first measured again, makes
    /// the row one of ``rowsOfSeveralLinks``. Answers whether it noted it:
    /// `false` outside such a walk.
    package func noteMeasuredRowLink(_ link: Int) -> Bool {
        guard let row = _measuringRow, !_rowLinksAreOwn else { return false }
        _measureNotes &+= 1
        if let first = _rowLinkIdentity[row] {
            if first != link { _rowsOfSeveralLinks.insert(row) }
        } else {
            _rowLinkIdentity[row] = link
        }
        return true
    }

    // HUNT-FITWIDTH, 2026-12-01.
    /// Notes that the row ``measuringRow`` names refuses selection, as
    /// `.selectionDisabled()` reports a drawn one (``disableSelection(row:)``):
    /// in a list with a selection, a link in such a row is drawn as a button,
    /// the row not being the list's to choose
    /// (``drawsLinkAsRowContent(measuring:followable:)``), and measured as one
    /// from here on. Measured as its label, a list sized to fit was narrower
    /// than the button it drew, and cut it.
    /// Nothing outside such a walk.
    package func noteMeasuredSelectionDisabled() {
        guard let row = _measuringRow else { return }
        _selectionDisabled.insert(row)
    }

    /// How many links ``noteMeasuredRowLink(_:)`` has noted: each is a
    /// replayable effect its link records, so that no measure memo keeps a
    /// size that would skip it, and which the walk's own memo excuses
    /// (`VolatileReadTracker.sizeHold(since:excusing:)`).
    package var measureNotes: Int { _measureNotes }
    private var _measureNotes = 0

    /// The focusable controls each list row holds, by list row, as they
    /// registered with the focus ring while their rows rendered (or a memo
    /// replayed the registration): what tells the list whether its cursor
    /// row's Return presses a `Button` (``rowButton(at:)``).
    package var rowControls: [Int: RowControls] { _rowControls }
    private var _rowControls: [Int: RowControls] = [:]

    /// Notes that `control` registered with the focus ring in the list row now
    /// rendering, if a row is rendering. Called for every registration, live
    /// or replayed (`FocusRegistrar.register`), so a row served from a memo is
    /// known as one drawn afresh is. One control is kept; a second one (by its
    /// focus id, so a control registered twice is still one) makes the row
    /// ``RowControls/several``.
    package func noteControl(_ control: any Focusable) {
        guard let row = _currentRowIndex else { return }
        switch _rowControls[row] {
        case nil: _rowControls[row] = .one(control)
        case .one(let held) where held.focusID != control.focusID: _rowControls[row] = .several
        default: break
        }
    }

    /// Whether the list can select a list row, set by a list with a selection
    /// once it has its rows, and `nil` for a list without one. Here rather than
    /// in the environment for ``swipeKeys``'s reason. It answers for a link
    /// drawing itself: a row the list can select needs no control inside it.
    package var rowIsSelectable: (@MainActor (Int) -> Bool)? {
        get { _rowIsSelectable }
        set { _rowIsSelectable = newValue }
    }
    private var _rowIsSelectable: (@MainActor (Int) -> Bool)?

    /// Whether a list without a selection follows the link in a list row on
    /// the row's Return or a click: set by such a list once it has its rows,
    /// true for a row of content (not a section's header or footer), and `nil`
    /// for a list with a selection, which asks ``rowIsSelectable`` instead.
    /// Here for ``rowIsSelectable``'s reason.
    package var rowFollowsLinks: (@MainActor (Int) -> Bool)? {
        get { _rowFollowsLinks }
        set { _rowFollowsLinks = newValue }
    }
    private var _rowFollowsLinks: (@MainActor (Int) -> Bool)?

    // Owner ruling PL-LINKFACE (a), 2026-11-30: a link with nothing to follow is a button.
    /// Whether a link drawing now is drawn as its row's plain content, the list
    /// doing what a press would: true in a row its list can select, and in a
    /// list without a selection in a row of content, where the link can be
    /// followed (`followable`: one with nothing to follow is disabled, which
    /// only a button draws). With no
    /// row being drawn, in a measure of a list, it assumes it is in such a row,
    /// which is what the hug that asks needs to know, but for a row the hug's
    /// walk has found two links in (``measuringRow``), which draws them as
    /// buttons.
    ///
    /// Never in a row whose links are its own controls, an outline's branch
    /// (``drawingRowWithOwnLinks(_:)``): such a link is a button, drawn and
    /// measured.
    package func drawsLinkAsRowContent(measuring: Bool, followable: Bool) -> Bool {
        if _rowLinksAreOwn { return false }
        if measuring, let row = _measuringRow, _rowsOfSeveralLinks.contains(row) { return false }
        // The row drawing, else the row a fitting list's walk is measuring.
        if let rowIsSelectable {
            guard let row = _currentRowIndex ?? _measuringRow else { return measuring }
            return rowIsSelectable(row) && !_selectionDisabled.contains(row)
        }
        guard followable, let rowFollowsLinks else { return false }
        guard let row = _currentRowIndex ?? _measuringRow else { return measuring }
        return rowFollowsLinks(row)
    }

    // Owner ruling OUTLINE-LINKFACE (a), 2026-12-01.
    /// Measures or draws, with `body`, a list row whose `NavigationLink`s are
    /// its own controls, drawn as buttons and reporting nothing to the list:
    /// an outline's branch row. A branch's Return opens and closes it, so the list cannot
    /// also follow a link from the row: the link keeps its button, its own
    /// Tab stop and click. A leaf row's link is drawn as its label and
    /// followed from the row, as any other row's is.
    ///
    /// Stamped as a row all the same (``currentRowIndex``), so what else the
    /// row holds reports to the list as any row's does.
    ///
    /// A field set and restored around `body`, not an environment value, for
    /// ``currentRowIndex``'s reason: it is asked of every row drawn.
    package func drawingRowWithOwnLinks<T>(_ body: () -> T) -> T {
        let saved = _rowLinksAreOwn
        _rowLinksAreOwn = true
        defer { _rowLinksAreOwn = saved }
        return body()
    }
    private var _rowLinksAreOwn = false

    /// Each list row's drag, by list row, as its `.draggable` reported it
    /// while the row rendered: what the list's Copy and pick-up chord take
    /// from the cursor row (``RowDrag``). A `.draggable` in a list row is no
    /// focus stop of its own, as its context menu is none.
    package var rowDrags: [Int: RowDrag] { _rowDrags }
    private var _rowDrags: [Int: RowDrag] = [:]

    /// Reports that list row `row` is dragged as `drag`. The outermost
    /// `.draggable` of a row wins, as it wins a press: it reports last.
    package func reportRowDrag(row: Int, _ drag: RowDrag) {
        _rowDrags[row] = drag
    }

    /// Each list row's swipe actions, by list row and edge, as
    /// `.swipeActions(edge:allowsFullSwipe:content:)` reported them while the
    /// row rendered: whether a full swipe on that edge performs its first
    /// action. What the list's swipe keys reveal on the cursor row.
    package var swipeEdges: [Int: [HorizontalEdge: Bool]] { _swipeEdges }
    private var _swipeEdges: [Int: [HorizontalEdge: Bool]] = [:]

    /// Reports that list row `row` has swipe actions on `edge`.
    package func reportSwipeActions(row: Int, edge: HorizontalEdge, allowsFullSwipe: Bool) {
        _swipeEdges[row, default: [:]][edge] = allowsFullSwipe
    }

    /// The row whose swipe actions are revealed, and at which edge — set by
    /// the list before its rows render, from its handler, for the row's own
    /// `.swipeActions` to draw them. On this collector for
    /// ``currentRowIndex``'s reason: the one row it names compares it with its
    /// own index, so no other row's environment changes.
    package var swipeReveal: ListRowSwipeReveal? { get { _swipeReveal } set { _swipeReveal = newValue } }
    private var _swipeReveal: ListRowSwipeReveal?

    /// Which edge a key reveals, as the list's row shortcuts bind the swipe
    /// keys — `nil` for a key that reveals none. Set by the list for its rows,
    /// so revealed actions know the chord that revealed them (again, the full
    /// swipe) and the other edge's (which slides them away). Here rather than
    /// in the environment, where a closure would leave every row of every list
    /// with an environment no memo can compare.
    package var swipeKeys: (@MainActor (KeyEvent) -> HorizontalEdge?)? {
        get { _swipeKeys }
        set { _swipeKeys = newValue }
    }
    private var _swipeKeys: (@MainActor (KeyEvent) -> HorizontalEdge?)?

    /// Presses the revealed swipe actions' first, reported by the revealed row
    /// as it draws them: what the list's horizontal wheel calls for a full
    /// swipe, outside the render, where a press belongs.
    package var swipeFullSwipe: (@MainActor () -> Void)? { get { _swipeFullSwipe } set { _swipeFullSwipe = newValue } }
    private var _swipeFullSwipe: (@MainActor () -> Void)?

    // Owner ruling B78-VISIBILITY.
    /// What decides, as the list extracts its sections, whether a section's
    /// actions are drawn: the list row of the
    /// cursor while the list holds the focus, and the first row of the section
    /// under the pointer. Set by `_ListCore` before it extracts its rows; on
    /// this collector for ``rowIndexBase``'s reason — the extraction is
    /// several calls deep and reads the list only through its rows' context.
    package var sectionsInUse: (cursorRow: Int?, hoveredSectionRow: Int?) {
        get { _sectionsInUse }
        set { _sectionsInUse = newValue }
    }

    /// The rows of each section with actions this frame, header to footer —
    /// what the pointer is found in. Gathered as the sections are extracted.
    package var sectionActionSpans: [Range<Int>] { _sectionActionSpans }

    /// Reports that the section spanning list rows `rows` carries actions.
    package func reportSectionActions(rows: Range<Int>) { _sectionActionSpans.append(rows) }

    private var _sectionsInUse: (cursorRow: Int?, hoveredSectionRow: Int?) = (nil, nil)
    private var _sectionActionSpans: [Range<Int>] = []

    /// No arguments, spelled out because the implicit initializer is internal
    /// and TUILists makes these, for its lists.
    package init() {}

    package func reportSeparator(row: Int, _ change: ListSeparatorChange) {
        change.apply(to: &_separators[row, default: ListSeparatorPreference()])
    }

    func reportSeparatorGuides(row: Int, _ guides: (leading: Int?, trailing: Int?)) {
        _separatorGuides[row] = guides
    }

    package func disableDelete(row: Int) { _deleteDisabled.insert(row) }
    package func disableMove(row: Int) { _moveDisabled.insert(row) }
    package func disableSelection(row: Int) { _selectionDisabled.insert(row) }

    /// What the row at list row `row` refused, as far as it reported here.
    package func refusals(ofRow row: Int) -> RowRefusals {
        var refusals: RowRefusals = []
        if _deleteDisabled.contains(row) { refusals.insert(.delete) }
        if _moveDisabled.contains(row) { refusals.insert(.move) }
        if _selectionDisabled.contains(row) { refusals.insert(.selection) }
        return refusals
    }

    /// Every row that refused something, with what it refused.
    package var reports: [Int: RowRefusals] {
        var reports: [Int: RowRefusals] = [:]
        for row in _deleteDisabled { reports[row, default: []].insert(.delete) }
        for row in _moveDisabled { reports[row, default: []].insert(.move) }
        for row in _selectionDisabled { reports[row, default: []].insert(.selection) }
        return reports
    }

    /// Whether a row drawing now reports its refusals here: always in a
    /// drawing render, and in a measuring one only while a row is probed
    /// (``probingRefusals(ofRow:_:)``). A measure otherwise reports nothing,
    /// as it registers nothing.
    package func takesRefusals(measuring: Bool) -> Bool { !measuring || _probesRefusals }

    // Owner ruling O-04, 2026-11-21.
    /// Runs `draw` — a MEASURING render of the row at list row `row` — with
    /// the row stamped and refusals taken from a measure, so the row reports
    /// what it refuses without drawing anything or registering anything: what
    /// a key acting on rows out of sight learns them by. A measure, as type select's probe is, so a row far out of
    /// sight puts up no presentation, takes no focus stop and runs no
    /// `.onAppear`.
    package func probingRefusals(ofRow row: Int, _ draw: () -> Void) {
        let saved = (_currentRowIndex, _probesRefusals)
        (_currentRowIndex, _probesRefusals) = (row, true)
        defer { (_currentRowIndex, _probesRefusals) = saved }
        draw()
    }

    private var _probesRefusals = false
}

/// What a list row refuses: the edits `.deleteDisabled()` and
/// `.moveDisabled()` refuse, and the selection `.selectionDisabled()` does.
package struct RowRefusals: OptionSet, Hashable, Sendable {
    package let rawValue: UInt8
    package init(rawValue: UInt8) { self.rawValue = rawValue }

    /// `.deleteDisabled()`.
    package static let delete = Self(rawValue: 1 << 0)
    /// `.moveDisabled()`.
    package static let move = Self(rawValue: 1 << 1)
    /// `.selectionDisabled()`.
    package static let selection = Self(rawValue: 1 << 2)
}

/// What a list row holds that the focus ring can reach: one control, or more.
/// See ``RowEditRestrictions/rowControls``.
package enum RowControls {
    /// The row's only focusable control.
    case one(any Focusable)
    /// Two or more.
    case several

    // Owner ruling NR-BUTTONROW (b), 2026-11-30.
    /// The `Button` that is the row's only focusable control, whether or not
    /// it is enabled, and `nil` for any other row: one with no control, with
    /// another kind of control (a toggle, a field, a menu's trigger), or with
    /// more than one.
    package var button: ActionHandler? {
        guard case .one(let control) = self, let handler = control as? ActionHandler, handler.isButton
        else { return nil }
        return handler
    }
}

extension EnvironmentValues {
    /// Where a row states the edits (and selection) it refuses. Installed by
    /// `_ListCore`.
    @inlinable
    package var listRowEditRestrictions: RowEditRestrictions? {
        get { self[RowEditRestrictionsKey.self] }
        set { self[RowEditRestrictionsKey.self] = newValue }
    }
}

// `@usableFromInline` since module split step A3.
/// `@usableFromInline`, so internal rather than `private`, with its default: the
/// `@inlinable` accessor reads it.
@usableFromInline
struct RowEditRestrictionsKey: EnvironmentKey, _RenderNeutralEnvironmentKey {
    @usableFromInline static let defaultValue: RowEditRestrictions? = nil
}

/// A list row's swipe actions revealed: which row, which edge, and how to
/// slide them away again.
package struct ListRowSwipeReveal {
    /// The list row whose actions are revealed.
    package let row: Int
    /// The edge revealed.
    package let edge: HorizontalEdge
    /// Slides the actions away and gives the list its keys back.
    package let hide: @MainActor () -> Void

    package init(row: Int, edge: HorizontalEdge, hide: @escaping @MainActor () -> Void) {
        self.row = row
        self.edge = edge
        self.hide = hide
    }
}
