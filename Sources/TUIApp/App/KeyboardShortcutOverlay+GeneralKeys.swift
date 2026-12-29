//  🖥️ TUI — A Terminal UI framework for Swift
//  KeyboardShortcutOverlay+GeneralKeys.swift
//
//  The keys TUI answers itself, in the list F1 shows: which are in force now,
//  and what each is called.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIFoundation

// The owner's T5 (2026-12-23). What the list leaves out on purpose, layer by
// layer: Return, Space and the arrows, which do whatever the focused control
// says; ⌃⇥ and ⌃↩, which only some terminals send, and which do what F7 and
// ⇧F10 do; the Menu key, few keyboards having one; ⌃R's keyboard drag and the
// keys of a drag, a carry or a screen selection in hand, which are in force
// for that moment alone; and ⌃\, which quits a hung app and, on one that
// isn't, risks what isn't saved.
@MainActor
extension InputHandler {
    /// Adds the keys TUI answers wherever the focus is, under General: those
    /// that do something as of the last frame, a key the app has taken left
    /// out. One a menu or the status bar has named already is listed there
    /// alone (``ShortcutOverlayListing/add(keys:title:to:)``).
    func addGeneralKeys(to listing: inout ShortcutOverlayListing) {
        let service = LocalizationService.shared
        let letterCase = statusBar.itemKeyLetterCase
        let general = service.string(for: LocalizationKey.Menu.shortcutsGeneral)
        func add(_ keys: [KeyEvent], _ title: String) {
            let names = keys.compactMap(\.displayString).map(letterCase.spelling)
            listing.add(keys: names, title: title, to: general)
        }
        func add(_ key: Key, _ title: LocalizationKey.Menu, shift: Bool = false) {
            add([KeyEvent(key: key, shift: shift)], service.string(for: title))
        }
        add(.f1, .keyboardShortcuts)
        // The settings panel's key, unless the app has it: its own row, from
        // the page's section above, then holds the key.
        if let settingsPanel, settingsPanel.isAvailable, let key = settingsPanel.key, tooltipState?.helpKey != key {
            add(key, .settings)
        }
        add(ScreenRedraw.key, .redraw)
        // Each a row for both its keys, Tab first.
        for backwards in [false, true] {
            let keys = statusBar.focusMovingKeys(backwards: backwards).compactMap(\.displayString)
            let title = service.string(for: backwards ? LocalizationKey.Menu.shortcutsPreviousControl : .shortcutsNextControl)
            listing.add(
                ListedShortcut(
                    keys: keys.map(letterCase.spelling), title: title, command: .moveFocus(backwards: backwards)),
                to: general)
        }
        if focusHasContextMenu { add(.f10, .shortcutsContextMenu, shift: true) }
        if focusManager.scrollsWithPagingKeys {
            let paging = [KeyEvent(key: .pageUp), KeyEvent(key: .pageDown)].filter { !appTakes($0) }
            add(paging, service.string(for: LocalizationKey.Menu.shortcutsScroll))
        }
        // A table too wide for its place, or a scroll view around the focus,
        // which nothing else says the keys of.
        if (focusManager.currentFocused as? any SidewaysScrollFocusHandler)?.scrollsSideways == true
            || focusManager.scrollsWithSidewaysKeys
        {
            let sideways = [KeyEvent(key: .left, shift: true), KeyEvent(key: .right, shift: true)].filter { !appTakes($0) }
            add(sideways, service.string(for: LocalizationKey.Menu.shortcutsScrollSideways))
        }
        if statusBar.notificationFocusLabel != nil, !appTakes(KeyEvent(key: .f6)) {
            add(.f6, .shortcutsNotifications)
        }
        if let label = statusBar.escapeLabelInForce { add([KeyEvent(key: .escape)], label.capitalizingFirstLetter) }
        if let tooltipState, tooltipState.showsTooltips {
            if let helpKey = tooltipState.helpKey, tooltipState.hasHelpOnScreen || tooltipState.hasCutTextOnScreen {
                add(helpKey, .shortcutsShowTooltip)
            }
            if tooltipState.hasHelpOnScreen { add(.f1, .showAllTooltips, shift: true) }
        }
        addUndoAndSuspend(to: &listing, under: general)
        if statusBar.isQuitAllowed {
            let quit = statusBar.quitShortcut
            let title =
                quit.label == QuitShortcut.ctrlQ.label
                ? service.string(for: LocalizationKey.Dialog.quitAction) : quit.label.capitalizingFirstLetter
            listing.add(
                ListedShortcut(keys: [letterCase.statusBarItemKey(quit.shortcutSymbol)], title: title), to: general)
        }
    }

    /// Undo and redo, each while there is a step for it, for a bar that
    /// doesn't show them; and ⌃Z's suspend, where undo hasn't the key.
    private func addUndoAndSuspend(to listing: inout ShortcutOverlayListing, under general: String) {
        let service = LocalizationService.shared
        let letterCase = statusBar.itemKeyLetterCase
        let field = focusManager.currentFocused as? any TextInputFocusHandler
        func add(_ command: UndoCommand, _ title: LocalizationKey.Menu) {
            guard let key = undoKeys.hint(for: command, sparing: field) else { return }
            listing.add(
                ListedShortcut(keys: [letterCase.statusBarItemKey(key)], title: service.string(for: title)), to: general)
        }
        if undoManager?.canUndo == true { add(.undo, .undo) }
        if undoManager?.canRedo == true { add(.redo, .redo) }
        #if !os(Windows)
        // Nothing to suspend to on Windows. A text field has a ⌃Z of its own.
        let suspend = KeyEvent(key: .character("z"), ctrl: true)
        let undoes = undoManager != nil && undoKeys.command(for: suspend) != nil
        guard !undoes, field == nil, !appTakes(suspend), let key = suspend.displayString else { return }
        listing.add(
            ListedShortcut(
                keys: [letterCase.spelling(key)], title: service.string(for: LocalizationKey.Menu.shortcutsSuspend)),
            to: general)
        #endif
    }

    /// Whether ⇧F10 opens a contextual menu where the focus is: a
    /// `.contextMenu` there, a list's or a table's for its row, a tab's, or a
    /// text control's own.
    private var focusHasContextMenu: Bool {
        if (focusManager.currentFocused as? any ContextMenuFocusHandler)?.hasContextMenu == true { return true }
        return keyboardShortcuts.contextMenuAnswers.contains { $0() }
    }

    /// Whether an app's own shortcut has `event` where the focus is.
    private func appTakes(_ event: KeyEvent) -> Bool {
        keyboardShortcuts.hasAppShortcut(for: event, whereFocusIs: focusManager)
    }
}

extension String {
    /// A status bar's label, as this list writes a title.
    fileprivate var capitalizingFirstLetter: String { prefix(1).uppercased() + dropFirst() }
}
