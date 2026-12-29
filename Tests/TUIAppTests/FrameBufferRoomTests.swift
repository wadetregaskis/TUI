//  🖥️ TUI — A Terminal UI framework for Swift
//  FrameBufferRoomTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport

/// A picture's pixels go through the terminal's frame buffers, which take
/// turns and keep the room they grew to.
@MainActor
@Suite("The room a terminal's frame buffers keep")
struct FrameBufferRoomTests {
    /// The bytes the two buffers have room for.
    private func room(_ terminal: Terminal) -> Int {
        terminal.frameBuffer.capacity + terminal.lastFrameData.capacity
    }

    private func send(_ content: String, on terminal: Terminal, held: Bool) {
        terminal.beginFrame()
        if held { terminal.beginSynchronizedUpdate() }
        terminal.moveCursor(toRow: 1, column: 1)
        terminal.write(content)
        terminal.endFrame()
    }

    @Test("A frame with a picture in it is let go of once small frames follow", arguments: [false, true])
    func roomIsGivenBack(held: Bool) {
        let (terminal, output) = ScriptedTerminalOutput.terminal()
        let picture = String(repeating: "pixels", count: 300_000)
        for _ in 0..<3 { send(picture, on: terminal, held: held) }
        #expect(room(terminal) >= 2 * picture.utf8.count, "both hold a picture's frame")
        output.clear()
        for index in 0..<3 { send("frame \(index)", on: terminal, held: held) }
        #expect(room(terminal) < 100_000, "\(room(terminal)) bytes are kept")
        #expect(output.writes.count == 3)
        #expect(output.writes.last?.contains("frame 2") == true)
        #expect(terminal.lastFrameData == Array((output.writes.last ?? "").utf8), "the frame dump sees the last frame")
    }

    @Test("Frames that all carry pictures keep their room, and so do frames of text")
    func roomInUseIsKept() {
        let (terminal, _) = ScriptedTerminalOutput.terminal()
        let picture = String(repeating: "pixels", count: 300_000)
        for _ in 0..<2 { send(picture, on: terminal, held: true) }
        let kept = room(terminal)
        for _ in 0..<4 { send(String(picture.prefix(1_000_000)), on: terminal, held: true) }
        #expect(room(terminal) == kept)

        let (plain, _) = ScriptedTerminalOutput.terminal()
        let screen = String(repeating: "text ", count: 20_000)
        for _ in 0..<2 { send(screen, on: plain, held: true) }
        let textRoom = room(plain)
        for _ in 0..<4 { send("a cell", on: plain, held: true) }
        #expect(room(plain) == textRoom, "a screenful of text is not large")
    }
}
