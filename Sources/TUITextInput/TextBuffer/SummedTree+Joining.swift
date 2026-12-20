//  🖥️ TUI — A Terminal UI framework for Swift
//  SummedTree+Joining.swift
//
//  Joining trees and parts of trees into one, kept balanced: xi-editor's
//  rope concatenation. An edit that the leaf it starts in can't take alone
//  (one across leaves, or one that leaves a leaf too short) rebuilds the
//  tree from the subtrees either side, shared, and the new leaves.
//
//  Created by Wade Tregaskis
//  License: MIT

extension SummedTree {
    /// Gathers subtrees and slices of leaves, in order, into one tree.
    struct Builder {
        /// What is gathered so far.
        private var root: Node?

        /// Adds the part of `node` in `range` of its base measure: whole
        /// subtrees where they lie inside it, slices of the leaves at its ends.
        mutating func append(_ node: Node, range: Range<Int>) {
            guard !range.isEmpty else { return }
            if range == 0..<node.summary.length {
                push(node)
                return
            }
            guard node.height > 0 else {
                push(Node(leaf: node.leaf.slice(range)))
                return
            }
            var offset = 0
            for child in node.children {
                let length = child.summary.length
                let lower = max(range.lowerBound - offset, 0)
                let upper = min(range.upperBound - offset, length)
                if lower < upper { append(child.node, range: lower..<upper) }
                offset += length
                if offset >= range.upperBound { break }
            }
        }

        /// Adds `node` whole.
        private mutating func push(_ node: Node) {
            guard node.summary.length > 0 else { return }
            root = root.map { SummedTree.join($0, node) } ?? node
        }

        /// The tree gathered, without a root of one child.
        func finish() -> Node {
            var node = root ?? Node(leaf: Leaf())
            while node.height > 0, node.children.count == 1 { node = node.children[0].node }
            return node
        }
    }

    /// `left`'s leaves and then `right`'s, in a balanced tree: every leaf at
    /// one depth, short neighbours merged. Neither is changed.
    static func join(_ left: Node, _ right: Node) -> Node {
        if left.height < right.height {
            let children = right.children
            if left.height == right.height - 1, left.isWellFilled { return merge([Node.Child(left)], children) }
            let joined = join(left, children[0].node)
            return joined.height == right.height - 1
                ? merge([Node.Child(joined)], children.dropFirst()) : merge(joined.children, children.dropFirst())
        }
        if left.height > right.height {
            let children = left.children
            if right.height == left.height - 1, right.isWellFilled { return merge(children, [Node.Child(right)]) }
            let joined = join(children[children.count - 1].node, right)
            return joined.height == left.height - 1
                ? merge(children.dropLast(), [Node.Child(joined)]) : merge(children.dropLast(), joined.children)
        }
        if left.isWellFilled, right.isWellFilled { return Node(children: [left, right]) }
        guard left.height > 0 else {
            var leaf = left.leaf
            guard let rest = leaf.absorb(right.leaf) else { return Node(leaf: leaf) }
            return Node(children: [Node(leaf: leaf), Node(leaf: rest)])
        }
        return merge(left.children, right.children)
    }

    /// A node over `first` and then `second`, of one height: two levels where
    /// they are too many for one node.
    private static func merge(_ first: some Collection<Node.Child>, _ second: some Collection<Node.Child>) -> Node {
        let all = Array(first) + Array(second)
        guard all.count > SummedTreeShape.maximumChildren else { return Node(all) }
        let split = min(SummedTreeShape.maximumChildren, all.count - SummedTreeShape.minimumChildren)
        return Node(children: [Node(Array(all[..<split])), Node(Array(all[split...]))])
    }
}

extension SummedTree {
    /// The leaves from the one holding a place in the base measure, in
    /// order, each with where it starts.
    struct LeafCursor: IteratorProtocol {
        /// The nodes above the next leaf, and which child of each leads to it.
        private var path: [(node: Node, index: Int)] = []
        /// The next leaf's node.
        private var pending: Node?
        /// Where the next leaf starts.
        private var start = 0

        /// From the leaf holding `offset` (the last where it is the end).
        init(root: Node, at offset: Int) {
            var node = root
            while node.height > 0 {
                let target = offset - start
                let (index, before) = node.child(where: { $0.length > target }, after: .zero)
                path.append((node, index))
                start += before.length
                node = node.children[index].node
            }
            pending = node.summary.length > 0 ? node : nil
        }

        mutating func next() -> (leaf: Leaf, start: Int)? {
            guard let node = pending else { return nil }
            let leaf = (node.leaf, start)
            start += node.summary.length
            pending = nil
            while let (parent, index) = path.popLast() {
                guard index + 1 < parent.children.count else { continue }
                path.append((parent, index + 1))
                var next = parent.children[index + 1].node
                while next.height > 0 {
                    path.append((next, 0))
                    next = next.children[0].node
                }
                pending = next
                break
            }
            return leaf
        }
    }
}
