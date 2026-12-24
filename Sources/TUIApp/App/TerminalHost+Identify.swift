//  🖥️ TUI — A Terminal UI framework for Swift
//  TerminalHost+Identify.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUITerminalHost

/// The app's startup asks the terminal what it is (``AppRunner``, before the
/// render loop is built). In the app layer, beside that one caller, because the
/// exchange needs the console ``Terminal``. What the exchange records
/// (``TerminalHost/startupIdentity``) and the verdict on its answers
/// (``TerminalHost/verdict(on:)``) stay with the host detection that reads them.
extension TerminalHost {
    /// Runs the identity exchange and keeps what it was told, where every
    /// question about the host finds it (``TerminalHost/environment``).
    ///
    /// Kept in the process, not in its environment, which a program the app
    /// starts would inherit.
    ///
    /// - Parameter terminal: the terminal to ask — it owns stdin, the termios
    ///   state the replies depend on, and the input buffer any stray keystrokes
    ///   have to be handed back to.
    @MainActor
    static func identify(using terminal: Terminal) {
        startupIdentity = terminal.queryIdentity()
    }
}
