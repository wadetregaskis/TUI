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

    // MARK: A release that never comes

    /// Has `lost` run if the left press being dispatched is never released:
    /// for a control that acts, or looks pressed, for as long as it is held.
    /// Run by the next left press, wherever it lands, and by a terminal that
    /// stops reporting the mouse. The release forgets it.
    @MainActor
    package func holdLeftPress(lost: @escaping @MainActor () -> Void) {
        leftPressLost = lost
    }

    /// Ends what a left press whose release was lost had begun, as another
    /// press shows it was; the release forgets there was anything to end.
    @MainActor
    func settleLostRelease(at phase: MousePhase) {
        switch phase {
        case .pressed: supersedeLostDrag()
        case .released: leftPressLost = nil
        default: break
        }
    }

    /// Ends the left press before this one, if its release was lost: the
    /// control holding it is told, and a click it was waiting to be is given
    /// up. A capture with no recognizer stays, and is ended by the next
    /// release unless another control takes the press.
    @MainActor
    func endLostLeftPress() {
        let lost = leftPressLost
        leftPressLost = nil
        lost?()
        guard let recognizer = pressedHandlers[.left]?.recognizer else { return }
        pressedHandlers[.left] = nil
        recognizer.cancel()
    }

    /// Ends whatever a held button was doing, its release being one that will
    /// never be reported: a drag, a gesture, a repeating control, a click. For
    /// a terminal whose mouse reporting is turned off mid-press, by a page that
    /// takes no clicks or as the terminal is handed to the shell.
    @MainActor
    package func cancelForLostReporting() {
        dragAndDropSession?.cancelForLostMouseReporting()
        endLostLeftPress()
        cancelHeldGestures()
        pressedHandlers.removeAll()
        handedOffPresses.removeAll()
    }
}
