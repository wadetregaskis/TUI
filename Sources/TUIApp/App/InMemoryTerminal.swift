//  🖥️ TUI — A Terminal UI framework for Swift
//  InMemoryTerminal.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUICore
import TUIFoundation

// MARK: - In-Memory Terminal

/// A ``TerminalProtocol`` that writes nowhere and counts what it was asked to
/// write: the terminal a ``HeadlessApp`` draws on. It keeps the ledger of
/// what the frames set on it beyond its cells (``HostStateKeeping``), as a
/// real one does, with no signal to owe it to.
@MainActor
final class InMemoryTerminal: HostStateKeeping {
    var size: (width: Int, height: Int)
    private(set) var bytesWritten = 0
    /// Whether ``graphicsWritten`` is kept: off unless a test asks, as a session
    /// run here can be long.
    var recordsGraphics = false
    var graphicsWritten = ""
    /// How many lone `BEL`s were written: the terminal's bell, which a frame
    /// writes as a write of its own (``TerminalBell/takePending()``).
    private(set) var bellsWritten = 0
    /// Where the cursor was last put, in cells from the top-left, or `nil`
    /// once something has been drawn after it, which moved it on, or a whole
    /// row has been erased (`ESC[2K`), which begins a row's redrawing.
    private(set) var cursor: CellPoint?
    /// Whether the cursor was last shown rather than hidden: hidden, as the
    /// app runner leaves it for the whole run, until something shows it.
    private(set) var cursorVisible = false
    /// The writes that set or restored the window title, or reported progress
    /// (``TerminalHostState``).
    private(set) var hostWrites: [String] = []
    /// What the frames have set on this terminal beyond its cells.
    var hostState = TerminalHostState()

    // The tool: `Tools/Profiling/scroll_output.py`.
    /// `TUI_HEADLESS_STREAM`: every byte this terminal is sent, to a file, so
    /// a tool can play a session's output through a real terminal or a model of
    /// one.
    private let stream: FileHandle?

    init(width: Int, height: Int) {
        size = (width, height)
        if let path = ProcessInfo.processInfo.environment["TUI_HEADLESS_STREAM"], !path.isEmpty {
            _ = FileManager.default.createFile(atPath: path, contents: nil)
            stream = FileHandle(forWritingAtPath: path)
        } else {
            stream = nil
        }
    }

    func getSize() -> (width: Int, height: Int) { size }
    func write(_ string: String) {
        bytesWritten &+= string.utf8.count
        stream?.write(Data(string.utf8))
        if recordsGraphics, string.contains("\u{1B}_G") { graphicsWritten += string }
        if string == "\u{07}" { bellsWritten += 1 }
        if string.hasPrefix(TerminalHostState.saveTitle) || string.hasPrefix(TerminalHostState.restoreTitle)
            || string.hasPrefix("\u{1B}]2;") || string.hasPrefix("\u{1B}]9;")
        {
            hostWrites.append(string)
        }
        // An erase-line sequence (`ESC[2K`) paints the whole row even when
        // trimmedWholeLine omits the redundant trailing spaces after it.
        if cursor != nil, !string.strippedIsEmpty || string.contains("\u{1B}[2K") { cursor = nil }
    }
    func readKeyEvent() -> KeyEvent? { nil }
    func enableRawMode() {}
    func disableRawMode() {}
    func beginFrame() {}
    func endFrame() {}
    // Counted as what a real terminal is sent for it, so the byte total is
    // the emission volume: a frame that repositions more writes more.
    func moveCursor(toRow row: Int, column: Int) {
        write(ANSIRenderer.moveCursor(toRow: row, column: column))
        cursor = CellPoint(x: column - 1, y: row - 1)
    }
    // Written, and counted, as a real terminal is sent them; only the proof of
    // concept that shows the cursor on the focus calls these here.
    func hideCursor() {
        write(ANSIRenderer.hideCursor)
        cursorVisible = false
    }
    func showCursor() {
        write(ANSIRenderer.showCursor)
        cursorVisible = true
    }
    func enterAlternateScreen() {}
    func exitAlternateScreen() {}
}
