//  🖥️ TUI — A Terminal UI framework for Swift
//  TerminalInputChunkingTests.swift
//
//  Metamorphic byte-boundary chunking property test for Terminal input decoding.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIFoundation
@testable import TUITestSupport

@MainActor
@Suite("Terminal input decoding byte-boundary chunking")
struct TerminalInputChunkingTests {
    private static let focusIn: [UInt8] = Array("\u{1B}[I".utf8)
    private static let focusOut: [UInt8] = Array("\u{1B}[O".utf8)

    private final class ByteBox { var bytes: [UInt8] = [] }

    private func makeTerminal() -> (Terminal, ([UInt8]) -> Void) {
        let terminal = Terminal()
        terminal.readsAtThePollsPace()
        let box = ByteBox()
        unsafe terminal.readSource = { buffer in
            guard !box.bytes.isEmpty else { return 0 }
            let count = min(box.bytes.count, buffer.count)
            for index in 0..<count { unsafe buffer[index] = box.bytes[index] }
            box.bytes.removeFirst(count)
            return count
        }
        return (terminal, { box.bytes.append(contentsOf: $0) })
    }

    private func events(_ terminal: Terminal, pumps: Int = 12) -> [TerminalInput] {
        (0..<pumps).compactMap { _ in terminal.readEvent() }
    }

    /// Deterministic PRNG for repeatable random byte-boundary chunkings.
    private struct ChunkPRNG: RandomNumberGenerator {
        var state: UInt64

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var mixed = state
            mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
            mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
            return mixed ^ (mixed >> 31)
        }
    }

    /// Feeds `stream` in `chunkSizes` and drains every ready event between
    /// chunks without idling past the lone-ESC window until the final chunk.
    private func decodeChunked(_ stream: [UInt8], chunkSizes: [Int]) -> [TerminalInput] {
        let (terminal, stage) = makeTerminal()
        var index = 0
        var sizeIndex = 0
        var decoded: [TerminalInput] = []
        while index < stream.count {
            let step = max(1, chunkSizes[sizeIndex % chunkSizes.count])
            sizeIndex += 1
            let end = min(stream.count, index + step)
            stage(Array(stream[index..<end]))
            index = end
            while let event = terminal.readEvent() {
                decoded.append(event)
            }
        }
        decoded += events(terminal)
        return decoded
    }

    @Test("Composite input stream decodes identically across fixed and random byte chunkings")
    func compositeStreamInvariantAcrossByteChunkings() {
        let stream: [UInt8] = Array("\u{1B}[A".utf8)
            + Array("\u{1B}[1;5C".utf8)
            + Array("\u{1B}[<0;10;5M".utf8)
            + Array("\u{1B}[<0;10;5m".utf8)
            + Array("\u{1B}OP".utf8)
            + Array("\u{1B}OQ".utf8)
            + Array("é你🎉".utf8)
            + Array("\u{1B}[200~hello 你好\u{1B}[201~".utf8)
            + Array("\u{1B}[?63;1;2c".utf8)
            + Self.focusIn
            + Array("\u{1B}[B".utf8)
            + Self.focusOut
            + Array("z".utf8)

        let bulk = decodeChunked(stream, chunkSizes: [stream.count])
        let leaked = bulk.filter { event in
            guard case .key(let key) = event else { return false }
            return key.key == .escape || key.key == .character("[") || key.key == .character("O")
                || key.key == .character("?") || key.key == .character(";") || key.key == .character("c")
        }
        #expect(leaked.isEmpty, "bulk decoding leaked escape/introducer characters: \(leaked)")
        #expect(bulk.contains(.key(KeyEvent(key: .up))))
        #expect(bulk.contains(.key(KeyEvent(key: .down))))
        #expect(bulk.contains(.key(KeyEvent(key: .right, ctrl: true))))
        #expect(bulk.contains(.key(KeyEvent(key: .f1))))
        #expect(bulk.contains(.key(KeyEvent(key: .f2))))
        #expect(bulk.contains(.key(KeyEvent(character: "é"))))
        #expect(bulk.contains(.key(KeyEvent(character: "你"))))
        #expect(bulk.contains(.key(KeyEvent(character: "🎉"))))
        #expect(bulk.contains(.focusChanged(isFocused: true)))
        #expect(bulk.contains(.focusChanged(isFocused: false)))
        #expect(bulk.last == .key(KeyEvent(character: "z")))

        for size in 1...3 {
            let chunked = decodeChunked(stream, chunkSizes: [size])
            #expect(chunked == bulk, "chunk size \(size) diverged:\n  got:  \(chunked)\n  bulk: \(bulk)")
        }

        var rng = ChunkPRNG(state: 0x5EED_1234_ABCD_5678)
        for trial in 0..<20 {
            let pattern = (0..<12).map { _ in Int.random(in: 1...7, using: &rng) }
            let chunked = decodeChunked(stream, chunkSizes: pattern)
            #expect(chunked == bulk, "trial \(trial) chunks \(pattern) diverged:\n  got:  \(chunked)\n  bulk: \(bulk)")
        }
    }
}
