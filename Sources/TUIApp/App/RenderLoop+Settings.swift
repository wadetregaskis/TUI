//  🖥️ TUI — A Terminal UI framework for Swift
//  RenderLoop+Settings.swift
//
//  The few of TUI's own settings that no view reads, because they are the run
//  loop's to act on: how long a double-click may take, whether the terminal's
//  own cursor follows the focus, and whether the bell rings and notifications
//  are posted.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

/// What the run loop does that one of TUI's settings decides, as of the last
/// frame.
struct RunLoopSettings {
    /// Whether the terminal's own cursor follows the focus, and is shown.
    var textCursorFollowsFocus: TextCursorFollowsFocus?

    /// Whether the terminal's bell rings.
    var playsAlertSound = true

    /// Whether notifications are posted to the desktop.
    var postsDesktopNotifications = true
}

extension RenderLoop {
    /// Adopts the settings that are the run loop's from `environment`, the
    /// frame's root with everything stated over it: for this frame's writes,
    /// and the clicks that arrive before the next.
    func applyRunLoopSettings(from environment: EnvironmentValues) {
        runLoopSettings.textCursorFollowsFocus = environment.textCursorFollowsFocus
        runLoopSettings.playsAlertSound = environment.playsAlertSound
        runLoopSettings.postsDesktopNotifications = environment.postsDesktopNotifications
        tuiContext.mouseEventDispatcher.multiClickWindow =
            environment.doubleClickInterval ?? MouseEventDispatcher.standardMultiClickWindow
    }

    /// Whether the terminal's own cursor follows the focus, as the user's
    /// `TUI_TEXT_CURSOR_FOLLOWS_FOCUS` states it, or `nil` where it says
    /// nothing: over what the person saved, beneath this run's choice.
    var textCursorFollowsFocusRequested: TextCursorFollowsFocus? {
        get {
            switch viewPreferenceOverrides.variables[.value(.textCursorFollowsFocus)] {
            case "shown": .shown
            case "hidden": .hidden
            default: nil
            }
        }
        set {
            viewPreferenceOverrides.variables[.value(.textCursorFollowsFocus)] =
                newValue.map { $0 == .shown ? "shown" : "hidden" }
        }
    }
}
