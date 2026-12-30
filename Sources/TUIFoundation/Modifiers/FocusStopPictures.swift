//  🖥️ TUI — A Terminal UI framework for Swift
//  FocusStopPictures.swift
//
//  The keyboard's way to a picture's Copy Image menu: the pictures drawn
//  inside a focused stop, gathered for it, so its Shift+F10 opens the menu of
//  the one picture in it.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

// MARK: - The Pictures Inside a Focus Stop

/// The pictures drawn inside a focused focus stop, gathered for it as its
/// content draws: each one's way to open its Copy Image menu
/// (``EnvironmentValues/focusStopPictures``).
///
/// A picture is no focus stop of its own: a Tab stop on every `Image` would
/// fill the focus ring of every view with a picture in it. So the keyboard
/// reaches its menu through the stop it is drawn in, as a list row's menu is
/// reached through the list. Where the stop holds one picture, Shift+F10 on
/// it opens that picture's menu; where it holds two or more, none, since the
/// key cannot say which.
@MainActor
package final class FocusStopPictures {
    /// What opens each picture's menu, in the order they were drawn.
    package private(set) var openers: [@MainActor () -> Void] = []

    package init() {}

    /// Notes a picture drawn inside the stop, whose menu `open` opens.
    package func add(_ open: @escaping @MainActor () -> Void) {
        openers.append(open)
    }

    /// The opener of the one picture drawn inside the stop, or `nil` where
    /// there were none or several.
    package var onlyOpener: (@MainActor () -> Void)? {
        openers.count == 1 ? openers[0] : nil
    }

    /// Opens the menu of the one picture inside the focus stop `focusID` on
    /// Shift+F10, the Menu key or Control-Return, while that stop holds the
    /// focus: the keys every other context menu opens on. Nothing where the
    /// stop holds no picture, or several, nor for a key the app has a keyboard
    /// shortcut of its own on where the focus is.
    package func registerOpenKey(focusID: String, context: RenderContext) {
        guard let open = onlyOpener, let keys = context.environment.keyEventDispatcher else { return }
        // Weakly, as `.contextMenu`'s handler holds it: the dispatcher holds
        // the handler, and must not keep the app's focus manager alive.
        let focusManager = context.environment.focusManager
        let shortcuts = context.environment.keyboardShortcutRegistry
        shortcuts?.noteContextMenu { [weak focusManager] in focusManager?.isFocused(id: focusID) == true }
        let opens: (KeyEvent) -> Bool = { [weak focusManager, weak shortcuts] event in
            guard event.opensContextMenu || event.isControlReturn, let focusManager,
                focusManager.isFocused(id: focusID),
                // Q1215-TABKEY (owner, 2026-12-15): app shortcuts win.
                shortcuts?.hasAppShortcut(for: event, whereFocusIs: focusManager) != true
            else { return false }
            open()
            return true
        }
        keys.addHandler(sectionID: context.environment.activeFocusSectionID, hearsCommandChords: true, opens)
    }
}

extension EnvironmentValues {
    /// EnvironmentKey for the pictures a focused focus stop gathers from its
    /// content.
    ///
    /// Render-neutral, as ``EnvironmentValues/focusStopHelp`` is, for the same
    /// reason: a new one is handed down each frame the stop holds the focus, and
    /// compared by identity it would keep every memo inside the stop from serving.
    /// A picture that posts into it declares a render side effect instead.
    private struct FocusStopPicturesKey: EnvironmentKey, _RenderNeutralEnvironmentKey {
        static let defaultValue: FocusStopPictures? = nil
    }

    /// Where a picture drawn inside a focused `.focusable()` view leaves the
    /// way to open its Copy Image menu, for that view's Shift+F10, or `nil`
    /// outside one.
    ///
    /// Set by the stop only while it holds the focus, and to `nil` by an
    /// unfocused one inside it, so a picture reaches the stop nearest to it.
    package var focusStopPictures: FocusStopPictures? {
        get { self[FocusStopPicturesKey.self] }
        set { self[FocusStopPicturesKey.self] = newValue }
    }
}

extension EnvironmentValues {
    /// Whether a picture offers itself to the list row it is drawn in: `false`
    /// inside `.hidden()`. Not render-neutral: whether a row's picture is
    /// offered is part of what its row reports, which a memo replays.
    private struct OffersRowPicturesKey: EnvironmentKey {
        static let defaultValue = true
    }

    /// Whether a picture drawn here offers itself to the list row it is in,
    /// for the row's Shift+F10 and its list's Copy menu: `true`, except
    /// inside `.hidden()`, whose content is not there to act on, as
    /// ``focusStopPictures`` is `nil` there for a focused view round it.
    package var offersRowPictures: Bool {
        get { self[OffersRowPicturesKey.self] }
        set { self[OffersRowPicturesKey.self] = newValue }
    }
}
