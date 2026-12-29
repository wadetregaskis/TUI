//  🖥️ TUI — A Terminal UI framework for Swift
//  AlertHold.swift
//
//  An alert asked for while a sheet in its content is up waits for the sheet,
//  as SwiftUI's does.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUIView

// Probe: Tools/SwiftUIProbes/Stacked presentations (HUNT-PRESENT), steps 19
// to 26.
/// What an alert presenter keeps, in a manual `StateStorage` box at its
/// identity, about the sheets in its content: an alert asked for while a sheet
/// or cover in its content is up, or in the same change as one, waits, drawing
/// only its content, and is presented once the sheet goes.
///
/// SwiftUI on macOS does this whichever of the two modifiers is written
/// first: a window takes one sheet at a time. TUI presented the alert over the
/// sheet, or under it, by the modifiers' order, with the sheet drawn inert
/// beneath.
///
/// Known only by drawing the content: a sheet presenter in it says it is up
/// (``EnvironmentValues/alertHold``) as it draws presented. Asked again on
/// every frame the alert waits; an alert already up stays, as SwiftUI's does
/// while a sheet asked for after it waits.
@MainActor
final class AlertHold: Equatable {
    nonisolated init() {}

    /// Whether the alert has been presented since its binding turned true.
    var isShown = false

    /// Whether the alert is waiting for a sheet in its content.
    var isHeld = false

    /// Whether a sheet in the content drew presented, in the drawing it was
    /// last asked about.
    var sheetIsUp = false

    nonisolated static func == (lhs: AlertHold, rhs: AlertHold) -> Bool { lhs === rhs }
}

extension EnvironmentValues {
    private struct AlertHoldKey: EnvironmentKey {
        static let defaultValue: AlertHold? = nil
    }

    /// The alert whose content this is, asking whether a sheet in it is up
    /// (``AlertHold``) — `nil` outside an alert's content.
    var alertHold: AlertHold? {
        get { self[AlertHoldKey.self] }
        set { self[AlertHoldKey.self] = newValue }
    }
}
