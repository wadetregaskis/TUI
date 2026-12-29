//  🖥️ TUI — A Terminal UI framework for Swift
//  MenuColumn.swift
//
//  The seam between a menu's CONTENT model and its CONTROL model.
//
//  A menu's rows are views — that is what gives `Menu` arbitrary `@ViewBuilder`
//  content, `ButtonRole`, per-row `.disabled()` and key equivalents, and it is
//  not negotiable: `.keyboardShortcut` is an environment modifier claimed during
//  the row's own render, so a static tree walk would silently drop it.
//
//  But a menu's HIGHLIGHT wants to be an index, not a focus id. An index is what
//  gives the `Picker` drop-down its jump keys, its windowed scrolling and its
//  hover-moves-highlight for free, and it is what lets a pop-up stop putting its
//  rows into the page's focus ring — where they never belonged, since a menu
//  grabs the keyboard while it is up.
//
//  This file is how both are true at once: rows still render as views, and each
//  one claims an ORDINAL and reports itself to the column instead of to the
//  focus manager. The menu's controller, which owns the highlight, is in
//  `MenuPopupController.swift`.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

// MARK: - The sink

/// Collects what a pop-up menu's rows report about themselves as they render.
///
/// One per presented menu, rebuilt each frame. `_ButtonCore` claims an ordinal
/// from it and publishes its action, its enabled state and its resolved
/// shortcut; the menu's controller then reads back which ordinals exist (so the
/// arrows have somewhere to go) and what to run when one is chosen.
///
/// Claims are keyed by `ViewIdentity` and first-wins, because one child can
/// contain two Buttons: the first takes the row, and the second falls back to
/// ordinary focus-ring behaviour rather than silently stealing it. Only a render
/// pass claims — see `_ButtonCore`.
///
/// `_ButtonCore` is the ONLY claimer, and that is the design rather than a
/// limitation: a row is not just an action and an enabled flag, it is also the
/// menu-row LOOK — the bar spanning the menu's interior, the key-equivalent
/// column, the hover wash — and all of that lives in `_MenuItemButtonStyle`,
/// which reaches Buttons. So another control joins the column by BEING one for
/// the frame: `_ToggleCore` renders a row `Button` carrying its own on/off mark
/// when this is non-nil, and a `Menu` or a `Picker` renders a row `Button` that
/// opens a submenu (`_MenuSubmenuRow`), publishing the submenu with its ordinal.
@MainActor
final class MenuRowSink {
    /// What one row told the column about itself.
    struct Row {
        let action: () -> Void
        let isEnabled: Bool
        /// The submenu the row opens, for a row that is one (a `Menu` or a
        /// `Picker` written in the menu); `nil` for a row that is a choice.
        let submenu: MenuSubmenu?
        /// The row of several choices side by side this one is a cell of
        /// (`MenuPaletteRow.swift`), or `nil` for a row of its own.
        var paletteRow: ViewIdentity?
    }

    /// Whether a row may be served from a memo: a pop-up's column, which
    /// handles a row served as it no longer is (`MenuRowSink+ServedRows.swift`),
    /// and not a swipe-actions strip, whose rows are drawn every pass.
    init(servesRows: Bool = false) {
        self.servesRows = servesRows
    }

    let servesRows: Bool
    private var claims: [ViewIdentity: Int] = [:]
    private(set) var rows: [Int: Row] = [:]

    /// Each ordinal's row, in ordinal order: who claimed it this pass.
    private(set) var claimants: [ViewIdentity] = []

    /// The rows served this pass whose stored drawing is not this pass's: a
    /// different ordinal, or a different highlight (``replayClaim(_:)``).
    var staleRows: [ViewIdentity] = []

    /// This row's ordinal — the same one on every pass of the same frame.
    func claimOrdinal(for identity: ViewIdentity) -> Int {
        if let existing = claims[identity] { return existing }
        let ordinal = claimants.count
        claims[identity] = ordinal
        claimants.append(identity)
        return ordinal
    }

    /// Records what the row at `ordinal` does — runs `action`, or opens
    /// `submenu` — and the row of choices side by side it is a cell of, if
    /// any.
    func publish(
        ordinal: Int, action: @escaping () -> Void, isEnabled: Bool, submenu: MenuSubmenu? = nil,
        paletteRow: ViewIdentity? = nil
    ) {
        rows[ordinal] = Row(action: action, isEnabled: isEnabled, submenu: submenu, paletteRow: paletteRow)
    }

    /// The submenu the row at `ordinal` opens, if it is enabled and opens one.
    func submenu(at ordinal: Int) -> MenuSubmenu? {
        guard let row = rows[ordinal], row.isEnabled else { return nil }
        return row.submenu
    }

    /// The rows that open a submenu, by ordinal.
    var submenuRows: [(ordinal: Int, submenu: MenuSubmenu)] {
        rows.compactMap { ordinal, row in row.submenu.map { (ordinal, $0) } }.sorted { $0.ordinal < $1.ordinal }
    }

    /// The ordinals a highlight may rest on, in visual order: rows that
    /// published and are enabled. A `Divider` never publishes; a `.disabled()`
    /// row publishes but declines, exactly as it declines focus on the page.
    var selectableOrdinals: [Int] {
        rows.filter { $0.value.isEnabled }.keys.sorted()
    }

    /// Runs the row at `ordinal`, if it is one that can be chosen. A row that
    /// opens a submenu runs nothing: the controller opens it
    /// (``MenuPopupController/choose(_:byKeyboard:)``).
    func activate(ordinal: Int) {
        guard let row = rows[ordinal], row.isEnabled, row.submenu == nil else { return }
        AmbientApp.renderState?.noteControlActivated()
        row.action()
    }

    /// Drops the previous frame's claims. Called once per `MenuColumn.render`, so
    /// the ordinals restart at zero and stay dense frame to frame.
    func beginPass() {
        claims.removeAll(keepingCapacity: true)
        claimants.removeAll(keepingCapacity: true)
        rows.removeAll(keepingCapacity: true)
        staleRows.removeAll()
        firstEnabledRow = nil
    }

    // MARK: The first row a keyboard-opened menu highlights

    // The owner, 2026-11-10.
    /// Whether the first enabled row to render this pass takes the highlight:
    /// set by a menu the keyboard just opened
    /// (``MenuPopupController/opened(withSelection:)``), which cannot know
    /// before its rows render which of them is the first it may rest on — a
    /// disabled row or a divider may lead, and either may have changed since
    /// the menu was last open (the Edit menu's Undo, disabled with nothing to
    /// undo).
    ///
    /// Decided while the rows draw, NOT after: the highlight moved to the first
    /// enabled row once the frame had drawn left that frame with no row lit,
    /// so a menu opened by the keyboard showed nothing highlighted until the
    /// next key.
    var highlightsFirstEnabledRow = false

    /// The row that took the highlight under ``highlightsFirstEnabledRow``.
    private(set) var firstEnabledRow: Int?

    /// Whether the row at `ordinal` takes the highlight as the first enabled
    /// row to render — the same answer on every pass of the frame.
    func takesFirstHighlight(ordinal: Int, isEnabled: Bool) -> Bool {
        guard highlightsFirstEnabledRow, isEnabled else { return false }
        if firstEnabledRow == nil { firstEnabledRow = ordinal }
        return firstEnabledRow == ordinal
    }
}

/// The column of rows a pop-up menu is.
enum MenuColumn {
    /// The hit-test identity of a pop-up menu's row.
    ///
    /// A menu row is not a focus stop, so this is not a focus id — but the reveal
    /// machinery finds a control by matching a region's `focusID`, and windowing a
    /// tall menu to its highlighted row is exactly a reveal. Derived from the
    /// ordinal alone so the column can name the row it wants revealed BEFORE the
    /// rows have drawn.
    static func rowRegionID(_ ordinal: Int) -> String {
        "menu-row-\(ordinal)"
    }

    /// The ordinal a region id names, or `nil` if it names something else.
    ///
    /// This is what lets a column of VIEWS be sliced back into rows: each row's own
    /// region says which line range is its, so the menu never has to guess a row's
    /// height or work out what a line is by looking at it.
    static func rowOrdinal(fromRegionID id: String) -> Int? {
        guard id.hasPrefix("menu-row-") else { return nil }
        return Int(id.dropFirst("menu-row-".count))
    }
}

// MARK: - Environment

extension EnvironmentValues {
    private struct MenuRowSinkKey: EnvironmentKey {
        static let defaultValue: MenuRowSink? = nil
    }

    // See Documentation/Controls and presentation/Unifying the menu implementations.md.
    /// The open pop-up menu a row is rendering into, or `nil` on the page.
    ///
    /// Non-nil is what puts a `Button` into menu-row mode: it claims an ordinal
    /// here instead of registering with the focus manager. It is also what makes
    /// a `Toggle` render AS such a row rather than as a checkbox — read on both
    /// the measure and the render, so the column hugs the width it will draw.
    /// Deliberately absent for an inline `Menu`, whose rows ARE page focus stops.
    var menuRowSink: MenuRowSink? {
        get { self[MenuRowSinkKey.self] }
        set { self[MenuRowSinkKey.self] = newValue }
    }

    private struct MenuHighlightedOrdinalKey: EnvironmentKey {
        static let defaultValue: Int? = nil
    }

    /// Which ordinal the open menu is highlighting this frame.
    var menuHighlightedOrdinal: Int? {
        get { self[MenuHighlightedOrdinalKey.self] }
        set { self[MenuHighlightedOrdinalKey.self] = newValue }
    }

    private struct IsInsideMenuKey: EnvironmentKey {
        static let defaultValue = false
    }

    /// Whether this view is a row of a menu — of EITHER kind.
    ///
    /// Unlike ``menuRowSink``, which is the pop-up's row-claiming channel and
    /// deliberately absent for an inline menu, this is the plain question "is
    /// the thing around me a menu". A `Button` reads it to say what Return does
    /// here: choosing from a menu rather than activating a button on the page.
    var isInsideMenu: Bool {
        get { self[IsInsideMenuKey.self] }
        set { self[IsInsideMenuKey.self] = newValue }
    }
}
