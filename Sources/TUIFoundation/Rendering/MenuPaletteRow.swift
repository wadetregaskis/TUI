//  🖥️ TUI — A Terminal UI framework for Swift
//  MenuPaletteRow.swift
//
//  A row of a pop-up menu holding several choices side by side: what macOS
//  makes of a `.palette` control group or picker in a menu. Measured on macOS 15.8,
//  `Tools/SwiftUIProbes/Control groups in menus/groups.out`: one inline row,
//  a cell per button, with no title of its own.
//
//  Each cell is a `Button` of the menu like any other: it claims an ordinal,
//  draws as a menu row (hugging its label rather than spanning the menu) and
//  says which row of cells it is in (`MenuRowSink.Row.paletteRow`). The
//  menu's keys read that: Left and Right move along the row, and Up and Down
//  leave it for the rows above and below, entering a row of cells at its
//  first. The pop-up's pointer map gives each cell a region of its own
//  (`DropdownMenu.Configuration.cells`).
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

// MARK: - The row

/// A row of a pop-up menu whose buttons sit side by side, each one a choice of
/// its own — a `.palette` control group's buttons, or a `.palette` picker's
/// options, in a menu.
///
/// Outside a pop-up column (``EnvironmentValues/isInPopUpMenu``) this is not
/// drawn; the view that makes it draws itself instead.
nonisolated package struct _MenuPaletteRow<Content: View>: View, Renderable, Layoutable {
    let content: Content

    /// The memberwise initialiser, spelled out because the synthesized one is
    /// internal and TUIMenus makes these, for a `ControlGroup`, and
    /// TUIPickers, for a `Picker`.
    package init(content: Content) {
        self.content = content
    }

    @MainActor package var body: Never {
        fatalError("_MenuPaletteRow renders via Renderable")
    }

    @MainActor package func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(row(context), proposal: proposal, context: rowContext(context))
    }

    @MainActor package func renderToBuffer(context: RenderContext) -> FrameBuffer {
        TUIView.renderToBuffer(row(context), context: rowContext(context))
    }

    /// The cells, side by side, each showing its label's icon where it has
    /// one, as a palette in a macOS menu does. After the menu's column of
    /// marks, where it has one, so the first cell's label starts where the
    /// other items' do.
    @MainActor private func row(_ context: RenderContext) -> some View {
        HStack(spacing: 0) { content }
            .labelStyle(.iconOnly)
            .padding(.leading, MenuMarkColumn.lead(context.environment.menuMarkColumn))
    }

    /// The row's context: its cells hug their labels, each with the same
    /// breathing room inside its highlight on the measure as on the render, so
    /// the menu is measured as wide as the row is drawn; and each names the
    /// row it is a cell of.
    @MainActor private func rowContext(_ context: RenderContext) -> RenderContext {
        var row = context.withChildIdentity(erasedType: Content.self, index: MenuPaletteRowChildIndex.cells)
        row.environment.menuRowWidth = nil
        row.environment.menuRowInset = 1
        row.environment.menuPaletteRow = context.identity
        // Spent on the row, before its first cell.
        row.environment.menuMarkColumn = 0
        return row
    }
}

/// ``_MenuPaletteRow``'s child-identity index: its cells. A free enum because
/// the row is generic.
private enum MenuPaletteRowChildIndex {
    static let cells = 0
}

// MARK: - Environment

extension EnvironmentValues {
    private struct MenuPaletteRowKey: EnvironmentKey {
        static let defaultValue: ViewIdentity? = nil
    }

    /// The row of choices side by side that the menu rows below are cells of
    /// (``_MenuPaletteRow``), named by its identity; `nil` outside one.
    var menuPaletteRow: ViewIdentity? {
        get { self[MenuPaletteRowKey.self] }
        set { self[MenuPaletteRowKey.self] = newValue }
    }
}

// MARK: - The rows' cells

extension MenuRowSink {
    /// The enabled cells of the row of choices side by side that `ordinal` is
    /// a cell of, left to right, or `nil` for a row of its own.
    func paletteRow(containing ordinal: Int) -> [Int]? {
        guard let row = rows[ordinal]?.paletteRow else { return nil }
        return rows.filter { $0.value.paletteRow == row && $0.value.isEnabled }.keys.sorted()
    }
}

// MARK: - The keys

extension MenuPopupController {
    /// Moves the highlight along the row of choices side by side it is on, for
    /// Left or Right: to the next cell that way.
    ///
    /// - Returns: Whether it moved. At the row's end, or off a row of cells,
    ///   the key is the menu's as on any other row.
    func movesAlongPaletteRow(_ event: KeyEvent) -> Bool {
        guard !event.shift, event.key == .left || event.key == .right, let current = highlightedOrdinal,
            let cells = sink.paletteRow(containing: current), let index = cells.firstIndex(of: current)
        else { return false }
        let next = index + (event.key == .right ? 1 : -1)
        guard cells.indices.contains(next) else { return false }
        highlight.move(to: cells[next])
        if let open = openSubmenu, open.ordinal != cells[next] { closeSubmenu() }
        return true
    }

    /// Where a plain Up or Down leaves a row of choices side by side: the
    /// highlight goes to the row's first cell for Up, or its last for Down,
    /// so the menu's own walk steps from there out of the row. What
    /// ``settleOnPaletteRow(after:leaving:)`` takes.
    struct PaletteRowExit {
        /// The cell the highlight was on.
        let from: Int
        /// The cell it was moved to, at the row's end.
        let edge: Int
    }

    /// Readies a plain Up or Down on a row of choices side by side to leave it
    /// (``PaletteRowExit``), or answers `nil` for any other key or row.
    func leavesPaletteRow(_ event: KeyEvent) -> PaletteRowExit? {
        guard !event.shift, event.key == .up || event.key == .down, let current = highlightedOrdinal,
            let cells = sink.paletteRow(containing: current), let edge = event.key == .up ? cells.first : cells.last
        else { return nil }
        highlight.move(to: edge)
        return PaletteRowExit(from: current, edge: edge)
    }

    /// After the menu has walked a plain Up or Down: a highlight that did not
    /// leave its row of cells, at the menu's top or bottom, goes back to the
    /// cell it was on; one that came onto a row of cells lands on its first.
    func settleOnPaletteRow(after event: KeyEvent, leaving exit: PaletteRowExit?) {
        guard !event.shift, event.key == .up || event.key == .down else { return }
        if let exit, highlightedOrdinal == exit.edge {
            highlight.move(to: exit.from)
            return
        }
        guard let landed = highlightedOrdinal, let first = sink.paletteRow(containing: landed)?.first,
            first != landed
        else { return }
        highlight.move(to: first)
    }
}
