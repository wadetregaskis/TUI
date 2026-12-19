//  🖥️ TUI — A Terminal UI framework for Swift
//  TerminalImageStoreSamePixelsTests.swift
//
//  A picture's pixels are compared as memory, to learn whether the terminal
//  already has the picture: the comparison must say what `==` on the arrays
//  says, a byte at the very end included.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation

@Suite("A picture's pixels compare as their bytes do")
struct TerminalImageStoreSamePixelsTests {
    @Test("Equal bytes in two arrays are the same pixels; a byte, a length or nothing apart is not")
    func samePixels() {
        let pixels = (0..<4_099).map { UInt8(truncatingIfNeeded: $0 &* 31) }
        var copy = pixels
        copy.append(0)
        copy.removeLast()  // the same bytes, in storage of its own
        #expect(TerminalImageStore.samePixels(pixels, copy))
        #expect(TerminalImageStore.samePixels(pixels, pixels))
        #expect(TerminalImageStore.samePixels([], []))
        var last = pixels
        last[last.count - 1] &+= 1
        #expect(!TerminalImageStore.samePixels(pixels, last))
        var first = pixels
        first[0] &+= 1
        #expect(!TerminalImageStore.samePixels(pixels, first))
        #expect(!TerminalImageStore.samePixels(pixels, Array(pixels.dropLast())))
        #expect(!TerminalImageStore.samePixels([], [0]))
    }
}
