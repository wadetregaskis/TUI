//  🖥️ TUI — A Terminal UI framework for Swift
//  TextBuffer.swift
//
//  A text kept in chunks (TEXT-BINDING-1 (c), B-CHUNK-1 to 5): a persistent
//  B-tree of UTF-8 chunks, so that an edit costs the chunk it changes and the
//  path to it, not the whole text, whoever else holds the text. Its
//  positions and lines are in `TextBuffer+Lines.swift`, its edits in
//  `TextBuffer+Editing.swift` and its chunks in `TextBuffer+Chunks.swift`.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

// Stages 2 to 6 of the chunked text model are behind `@_spi(TextBuffer)`, so
// a half-built editor is never public; stage 7 makes it public. The SPI's name
// is the type's, which SwiftLint takes for a reference to it.

/// TUI-specific. A text kept in pieces, so that a change costs the piece it
/// changes, not the whole text: for documents too large to edit as a
/// `String`.
///
/// A buffer is a value, as a `String` is. Copying one copies nothing: the
/// copies share their pieces until one is changed, and then only the piece
/// changed and the few above it are copied. An insertion costs a few
/// microseconds at any size, with older versions of the text still held.
///
/// A buffer counts its lines as it goes, so finding a line by its number,
/// or the line an index lies in, costs about a microsecond. A line break is
/// a line feed, a carriage return and line feed together, or a carriage
/// return alone, each counted once.
///
/// Two buffers are equal when their UTF-8 is, byte for byte. That differs
/// from `String`, which takes canonically equivalent text for equal ("é" as
/// one scalar, or as "e" and a combining accent).
///
/// Asking for the whole text as one ``string`` copies all of it, which at
/// 100 MB takes tens of milliseconds: read it by its ``chunks``, or a line
/// at a time, instead.
@_spi(TextBuffer)  // swiftlint:disable:this prefer_self_in_static_references
public struct TextBuffer: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    /// A position in a buffer: always between two Unicode scalars.
    ///
    /// An index is a count of UTF-8 bytes from the start. A change to a
    /// buffer leaves every index before the change where it was; an index at
    /// or after it may now name another place, as with a `String`. A buffer
    /// given an index that falls inside a scalar (one made for another
    /// buffer, or for this one before a change) rounds it down to that
    /// scalar's start. One past the end stops the program.
    public struct Index: Comparable, Hashable, Sendable {
        /// The UTF-8 bytes before it.
        let offset: Int

        /// An index `offset` bytes from the start.
        init(_ offset: Int) { self.offset = offset }

        public static func < (lhs: Self, rhs: Self) -> Bool { lhs.offset < rhs.offset }
    }

    /// The chunks.
    var tree: SummedTree<TextChunk>

    /// An empty buffer.
    public init() { tree = SummedTree() }

    /// A buffer holding `string`, cut into chunks of about 3 KB.
    public init(_ string: some StringProtocol) {
        tree = SummedTree(leaves: TextChunk.pieces(of: Self.contiguous(string)))
    }

    /// Whether the buffer holds no text.
    public var isEmpty: Bool { tree.summary.bytes == 0 }

    /// How many UTF-8 bytes the text is.
    public var utf8Count: Int { tree.summary.bytes }

    /// How many lines the text has: one more than its line breaks, so never
    /// fewer than one, and a text that ends with a break ends with an empty
    /// line.
    public var lineCount: Int { tree.summary.lineBreaks + 1 }

    /// How many of the text's UTF-8 bytes aren't ASCII: where none are,
    /// every character is one byte.
    var nonASCIICount: Int { tree.summary.nonASCII }

    /// How many of the text's line breaks are each of a line feed, a carriage
    /// return and the two together.
    var breakKinds: (lf: Int, cr: Int, crlf: Int) { tree.summary.breakKinds }

    /// The position of the first scalar, or ``endIndex`` in an empty buffer.
    public var startIndex: Index { Index(0) }

    /// The position after the last scalar.
    public var endIndex: Index { Index(utf8Count) }

    /// The whole text as one string: a copy, as long as the text.
    public var string: String {
        var string = String()
        string.reserveCapacity(utf8Count)
        for chunk in chunks { string.append(contentsOf: chunk) }
        return string
    }

    /// The text in `bounds`, copied out.
    public subscript(bounds: some RangeExpression<Index>) -> String {
        var string = String()
        for chunk in chunks(in: bounds) { string.append(contentsOf: chunk) }
        return string
    }

    /// The text, as ``string`` is: a copy of it all.
    public var description: String { string }

    /// How long the text is, never the text: a debugger shows this, so a
    /// large buffer is never printed whole.
    public var debugDescription: String { "TextBuffer: \(utf8Count) bytes, \(lineCount) lines" }

    /// Whether the two hold the same UTF-8, byte for byte. Two versions of
    /// one buffer compare only where they differ: the parts they share are
    /// skipped, and texts of different lengths or line counts differ at once.
    public static func == (lhs: Self, rhs: Self) -> Bool {
        SummedTree.same(lhs.tree.root, rhs.tree.root) { left, right in
            !sameBytes(SummedTree(root: left), SummedTree(root: right))
        }
    }

    /// Whether two trees of one length hold the same bytes, compared chunk
    /// against chunk wherever their chunks' edges fall.
    private static func sameBytes(_ left: SummedTree<TextChunk>, _ right: SummedTree<TextChunk>) -> Bool {
        var lefts = SummedTree.LeafCursor(root: left.root, at: 0)
        var rights = SummedTree.LeafCursor(root: right.root, at: 0)
        var leftChunk = lefts.next()?.leaf
        var rightChunk = rights.next()?.leaf
        var leftOffset = 0
        var rightOffset = 0
        while let leftBytes = leftChunk, let rightBytes = rightChunk {
            let length = min(leftBytes.summary.bytes - leftOffset, rightBytes.summary.bytes - rightOffset)
            let same = unsafe leftBytes.withBytes { lefts in
                unsafe rightBytes.withBytes { rights in
                    unsafe memcmp(lefts.baseAddress! + leftOffset, rights.baseAddress! + rightOffset, length) == 0
                }
            }
            guard same else { return false }
            leftOffset += length
            rightOffset += length
            if leftOffset == leftBytes.summary.bytes {
                leftChunk = lefts.next()?.leaf
                leftOffset = 0
            }
            if rightOffset == rightBytes.summary.bytes {
                rightChunk = rights.next()?.leaf
                rightOffset = 0
            }
        }
        return leftChunk == nil && rightChunk == nil
    }

    /// `text` as a substring of native UTF-8: no copy of a native string's.
    static func contiguous(_ text: some StringProtocol) -> Substring {
        var substring: Substring
        if let string = text as? String {
            substring = string[...]
        } else if let slice = text as? Substring {
            substring = slice
        } else {
            substring = String(text)[...]
        }
        substring.makeContiguousUTF8()
        return substring
    }
}
