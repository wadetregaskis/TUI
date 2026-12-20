//  🖥️ TUI — A Terminal UI framework for Swift
//  TextBuffer+Editing.swift
//
//  Changing a `TextBuffer`: an edit inside one chunk changes that chunk in
//  place (copying it, and the path to it, where another value shares them),
//  and splits it where it grows past 4 KB; any other rebuilds the tree from
//  the subtrees either side, shared, and the new text's chunks.
//
//  Created by Wade Tregaskis
//  License: MIT

@_spi(TextBuffer)  // swiftlint:disable:this prefer_self_in_static_references
extension TextBuffer {
    /// Replaces the text in `bounds` with `replacement`.
    public mutating func replaceSubrange(_ bounds: some RangeExpression<Index>, with replacement: some StringProtocol) {
        replace(offsets(of: bounds), with: Self.contiguous(replacement))
    }

    /// Inserts `string` at `index`.
    public mutating func insert(contentsOf string: some StringProtocol, at index: Index) {
        let offset = offset(of: index)
        replace(offset..<offset, with: Self.contiguous(string))
    }

    /// Removes the text in `bounds`.
    public mutating func removeSubrange(_ bounds: some RangeExpression<Index>) {
        replace(offsets(of: bounds), with: "")
    }

    /// Appends `string` to the end.
    public mutating func append(contentsOf string: some StringProtocol) {
        replace(utf8Count..<utf8Count, with: Self.contiguous(string))
    }

    /// Replaces the bytes in `range`, which lie between scalars, with
    /// `text`, native UTF-8.
    mutating func replace(_ range: Range<Int>, with text: Substring) {
        guard !range.isEmpty || !text.isEmpty else { return }
        var range = range
        var text = text
        // B-CHUNK-4: no CR is left on one side of the edit's edges and its LF
        // on the other, or chunks cut there would part them. The edit takes
        // in the CR, or the LF, instead.
        let lineFeed = TextBytes.lineFeed
        let carriageReturn = TextBytes.carriageReturn
        let first = text.utf8.first ?? (range.upperBound < utf8Count ? byte(at: range.upperBound) : nil)
        if first == lineFeed, range.lowerBound > 0, byte(at: range.lowerBound - 1) == carriageReturn {
            range = range.lowerBound - 1..<range.upperBound
            text = Substring("\r" + text)
        }
        let last = text.utf8.last ?? (range.lowerBound > 0 ? byte(at: range.lowerBound - 1) : nil)
        if last == carriageReturn, range.upperBound < utf8Count, byte(at: range.upperBound) == lineFeed {
            range = range.lowerBound..<range.upperBound + 1
            text = Substring(text + "\n")
        }
        guard !replaceInChunk(range, with: text) else { return }
        tree.replace(range, with: SummedTree(leaves: TextChunk.pieces(of: text)))
    }

    /// Makes the edit in the one chunk that holds all of `range`, where
    /// there is one and the edit leaves it long enough to stand: whether it
    /// did.
    private mutating func replaceInChunk(_ range: Range<Int>, with text: Substring) -> Bool {
        let isOnlyChunk = tree.root.height == 0
        let lower = range.lowerBound
        let edit = { (chunk: inout TextChunk, before: TextSummary) -> Bool in
            let start = range.lowerBound - before.bytes
            let end = range.upperBound - before.bytes
            guard end <= chunk.summary.bytes else { return false }
            let length = chunk.summary.bytes - (end - start) + text.utf8.count
            guard isOnlyChunk || length >= TextChunk.minimumLength else { return false }
            chunk.replace(start..<end, with: text)
            return true
        }
        return tree.modifyLeaf(where: { $0.bytes > lower }, edit)
    }
}
