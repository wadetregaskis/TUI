//  🖥️ TUI — A Terminal UI framework for Swift
//  EditorLines.swift
//
//  A TextEditor's lines, read from its text's bytes as each is asked for:
//  what a layout's lines are, where every line was once made and kept as a
//  string of its own beside the text.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIFoundation

/// A text's lines, each made from its bytes when it is asked for: the bytes
/// between where one line starts and the break before the next.
///
/// Not every line made up front and kept, as an editor's layout once had
/// them: 1.95 M lines of 100 MB of Markdown took 600 ms to make, in a debug
/// build, and three times the text's bytes to keep. Here they cost the starts
/// a layout keeps anyway, and a line asked for again soon after is served
/// from a few kept (``LineCache``): a frame's rows and a key's edits ask for
/// the same few lines many times.
///
/// A line is its bytes' characters as a string of their own splits them
/// (``TextCharacters/init(_:)-(String)``): what the layout's lines always
/// were, its edits' lines being made that way too
/// (``EditorLayout/segmented(_:)``).
struct EditorLines: RandomAccessCollection {
    typealias Indices = Range<Int>

    /// The text the lines are of: native and contiguous, so its bytes are
    /// read by offset.
    let text: String

    /// Where each line starts in ``text``, in bytes: never empty, but for
    /// lines held as an array.
    let starts: [Int]

    /// The lines, where they are held as an array rather than read from a
    /// text (``init(_:)``).
    private let array: [TextCharacters]?

    /// The lines made lately, shared by the copies of this value.
    private let cache: LineCache

    /// The lines of `text`, which start at `starts`
    /// (``EditorLayout/lineBreaks(in:)``).
    init(text: String, starts: [Int]) {
        var text = text
        // Bridged text read as UTF-8 once, so the offsets below are O(1).
        text.makeContiguousUTF8()
        self.text = text
        self.starts = starts.isEmpty ? [0] : starts
        array = nil
        cache = LineCache()
    }

    /// `lines`, as they are: what a test, or an edit's lines, hands over,
    /// with no text of their own. One empty line where `lines` is empty.
    init(_ lines: [TextCharacters]) {
        text = ""
        starts = []
        array = lines.isEmpty ? [[]] : lines
        cache = LineCache()
    }

    /// One empty line.
    static var empty: Self { Self(text: "", starts: [0]) }

    var startIndex: Int { 0 }
    var endIndex: Int { array?.count ?? starts.count }

    /// Whether the lines are read from ``text``, at ``starts``, rather than
    /// held as an array.
    var isReadFromText: Bool { array == nil }

    /// Line `index`: made from its bytes, unless it was made lately.
    subscript(index: Int) -> TextCharacters {
        if let array { return array[index] }
        if let kept = cache.line(index) { return kept }
        let line = made(index)
        cache.keep(line, as: index)
        return line
    }

    /// Line `index` made from its bytes, and not kept: for a pass over every
    /// line, which would put out the lines a frame keeps asking for.
    func uncached(_ index: Int) -> TextCharacters {
        if let array { return array[index] }
        return made(index)
    }

    /// Told of every line made from its bytes, while a task binds it: the
    /// test seam that counts how many lines a frame makes.
    @TaskLocal static var madeReporter: TaskLocalReporter<Void>?

    /// Line `index` made from its bytes.
    private func made(_ index: Int) -> TextCharacters {
        Self.madeReporter?()
        let bytes = bytes(ofLine: index)
        let utf8 = text.utf8
        if let line = utf8.withContiguousStorageIfAvailable({ buffer in
            // Whole lines of a string's own bytes: valid UTF-8.
            // swiftlint:disable:next optional_data_string_conversion
            TextCharacters(unsafe String(decoding: UnsafeBufferPointer(rebasing: buffer[bytes]), as: UTF8.self))
        }) {
            return line
        }
        let lower = utf8.index(utf8.startIndex, offsetBy: bytes.lowerBound)
        return TextCharacters(text[lower..<utf8.index(lower, offsetBy: bytes.count)])
    }

    /// Line `index`'s bytes in ``text``, its break left out: a CRLF's two
    /// bytes, a CR's or an LF's one.
    func bytes(ofLine index: Int) -> Range<Int> {
        let lower = starts[index]
        let utf8 = text.utf8
        guard index + 1 < starts.count else { return lower..<utf8.count }
        var upper = starts[index + 1] - 1
        if upper > lower, Self.byte(upper, of: text) == 0x0A, Self.byte(upper - 1, of: text) == 0x0D { upper -= 1 }
        return lower..<upper
    }

    /// The byte at `offset` in `text`.
    private static func byte(_ offset: Int, of text: String) -> UInt8 {
        let utf8 = text.utf8
        return utf8.withContiguousStorageIfAvailable { unsafe $0[offset] }
            ?? utf8[utf8.index(utf8.startIndex, offsetBy: offset)]
    }
}

extension EditorLines: ExpressibleByArrayLiteral {
    init(arrayLiteral lines: TextCharacters...) {
        self.init(lines)
    }
}

extension EditorLines: Equatable {
    /// Whether the two are the same lines: each the other's, as two arrays of
    /// them are equal.
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.elementsEqual(rhs)
    }
}

/// The lines an ``EditorLines`` made lately, a few by their index: a
/// reference, so a line made through one copy is there for the others.
///
/// Each line has one place, its index's remainder by the places' count, so a
/// frame's run of lines one after another never puts one out for another.
private final class LineCache {
    /// How many lines are kept: more than a screen has rows.
    static let places = 256

    /// The places, made with the first line kept.
    private var lines: [(index: Int, line: TextCharacters)?] = []

    /// Line `index`, where it is kept.
    func line(_ index: Int) -> TextCharacters? {
        guard !lines.isEmpty, let kept = lines[index % Self.places], kept.index == index else { return nil }
        return kept.line
    }

    /// Keeps `line` as line `index`, in place of the line kept there.
    func keep(_ line: TextCharacters, as index: Int) {
        if lines.isEmpty { lines = Array(repeating: nil, count: Self.places) }
        lines[index % Self.places] = (index, line)
    }
}
