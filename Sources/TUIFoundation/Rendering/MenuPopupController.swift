//  🖥️ TUI — A Terminal UI framework for Swift
//  MenuPopupController.swift
//
//  An open pop-up menu's control model: its highlight, where its rows were
//  drawn, what a typed prefix finds, and the submenus open from it. The rows
//  report to it through the sink in `MenuColumn.swift`.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

// MARK: - The controller

/// The open pop-up menu's own state: which row is highlighted, and which rows
/// there are to highlight.
///
/// The highlight itself is a ``MenuHighlight``, shared with the `Picker`
/// drop-down and the combo box — the walk is the same walk everywhere, and only
/// the edge rule differs (a `Menu` clamps; only the `Picker` wraps). What is
/// particular to a view-composed pop-up lives here: the sink its rows report
/// to, and the reveal target that scrolls a tall menu to its highlight.
///
/// One per presented menu, living on the presenter's persisted state, so the
/// highlight survives the frames between key presses.
@MainActor
package final class MenuPopupController {
    /// No arguments: spelled out because the implicit initialiser is internal and a
    /// menu's popup (TUIMenus) makes these, as does the screen selection's Copy
    /// menu (TUIChrome).
    package init() {}

    /// Collects what the rows report as they render. Its rows may be served
    /// from a memo: ``forgetRowsChangingHighlight(in:)`` and the column's
    /// second drawing keep what is served what this frame would draw.
    let sink = MenuRowSink(servesRows: true)

    /// The highlighted row, and every gesture that moves it.
    let highlight = MenuHighlight.popUpMenu()

    /// The window scroll, when the menu is taller than the screen can show.
    /// Owned here so it survives the frames between key presses, exactly as a
    /// `Picker` drop-down's does.
    let scroll = ScrollAxis()

    /// The highlighted row's ordinal, or `nil` for "nothing chosen yet".
    var highlightedOrdinal: Int? { highlight.ordinal }

    // Probe: Tools/SwiftUIProbes/Menu keyboard walk (1110E).
    /// Records that the menu has just been opened.
    ///
    /// - Parameter withSelection: Whether to open with a row already
    ///   highlighted. `false` for a pointer-opened menu (macOS behaviour: the
    ///   pointer has chosen nothing yet, so highlighting a row invites a
    ///   mis-click); `true` when the keyboard opened it, since there is nothing
    ///   else to point with. From the unhighlighted state the first Down takes
    ///   the first row and the first Up the last.
    ///
    /// The first row is the first ENABLED one, found as the rows draw
    /// (``MenuRowSink/highlightsFirstEnabledRow``): a leading `Divider` or
    /// `.disabled()` row is passed over, as macOS passes over them (measured
    /// on 15.8), and the
    /// frame that opens the menu draws it lit. Until then nothing is
    /// highlighted, but the menu counts as entered (``isEntered``).
    ///
    /// Opened with a selection — by the keyboard — a pointer resting over it
    /// takes no row until it moves (``MenuHighlight/noteOpened(byKeyboard:)``).
    package func opened(withSelection: Bool) {
        closeSubmenu()
        highlight.move(to: nil)
        highlight.noteOpened(byKeyboard: withSelection)
        highlightsFirstRow = withSelection
    }

    /// Records that the keyboard has just opened the menu with the submenu of
    /// its row at `ordinal` open too, and that one's first enabled row
    /// highlighted: a menu bar's menu that the bar has no title for.
    package func opened(atSubmenu ordinal: Int) {
        opened(withSelection: true)
        highlightsFirstRow = false
        highlight.move(to: ordinal)
        openSubmenu(at: ordinal, withSelection: true)
    }

    /// Notes, for the run loop, that a key has just opened a menu, or put the
    /// keys in the menu bar: the frame that shows it is drawn before the next
    /// key is read (`ActivationHold`).
    ///
    /// A menu takes the keyboard where it is drawn. Keys read right behind the
    /// one that opened it (F10, F, Return typed quickly, over ssh or during a
    /// slow frame) went to what the last frame drew instead: into the page's
    /// focused field, or to its focused button, which Return pressed. Moving
    /// along what is already open does not note it, so that stays one batch.
    package static func noteOpenedByKey() {
        AmbientApp.renderState?.noteControlActivated()
    }

    /// Records that the menu has closed, and any submenu open from it.
    package func closed() {
        closeSubmenu()
        highlight.move(to: nil)
        highlight.noteOpened(byKeyboard: false)
        highlightsFirstRow = false
    }

    /// Whether the next render highlights the first enabled row: the keyboard
    /// opened the menu, and no key has moved the highlight since.
    private var highlightsFirstRow = false

    /// Whether the keyboard is in this menu: a row is highlighted, or will be
    /// as soon as the rows draw (``opened(withSelection:)``).
    var isEntered: Bool { highlightedOrdinal != nil || highlightsFirstRow }

    /// Arms the rows' channel for the pass about to draw: the first enabled
    /// row takes the highlight where the keyboard opened the menu and no key
    /// has highlighted a row since.
    func beginRenderPass() {
        sink.beginPass()
        sink.highlightsFirstEnabledRow = highlightsFirstRow && highlightedOrdinal == nil
    }

    /// Takes the ordinals the frame just published, and the first enabled row
    /// as the highlight where it took it.
    func adoptRenderedRows() {
        drawnClaimants = sink.claimants
        drawnHighlight = highlightedOrdinal ?? sink.firstEnabledRow
        if highlightsFirstRow {
            highlightsFirstRow = false
            if highlightedOrdinal == nil, let first = sink.firstEnabledRow { highlight.move(to: first) }
        }
        highlight.adopt(selectable: sink.selectableOrdinals)
    }

    /// Who drew each ordinal last frame, and the ordinal drawn highlighted
    /// (``forgetRowsChangingHighlight(in:)``).
    var drawnClaimants: [ViewIdentity] = []
    var drawnHighlight: Int?

    /// The row a scrolling menu should keep on screen, named the way the row's
    /// own hit-test region is.
    var revealTargetID: String? {
        highlight.ordinal.map(MenuColumn.rowRegionID)
    }

    /// Runs the highlighted row, or opens the submenu it opens, if there is
    /// one.
    func activateHighlighted() -> Bool {
        guard let ordinal = highlight.ordinal else { return false }
        choose(ordinal, byKeyboard: true)
        return true
    }

    // MARK: - Where the rows were drawn

    /// Each row's first line in the popup as last drawn, by ordinal: what a
    /// submenu opened from the row hangs level with.
    private var drawnLines: [Int: Int] = [:]

    /// Records where the rows were drawn: `firstRows` — each ordinal's first
    /// row of the column — through a window scrolled by `offset`, under the
    /// popup's top border.
    func noteDrawnRows(_ firstRows: [Int: Int], scrolledBy offset: Int) {
        let visible = max(1, scroll.viewportHeight)
        drawnLines = firstRows.mapValues { min(max(1, $0 - offset + 1), visible) }
    }

    /// The line of the popup the row at `ordinal` was drawn on — kept within
    /// the window when the row is scrolled out of it — or `nil` for a row
    /// that was not drawn.
    func drawnLine(ofOrdinal ordinal: Int) -> Int? {
        drawnLines[ordinal]
    }

    // MARK: - Type select

    /// The lines last drawn, each row's first among them by ordinal, the
    /// cells of a line of several rows, and the titles made from them once a
    /// character is typed.
    private var titleLines: (lines: [String], firstLines: [Int: Int], cells: [Int: (x: Int, width: Int)]) =
        ([], [:], [:])
    private var madeTitles: [Int: String]?

    /// Each row's title as last drawn, by ordinal: what a typed prefix finds
    /// it by (``TypeSelectBuffer/title(ofDrawn:)``). Made on the first typed
    /// character after a frame, not by every frame, which stripped every row.
    /// A cell of a palette row is titled by its own columns of the line, not
    /// the whole line, which titled every cell by the first's words.
    private var titles: [Int: String] {
        if let madeTitles { return madeTitles }
        var made: [Int: String] = [:]
        for (ordinal, line) in titleLines.firstLines {
            var drawn = titleLines.lines[line]
            if let cell = titleLines.cells[ordinal] {
                drawn = drawn.ansiAwareSlice(visibleStart: cell.x, visibleCount: cell.width)
            }
            made[ordinal] = TypeSelectBuffer.title(ofDrawn: drawn)
        }
        madeTitles = made
        return made
    }

    /// What has been typed to find a row, in whichever menu open from this
    /// one the keys are in.
    private var typeSelected = TypeSelectBuffer()

    /// Takes, where the menu is presented, for event time, whether a typed
    /// character finds a row (``EnvironmentValues/isTypeSelectEnabled``) and
    /// the clock a pause between two is measured on
    /// (``TypeSelectBuffer/sync(with:)``).
    func syncTypeSelect(with environment: EnvironmentValues) {
        typeSelected.sync(with: environment)
    }

    /// The menu the prefix was typed in: one typed in another — the keys gone
    /// into a submenu, or back out of one — is forgotten.
    private weak var typedIn: MenuPopupController?

    /// Records the lines drawn, `firstLines` naming each row's first, by
    /// ordinal, for the titles a typed character finds rows by. `cells` gives
    /// the columns of each row drawn as a cell of a shared line, by ordinal.
    func noteTitles(lines: [String], firstLines: [Int: Int], cells: [Int: (x: Int, width: Int)]) {
        titleLines = (lines, firstLines, cells)
        madeTitles = nil
    }

    // MARK: - Submenus

    /// The submenu open from this menu — on which row, and its own controller
    /// — or `nil`. See `MenuSubmenus.swift`.
    private(set) var openSubmenu: (ordinal: Int, controller: MenuPopupController)?

    /// Chooses the row at `ordinal`: runs it, or — for a row that opens a
    /// submenu — opens that, with its first row highlighted when the keyboard
    /// chose it, as a keyboard-opened menu is, and nothing highlighted when
    /// the pointer did.
    ///
    /// - Returns: Whether that was a choice, which ends a press-and-hold
    ///   gesture; opening a submenu is not one.
    @discardableResult
    func choose(_ ordinal: Int, byKeyboard: Bool) -> Bool {
        guard sink.submenu(at: ordinal) != nil else {
            sink.activate(ordinal: ordinal)
            return true
        }
        highlight.move(to: ordinal)
        openSubmenu(at: ordinal, withSelection: byKeyboard)
        return false
    }

    /// Whether the open submenu is open because the pointer passed over its
    /// row, and nothing has chosen it.
    private(set) var openSubmenuIsPassedOver = false

    /// The screen column the menu starts at, where its presenter knows it, as
    /// a menu bar does: what says whether a submenu would hide the menu
    /// (``hidesItsMenu(submenuWidth:menuWidth:in:)``).
    package var screenColumn: Int?

    /// Opens the submenu of the row at `ordinal`, closing any other, and keeps
    /// one that is already open there as it is unless the keyboard is entering
    /// it, when its first row is highlighted. `passedOver` says the pointer
    /// only came over the row (``openSubmenuIsPassedOver``).
    func openSubmenu(at ordinal: Int, withSelection: Bool, passedOver: Bool = false) {
        if let open = openSubmenu, open.ordinal == ordinal {
            if !passedOver { openSubmenuIsPassedOver = false }
            if withSelection, !open.controller.isEntered {
                open.controller.opened(withSelection: true)
            }
            return
        }
        closeSubmenu()
        let child = MenuPopupController()
        child.opened(withSelection: withSelection)
        openSubmenu = (ordinal, child)
        openSubmenuIsPassedOver = passedOver
        // The keyboard's: the submenu has no rows until it is drawn, so a
        // Return read right behind the key that opened it chose nothing.
        if withSelection { Self.noteOpenedByKey() }
    }

    /// Closes the submenu open from this menu, and every one open from it.
    func closeSubmenu() {
        openSubmenu?.controller.closed()
        openSubmenu = nil
        openSubmenuIsPassedOver = false
    }

    /// The pointer is over the row at `ordinal`: highlight it, open its
    /// submenu if it has one, and close the open one if it is another row's —
    /// as a desktop menu tracks the pointer.
    func pointerEntered(_ ordinal: Int) {
        highlight.point(at: ordinal)
        if sink.submenu(at: ordinal) != nil {
            openSubmenu(at: ordinal, withSelection: false, passedOver: true)
        } else {
            closeSubmenu()
        }
    }

    /// The menus open from this one, this one first and the deepest last, as
    /// far as the keyboard reaches: into a submenu once it has a highlight —
    /// the keyboard entered it, or the pointer is in it — and no further while
    /// it has none, which is how a submenu the pointer opened leaves the keys
    /// with the menu it opened from.
    var keyboardChain: [MenuPopupController] {
        var chain = [self]
        while let open = chain[chain.count - 1].openSubmenu, open.controller.isEntered {
            chain.append(open.controller)
        }
        return chain
    }
}

extension MenuPopupController {
    /// The screen column this menu, `menuWidth` wide, is put at in a terminal
    /// `terminalWidth` wide, moved left where it would run off the right edge;
    /// `nil` where its presenter didn't say (``screenColumn``).
    private func placedColumn(menuWidth: Int, in terminalWidth: Int) -> Int? {
        screenColumn.map { max(0, min($0, terminalWidth - menuWidth)) }
    }

    /// The column just past this menu, where a submenu of it goes first.
    func submenuColumn(menuWidth: Int, in terminalWidth: Int) -> Int? {
        placedColumn(menuWidth: menuWidth, in: terminalWidth).map { $0 + menuWidth }
    }

    /// Whether a submenu `submenuWidth` wide has room on neither side of this
    /// menu, and would lie over more than half of it, hiding the rows the
    /// pointer is on its way to. Such a submenu opens on a click or from the
    /// keyboard, not as the pointer passes over its row. Never where the
    /// menu's place isn't known (``screenColumn``).
    func hidesItsMenu(submenuWidth: Int, menuWidth: Int, in terminalWidth: Int) -> Bool {
        guard let column = placedColumn(menuWidth: menuWidth, in: terminalWidth) else { return false }
        let end = column + menuWidth
        guard end + submenuWidth > terminalWidth, column < submenuWidth else { return false }
        let covered = end - max(0, terminalWidth - submenuWidth)
        return covered * 2 > menuWidth
    }

    /// Takes a typed character for type select, in the menu the keys are in
    /// (``keyboardChain``): moves its highlight to the row whose title the
    /// prefix starts — the next one after the highlight for a first character,
    /// the one it is on still for a longer prefix — closing a submenu open
    /// from the row it leaves, as an arrow does.
    ///
    /// - Returns: Whether the key was taken — whether or not a row matched.
    func typeSelect(_ event: KeyEvent) -> Bool {
        let chain = keyboardChain
        let menu = chain[chain.count - 1]
        if typedIn !== menu { typeSelected.reset() }
        guard typeSelected.take(event) else { return false }
        typedIn = menu
        let selectable = menu.highlight.selectable
        let current = menu.highlightedOrdinal.flatMap(selectable.firstIndex(of:))
        guard
            let match = TypeSelectBuffer.match(
                typeSelected.prefix, count: selectable.count, current: current,
                text: { menu.titles[selectable[$0]] })
        else { return true }
        menu.highlight.move(to: selectable[match])
        if let open = menu.openSubmenu, open.ordinal != menu.highlightedOrdinal { menu.closeSubmenu() }
        return true
    }
}
