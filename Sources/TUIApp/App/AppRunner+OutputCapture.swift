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
import TUIFoundation
import TUIView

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
    ///
    /// With it, what the app shows of the output (``OutputPanel``): the toast
    /// standard error puts up, and the View menu's Message Log sheet. Before the
    /// render loop is made, which hands the panel to its scene presenter.
    func startOutputCapture() {
        #if !canImport(WASILibc)
            let counts = CapturedOutputCounts()
            // On the drain's thread: counted there, and the main actor told
            // once a burst, never once a write.
            let observer: @Sendable (CapturedStream, Data) -> Void = { [weak self] stream, bytes in
                guard counts.note(stream, bytes) else { return }
                Task { @MainActor in self?.outputPanel?.noteOutput() }
            }
            guard terminal.exchangeTransport == nil,
                OutputCapture.isWanted(
                    environment: ProcessInfo.processInfo.environment, standardOutputIsTerminal: isatty(1) == 1),
                let capture = OutputCapture.start(observer: observer)
            else { return }
            outputCapture = capture
            outputPanel = OutputPanel(spool: capture.spool, counts: counts) { [appState = tuiContext.appState] in
                appState.setNeedsRender()
            }
            tuiContext.keysAfterFrame.keepsOutput = true
            #if !os(Windows)
                terminal.outputDescriptor = capture.terminalDescriptor
            #endif
        #endif
    }

    /// Hands the Message Log sheet to the scene presenter, which draws it over the
    /// window in front. Nothing where nothing is captured.
    func hostOutputPanel(in scenes: ScenePresenter) {
        #if !canImport(WASILibc)
            scenes.outputPanel = outputPanel
        #endif
    }

    /// Puts the Message Log sheet up: the View menu's Message Log….
    func showOutput() {
        #if !canImport(WASILibc)
            outputPanel?.show()
        #endif
    }

    /// Stops capturing and writes out what was captured, under the shell's
    /// prompt: once the terminal has been handed back for good.
    func finishOutputCapture() {
        #if !canImport(WASILibc)
            guard let capture = outputCapture else { return }
            outputCapture = nil
            tuiContext.keysAfterFrame.keepsOutput = false
            #if !os(Windows)
                terminal.outputDescriptor = STDOUT_FILENO
            #endif
            capture.finish()
        #endif
    }
}
