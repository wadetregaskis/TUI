//  🖥️ TUI — A Terminal UI framework for Swift
//  TextBuffer+Chunks.swift
//
//  A `TextBuffer`'s chunks, in order, each a substring of a chunk's own
//  string: the text read without a copy.
//
//  Created by Wade Tregaskis
//  License: MIT

@_spi(TextBuffer)  // swiftlint:disable:this prefer_self_in_static_references
extension TextBuffer {
    /// The text's pieces, in order, read without copying: each a substring
    /// of a string the buffer keeps. A piece ends between two scalars, and
    /// never between a carriage return and its line feed, so a line break
    /// lies whole in one piece; a line may span several.
    public struct Chunks: Sequence {
        /// The pieces' tree.
        let tree: SummedTree<TextChunk>
        /// The bytes read.
        let range: Range<Int>

        /// An iterator over the pieces.
        public struct Iterator: IteratorProtocol {
            /// The chunks from the first read.
            var cursor: SummedTree<TextChunk>.LeafCursor
            /// The bytes read.
            let range: Range<Int>

            public mutating func next() -> Substring? {
                guard let (chunk, start) = cursor.next(), start < range.upperBound else { return nil }
                let lower = Swift.max(range.lowerBound - start, 0)
                let upper = Swift.min(range.upperBound - start, chunk.summary.bytes)
                return lower == 0 && upper == chunk.summary.bytes ? chunk.string[...] : chunk.substring(lower..<upper)
            }
        }

        public func makeIterator() -> Iterator {
            Iterator(cursor: SummedTree.LeafCursor(root: tree.root, at: range.lowerBound), range: range)
        }
    }

    /// The whole text's pieces, in order.
    public var chunks: Chunks { Chunks(tree: tree, range: 0..<utf8Count) }

    /// The pieces of the text in `bounds`, in order: the first and last cut
    /// to `bounds`.
    public func chunks(in bounds: some RangeExpression<Index>) -> Chunks {
        let range = offsets(of: bounds)
        return Chunks(tree: tree, range: range.isEmpty ? 0..<0 : range)
    }
}
