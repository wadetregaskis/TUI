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

    /// The text the lines are of (``EditorStorage``).
    private(set) var storage: EditorStorage

    /// Where each line starts in a `String` ``storage``, in bytes: never
    /// empty, but for lines held as an array, and for a buffer's, whose tree
    /// counts its lines.
    let starts: [Int]

    /// How many lines there are.
    private let lineCount: Int

    /// The lines, where they are held as an array rather than read from a
    /// text (``init(_:)``).
    private let array: [TextCharacters]?

    /// The lines made lately, shared by the copies of this value.
    private let cache: LineCache

    /// The lines of `text`, which start at `starts`
    /// (``EditorLayout/lineBreaks(in:)``).
    init(text: String, starts: [Int]) {
        self.init(storage: EditorStorage(text), starts: starts)
    }

    /// The lines of `storage`: a `String`'s, which start at `starts`, or a
    /// buffer's, which the tree finds.
    init(storage: EditorStorage, starts: [Int]) {
        self.storage = storage
        switch storage {
        case .string:
            self.starts = starts.isEmpty ? [0] : starts
            lineCount = self.starts.count
        case .buffer(let buffer):
            self.starts = []
            lineCount = buffer.lineCount
        }
        array = nil
        cache = LineCache()
    }

    /// `lines`, as they are: what a test, or an edit's lines, hands over,
    /// with no text of their own. One empty line where `lines` is empty.
    init(_ lines: [TextCharacters]) {
        storage = .empty
        starts = []
        let array: [TextCharacters] = lines.isEmpty ? [[]] : lines
        self.array = array
        lineCount = array.count
        cache = LineCache()
    }

    /// One empty line.
    static var empty: Self { Self(storage: .empty, starts: [0]) }

    var startIndex: Int { 0 }
    var endIndex: Int { lineCount }

    /// Whether the lines are read from ``storage``, at ``starts``, rather
    /// than held as an array.
    var isReadFromText: Bool { array == nil }

    /// Replaces ``storage`` with `other` when both are `String` storages
    /// already proven byte-equal, so subsequent asks with `other` hit O(1)
    /// pointer identity without holding two copies of the document alive.
    mutating func adoptEqualStorage(_ other: EditorStorage) {
        guard isReadFromText, case .string = storage, case .string = other else { return }
        storage = other
    }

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
        return storage.characters(in: bytes(ofLine: index))
    }

    /// Where line `index` starts in ``storage``, in bytes.
    func start(ofLine index: Int) -> Int {
        if case .buffer(let buffer) = storage { return buffer.lineStart(index) }
        return starts[index]
    }

    /// The line the byte at `offset` is in, a line's break counted as its
    /// own: the last line for an offset past the text.
    func line(containingUTF8Offset offset: Int) -> Int {
        if case .buffer(let buffer) = storage {
            return buffer.line(containing: TextBuffer.Index(Swift.min(Swift.max(0, offset), buffer.utf8Count)))
        }
        return Self.lastIndex(in: starts, atOrBefore: offset)
    }

    /// The last index of `starts`, ascending from 0, whose value is at most
    /// `value`.
    private static func lastIndex(in starts: [Int], atOrBefore value: Int) -> Int {
        var low = 0
        var high = starts.count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if starts[middle] <= value { low = middle } else { high = middle - 1 }
        }
        return low
    }

    /// Line `index`'s bytes in ``storage``, its break left out: a CRLF's two
    /// bytes, a CR's or an LF's one.
    func bytes(ofLine index: Int) -> Range<Int> {
        if case .buffer(let buffer) = storage {
            let range = buffer.lineRange(index)
            return range.lowerBound.offset..<range.upperBound.offset
        }
        let lower = starts[index]
        guard index + 1 < starts.count else { return lower..<storage.utf8Count }
        var upper = starts[index + 1] - 1
        if upper > lower, storage.byte(at: upper) == 0x0A, storage.byte(at: upper - 1) == 0x0D { upper -= 1 }
        return lower..<upper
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
