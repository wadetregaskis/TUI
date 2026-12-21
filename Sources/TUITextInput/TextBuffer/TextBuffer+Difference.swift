//  🖥️ TUI — A Terminal UI framework for Swift
//  TextBuffer+Difference.swift
//
//  Where two versions of a buffer differ, found by skipping the subtrees they
//  share (B-CHUNK-6): what tells an app's write to a bound buffer from the
//  editor's own, and makes an undo step's edit, without reading the text.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

extension TextBuffer {
    /// How many bytes `old` and `new` share at their start, and then at their
    /// end, the end not reaching into the start: ``TextEdit/sharedEnds(_:_:)``
    /// for two buffers.
    ///
    /// Found from each end by walking the two trees side by side: a subtree
    /// the two share, at the same place, is passed whole, and only the
    /// chunks the walk reaches that differ are compared, a block at a time.
    /// Two versions of a buffer a key apart, or an app's append, cost a path
    /// down each tree and a chunk's bytes, whatever their size; two buffers
    /// made apart, the bytes up to where they differ.
    static func sharedEnds(_ old: TextBuffer, _ new: TextBuffer) -> (start: Int, end: Int) {
        let start = sharedLength(old.tree.root, new.tree.root, fromEnd: false)
        let end = sharedLength(old.tree.root, new.tree.root, fromEnd: true)
        return (start, min(end, min(old.utf8Count, new.utf8Count) - start))
    }

    /// ``sharedEnds(_:_:)`` drawn in to the edges of scalars: the start
    /// rounded down to one, and the end shortened until it starts at one.
    /// So the bytes between them, in either buffer, are whole scalars, which
    /// a buffer's edit is made of.
    static func sharedScalarEnds(_ old: TextBuffer, _ new: TextBuffer) -> (start: Int, end: Int) {
        var (start, end) = sharedEnds(old, new)
        // The bytes before `start` are the two buffers' own alike, and so are
        // those after the end: a scalar's edge in one is one in the other.
        start = old.scalarStart(atOrBefore: start)
        while end > 0, Self.isContinuation(old.byte(at: old.utf8Count - end)) {
            end -= 1
        }
        return (start, end)
    }

    /// Whether `byte` continues a scalar (`10xxxxxx`) rather than starting one.
    private static func isContinuation(_ byte: UInt8) -> Bool { byte & 0xC0 == 0x80 }

    /// The bytes two trees share at their start (or, `fromEnd`, at their
    /// end).
    ///
    /// The two walks keep to the same byte: where both stand at the start of
    /// a node, the same node is passed whole, and nodes of two heights are
    /// gone into, the taller first, until the two are one or both are
    /// chunks. Two chunks are compared byte for byte; where they are of two
    /// lengths the walks part, a chunk at a time, until both finish a chunk
    /// at the same byte and stand at nodes' starts again.
    private static func sharedLength(_ old: TextNode, _ new: TextNode, fromEnd: Bool) -> Int {
        var left = TextWalk(old, fromEnd: fromEnd)
        var right = TextWalk(new, fromEnd: fromEnd)
        // The bytes of each walk's chunk already matched, where the walks parted.
        var (leftTaken, rightTaken) = (0, 0)
        while true {
            if leftTaken == 0, rightTaken == 0, left.start == right.start {
                if left.node === right.node {
                    let shared = left.start + left.length
                    let leftGoesOn = left.advance()
                    let rightGoesOn = right.advance()
                    guard leftGoesOn, rightGoesOn else { return shared }
                    continue
                }
                let (leftHeight, rightHeight) = (left.node.height, right.node.height)
                if leftHeight > 0 || rightHeight > 0 {
                    if leftHeight >= rightHeight, leftHeight > 0 { left.descend() }
                    if rightHeight >= leftHeight, rightHeight > 0 { right.descend() }
                    continue
                }
            }
            left.descendToChunk()
            right.descendToChunk()
            let count = min(left.length - leftTaken, right.length - rightTaken)
            let matched = matchedBytes(
                left.node.leaf, from: leftTaken, right.node.leaf, from: rightTaken, count: count, fromEnd: fromEnd)
            guard matched == count else { return left.start + leftTaken + matched }
            leftTaken += count
            rightTaken += count
            if leftTaken == left.length {
                leftTaken = 0
                guard left.advance() else { return left.start }
            }
            if rightTaken == right.length {
                rightTaken = 0
                guard right.advance() else { return right.start }
            }
        }
    }

    /// How many of `count` bytes of `left` from `leftTaken` and of `right`
    /// from `rightTaken` are the same, from the first on (or, `fromEnd`,
    /// counted back from each chunk's end).
    private static func matchedBytes(
        _ left: TextChunk, from leftTaken: Int, _ right: TextChunk, from rightTaken: Int, count: Int, fromEnd: Bool
    ) -> Int {
        guard count > 0 else { return 0 }
        // The closures' types stated and the comparison a function of its
        // own: inferred, the nested closures took the type checker past the
        // solver-scope guard's threshold.
        return unsafe left.withBytes { (lefts: UnsafeRawBufferPointer) -> Int in
            unsafe right.withBytes { (rights: UnsafeRawBufferPointer) -> Int in
                let a = fromEnd ? lefts.count - leftTaken - count : leftTaken
                let b = fromEnd ? rights.count - rightTaken - count : rightTaken
                return unsafe matchedBytes(lefts, at: a, rights, at: b, count: count, fromEnd: fromEnd)
            }
        }
    }

    /// How many of the `count` bytes of `lefts` from `a` and of `rights` from
    /// `b` are the same, from the first on (or, `fromEnd`, from the last
    /// back): all of them where `memcmp` finds them equal, else counted up
    /// to the first that differs.
    private static func matchedBytes(
        _ lefts: UnsafeRawBufferPointer, at a: Int, _ rights: UnsafeRawBufferPointer, at b: Int, count: Int, fromEnd: Bool
    ) -> Int {
        guard let leftBase = lefts.baseAddress, let rightBase = rights.baseAddress else { return 0 }
        if unsafe memcmp(leftBase + a, rightBase + b, count) == 0 { return count }
        var matched = 0
        if fromEnd {
            while unsafe lefts[a + count - 1 - matched] == rights[b + count - 1 - matched] { matched += 1 }
        } else {
            while unsafe lefts[a + matched] == rights[b + matched] { matched += 1 }
        }
        return matched
    }
}

/// A node of a buffer's tree.
private typealias TextNode = SummedTreeNode<TextChunk>

/// A walk through a buffer's tree from one end, a node at a time: what
/// ``TextBuffer/sharedEnds(_:_:)`` keeps two of, side by side.
private struct TextWalk {
    /// Whether the walk goes from the text's end towards its start.
    let fromEnd: Bool
    /// The nodes above ``node``, each with the index of the child the walk is in.
    private var path: [(node: TextNode, index: Int)] = []
    /// The node the walk stands at the start of (from its end, walking back).
    private(set) var node: TextNode
    /// The bytes passed before ``node``, from the walk's end of the text.
    private(set) var start = 0

    init(_ root: TextNode, fromEnd: Bool) {
        self.fromEnd = fromEnd
        node = root
    }

    /// ``node``'s bytes.
    var length: Int { node.summary.bytes }

    /// Into ``node``'s first child, from the walk's end.
    mutating func descend() {
        let index = fromEnd ? node.children.count - 1 : 0
        path.append((node, index))
        node = node.children[index].node
    }

    /// Down to the chunk at ``node``'s start.
    mutating func descendToChunk() {
        while node.height > 0 { descend() }
    }

    /// Past ``node``, to the highest node that starts where it ends, or
    /// `false` where the text ends there.
    mutating func advance() -> Bool {
        start += length
        while let (parent, index) = path.popLast() {
            let next = fromEnd ? index - 1 : index + 1
            guard parent.children.indices.contains(next) else { continue }
            path.append((parent, next))
            node = parent.children[next].node
            return true
        }
        return false
    }
}
