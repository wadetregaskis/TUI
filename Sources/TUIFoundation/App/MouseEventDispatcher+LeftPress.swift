//  🖥️ TUI — A Terminal UI framework for Swift
//  MouseEventDispatcher+LeftPress.swift
//
//  Which left press the dispatcher holds, for a control that goes on acting
//  on a held gesture between its reports: a TextEditor's drag held past its
//  edge, which scrolls on a clock while the pointer is still.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

extension MouseEventDispatcher {
    /// A left press as the dispatcher holds it: which one, counted from the
    /// first, and the region that took it.
    package struct LeftPress: Equatable {
        let serial: UInt64
        let handlerID: HitTestRegion.HandlerID?
    }

    // A newer press as the lost release: as H-34 reads it.
    /// The left press whose capture is held now, or `nil` once nothing holds
    /// one.
    ///
    /// A control that acts on a held gesture between its reports keeps the
    /// value from a report and goes on only while this is still equal to it.
    /// The release lets the capture go, as does a mouse mode that stopped
    /// reporting clicks. A newer press says the held one's release was lost
    /// (let go outside the window, behind a multiplexer), and changes the serial wherever it lands, even where nothing takes it
    /// and the old capture stays.
    package var leftPressHeld: LeftPress? {
        guard let capture = pressedHandlers[.left] else { return nil }
        return LeftPress(serial: leftPressCount, handlerID: capture.handlerID)
    }
}
