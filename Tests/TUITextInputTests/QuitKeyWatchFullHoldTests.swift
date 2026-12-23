//  🖥️ TUI — A Terminal UI framework for Swift
//  QuitKeyWatchFullHoldTests.swift
//
//  The quit key's watch beside a large paste into an app that has stalled: it
//  held 64 KiB, looked no further, and went round without a pause while the
//  rest waited.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp

#if !canImport(WASILibc) && !os(Windows)  // neither has the watch thread, nor the shared input it reads
@Suite("The quit key's watch, with more input than a terminal queues")
struct QuitKeyWatchFullHoldTests {
    /// A pipe neither end of which waits.
    private func makePipe() throws -> (read: Int32, write: Int32) {
        var ends: [Int32] = [-1, -1]
        try unsafe #require(pipe(&ends) == 0)
        for end in ends { _ = fcntl(end, F_SETFL, fcntl(end, F_GETFL) | O_NONBLOCK) }
        return (ends[0], ends[1])
    }

    /// Writes as much of `count` bytes of text as the pipe has room for.
    private func write(_ count: Int, to descriptor: Int32) {
        let text = [UInt8](repeating: 0x61, count: count)
        _ = unsafe Foundation.write(descriptor, text, text.count)
    }

    @Test("The key is found after a paste longer than 64 KiB")
    func keyAfterALongPaste() throws {
        let pipe = try makePipe()
        defer {
            close(pipe.read)
            close(pipe.write)
        }
        let input = SharedStandardInput(descriptor: pipe.read)
        var unread: [UInt8]? = []
        for _ in 0..<10 {
            write(8192, to: pipe.write)
            unread = input.holdWaitingInput()
        }
        _ = unsafe Foundation.write(pipe.write, [0x1C as UInt8], 1)
        unread = input.holdWaitingInput()
        #expect(unread?.count == 81_921)
        #expect(UnreadQuitKey.isIn(unread ?? [], byte: 0x1C))
    }

    @Test("Full, it says that it took nothing, for the watch to wait before it looks again")
    func fullHoldSaysSo() throws {
        let pipe = try makePipe()
        defer {
            close(pipe.read)
            close(pipe.write)
        }
        let input = SharedStandardInput(descriptor: pipe.read)
        var unread: [UInt8]? = []
        // 1.3 MiB, a write at a time.
        for _ in 0..<160 {
            write(8192, to: pipe.write)
            unread = input.holdWaitingInput()
        }
        #expect(unread == nil)
        #expect(input.holdsInput)
    }
}
#endif
