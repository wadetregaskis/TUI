//  🖥️ TUI — A Terminal UI framework for Swift
//  TextBufferBench.swift
//
//  `Stress --text-buffer`: what a `TextBuffer` costs at 1, 16, 100 and 512
//  MB, measured as the chunked text model's design measured its prototype
//  (stage 2's target): a key typed, scattered and erased with the version
//  before it held, a line found both ways, two versions a key apart
//  compared, the buffer built from a `String` and made one again, and the
//  memory it takes beyond the text. A `String`'s key, which copies the text
//  while the version before is held, beside it.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
@_spi(TextBuffer) import TUITextInput

/// The `--text-buffer` mode.
enum TextBufferBench {
    /// Samples of each per-operation measurement; the median is reported.
    private static let samples = 2_000
    /// Builds and whole-text copies, which are slow at 512 MB: the median of these.
    private static let wholeRuns = 3

    /// Measures each size in MB (of 2^20 bytes) and prints a block for each.
    static func run(sizes: [Int]) -> Int32 {
        print("TextBuffer, release; medians; the version before each edit held")
        for size in sizes { measure(megabytes: size) }
        return 0
    }

    /// A seeded generator: the same text and places every run.
    private struct Seeded: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var mixed = state
            mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
            mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
            return mixed ^ (mixed >> 31)
        }
    }

    /// Markdown-like lines averaging about 57 bytes, a few not ASCII, as the
    /// design's prototype measured: `megabytes` of them.
    static func text(megabytes: Int) -> String {
        var random = Seeded(state: 1_220)
        let words = [
            "the", "editor", "reads", "a", "line", "of", "text", "chunk", "tree", "node", "counts", "bytes", "and", "breaks",
            "café", "naïve", "terminal", "frame", "row", "caret", "—", "value", "copy", "shared", "path", "leaf",
        ]
        var block = ""
        while block.utf8.count < 1 << 18 {
            let count = Int.random(in: 8...15, using: &random)
            let line = (0..<count).map { _ in words.randomElement(using: &random)! }.joined(separator: " ")
            switch Int.random(in: 0..<12, using: &random) {
            case 0: block += "## " + line + "\n"
            case 1, 2: block += "- " + line + "\n"
            case 3: block += "\n"
            default: block += line.prefix(1).uppercased() + line.dropFirst() + ".\n"
            }
        }
        let target = megabytes << 20
        var text = String(repeating: block, count: target / block.utf8.count)
        text += String(block.utf8.prefix(target - text.utf8.count).map { $0 < 0x80 ? Character(UnicodeScalar($0)) : "?" })
        return text
    }

    /// One size's block.
    private static func measure(megabytes: Int) {
        let text = text(megabytes: megabytes)
        var random = Seeded(state: UInt64(megabytes))
        print("\n\(megabytes) MB: \(text.utf8.count) bytes")

        // Built from a String, and the memory it takes beyond the text.
        let allocatedBefore = allocatedBytes()
        var builds: [Double] = []
        var buffer = TextBuffer()
        for run in 0..<wholeRuns {
            buffer = TextBuffer()
            let start = ContinuousClock.now
            let built = TextBuffer(text)
            builds.append(seconds(since: start))
            buffer = built
            if run == 0, let before = allocatedBefore, let after = allocatedBytes() {
                let beyond = Double(after - before - text.utf8.count)
                let percent = 100 * beyond / Double(text.utf8.count)
                print(row("memory beyond the text", "\(format(beyond / 1_048_576, 1)) MB (\(format(percent, 1))%)"))
            }
        }
        print(row("built from a String", milliseconds(median(builds))))
        print(row("lines, chunks", "\(buffer.lineCount), \(buffer.chunks.count { _ in true })"))

        var held = buffer
        let middle = buffer.utf8Offset(of: buffer.index(ofLine: buffer.lineCount / 2))
        print(row("a key, typing", microseconds(median(edits(&buffer, &held) { buffer, step in
            buffer.insert(contentsOf: "x", at: buffer.index(atUTF8Offset: middle + step))
        }))))
        let places = (0..<samples).map { _ in Int.random(in: 0...text.utf8.count, using: &random) }
        print(row("a key, scattered", microseconds(median(edits(&buffer, &held) { buffer, step in
            buffer.insert(contentsOf: "x", at: buffer.index(atUTF8Offset: places[step]))
        }))))
        let end = middle + samples
        print(row("Backspace", microseconds(median(edits(&buffer, &held) { buffer, step in
            let caret = end - step
            buffer.removeSubrange(buffer.index(atUTF8Offset: caret - 1)..<buffer.index(atUTF8Offset: caret))
        }))))
        readings(buffer, &random)
        comparisons(buffer, &random)
        stringKeys(text, at: middle)
    }

    /// Lines found both ways, and the text made one string.
    private static func readings(_ buffer: TextBuffer, _ random: inout Seeded) {
        var checksum = 0
        let lines = (0..<samples).map { _ in Int.random(in: 0..<buffer.lineCount, using: &random) }
        print(row("a line's start, by its number", microseconds(median(lines.map { line in
            let start = ContinuousClock.now
            checksum &+= buffer.utf8Offset(of: buffer.index(ofLine: line))
            return seconds(since: start)
        }))))
        let offsets = (0..<samples).map { _ in buffer.index(atUTF8Offset: Int.random(in: 0...buffer.utf8Count, using: &random)) }
        print(row("the line holding an index", microseconds(median(offsets.map { index in
            let start = ContinuousClock.now
            checksum &+= buffer.line(containing: index)
            return seconds(since: start)
        }))))
        let wholes = (0..<wholeRuns).map { _ in
            let start = ContinuousClock.now
            checksum &+= buffer.string.utf8.count
            return seconds(since: start)
        }
        print(row("the whole text made a String", milliseconds(median(wholes))))
        print(row("checksum", "\(checksum)"))
    }

    /// Two versions a key apart compared: one letter changed for another.
    private static func comparisons(_ buffer: TextBuffer, _ random: inout Seeded) {
        var times: [Double] = []
        var equal = 0
        for _ in 0..<(samples / 4) {
            var other = buffer
            let line = other.lineRange(Int.random(in: 0..<other.lineCount, using: &random))
            guard line.lowerBound < line.upperBound else { continue }
            let next = other.index(atUTF8Offset: other.utf8Offset(of: line.lowerBound) + 1)
            let letter = other[line.lowerBound..<next]
            other.replaceSubrange(line.lowerBound..<next, with: letter == "x" ? "y" : "x")
            let start = ContinuousClock.now
            if other == buffer { equal += 1 }
            times.append(seconds(since: start))
        }
        print(row("== a key apart", "\(microseconds(median(times))) (\(equal) equal)"))
    }

    /// A `String`'s key while the version before it is held: a copy.
    private static func stringKeys(_ text: String, at offset: Int) {
        var string = text
        var held = string
        let runs = 20
        let times = (0..<runs).map { step in
            let start = ContinuousClock.now
            string.insert("x", at: string.utf8.index(string.utf8.startIndex, offsetBy: offset + step))
            let time = seconds(since: start)
            held = string
            return time
        }
        print(row("a String's key, typing", milliseconds(median(times))) + " (\(held.utf8.count) bytes)")
    }

    /// Times `samples` edits made by `edit`, `held` holding the version
    /// before each, as an app's model does until the editor writes the next.
    private static func edits(
        _ buffer: inout TextBuffer, _ held: inout TextBuffer, _ edit: (inout TextBuffer, Int) -> Void
    ) -> [Double] {
        (0..<samples).map { step in
            held = buffer
            let start = ContinuousClock.now
            edit(&buffer, step)
            return seconds(since: start)
        }
    }

    /// The bytes the process has allocated and not freed, or `nil` where
    /// the platform won't say. Not the footprint, which keeps what an
    /// earlier size freed and this one reuses.
    private static func allocatedBytes() -> Int? {
        #if canImport(Darwin)
        var statistics = malloc_statistics_t()
        unsafe malloc_zone_statistics(nil, &statistics)
        return Int(statistics.size_in_use)
        #else
        return nil
        #endif
    }

    // MARK: - Printing

    private static func seconds(since start: ContinuousClock.Instant) -> Double {
        let (seconds, attoseconds) = (ContinuousClock.now - start).components
        return Double(seconds) + Double(attoseconds) * 1e-18
    }

    private static func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        return sorted.isEmpty ? 0 : sorted[sorted.count / 2]
    }

    private static func format(_ value: Double, _ decimals: Int) -> String {
        value.formatted(.number.precision(.fractionLength(decimals)).grouping(.never).locale(Locale(identifier: "en_US_POSIX")))
    }

    private static func microseconds(_ seconds: Double) -> String { "\(format(seconds * 1e6, 2)) µs" }

    private static func milliseconds(_ seconds: Double) -> String { "\(format(seconds * 1e3, 2)) ms" }

    private static func row(_ name: String, _ value: String) -> String {
        "  " + name.padding(toLength: 32, withPad: " ", startingAt: 0) + value
    }
}
