//  🖥️ TUI — A Terminal UI framework for Swift
//  TextBufferChecks.swift
//
//  What the text buffer tests check a buffer against: its tree's shape (one
//  depth, nodes and chunks within their bounds, every count the sum of what
//  it counts, no CR and LF parted by a chunk's edge) and a `String` of the
//  same bytes (its contents, counts and lines, both ways).
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@_spi(TextBuffer) @testable import TUITextInput

/// Checks of a ``TextBuffer`` against itself and against the bytes it should hold.
enum TextBufferChecks {
    /// What is wrong with `buffer`'s tree: nothing, for a sound one.
    static func treeFaults(_ buffer: TextBuffer) -> [String] {
        var faults: [String] = []
        var leaves: [TextChunk] = []
        let root = buffer.tree.root
        check(root, isRoot: true, faults: &faults, leaves: &leaves)
        if leaves.count == 1, root.height != 0 { faults.append("one chunk under an inner node") }
        for (left, right) in zip(leaves, leaves.dropFirst()) {
            if left.string.utf8.last == TextBytes.carriageReturn, right.string.utf8.first == TextBytes.lineFeed {
                faults.append("a CR and its LF parted by a chunk's edge")
            }
        }
        return faults
    }

    /// Expects `buffer`'s tree to be sound, saying what is wrong where not.
    static func expectSound(_ buffer: TextBuffer, _ label: String = "", sourceLocation: SourceLocation = #_sourceLocation) {
        let faults = treeFaults(buffer)
        #expect(faults.isEmpty, "\(label): \(faults)", sourceLocation: sourceLocation)
    }

    /// Checks `node` and everything below it.
    private static func check(
        _ node: SummedTreeNode<TextChunk>, isRoot: Bool, faults: inout [String], leaves: inout [TextChunk]
    ) {
        guard node.height > 0 else {
            let chunk = node.leaf
            let counted = TextChunk(chunk.string).summary
            if counted != chunk.summary { faults.append("a chunk's counts \(chunk.summary), counted \(counted)") }
            if node.summary != chunk.summary { faults.append("a leaf node's counts aren't its chunk's") }
            if chunk.isOverfull { faults.append("a chunk of \(chunk.summary.bytes) bytes") }
            if !isRoot, !chunk.isWellFilled { faults.append("a chunk of \(chunk.summary.bytes) bytes beside others") }
            if !isRoot, chunk.summary.bytes == 0 { faults.append("an empty chunk") }
            leaves.append(chunk)
            return
        }
        let count = node.children.count
        if count > SummedTreeShape.maximumChildren { faults.append("a node of \(count) children") }
        if !isRoot, count < SummedTreeShape.minimumChildren { faults.append("a node of \(count) children below the root") }
        if isRoot, count < 2 { faults.append("a root of one child") }
        for child in node.children where child.node.height != node.height - 1 {
            faults.append("a child of height \(child.node.height) under one of \(node.height)")
        }
        for child in node.children where child.summary != child.node.summary {
            faults.append("a child's counts \(child.node.summary), kept as \(child.summary)")
        }
        let sum = node.children.reduce(into: TextSummary.zero) { $0 += $1.summary }
        if sum != node.summary { faults.append("a node's counts \(node.summary), its children's \(sum)") }
        for child in node.children { check(child.node, isRoot: false, faults: &faults, leaves: &leaves) }
    }

    /// Where each line of `bytes` starts, as the editor finds them.
    static func lineStarts(_ bytes: [UInt8]) -> [Int] {
        EditorLayout.lineBreaks(in: string(bytes)).starts
    }

    /// `bytes`, whole scalars of UTF-8, as a string.
    static func string(_ bytes: [UInt8]) -> String {
        // swiftlint:disable:next optional_data_string_conversion
        String(decoding: bytes, as: UTF8.self)
    }

    /// Checks `buffer` against `bytes`: its contents and counts, and its
    /// lines both ways, at every line in `lines` and every offset in
    /// `offsets`, with the line starts given.
    static func expect(
        _ buffer: TextBuffer, holds bytes: [UInt8], starts: [Int], lines: some Sequence<Int>, offsets: some Sequence<Int>,
        _ label: String, sourceLocation: SourceLocation = #_sourceLocation
    ) {
        expectSound(buffer, label, sourceLocation: sourceLocation)
        #expect(buffer.utf8Count == bytes.count, "\(label)", sourceLocation: sourceLocation)
        #expect(buffer.isEmpty == bytes.isEmpty, "\(label)", sourceLocation: sourceLocation)
        #expect(buffer.lineCount == starts.count, "\(label)", sourceLocation: sourceLocation)
        #expect(Array(buffer.string.utf8) == bytes, "\(label)", sourceLocation: sourceLocation)
        #expect(buffer.nonASCIICount == bytes.count { $0 >= 0x80 }, "\(label)", sourceLocation: sourceLocation)
        let (feeds, returns) = (bytes.count { $0 == 0x0A }, bytes.count { $0 == 0x0D })
        let pairs = zip(bytes, bytes.dropFirst()).count { $0 == 0x0D && $1 == 0x0A }
        #expect(
            buffer.breakKinds == (lf: feeds - pairs, cr: returns - pairs, crlf: pairs), "\(label)",
            sourceLocation: sourceLocation)
        for line in lines where line >= 0 && line < starts.count {
            let range = buffer.lineRange(line)
            let end = line + 1 < starts.count ? breakStart(before: starts[line + 1], in: bytes) : bytes.count
            #expect(buffer.utf8Offset(of: buffer.index(ofLine: line)) == starts[line], "\(label): line \(line)", sourceLocation: sourceLocation)
            #expect(
                buffer.utf8Offset(of: range.lowerBound) == starts[line] && buffer.utf8Offset(of: range.upperBound) == end,
                "\(label): line \(line)'s range", sourceLocation: sourceLocation)
        }
        for offset in offsets where offset >= 0 && offset <= bytes.count && isScalarStart(offset, in: bytes) {
            // An offset between a CR and its LF lies in the line before,
            // whose successor starts after the LF.
            let line = starts.lastIndex { $0 <= offset } ?? 0
            #expect(
                buffer.line(containing: buffer.index(atUTF8Offset: offset)) == line,
                "\(label): the line at \(offset)", sourceLocation: sourceLocation)
        }
    }

    /// Where the break ending at `nextStart` begins: two bytes back for a CRLF.
    static func breakStart(before nextStart: Int, in bytes: [UInt8]) -> Int {
        nextStart >= 2 && bytes[nextStart - 1] == 0x0A && bytes[nextStart - 2] == 0x0D ? nextStart - 2 : nextStart - 1
    }

    /// Whether `offset` starts a scalar of `bytes`, or is their end.
    static func isScalarStart(_ offset: Int, in bytes: [UInt8]) -> Bool {
        offset == bytes.count || bytes[offset] & 0xC0 != 0x80
    }
}
