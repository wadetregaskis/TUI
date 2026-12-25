//  🖥️ TUI — A Terminal UI framework for Swift
//  ScriptedTerminalInput.swift
//
//  Shared `Terminal.readSource` harnesses for tests that feed scripted bytes,
//  staged chunks, or bounded byte streams into a real `Terminal`.
//
//  Created by LAYERED.work
//  License: MIT

// Built for tests only: a plain `swift build -c release` compiles this file empty (see TUIAppTestSupport in Package.swift).
#if TUI_TEST_SUPPORT && canImport(Testing)

@testable import TUIApp
@testable import TUICore

/// Queued byte buffer attached to `Terminal.readSource`, delivering up to
/// `buffer.count` staged bytes per read.
@MainActor
final class ScriptedTerminalInput {
    var bytes: [UInt8]

    init(bytes: [UInt8] = []) {
        self.bytes = bytes
    }

    func stage(_ more: [UInt8]) {
        bytes.append(contentsOf: more)
    }

    func stage(_ text: String) {
        bytes.append(contentsOf: text.utf8)
    }

    func attach(to terminal: Terminal) {
        unsafe terminal.readSource = { [self] buffer in
            let count = min(self.bytes.count, buffer.count)
            guard count > 0 else { return 0 }
            for index in 0..<count { unsafe buffer[index] = self.bytes[index] }
            self.bytes.removeFirst(count)
            return count
        }
    }

    /// Creates a `Terminal` paced at `readsAtThePollsPace()` and attached to a
    /// new `ScriptedTerminalInput` pre-loaded with `bytes`.
    static func makeTerminal(bytes: [UInt8] = []) -> (Terminal, ScriptedTerminalInput) {
        let terminal = Terminal()
        terminal.readsAtThePollsPace()
        let input = ScriptedTerminalInput(bytes: bytes)
        input.attach(to: terminal)
        return (terminal, input)
    }
}

/// Staged chunk queue attached to `Terminal.readSource`, delivering one staged
/// chunk per read and counting read calls.
@MainActor
final class ScriptedTerminalChunks {
    var reads: [[UInt8]]
    var requests: [String] = []
    private(set) var readCount = 0

    init(reads: [String] = []) {
        self.reads = reads.map { Array($0.utf8) }
    }

    init(chunks: [[UInt8]]) {
        self.reads = chunks
    }

    func attach(to terminal: Terminal, waitForInput: Bool = true) {
        unsafe terminal.readSource = { [self] buffer in
            self.readCount += 1
            guard !self.reads.isEmpty else { return 0 }
            let chunk = self.reads.removeFirst()
            precondition(chunk.count <= buffer.count, "a staged read larger than the buffer")
            for (index, byte) in chunk.enumerated() { unsafe buffer[index] = byte }
            return chunk.count
        }
        terminal.exchangeTransport = .init(
            send: { [self] in self.requests.append($0) },
            waitForInput: { _ in waitForInput })
    }
}

/// Offset-based byte stream attached to `Terminal.readSource` that feeds large
/// payloads in O(n) total work while respecting `readLimit` and `boundaries`.
@MainActor
final class ScriptedByteStream {
    var bytes: [UInt8]
    var offset = 0
    let readLimit: Int
    let boundaries: [Int]

    init(bytes: [UInt8], readLimit: Int = .max, boundaries: [Int] = []) {
        self.bytes = bytes
        self.readLimit = readLimit
        self.boundaries = boundaries
    }

    var isDry: Bool { offset == bytes.count }

    func read(into buffer: UnsafeMutableBufferPointer<UInt8>) -> Int {
        var count = min(bytes.count - offset, buffer.count, readLimit)
        if let next = boundaries.first(where: { $0 > offset }) { count = min(count, next - offset) }
        guard count > 0, let destination = buffer.baseAddress else { return 0 }
        bytes.withUnsafeBufferPointer { source in
            guard let sourceBase = source.baseAddress else { return }
            unsafe destination.update(from: sourceBase + offset, count: count)
        }
        offset += count
        return count
    }

    func attach(to terminal: Terminal) {
        unsafe terminal.readSource = { [self] in unsafe self.read(into: $0) }
    }
}

#endif
