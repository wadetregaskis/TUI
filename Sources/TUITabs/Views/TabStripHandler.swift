//  🖥️ TUI — A Terminal UI framework for Swift
//  TabStripHandler.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

// MARK: - Focus handler

/// Switches the active tab with the arrow keys when the strip is focused:
/// left/right step through the tabs in order; up/down move between rows of a
/// wrapped strip, to the tab nearest above/below the current one's centre.
final class TabStripHandler: PersistedFocusable, AutomaticFocusDeclining {
    var focusID: String

    /// ``AutomaticFocusDeclining``: a paging tab view with its dots hidden,
    /// whose stop draws its dots over the page while it has the focus, takes
    /// the focus only from a key or a click, or where nothing else can.
    var declinesAutomaticFocus = false

    /// ``PersistedFocusable``: answers to `focusID` from now on.
    func repoint(focusID: String) { self.focusID = focusID }

    var canBeFocused: Bool
    var selection: Binding<AnyHashable>
    var values: [AnyHashable]

    /// The values of the tabs that are disabled, which the keys step over.
    var disabledValues: Set<AnyHashable> = []

    /// The visual rows (tab indices, top-to-bottom) and each tab's horizontal
    /// centre, refreshed each render so up/down navigation matches the layout.
    var rows: [[Int]] = []
    var centers: [Int: Int] = [:]

    /// Where Shift+F10 finds the selected tab's context menu, and Ctrl-R and
    /// Copy its drag: each chip with one files it here as it draws.
    let menuOpeners = _TabMenuOpeners()

    init(focusID: String, selection: Binding<AnyHashable>, values: [AnyHashable], canBeFocused: Bool = true) {
        self.focusID = focusID
        self.selection = selection
        self.values = values
        self.canBeFocused = canBeFocused
    }

    private func move(by delta: Int) {
        guard !values.isEmpty else { return }
        let current = values.firstIndex(of: selection.wrappedValue) ?? 0
        // The nearest enabled tab that way; none, and the selection stays.
        var next = current + delta
        while values.indices.contains(next), disabledValues.contains(values[next]) { next += delta }
        guard values.indices.contains(next) else { return }
        selection.wrappedValue = values[next]
    }

    /// Moves to the tab nearest (by centre) in the row `delta` rows away, or
    /// returns `false` when the strip is a single row — so the key bubbles up and
    /// focus can leave the strip (e.g. to the control above/below the TabView).
    ///
    /// The step wraps, because `rows` is the *rendered* geometry and the render
    /// floats the active row to the bottom (it abuts the content). The current
    /// row is therefore always the last one, so `row + 1` is always out of
    /// bounds — taking it literally made Down impossible and the strip a one-way
    /// trip upwards. The strip is a ring: the row after the bottom one is the
    /// top one, and stepping either way rotates it back to the bottom, so up and
    /// down are inverses of each other.
    private func moveVertically(_ delta: Int) -> Bool {
        guard rows.count > 1, !values.isEmpty else { return false }
        let current = values.firstIndex(of: selection.wrappedValue) ?? 0
        guard let row = rows.firstIndex(where: { $0.contains(current) }) else { return false }
        let cx = centers[current] ?? 0
        let stepSign = delta >= 0 ? 1 : -1
        for step in 1..<rows.count {
            let target = ((row + stepSign * step) % rows.count + rows.count) % rows.count
            if let nearest = rows[target]
                .filter({ values.indices.contains($0) && !disabledValues.contains(values[$0]) })
                .min(by: { abs((centers[$0] ?? 0) - cx) < abs((centers[$1] ?? 0) - cx) })
            {
                selection.wrappedValue = values[nearest]
                return true
            }
        }
        return false
    }

    /// A paging tab view's ← and → from inside its page: the arrow the
    /// focused control there let go, which reaches this through the page's
    /// move-command route (`_TabViewCore.renderPage`). It turns the page as
    /// the dots' arrows do, stepping over a disabled page and stopping at the
    /// ends, where the arrow is still taken, as the dots take it.
    ///
    /// Bare arrows only: a chorded one is left to the app's shortcuts and the
    /// focus.
    func turnPage(_ event: KeyEvent) -> Bool {
        guard !event.ctrl, !event.alt, !event.shift, !event.command else { return false }
        switch event.key {
        case .left: move(by: -1)
        case .right: move(by: 1)
        default: return false
        }
        return true
    }

    func handleKeyEvent(_ event: KeyEvent) -> Bool {
        switch event.key {
        case .left: move(by: -1); return true
        case .right: move(by: 1); return true
        case .up: return moveVertically(-1)
        case .down: return moveVertically(1)
        case _ where event.opensContextMenu:
            // The selected tab's context menu, under its chip — the keyboard's
            // way to one, as Shift+F10 (or the Menu key) is to every
            // `.contextMenu`.
            return menuOpeners.open(selection.wrappedValue)
        default:
            // The selected tab's drag, carried (A53-KEYBOARD-DRAG): the
            // strip's pick-up chord, as a list's is its rows'.
            return KeyboardShortcut.trigger(for: event) == DragAndDropSession.carryChord.trigger
                && menuOpeners.pickUp(selection.wrappedValue)
        }
    }

    // MODKEY-1 (owner, 2026-12-09).
    /// The one chord the strip binds: the pick-up chord, which carries the
    /// selected tab.
    func takesCommandChord(_ event: KeyEvent) -> Bool {
        KeyboardShortcut.trigger(for: event) == DragAndDropSession.carryChord.trigger
    }
}

// MARK: - The contextual menu's key

extension TabStripHandler: ContextMenuFocusHandler {
    var hasContextMenu: Bool { menuOpeners.hasMenu(selection.wrappedValue) }
}
