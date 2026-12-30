//  🖥️ TUI — A Terminal UI framework for Swift
//  TextEditorHighlighter.swift
//
//  The seam a styler of any kind highlights a TextEditor through (the
//  highlighting design's §8.1 and §8.6, lane H6′): the styler itself, the
//  editor's text as it hands it over, a change by whole lines, and the
//  tokens a styler publishes. Behind `@_spi(TextEditorHighlighting)` until a
//  second real styler has been written against it (A-ATTRED-10 (b)).
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

// B-ATTRED-25 (one highlighter per type, as `.task(id:)`); B-ATTRED-26 (units);
// owner's rulings A-ATTRED-10, 15 (the seam stays SPI until a real highlighter
// has settled it).
/// TUI-specific. Anything that styles a ``TextEditor``'s text: a tree-sitter
/// adapter, a language server's client, a hand-written lexer that keeps its
/// own line states.
///
/// The editor runs ``highlight(_:)`` in a task of its own, off the main
/// actor, for as long as it shows this highlighter, and cancels it when it
/// stops (the editor goes, or is given a highlighter that is not this one).
/// The highlighter takes the editor's text from its session as it changes
/// (``TextEditorHighlightSession/nextUpdate()``) and publishes tokens for
/// lines of it (``TextEditorHighlightSession/publish(_:forLine:of:)``). The
/// editor draws whatever was published last, and never waits for a
/// highlighter: a line it has not styled is drawn in the editor's own ink, or
/// in its tokens from before the edit, carried with it.
///
/// Two values of one type are one highlighter, and an editor given one keeps
/// the task it started, unless the type is `Equatable` and the two are
/// unequal: as `.task(id:)` restarts only for a new id.
///
/// Units: lines split at LF, CRLF and a lone CR, as the editor
/// splits them, numbered from 0; offsets in UTF-8 bytes, from the start of
/// the text or of a line. tree-sitter's rows and byte columns are these,
/// except that it does not take a lone CR for a line break.
///
/// The seam is SPI: a module uses it after
/// `@_spi(TextEditorHighlighting) import TUITextInput`, and gives a
/// highlighter to an editor with `textEditorHighlighter(_:maximumLineLength:style:)`.
/// It is outside the API stability policy, and may change in any release,
/// minor ones included, until a real highlighter outside TUI (bonsai's
/// tree-sitter adapter is to be the first) has been written against it and
/// settled, and it is made public in a minor release.
@_spi(TextEditorHighlighting)
public protocol TextEditorHighlighter: Sendable {
    /// What the highlighter calls a token: each distinct value is styled once,
    /// by the modifier's `style`.
    associatedtype Token: Hashable, Sendable

    /// Highlights the editor's text for as long as the editor shows this
    /// highlighter, off the main actor. Returning, or the task's
    /// cancellation, ends it; ``TextEditorHighlightSession/nextUpdate()``
    /// returns `nil` once the editor has gone.
    func highlight(_ session: TextEditorHighlightSession<Token>) async
}

// B-ATTRED-60 (read back for a highlighter's tests).
/// TUI-specific. The tokens of one line, each where it starts: a UTF-8 offset
/// from the line's start, without its break. A token lasts to the next one's
/// start, or to the line's end, so a gap between two tokens is a token too,
/// one the style draws nothing for.
///
/// Never trusted: an offset that goes backwards is taken as the one before
/// it, one past the line as its end, and one inside a character styles the
/// whole character.
///
/// Read back in order, each token with its offset as published, before the
/// session clamps it: so a highlighter's own tests can check what it made.
@_spi(TextEditorHighlighting)
public struct TextEditorTokens<Token: Hashable & Sendable>: Sendable, RandomAccessCollection {
    /// Each token, and where it starts.
    var tokens: [Token] = []
    var offsets: [Int] = []

    /// No tokens: a line drawn in the editor's own ink.
    public init() {}

    public var startIndex: Int { 0 }
    public var endIndex: Int { tokens.count }

    /// The `index`th token, and the UTF-8 offset in the line it starts at.
    public subscript(index: Int) -> (utf8Offset: Int, token: Token) {
        (offsets[index], tokens[index])
    }

    /// Adds `token`, starting at `utf8Offset` of the line.
    public mutating func append(_ token: Token, at utf8Offset: Int) {
        tokens.append(token)
        offsets.append(utf8Offset)
    }

    /// Makes room for `count` tokens.
    public mutating func reserveCapacity(_ count: Int) {
        tokens.reserveCapacity(count)
        offsets.reserveCapacity(count)
    }

    /// How many tokens there are.
    public var count: Int { tokens.count }

    /// Whether there are none.
    public var isEmpty: Bool { tokens.isEmpty }
}

/// TUI-specific. The editor's text as a highlighter is given it: one version
/// of it, which never changes. A snapshot shares the editor's own `String`.
@_spi(TextEditorHighlighting)
public struct TextEditorText: Sendable {
    /// The version: one more for each change the editor made or was given.
    /// What a publish names, so tokens for an older text are refused.
    public let version: Int
    /// The text.
    public let string: String
    // B-ATTRED-34.
    /// Where each line starts, in UTF-8 bytes: found from ``string`` by the
    /// highlighter's task when it takes the text, never shared with the
    /// editor's layout, whose own array each key splices in place.
    let lineStarts: [Int]

    // B-ATTRED-60.
    /// `string` as version `version` of an editor's text, as a highlighter
    /// is given it: its lines found as the editor finds them, at LF, CRLF and
    /// a lone CR. For a highlighter's tests, and for code that takes a text
    /// to be measured without an editor.
    ///
    /// - Parameters:
    ///   - string: The text.
    ///   - version: Its version: what a publish names.
    public init(_ string: String, version: Int) {
        self.init(version: version, string: string)
    }

    /// `string` as version `version`, its lines found as ``EditorLayout``
    /// finds them, and its bytes made contiguous for ``withUTF8(_:)``.
    init(version: Int, string: String) {
        var string = string
        string.makeContiguousUTF8()
        self.version = version
        self.string = string
        lineStarts = EditorLayout.lineBreaks(in: string).starts
    }

    // B-ATTRED-45.
    /// `string` as version `version`, which `change` made from `previous`,
    /// its lines found from `previous`'s: those before the
    /// change kept, those after it moved by the bytes it added or took, and
    /// only its own bytes walked, not the whole text's as
    /// ``init(version:string:)`` walks them. Where the change does not fit
    /// `previous`, or a CR at either of its ends might join a break across
    /// it, or the lines found are not `lineCount`, they are found whole.
    init(version: Int, string: String, changing previous: Self, by change: TextEditorTextChange, lineCount: Int) {
        var string = string
        string.makeContiguousUTF8()
        guard let starts = Self.lineStarts(of: string.utf8, changing: previous, by: change), starts.count == lineCount
        else {
            self = Self(version: version, string: string)
            return
        }
        self.version = version
        self.string = string
        lineStarts = starts
    }

    /// The line starts of `utf8`, the text `change` made from `previous`, or
    /// `nil` where the change cannot be trusted to have left them. A native
    /// string's view, whose indices move by offsets in constant time.
    static func lineStarts(
        of utf8: String.UTF8View, changing previous: Self, by change: TextEditorTextChange
    ) -> [Int]? {
        let old = previous.lineStarts
        let (oldLines, newLines, oldUTF8, newUTF8) = (change.oldLines, change.newLines, change.oldUTF8, change.newUTF8)
        let (oldTotal, newTotal) = (previous.utf8Count, utf8.count)
        // The change as `previous` has it: whole lines, at their starts.
        guard oldLines.lowerBound < old.count, oldLines.upperBound <= old.count,
            old[oldLines.lowerBound] == oldUTF8.lowerBound, newUTF8.lowerBound == oldUTF8.lowerBound,
            oldUTF8.upperBound == (oldLines.upperBound < old.count ? old[oldLines.upperBound] : oldTotal),
            newUTF8.upperBound <= newTotal, oldTotal - oldUTF8.upperBound == newTotal - newUTF8.upperBound
        else { return nil }
        let hasSuffix = oldLines.upperBound < old.count
        func index(_ offset: Int) -> String.UTF8View.Index { utf8.index(utf8.startIndex, offsetBy: offset) }
        // A lone CR before the change, or one ending it, could pair with an
        // LF the other side of it into one CRLF: walked whole.
        let cr = UInt8(ascii: "\r")
        if newUTF8.lowerBound > 0, utf8[index(newUTF8.lowerBound - 1)] == cr { return nil }
        if hasSuffix, !newUTF8.isEmpty, utf8[index(newUTF8.upperBound - 1)] == cr { return nil }
        var starts: [Int] = []
        starts.reserveCapacity(old.count - oldLines.count + newLines.count)
        starts += old[..<oldLines.lowerBound]
        if !newLines.isEmpty {
            var found = EditorLayout.lineBreaks(
                inBytes: utf8[index(newUTF8.lowerBound)..<index(newUTF8.upperBound)], startingAt: newUTF8.lowerBound
            ).starts
            // The last break's start is the first line after the change's.
            if hasSuffix, found.last == newUTF8.upperBound { found.removeLast() }
            guard found.count == newLines.count else { return nil }
            starts += found
        }
        let shift = newUTF8.upperBound - oldUTF8.upperBound
        starts += old[oldLines.upperBound...].lazy.map { $0 + shift }
        return starts
    }

    /// How many lines there are: never fewer than one.
    public var lineCount: Int { lineStarts.count }

    /// How many UTF-8 bytes the text is.
    public var utf8Count: Int { string.utf8.count }

    /// Where `line` starts, in UTF-8 bytes from the text's start: clamped to
    /// the lines there are.
    public func utf8Offset(ofLine line: Int) -> Int {
        lineStarts[min(max(0, line), lineStarts.count - 1)]
    }

    /// Where `line` ends, before its break, in UTF-8 bytes from the text's
    /// start.
    func utf8End(ofLine line: Int) -> Int {
        let line = min(max(0, line), lineStarts.count - 1)
        guard line + 1 < lineStarts.count else { return string.utf8.count }
        let (start, next) = (lineStarts[line], lineStarts[line + 1])
        // Back over its break: an LF, a lone CR, or a CRLF.
        let utf8 = string.utf8
        func byte(_ offset: Int) -> UInt8 { utf8[utf8.index(utf8.startIndex, offsetBy: offset)] }
        if byte(next - 1) == 0x0A, next - 2 >= start, byte(next - 2) == 0x0D { return next - 2 }
        return next - 1
    }

    /// `line`'s UTF-8, without its break: a view of ``string``'s own bytes.
    public func line(_ line: Int) -> Substring.UTF8View {
        let utf8 = string.utf8
        let start = utf8.index(utf8.startIndex, offsetBy: utf8Offset(ofLine: line))
        let end = utf8.index(utf8.startIndex, offsetBy: utf8End(ofLine: line))
        return string[start..<end].utf8
    }

    // B-ATTRED-29.
    /// The line that holds the byte at `utf8Offset`, by a binary search of
    /// the line starts: a line's break is its own; an offset past the text's
    /// end is the last line's. For a changed range, or a capture a tree
    /// styler maps to lines.
    public func line(containingUTF8Offset utf8Offset: Int) -> Int {
        var (low, high) = (0, lineStarts.count - 1)
        while low < high {
            let middle = (low + high + 1) / 2
            if lineStarts[middle] <= utf8Offset { low = middle } else { high = middle - 1 }
        }
        return low
    }

    // B-ATTRED-29.
    /// Calls `body` with the whole text's UTF-8, borrowed, not copied: for a
    /// parse through a C library. The buffer is valid only
    /// while `body` runs.
    public func withUTF8<Result>(_ body: (UnsafeBufferPointer<UInt8>) throws -> Result) rethrows -> Result {
        // Contiguous since ``init(version:string:)``; copied only if not.
        if let result = try string.utf8.withContiguousStorageIfAvailable(body) { return result }
        return try Array(string.utf8).withUnsafeBufferPointer(body)
    }
}

// B-ATTRED-21.
/// TUI-specific. What changed from the text a highlighter last took to the
/// one it takes now, by whole lines, as the editor splices them: the lines
/// replaced, the lines in their place, and their bytes. Every
/// edit made since the last update is folded into one.
///
/// Both ranges start at the start of a line, so a tree-sitter `InputEdit` is
/// `startByte` = `oldUTF8.lowerBound`, `oldEndByte` = `oldUTF8.upperBound`,
/// `newEndByte` = `newUTF8.upperBound`, its start point at column 0 of
/// `oldLines.lowerBound`. Its end points are at column 0 of
/// `oldLines.upperBound` and `newLines.upperBound` only where lines follow the
/// change: one that reaches the text's end ends there, mid-line, on its last
/// line (`"a\nb"` typed on at its end: `oldLines` `1..<2`, `oldUTF8` `2..<3`,
/// so the old end is row 1, column 1, and there is no row 2). Find each end
/// point from its own text: `line(containingUTF8Offset:)` of the end byte,
/// and the byte less `utf8Offset(ofLine:)` of that line.
@_spi(TextEditorHighlighting)
public struct TextEditorTextChange: Sendable, Equatable {
    /// The lines of the old text that were replaced.
    public var oldLines: Range<Int>
    /// The lines of the new text put in place of ``oldLines``.
    public var newLines: Range<Int>
    /// The UTF-8 byte range in the old text, from the text's start, line breaks included.
    public var oldUTF8: Range<Int>
    /// The UTF-8 byte range in the new text, from the text's start, line breaks included.
    public var newUTF8: Range<Int>

    /// Creates a text change describing replaced line and UTF-8 byte ranges.
    public init(oldLines: Range<Int>, newLines: Range<Int>, oldUTF8: Range<Int>, newUTF8: Range<Int>) {
        self.oldLines = oldLines
        self.newLines = newLines
        self.oldUTF8 = oldUTF8
        self.newUTF8 = newUTF8
    }
}

/// TUI-specific. What a highlighter is told: the latest text, what changed
/// since the text it took last, the lines on screen, the lines the editor
/// keeps tokens for, and those of them it holds no tokens of this text for.
@_spi(TextEditorHighlighting)
public struct TextEditorHighlightUpdate: Sendable {
    /// The latest text: only the latest is kept, so a slow highlighter holds
    /// one old text, never a queue of them.
    public var text: TextEditorText
    // B-ATTRED-58 (a whole write as a change); B-ATTRED-27 (a scroll).
    /// Every edit since the text the highlighter took last, as one; `nil`
    /// when the text is all new: the first update, or a text written whole
    /// (by the app, an undo or a redo) that shares no byte at either end with
    /// the last; a text written whole that does comes as the change from it,
    /// by whole lines. An update whose text has the version the highlighter
    /// last had is a scroll: only ``visibleLines`` moved.
    public var change: TextEditorTextChange?
    /// The lines on screen: what to style first.
    public var visibleLines: Range<Int>
    // B-ATTRED-20, 30; B-ATTRED-57.
    /// The lines the editor keeps tokens for: those on screen and a screen
    /// either side. Tokens published for any other line are kept nowhere.
    public var window: Range<Int>
    // B-ATTRED-38 (leaving the window); B-ATTRED-28 (edited in place);
    // B-ATTRED-63 (refused publishes); B-ATTRED-57 (a stateless styler).
    /// The lines of ``window`` the editor holds no tokens of this text for:
    /// lines never published, lines that left the window and came back (a
    /// line that leaves it loses its tokens), lines an edit put in, and lines
    /// edited in place, which the editor draws in their old tokens, moved,
    /// until they are published again. And the lines a publish refused for an
    /// older text named, where the edits since put them: a parse's changed
    /// ranges are of the tree just made, which already has them, so the
    /// refused publish's lines would otherwise hold the tokens it said were
    /// stale.
    ///
    /// A highlighter that publishes these, and the lines of the window its
    /// own analysis says changed (tree-sitter's changed ranges), leaves no
    /// line drawn in another text's tokens: a line not listed holds the
    /// tokens last published for it, moved with its text where an edit moved
    /// it. A stateless line styler publishes these alone.
    ///
    /// Runs of lines, ascending, none empty and no two touching: each a batch
    /// to publish.
    public var linesToStyle: [Range<Int>]
}

// B-ATTRED-57, 64; B-ATTRED-37 (a batch not one a line); B-ATTRED-63.
/// TUI-specific. What became of tokens or marks published to a
/// ``TextEditorHighlightSession``.
@_spi(TextEditorHighlighting)
public enum TextEditorPublishOutcome: Sendable, Equatable {
    /// Taken, and kept for these lines: those published that are in the
    /// editor's window. A publish's other lines are kept nowhere, so a range
    /// short of the lines published, or empty, says the window moved; the
    /// next update lists the lines in
    /// ``TextEditorHighlightUpdate/linesToStyle`` once they are in it. Marks
    /// are kept for every line of the text, whatever the window.
    case kept(Range<Int>)
    /// Refused, and kept nowhere: the text is no longer the editor's (take
    /// the next update), a line is past its end, or a batch's tokens are not
    /// one a line. Refused for an older text, the lines it
    /// named are in the next update's
    /// ``TextEditorHighlightUpdate/linesToStyle`` where the window holds
    /// them, moved through the edits since (all the window's, for a text
    /// older than the update taken last), so a highlighter need remember
    /// nothing of it.
    case refused

    /// Whether it was refused.
    public var isRefused: Bool { self == .refused }
}
