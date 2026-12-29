//  🖥️ TUI — A Terminal UI framework for Swift
//  MenuPopover+Keys.swift
//
//  The keyboard of an open pop-up menu, and what a menu bar's menu adds to
//  it: Left and Right step to the menu beside, and the bar's titles go on
//  hearing the pointer under the menu's dismiss backdrop. The menu itself is
//  presented in `MenuPopover.swift`.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

// MARK: - The Keyboard

extension MenuPopover {
    // The owner, 2026-11-10, MENUBAR-KEYS: a pop-up menu and a submenu stop at their first row.
    // Internal, not private: `MenuPopover.present`, in MenuPopover.swift, attaches it.
    /// Gives the open menu the whole keyboard: the arrows, the jump gestures every
    /// other list-like control in TUI answers (Home, End, PageUp, PageDown,
    /// Shift+arrow), Enter/Space to choose a row, and Escape to close.
    ///
    /// One handler, because the menu owns an ordinal rather than a focus id — there
    /// is no ring underneath to implement half of this. The gestures themselves come
    /// from ``OptionListNavigation``, the same helper the `Picker` drop-down, the
    /// combo box and `RadioButtonGroup` use, so a menu and a drop-down move
    /// identically for the same keystroke.
    ///
    /// Right on a row that opens a submenu opens it and enters it, its first row
    /// highlighted; Left, or Escape, in a submenu closes it and goes back to its
    /// row. Otherwise Left and Right do nothing in a menu of its own, and in a
    /// menu bar's menu step to the menu beside it
    /// (``EnvironmentValues/menuBarStep``), as a menu bar's arrows do on every
    /// desktop. The keys go to the deepest open menu that has a highlight
    /// (``MenuPopupController/keyboardChain``), so a submenu the pointer opened
    /// leaves them with the menu it opened from until the pointer or Right goes
    /// into it.
    ///
    /// A menu bar's menu has one stop more: Up on its first row goes back to its
    /// title — the menu stays open with no row highlighted, as a pointer-opened
    /// one is — where Left and Right step along the titles with nothing
    /// highlighted in the menus they open, so no submenu's row catches Right;
    /// Down comes back to the first row, and Up to the last. A pop-up menu and
    /// a submenu stop at their first row, as macOS's do.
    ///
    /// Only what the menu acts on is swallowed — exactly what the focus ring
    /// swallowed for it before. A key equivalent typed with the menu open must still
    /// reach the shortcut registry (`InputHandler` layer 3.5, below this one), which
    /// is how a menu row's accelerator fires while its own menu is showing.
    @MainActor
    static func attachKeys(
        controller: MenuPopupController, sectionID: String, dismiss: @escaping () -> Void,
        context: RenderContext
    ) {
        guard let dispatcher = context.environment.keyEventDispatcher else { return }
        let multiplier = context.environment.shiftStepMultiplier
        // A page is the menu's visible rows; the cap is what the column was given.
        let pageSize = max(1, context.environment.overlayContentHeight - 2)
        let barStep = context.environment.menuBarStep

        dispatcher.addHandler(sectionID: sectionID) { event in
            // The keys go to the deepest menu open that has a highlight — a
            // submenu the keyboard entered, or one the pointer is in — and the
            // menu it opened from is the one Left and Escape return to.
            let chain = controller.keyboardChain
            let menu = chain[chain.count - 1]
            let opener = chain.count > 1 ? chain[chain.count - 2] : nil
            // A row of choices side by side takes Left and Right along it, and
            // Up and Down out of it (`MenuPaletteRow.swift`).
            if menu.movesAlongPaletteRow(event) { return true }
            let exit = menu.leavesPaletteRow(event)
            defer { menu.settleOnPaletteRow(after: event, leaving: exit) }
            switch event.key {
            case .escape:
                // A submenu closes, back to its row; the menu itself closes.
                if let opener { opener.closeSubmenu() } else { dismiss() }
                return true
            case .enter, .space:
                // On a submenu's row, opens it with its first row highlighted.
                return menu.activateHighlighted()
            case .right:
                // On a submenu's row, opens it and enters it, as on every desktop.
                // Anywhere else, Right does what Up and Down do on the focus ring
                // (`dispatchKeyEvent` treats the axes alike), which in a vertical
                // menu is simply wrong, so it is eaten — except in a menu bar's
                // menu, which steps to its neighbour.
                if let ordinal = menu.highlightedOrdinal, menu.sink.submenu(at: ordinal) != nil {
                    menu.openSubmenu(at: ordinal, withSelection: true)
                } else if let barStep {
                    barStep.step(1, chain[0].isEntered)
                    // Another menu's rows: the keys behind this one are its.
                    MenuPopupController.noteOpenedByKey()
                }
                return true
            case .left:
                // Leaves a submenu for its row; in a menu bar's menu, steps to the
                // menu before it.
                if let opener {
                    opener.closeSubmenu()
                } else if let barStep {
                    barStep.step(-1, menu.isEntered)
                    MenuPopupController.noteOpenedByKey()
                }
                return true
            case .up where barStep != nil && opener == nil && !event.shift
                && menu.highlightedOrdinal != nil && menu.highlightedOrdinal == menu.highlight.selectable.first:
                // From a menu bar's menu's first row, back to its title.
                menu.closeSubmenu()
                menu.highlight.move(to: nil)
                return true
            default:
                guard menu.highlight.handle(event, multiplier: multiplier, pageSize: pageSize) else { return false }
                // Off the row of the submenu that is open: it closes.
                if let open = menu.openSubmenu, open.ordinal != menu.highlightedOrdinal { menu.closeSubmenu() }
                return true
            }
        }
    }
}

// MARK: - A Menu Bar's Menu

/// What an open menu's dismiss backdrop offers first, before it closes the menu
/// or spends the event: the pointer's events anywhere outside the menu, in
/// screen coordinates (`event.x`, `event.y` are the screen's cell).
///
/// A menu bar's, whose titles lie under the backdrop of the menu one of them
/// opened and must still follow the pointer, as a Mac's do: moved onto another
/// title, the pointer opens its menu instead; pressed on one, it opens that
/// menu, or closes the open one on its own title. `handle` answers whether it
/// took the event — for a move, whether it changed anything, so a move that
/// changed nothing asks for no frame.
package struct MenuBackdropPassThrough {
    /// Takes `event`, in screen coordinates, or answers `false` and leaves it
    /// to the backdrop.
    package let handle: (MouseEvent) -> Bool

    package init(handle: @escaping (MouseEvent) -> Bool) {
        self.handle = handle
    }
}

/// What Left and Right do in an open menu that is one of a menu bar's: step to
/// the menu beside it, `-1` the one before and `1` the one after, its first
/// row highlighted if the keyboard was in the menu stepped from, and nothing
/// highlighted if it was on the title (Up from the first row): the step keeps
/// the keyboard at the level it was.
package struct MenuBarStep {
    /// Steps by the offset given, entering the menu stepped to or not.
    package let step: (_ offset: Int, _ entersMenu: Bool) -> Void

    package init(step: @escaping (_ offset: Int, _ entersMenu: Bool) -> Void) {
        self.step = step
    }
}

extension EnvironmentValues {
    private struct MenuBarStepKey: EnvironmentKey {
        // Computed: the step is a closure, not `Sendable`, so it cannot be a stored
        // global, and no menu is a menu bar's by default anyway.
        static var defaultValue: MenuBarStep? { nil }
    }

    /// Where an open menu's Left and Right go: the menu bar presenting it
    /// (TUICommands) sets it; `nil` for any other menu, whose arrows across
    /// do nothing.
    package var menuBarStep: MenuBarStep? {
        get { self[MenuBarStepKey.self] }
        set { self[MenuBarStepKey.self] = newValue }
    }
}
