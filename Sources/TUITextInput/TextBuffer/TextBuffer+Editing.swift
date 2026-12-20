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
        replace(places(of: bounds), with: Self.contiguous(replacement))
    }

    /// Inserts `string` at `index`.
    public mutating func insert(contentsOf string: some StringProtocol, at index: Index) {
        let place = place(of: index.offset)
        replace((place, place), with: Self.contiguous(string))
    }

    /// Removes the text in `bounds`.
    public mutating func removeSubrange(_ bounds: some RangeExpression<Index>) {
        replace(places(of: bounds), with: "")
    }

    /// Appends `string` to the end.
    public mutating func append(contentsOf string: some StringProtocol) {
        let end = place(of: utf8Count)
        replace((end, end), with: Self.contiguous(string))
    }

    /// An edit's place: an offset between scalars, and the bytes either
    /// side of it.
    struct Place {
        /// The UTF-8 bytes before it.
        var offset: Int
        /// The byte just before it, where there is one.
        var before: UInt8?
        /// The byte just after it, where there is one.
        var after: UInt8?
    }

    /// `offset` rounded down to a scalar's start, and the bytes either side:
    /// one search of the tree, two where it is a chunk's start.
    func place(of offset: Int) -> Place {
        precondition(offset >= 0 && offset <= utf8Count, "TextBuffer: an index outside the text")
        let (chunk, before) = tree.leaf { $0.bytes > offset }
        var local = offset - before.bytes
        let length = chunk.summary.bytes
        while local > 0, local < length, chunk.byte(at: local) & 0xC0 == 0x80 { local -= 1 }
        let previous = local > 0 ? chunk.byte(at: local - 1) : before.bytes > 0 ? byte(at: before.bytes - 1) : nil
        return Place(offset: before.bytes + local, before: previous, after: local < length ? chunk.byte(at: local) : nil)
    }

    /// `bounds`' places.
    func places(of bounds: some RangeExpression<Index>) -> (lower: Place, upper: Place) {
        let range = bounds.relative(to: ScalarIndices(buffer: self))
        let lower = place(of: range.lowerBound.offset)
        return (lower, range.isEmpty ? lower : place(of: range.upperBound.offset))
    }

    /// Replaces the bytes between two places with `text`, native UTF-8.
    mutating func replace(_ places: (lower: Place, upper: Place), with text: Substring) {
        var range = places.lower.offset..<places.upper.offset
        guard !range.isEmpty || !text.isEmpty else { return }
        var text = text
        // B-CHUNK-4: no CR is left on one side of the edit's edges and its LF
        // on the other, or chunks cut there would part them. The edit takes
        // in the CR, or the LF, instead.
        let lineFeed = TextBytes.lineFeed
        let carriageReturn = TextBytes.carriageReturn
        if (text.utf8.first ?? places.upper.after) == lineFeed, places.lower.before == carriageReturn {
            range = range.lowerBound - 1..<range.upperBound
            text = Substring("\r" + text)
        }
        if (text.utf8.last ?? places.lower.before) == carriageReturn, places.upper.after == lineFeed {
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
