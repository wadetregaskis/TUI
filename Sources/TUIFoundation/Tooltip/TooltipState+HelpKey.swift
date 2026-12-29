//  🖥️ TUI — A Terminal UI framework for Swift
//  TooltipState+HelpKey.swift
//
//  A press of the help key: the focused control's tooltip, and the control
//  itself first, where it has been scrolled out of sight.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

extension TooltipState {
    /// Answers a press of the help key.
    ///
    /// It shows the focused control's help, or what the control cut to fit, and
    /// a second press hides it. A control that has been scrolled out of sight is
    /// brought back first, as any key it took would bring it, and its tooltip
    /// shows with it: a view that isn't drawn publishes no help, so there is no
    /// knowing before then whether it has any.
    ///
    /// - Parameters:
    ///   - focusManager: What holds the focus.
    ///   - screen: The regions of the frame on screen.
    /// - Returns: `false` where the focused control is in sight and has nothing
    ///   to say, or nothing has the focus: the key is for whatever else wants it.
    @MainActor
    package func runHelpKey(focusManager: FocusManager, screen: MouseEventDispatcher?) -> Bool {
        let focusID = focusManager.currentFocusedID
        if let focusID, let screen {
            // One brought back and still not seen is a view that takes no click,
            // and so has no region wherever it is: the key hides its help.
            if !screen.shows(focusID: focusID), broughtBackFocusID != focusID {
                focusManager.noteFocusedInteraction()
                reveal(focusID: focusID)
                broughtBackFocusID = focusID
                return true
            }
        }
        broughtBackFocusID = nil
        // Where the focused control has no help, what it cut to fit.
        screen?.claimCutTextsOnScreen(focusID: focusID)
        return toggleKeyboardReveal(focusID: focusID)
    }

    // The owner, 2026-12-29: a cut-off row has a keyboard route, not just the pointer's. Narrows B77-KEYTIME.
    /// Answers a press of the help key in a list or a table, whose type select
    /// would take the character: the row the keyboard is on shows what it cut,
    /// or the control its help, and a second press hides it.
    ///
    /// Type select keeps the character part-way through a prefix, and where
    /// there is nothing to show, so a row whose name starts with it can still
    /// be found from any row that fits.
    ///
    /// - Parameters:
    ///   - event: The key pressed.
    ///   - focusManager: What holds the focus.
    ///   - screen: The regions of the frame on screen.
    /// - Returns: `false` where the key is type select's, or no list or table
    ///   that takes typed characters has the focus.
    @MainActor
    package func showsHelpAheadOfTypeSelect(
        for event: KeyEvent, focusManager: FocusManager, screen: MouseEventDispatcher?
    ) -> Bool {
        guard event.key == helpKey, TypeSelectBuffer.takes(event),
            let focused = focusManager.currentFocused as? any TypeSelectingFocusHandler,
            focused.takesTypedCharacters, !focused.isTypingPrefix
        else { return false }
        return runHelpKey(focusManager: focusManager, screen: screen)
    }

    /// Forgets the control the help key brought back once a frame has shown it:
    /// scrolled away again, the next press brings it back again.
    ///
    /// - Parameter screen: The regions of the frame just finished.
    @MainActor
    package func noteBroughtBack(on screen: MouseEventDispatcher) {
        if let broughtBackFocusID, screen.shows(focusID: broughtBackFocusID) { self.broughtBackFocusID = nil }
    }
}

extension MouseEventDispatcher {
    /// Whether any of the control `focusID` names is on screen, where it takes
    /// the pointer.
    fileprivate func shows(focusID: String) -> Bool {
        regions.contains { $0.focusID == focusID && $0.width > 0 && $0.height > 0 && !$0.isGeometryMarker }
    }
}
