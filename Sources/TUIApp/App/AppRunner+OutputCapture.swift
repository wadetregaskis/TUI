//  🖥️ TUI — A Terminal UI framework for Swift
//  AppRunner+OutputCapture.swift
//
//  When the runner captures what the app prints (`OutputCapture`): from before
//  the first byte it draws to after the terminal is handed back, with the
//  streams given back for a hand-off.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

#if canImport(Glibc)
    import Glibc
#elseif canImport(Musl)
    import Musl
#elseif canImport(Darwin)
    import Darwin
#endif

extension AppRunner {
    /// Starts capturing what the app prints, where that is wanted
    /// (``OutputCapture/isWanted(environment:standardOutputIsTerminal:debuggerAttached:)``),
    /// and points the terminal at its own descriptor. Before anything is drawn.
    /// Never for a scripted terminal, whose test's process the streams belong to.
    func startOutputCapture() {
        #if !canImport(WASILibc)
            guard terminal.exchangeTransport == nil,
                OutputCapture.isWanted(
                    environment: ProcessInfo.processInfo.environment, standardOutputIsTerminal: isatty(1) == 1),
                let capture = OutputCapture.start()
            else { return }
            outputCapture = capture
            #if !os(Windows)
                terminal.outputDescriptor = capture.terminalDescriptor
            #endif
        #endif
    }

    /// Stops capturing and writes out what was captured, under the shell's
    /// prompt: once the terminal has been handed back for good.
    func finishOutputCapture() {
        #if !canImport(WASILibc)
            guard let capture = outputCapture else { return }
            outputCapture = nil
            #if !os(Windows)
                terminal.outputDescriptor = STDOUT_FILENO
            #endif
            capture.finish()
        #endif
    }
}
