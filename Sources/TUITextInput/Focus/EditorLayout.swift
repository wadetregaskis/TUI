//  🖥️ TUI — A Terminal UI framework for Swift
//  EditorLayout.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

/// A ``TextEditor``'s document laid out: split into lines once for each text
/// the binding holds, rather than once per use.
///
/// The editor used to split its whole document into lines four times over: in
/// its measure, its render, every key's handling and every pointer event's.
/// Its handler keeps one of these instead, keyed by the text it was made from.
/// An untouched document costs one string comparison a frame — `String ==`
/// answers from the storage when the binding hands back the same string — and
/// an edit, which the editor writes itself, is made from the layout before it
/// (``replacing(_:)``, ``laidOut(_:reusingStorage:)``): the lines it changed
/// are spliced into the text's bytes and wrapped again, and the rest are kept
/// as they are, so a key costs the lines it touched and not the document.
final class EditorLayout {
    /// The text laid out, as its lines read it (``EditorStorage``).
    var storage: EditorStorage { lines.storage }

    /// Adopts an already-verified byte-equal `String` storage so later
    /// `hasSameBytes(as:)` checks against `other` take the O(1) address path.
    func adoptEqualStorage(_ other: EditorStorage) {
        lines.adoptEqualStorage(other)
    }

    /// The text laid out, as one `String`: the text of an editor bound to
    /// one, which its handler compares with the binding's.
    var text: String { storage.string }

    /// Its lines, as characters, a newline between each and the next, each
    /// made from the text's bytes when it is asked for. Never empty: an
    /// empty text is one empty line.
    private(set) var lines: EditorLines

    /// The line ending separator detected from the text ("\n", "\r\n", or "\r").
    let lineEnding: String

    /// Where line `line` starts in the text, in UTF-8 bytes.
    func lineStart(_ line: Int) -> Int { lines.start(ofLine: line) }

    /// Where each line starts in the text, in characters: a line break is
    /// one. Empty for a buffer's: a `String` binding's selection is in
    /// characters, a buffer's is not, and nothing else asks.
    private(set) var characterStarts: [Int]

    /// Whether every line break in the text is ``lineEnding``, so the text is
    /// its lines joined by it, byte for byte, and an edit can be spliced into
    /// it (``replacing(lines:)``). A text that mixes them is joined afresh by
    /// each edit, which writes every break as ``lineEnding``.
    let hasOneLineEnding: Bool

    /// The lines wrapped at the widths asked for this frame and the last
    /// (``wrapped(width:tabWidth:)``), each with the frame that last asked,
    /// and the same rows spaced by the line heights last asked for
    /// (``wrapped(width:tabWidth:gaps:)``).
    var wrappings: [(rows: WrappedRows, tabWidth: TabWidth, frame: UInt, spaced: (gaps: [Int], rows: WrappedRows)?)] = []

    /// The frame the wrappings are stamped with, moved on by ``endFrame()``.
    var frame: UInt = 0

    /// How many times this layout has wrapped its lines: what shows a frame
    /// served from the wrappings it kept rather than wrapping again.
    var wrapsMade = 0

    /// The cells of the lines an editor that scrolls sideways drew or put the
    /// caret on (``cells(ofLine:tabWidth:)``), by line, each with the frame
    /// that last asked: carried through an edit but for the lines it replaced
    /// (``laidOut(_:reusingStorage:)``), and let go a frame after the last
    /// that asked (``endFrame()``), so only the lines on screen keep any.
    var lineCells: [Int: (cells: LineCells, frame: UInt)] = [:]

    /// The widest line an editor that scrolls sideways has had on screen, for
    /// its horizontal scroll bar: `nil` before one is drawn.
    ///
    /// Not the text's widest. Finding that reads every character, in a file
    /// that may be many megabytes; this is taken from ``lineCells``, which a
    /// frame makes for the lines it draws, so it costs nothing more at any
    /// length of text. It grows as wider lines come into view and shrinks only
    /// when an edit shortens the line itself, so typing elsewhere, or scrolling
    /// back, leaves the bar's thumb as it was. A text replaced whole starts
    /// again.
    var widestLine: WidestLine?

    /// A line, its cells, and the tab stops they were counted with.
    struct WidestLine: Equatable {
        var line: Int
        var cells: Int
        var tabWidth: TabWidth
    }

    /// Told of every text split into lines whole (``init(text:)``), while a
    /// task binds it: the test seam that counts how often a frame lays a
    /// document out, as `DroppedMember.reporter` is one for its reports.
    @TaskLocal static var buildReporter: TaskLocalReporter<Void>?

    // EDMEM-1 (2026-11-22): the byte-wise split replaced one on `Character`
    // comparisons.
    /// Splits `text` into its lines.
    ///
    /// Each line is its bytes between the breaks ``lineBreaks(in:)`` finds, a
    /// byte at a time: not the text split on `Character` comparisons, which
    /// walked every character of it. A line break is a character of its own
    /// (GB4, GB5), so a line's bytes are the characters the split found. The
    /// lines are made as they are asked for (``EditorLines``).
    convenience init(text: String) {
        Self.buildReporter?()
        self.init(text: text, breaks: Self.lineBreaks(in: text))
    }

    /// The layout of `text`, the editor's own edit, written as its lines
    /// joined by `lineEnding`.
    convenience init(text: String, lineEnding: String) {
        self.init(text: text, lineEnding: lineEnding, breaks: Self.lineBreaks(in: text))
    }

    /// The layout of `text`, whose breaks the caller has found.
    private init(text: String, lineEnding: String? = nil, breaks: (starts: [Int], ending: String, isUniform: Bool)) {
        self.lines = EditorLines(text: text, starts: breaks.starts)
        self.lineEnding = lineEnding ?? breaks.ending
        self.hasOneLineEnding = breaks.isUniform
        self.characterStarts =
            Self.asciiCharacterStarts(of: text, breaks: breaks, lineCount: self.lines.count)
            ?? Self.characterStarts(of: self.lines, in: text)
    }

    /// Where each line of `text` starts in characters, read from `breaks`,
    /// where each starts in bytes, where `text` is ASCII with one kind of line
    /// break: each byte a character, and each break one, so a line starts as
    /// many characters in as bytes, less one for each CRLF before it. `nil`
    /// otherwise, or where the breaks are not `lineCount` lines'.
    ///
    /// A text of LFs or of CRs shares the byte starts' array. Counted from
    /// each line's characters, the starts of 1.95 M lines took 265 ms in a
    /// debug build.
    private static func asciiCharacterStarts(
        of text: String, breaks: (starts: [Int], ending: String, isUniform: Bool), lineCount: Int
    ) -> [Int]? {
        guard breaks.isUniform, breaks.starts.count == lineCount, TextBytes.isASCII(text) else {
            return nil
        }
        guard breaks.ending == "\r\n" else { return breaks.starts }
        var starts = breaks.starts
        starts.withUnsafeMutableBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return }
            var index = 0
            while index < buffer.count {
                unsafe base[index] -= index
                index += 1
            }
        }
        return starts
    }

    /// The layout of `buffer`: its lines, and its kinds of line break, from the
    /// tree, which counts them.
    ///
    /// - Parameter lineEnding: The ending of the editor's own edit, written
    ///   as its lines joined by it; `nil` for the one the text uses.
    convenience init(buffer: TextBuffer, lineEnding: String? = nil) {
        Self.buildReporter?()
        let breaks = Self.lineBreakKinds(of: buffer)
        self.init(
            storage: .buffer(buffer), lineEnding: lineEnding ?? breaks.ending, lineStarts: [], characterStarts: [],
            hasOneLineEnding: breaks.isUniform)
    }

    /// The layout of `storage`: a `String`'s lines split (``init(text:)``),
    /// a buffer's read from its tree (``init(buffer:lineEnding:)``).
    convenience init(storage: EditorStorage) {
        switch storage {
        case .string(let text): self.init(text: text)
        case .buffer(let buffer): self.init(buffer: buffer)
        }
    }

    /// The layout of `storage`, the editor's own edit, written as its lines
    /// joined by `lineEnding`.
    convenience init(storage: EditorStorage, lineEnding: String) {
        switch storage {
        case .string(let text): self.init(text: text, lineEnding: lineEnding)
        case .buffer(let buffer): self.init(buffer: buffer, lineEnding: lineEnding)
        }
    }

    /// A layout made by ``laidOut(_:reusingStorage:)``, with its parts
    /// worked out there.
    private init(
        storage: EditorStorage, lineEnding: String, lineStarts: [Int], characterStarts: [Int], hasOneLineEnding: Bool = true
    ) {
        self.lines = EditorLines(storage: storage, starts: lineStarts)
        self.lineEnding = lineEnding
        self.characterStarts = characterStarts
        self.hasOneLineEnding = hasOneLineEnding
    }

    /// Where each of `lines`, `text`'s, starts, in characters, a line break
    /// between each and the next.
    ///
    /// A line holds no break, so one of ASCII has a character a byte, and only
    /// the others are made to be counted: one dash in a long document was
    /// enough to have every line of it made.
    private static func characterStarts(of lines: EditorLines, in text: String) -> [Int] {
        var starts: [Int] = []
        starts.reserveCapacity(lines.count)
        text.utf8.withContiguousStorageIfAvailable { utf8 in
            let bytes = UnsafeRawBufferPointer(utf8)
            var next = 0
            // The first byte at or after the line's start that isn't ASCII.
            var nonASCII = unsafe TextBytes.firstNonASCII(in: bytes, from: 0)
            for index in 0..<lines.count {
                starts.append(next)
                let line = lines.bytes(ofLine: index)
                if nonASCII < line.lowerBound {
                    nonASCII = unsafe TextBytes.firstNonASCII(in: bytes, from: line.lowerBound)
                }
                next += (nonASCII < line.upperBound ? lines.uncached(index).count : line.count) + 1
            }
        }
        guard starts.isEmpty else { return starts }
        var next = 0
        for index in 0..<lines.count {
            starts.append(next)
            next += lines.uncached(index).count + 1
        }
        return starts
    }
}

// MARK: - An edit

extension EditorLayout {
    /// An edit to a layout's lines, as ``replacing(_:)`` makes it: the text it
    /// leaves, and what of the lines it changed, to be laid out
    /// (``laidOut(_:reusingStorage:)``) once the binding has taken the text.
    struct Edit {
        /// The text with the edit made.
        let storage: EditorStorage
        /// The text with the edit made, as one `String`: what an editor bound
        /// to one writes to its binding.
        var text: String { storage.string }
        /// The lines of the layout before it that the edit replaced
        /// (``EditorLayout/lines`` indices), and those of the layout after it
        /// that took their place.
        let replaced: Range<Int>
        let replacement: Range<Int>
        /// The lines in ``replacement``, each as its string's characters, where
        /// the edit was made of them; `nil` for Replace All's, made from the
        /// text's bytes, whose lines are read from ``storage``
        /// (``line(_:)``).
        let made: [TextCharacters]?
        /// Where they start in the text, in bytes and in characters.
        let lineStarts: [Int]
        let characterStarts: [Int]
        /// How long a line's break is, and where the last of them ends, before
        /// its own: what ``line(_:)`` reads a line by.
        let endingLength: Int
        let end: Int
        /// How far the lines after them moved, in bytes and in characters.
        let byteShift: Int
        let characterShift: Int

        /// Line `index` of ``replacement``, counted from its first.
        func line(_ index: Int) -> TextCharacters {
            if let made { return made[index] }
            let end = index + 1 < lineStarts.count ? lineStarts[index + 1] - endingLength : end
            return storage.characters(in: lineStarts[index]..<end)
        }

        /// Every line in ``replacement``: made, where the edit was not made of
        /// them.
        var lines: [TextCharacters] { made ?? (0..<replacement.count).map(line) }

        /// Whether the edit changed no line: its layout is the one before.
        var isUnchanged: Bool { replaced.isEmpty && replacement.isEmpty }
    }

    /// The text `edited` is, made from this layout's: the lines that differ
    /// from this layout's, at its start and its end, are spliced into its
    /// text's bytes, and the rest is kept, so an edit costs the lines it
    /// changed and a copy of the bytes, not the whole document read again as
    /// characters. `nil` where the text has more than one kind of line break
    /// (``hasOneLineEnding``): there every break is written as
    /// ``lineEnding``, as joining the lines writes it.
    ///
    /// `edited`'s base must be this layout's ``lines``: every line outside
    /// the span it replaced is taken as this layout's own, unchanged, so the
    /// scans for the first and last line that differ start at that span's
    /// edges rather than at the document's ends. They find the lines a scan
    /// from the ends would: a line that is the base's own is the same line.
    ///
    /// Nothing of this layout changes: the binding can refuse the text, and
    /// the layout of the text it keeps is this one.
    ///
    /// Each line the edit replaced is laid out as its string's characters
    /// (``segmented(_:)``), whatever characters the edit put together.
    ///
    /// - Parameter known: The text the edit should leave, where the caller has
    ///   it already — an undo's, a redo's, the app's write — or `nil`. Given,
    ///   the edit's text is `known`, compared with the splice by `memcmp`
    ///   rather than made, and the answer is `nil` where they differ: so the
    ///   edit makes no second copy of the document.
    func replacing(_ edited: EditedLines, known: EditorStorage? = nil) -> Edit? {
        // Never empty from an editor's lines: an empty text is one empty line.
        guard hasOneLineEnding, edited.count >= 1 else { return nil }
        let old = lines
        let newCount = edited.count
        let shorter = min(old.count, newCount)
        var first = min(edited.replaced.lowerBound, shorter)
        while first < shorter, Self.same(old[first], edited[first]) { first += 1 }
        if first == old.count, first == newCount {
            if let known, !known.hasSameBytes(as: storage) { return nil }
            return unchangedEdit(leaving: known)
        }
        var kept = min(old.count - edited.replaced.upperBound, shorter - first)
        while kept < shorter - first, Self.same(old[old.count - 1 - kept], edited[newCount - 1 - kept]) {
            kept += 1
        }
        let replaced = first..<(old.count - kept)
        let replacement = first..<(newCount - kept)
        // Copied only where one changes, which an edit rarely makes one do.
        // Compared character by character, not by count: regional indicators
        // can pair afresh and keep it — "🇺" before "🇸🇬" is "🇺🇸" and "🇬".
        let newLines = replacement.map { index in
            let line = edited[index]
            let segmented = Self.segmented(line)
            return Self.same(segmented, line) ? line : segmented
        }
        let ending = Array(lineEnding.utf8)
        let total = storage.utf8Count

        // The bytes the edit replaces, and those it puts there: each new line
        // with the break after it while lines follow, else the break before
        // it, or nothing where lines at the end went.
        var bytes: [UInt8] = []
        var lengths: [Int] = []
        lengths.reserveCapacity(replacement.count)
        let span: Range<Int>
        var firstStart: Int
        if kept > 0 {
            span = lineStart(replaced.lowerBound)..<lineStart(replaced.upperBound)
            firstStart = span.lowerBound
            for line in newLines {
                let utf8 = line.string.utf8
                lengths.append(utf8.count)
                bytes += utf8
                bytes += ending
            }
        } else if first < old.count {
            if replacement.isEmpty {
                // Lines at the end gone, with the break before them.
                span = (lineStart(first) - ending.count)..<total
            } else {
                span = lineStart(first)..<total
            }
            firstStart = span.lowerBound
            for (index, line) in newLines.enumerated() {
                if index > 0 { bytes += ending }
                let utf8 = line.string.utf8
                lengths.append(utf8.count)
                bytes += utf8
            }
        } else {
            // Lines added at the end.
            span = total..<total
            firstStart = total + ending.count
            for line in newLines {
                let utf8 = line.string.utf8
                lengths.append(utf8.count)
                bytes += ending
                bytes += utf8
            }
        }
        let newText: EditorStorage
        if let known {
            guard storage.isSplice(known, bytes: span, with: bytes) else { return nil }
            newText = known
        } else {
            newText = storage.splicing(bytes: span, with: bytes)
        }

        // Where the lines start: the kept ones before as they were, the new
        // ones where their bytes went, the kept ones after moved by as much
        // as the edit grew or shrank the text.
        var newStarts: [Int] = []
        var newCharacters: [Int] = []
        newStarts.reserveCapacity(replacement.count)
        newCharacters.reserveCapacity(replacement.count)
        // A buffer's lines have no character starts (``characterStarts``).
        let countsCharacters = !storage.isBuffer
        var characterStart =
            !countsCharacters ? 0
            : first < old.count ? characterStarts[first] : characterStarts[old.count - 1] + old[old.count - 1].count + 1
        for (line, length) in zip(newLines, lengths) {
            newStarts.append(firstStart)
            newCharacters.append(characterStart)
            firstStart += length + ending.count
            characterStart += line.count + 1
        }
        // Nothing follows the replaced lines unless some were kept after them.
        return Edit(
            storage: newText, replaced: replaced, replacement: replacement, made: newLines, lineStarts: newStarts,
            characterStarts: newCharacters, endingLength: ending.count, end: firstStart - ending.count,
            byteShift: kept > 0 ? firstStart - lineStart(replaced.upperBound) : 0,
            characterShift: kept > 0 && countsCharacters ? characterStart - characterStarts[replaced.upperBound] : 0)
    }

    // The copy below cost 26.8% of the `bigtext` session's time until
    // 2026-11-19, when `reusingStorage` was added.
    /// The layout `edit`, which ``replacing(_:)`` made from this layout,
    /// leaves: this layout's lines and line starts with the edit's spliced
    /// in, and its wrappings, the lines the edit replaced wrapped again
    /// (``WrappedRows/replaceLines(_:with:of:tabWidth:)``), so a key wraps the
    /// lines it touched and not the document. Made once the binding has taken
    /// the edit's text: this layout keeps no wrappings, being the layout of a
    /// text no longer there.
    ///
    /// - Parameter reusingStorage: Whether to make the edit in this layout's
    ///   own arrays, in place, leaving it the layout of an empty text: for a
    ///   layout nothing else holds, whose arrays nothing else shares. Without
    ///   it they are copied and this layout keeps its lines. A copy of forty
    ///   thousand lines, and their release with this layout, cost 26.8% of
    ///   the `bigtext` session's time.
    func laidOut(_ edit: Edit, reusingStorage: Bool) -> EditorLayout {
        if edit.isUnchanged { return self }
        var (starts, characters) = (lines.starts, characterStarts)
        // The wrappings read the lines too: let go of them before the splice.
        var taken = wrappings
        wrappings = []
        let singleLineChange: (oldChanged: Range<Int>, newChanged: Range<Int>, newLine: TextCharacters)?
        if !taken.isEmpty, edit.replaced.count == 1, edit.replacement.count == 1,
            taken.contains(where: { $0.rows.lines.existingLayout(at: edit.replaced.lowerBound) != nil })
        {
            let oldLine = lines[edit.replaced.lowerBound]
            let newLine = edit.line(0)
            let span = SoftWrapLayout.changedSpan(from: oldLine, to: newLine)
            singleLineChange = (span.old, span.new, newLine)
        } else {
            singleLineChange = nil
        }
        for index in taken.indices {
            taken[index].rows.releaseLines()
            // Spaced by the gaps of the lines before the edit.
            taken[index].spaced = nil
        }
        if reusingStorage {
            // Let go, so the arrays above are the only references to them.
            (lines, characterStarts) = (.empty, [0])
        }
        // A buffer's tree has the lines' starts: there are none to move.
        if !edit.storage.isBuffer {
            Self.splice(&starts, edit.replaced, with: edit.lineStarts, shiftingRestBy: edit.byteShift)
            Self.splice(&characters, edit.replaced, with: edit.characterStarts, shiftingRestBy: edit.characterShift)
        }
        let layout = EditorLayout(
            storage: edit.storage, lineEnding: lineEnding, lineStarts: starts, characterStarts: characters)
        if !lineCells.isEmpty || widestLine != nil {
            layout.widestLine = widestLine(through: edit)
            layout.lineCells = cellsKept(through: edit)
            widestLine = nil
            lineCells = [:]
            layout.frame = frame
        }
        if !taken.isEmpty {
            for index in taken.indices {
                taken[index].rows.replaceLines(
                    edit.replaced, with: edit.replacement, of: layout.rowCountSource, tabWidth: taken[index].tabWidth,
                    singleLineChange: singleLineChange)
            }
            layout.wrappings = taken
            layout.frame = frame
        }
        return layout
    }

    // The splice-and-decode way was replaced on 2026-11-19.
    /// `text` with the bytes in `span` given way to `inserted`: the bytes kept
    /// copied once, as blocks, into a string made the size it ends up.
    ///
    /// Not the bytes spliced into an array and decoded, as an edit was once
    /// made: that copied the text twice and checked every byte of
    /// it was UTF-8, which the text's own bytes are, and was 17.9% of the
    /// `bigtext` session's time. Only the inserted lines' bytes are decoded.
    static func splicing(_ text: String, bytes span: Range<Int>, with inserted: [UInt8]) -> String {
        var source = text
        // Bridged text read as UTF-8 once, so the offsets below are bytes.
        source.makeContiguousUTF8()
        let utf8 = source.utf8
        let lower = utf8.index(utf8.startIndex, offsetBy: span.lowerBound)
        let upper = utf8.index(utf8.startIndex, offsetBy: span.upperBound)
        var spliced = String()
        spliced.reserveCapacity(utf8.count - span.count + inserted.count)
        spliced.append(contentsOf: source[..<lower])
        // Bytes, not `Data`: whole lines' UTF-8, from their characters.
        spliced.append(contentsOf: String.utf8Decoded(inserted))
        spliced.append(contentsOf: source[upper...])
        return spliced
    }

    // The old way was replaced on 2026-11-19.
    /// `starts` with its entries in `replaced` giving way to `inserted`, and
    /// those after them moved by `shift`, in place: in the array itself where
    /// nothing else shares it (``laidOut(_:reusingStorage:)``), else in its
    /// copy.
    ///
    /// Not the prefix copied into an array, that array grown (copied again)
    /// and the rest appended an entry at a time through a lazy map, as both
    /// of a key's line-start arrays were once made: 3.6% of the `bigtext`
    /// session's time.
    static func splice(_ starts: inout [Int], _ replaced: Range<Int>, with inserted: [Int], shiftingRestBy shift: Int) {
        starts.replaceSubrange(replaced, with: inserted)
        Self.shift(&starts, from: replaced.lowerBound + inserted.count, by: shift)
    }

    /// Adds `shift` to each of `values` from `start` on: an edit's move of
    /// the starts of every line, and every row, after it.
    ///
    /// Through the array's buffer, a `while` at a time: the array subscripted
    /// in a `for`, each step a call to the range's iterator and each write a
    /// check that the array is unshared, took 200 ms for each of a key's two
    /// line-start arrays near the start of 1.95 M lines, in a debug build.
    static func shift(_ values: inout [Int], from start: Int, by shift: Int) {
        guard shift != 0, start < values.count else { return }
        values.withUnsafeMutableBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return }
            var index = start
            let count = buffer.count
            while index < count {
                unsafe base[index] &+= shift
                index &+= 1
            }
        }
    }

    /// `line` as its string's characters. An edit that takes characters out
    /// of a line, or joins two, can leave a combining mark, a joiner or a
    /// regional indicator beside the character it belongs to — "e" and a line
    /// that began with a combining acute, joined, are "é" — and kept apart, the
    /// line put the caret, and the next character typed, between them: the
    /// accent went to the "Y" typed after the "e". An insertion's characters
    /// merge as they are typed, as the string's own do.
    static func segmented(_ line: TextCharacters) -> TextCharacters {
        line.segmented()
    }

    /// Whether two lines are the same characters, byte for byte
    /// (``TextCharacters/hasSameBytes(as:)``). Not `==`, which takes
    /// canonically equivalent characters for one.
    private static func same(_ a: TextCharacters, _ b: TextCharacters) -> Bool {
        a.hasSameBytes(as: b)
    }
}
