//  🖥️ TUI — A Terminal UI framework for Swift
//  SummedTree.swift
//
//  A persistent B-tree of leaves, each node keeping the sum of its leaves'
//  counts (B-CHUNK-4, Zed's `SumTree`): found by any count in `O(log n)`,
//  copied on write a node at a time, so an edit of a tree another value
//  shares copies the path to one leaf. `TextBuffer`'s text is one; a
//  document's rows and the find bar's matches are to be others.
//
//  Created by Wade Tregaskis
//  License: MIT

/// The counts a ``SummedTree`` keeps of each subtree: they add up.
protocol SummedTreeSummary: Equatable, Sendable {
    /// Nothing counted.
    static var zero: Self { get }
    /// The tree's base measure, which a leaf is sliced by.
    var length: Int { get }
    /// Both counted.
    static func + (lhs: Self, rhs: Self) -> Self
    /// `lhs` without `rhs`.
    static func - (lhs: Self, rhs: Self) -> Self
    /// Adds `rhs` to `lhs`.
    static func += (lhs: inout Self, rhs: Self)
}

/// A leaf of a ``SummedTree``: a value that counts itself, and joins and
/// splits by the tree's base measure.
protocol SummedTreeLeaf: Sendable {
    /// What the tree adds up.
    associatedtype Summary: SummedTreeSummary
    /// An empty leaf.
    init()
    /// The leaf's counts.
    var summary: Summary { get }
    /// Long enough to stand beside other leaves.
    var isWellFilled: Bool { get }
    /// Too long to stand: the tree splits it.
    var isOverfull: Bool { get }
    /// The leaf's part in `range` of its base measure.
    func slice(_ range: Range<Int>) -> Self
    /// Appends `next`; where the result is too long, splits it in two, keeps
    /// the first half and returns the second.
    mutating func absorb(_ next: Self) -> Self?
    /// Splits an overfull leaf into well-filled ones: keeps the first and
    /// returns the rest.
    mutating func splitOverfull() -> [Self]
}

/// How wide a ``SummedTree``'s nodes are: not generic, as a generic type
/// can't have stored statics.
enum SummedTreeShape {
    /// The most children a node has: 16.
    static let maximumChildren = 16
    /// The fewest children a node has, other than the root: 8.
    static let minimumChildren = 8
}

// A node is shared by many trees but changed only by one that alone holds it
// (`isKnownUniquelyReferenced`), so no two threads ever see it changing:
// `Array`'s buffer's reasoning, which a Mutex would only slow.
/// A node of a ``SummedTree``: a leaf (height 0) or up to 16 children of one
/// height. Changed only while one tree holds it, as `Array`'s buffer is, so
/// it is `Sendable` on the same reasoning.
final class SummedTreeNode<Leaf: SummedTreeLeaf>: @unchecked Sendable {  // swiftlint:disable:this concurrency_escape
    /// 0 for a leaf; one more than its children's otherwise.
    let height: Int
    /// The sum of the leaves below.
    var summary: Leaf.Summary
    /// The leaf, where ``height`` is 0; empty otherwise.
    var leaf: Leaf
    /// The children, where ``height`` is above 0; none otherwise.
    var children: [Child]

    /// A child, and its summary kept beside it: a search reads its
    /// parent's array, not each child it passes.
    struct Child {
        /// The child's ``SummedTreeNode/summary``.
        var summary: Leaf.Summary
        /// The child.
        var node: SummedTreeNode

        /// `node`, with its summary.
        init(_ node: SummedTreeNode) {
            summary = node.summary
            self.node = node
        }
    }

    /// A node holding `leaf`.
    init(leaf: Leaf) {
        height = 0
        summary = leaf.summary
        self.leaf = leaf
        children = []
    }

    /// A node over `children`, which share one height: at least one.
    convenience init(children: [SummedTreeNode]) {
        self.init(children.map(Child.init))
    }

    /// A node over `children`, which share one height: at least one.
    init(_ children: [Child]) {
        height = children[0].node.height + 1
        summary = children.reduce(into: .zero) { $0 += $1.summary }
        leaf = Leaf()
        self.children = children
    }

    /// A copy, sharing every child.
    private init(copying node: SummedTreeNode) {
        height = node.height
        summary = node.summary
        leaf = node.leaf
        children = node.children
    }

    /// A copy to change, sharing every child.
    func copy() -> SummedTreeNode { SummedTreeNode(copying: self) }

    /// Full enough to stand beside other nodes.
    var isWellFilled: Bool {
        height == 0 ? leaf.isWellFilled : children.count >= SummedTreeShape.minimumChildren
    }

    /// The child where `reached` first holds of the running total from
    /// `before`, or the last, and the total before it.
    func child(where reached: (Leaf.Summary) -> Bool, after before: Leaf.Summary) -> (index: Int, before: Leaf.Summary) {
        var before = before
        let last = children.count - 1
        for index in 0..<last {
            let total = before + children[index].summary
            if reached(total) { return (index, before) }
            before = total
        }
        return (last, before)
    }

    /// Changes the leaf `child(where:after:)` leads to, below this node,
    /// which no other tree holds: the nodes it passes are copied where
    /// shared. Returns the nodes split off this one where it grew too wide.
    func modifyLeaf<R>(
        after before: Leaf.Summary, where reached: (Leaf.Summary) -> Bool,
        _ body: (inout Leaf, Leaf.Summary) -> R, result: inout R?
    ) -> [SummedTreeNode] {
        guard height > 0 else {
            result = body(&leaf, before)
            summary = leaf.summary
            guard leaf.isOverfull else { return [] }
            let rest = leaf.splitOverfull()
            summary = leaf.summary
            return rest.map { Self(leaf: $0) }
        }
        let (index, childBefore) = child(where: reached, after: before)
        if !isKnownUniquelyReferenced(&children[index].node) { children[index].node = children[index].node.copy() }
        let child = children[index].node
        let old = children[index].summary
        let added = child.modifyLeaf(after: childBefore, where: reached, body, result: &result)
        children[index].summary = child.summary
        summary = summary - old + child.summary
        guard !added.isEmpty else { return [] }
        children.insert(contentsOf: added.map(Child.init), at: index + 1)
        guard children.count > SummedTreeShape.maximumChildren else {
            summary = added.reduce(into: summary) { $0 += $1.summary }
            return []
        }
        let groups = SummedTree<Leaf>.groups(of: children)
        children = groups[0]
        summary = children.reduce(into: .zero) { $0 += $1.summary }
        return groups.dropFirst().map { Self($0) }
    }
}

// B-CHUNK-4.
/// A persistent B-tree of leaves that knows the sum of every subtree's
/// counts: a value, copied on write a node at a time.
struct SummedTree<Leaf: SummedTreeLeaf>: Sendable {
    /// A node of this tree.
    typealias Node = SummedTreeNode<Leaf>
    /// What the tree adds up.
    typealias Summary = Leaf.Summary

    /// The root: an empty leaf for an empty tree.
    private(set) var root: Node

    /// An empty tree.
    init() { root = Node(leaf: Leaf()) }

    /// A tree of `leaves`, in order, as shallow as they allow.
    init(leaves: [Leaf]) {
        guard !leaves.isEmpty else {
            root = Node(leaf: Leaf())
            return
        }
        var level = leaves.map(Node.init(leaf:))
        while level.count > 1 { level = Self.groups(of: level).map(Node.init(children:)) }
        root = level[0]
    }

    /// A tree whose root is `root`.
    init(root: Node) { self.root = root }

    /// The sum of every leaf's counts.
    var summary: Summary { root.summary }

    /// `nodes` in as few runs as hold them, as even as they can be: each run
    /// at least `minimumChildren` long where there is more than one.
    static func groups<Element>(of nodes: [Element]) -> [[Element]] {
        let count = nodes.count
        let groupCount = (count + SummedTreeShape.maximumChildren - 1) / SummedTreeShape.maximumChildren
        guard groupCount > 1 else { return [nodes] }
        var groups: [[Element]] = []
        groups.reserveCapacity(groupCount)
        var start = 0
        for group in 0..<groupCount {
            let end = count * (group + 1) / groupCount
            groups.append(Array(nodes[start..<end]))
            start = end
        }
        return groups
    }

    /// The leaf where `reached` first holds of the running total of the
    /// leaves' summaries (the last leaf where it never does), and the total
    /// of the leaves before it.
    func leaf(where reached: (Summary) -> Bool) -> (leaf: Leaf, before: Summary) {
        var node = root
        var before = Summary.zero
        while node.height > 0 {
            let (index, childBefore) = node.child(where: reached, after: before)
            node = node.children[index].node
            before = childBefore
        }
        return (node.leaf, before)
    }

    /// Calls `body` with the leaf ``leaf(where:)`` finds and the total
    /// before it, to change in place: the leaf and the nodes above it are
    /// copied first where another tree shares them. A leaf `body` makes too
    /// long is split, and its nodes above with it.
    mutating func modifyLeaf<R>(where reached: (Summary) -> Bool, _ body: (inout Leaf, Summary) -> R) -> R {
        if !isKnownUniquelyReferenced(&root) { root = root.copy() }
        var result: R?
        let added = root.modifyLeaf(after: .zero, where: reached, body, result: &result)
        if !added.isEmpty {
            var level = [root] + added
            while level.count > 1 { level = Self.groups(of: level).map(Node.init(children:)) }
            root = level[0]
        }
        guard let result else { preconditionFailure("SummedTree.modifyLeaf reached no leaf") }
        return result
    }

    /// The tree with the part in `range` of its base measure given way to
    /// `replacement`'s leaves: the subtrees either side shared, not copied.
    mutating func replace(_ range: Range<Int>, with replacement: Self) {
        var builder = Builder()
        builder.append(root, range: 0..<range.lowerBound)
        builder.append(replacement.root, range: 0..<replacement.summary.length)
        builder.append(root, range: range.upperBound..<root.summary.length)
        root = builder.finish()
    }

    /// Whether two trees' leaves hold the same, skipping the subtrees they
    /// share: `differ` compares two subtrees of equal summaries whose shapes
    /// part, and says whether their contents do.
    static func same(_ left: Node, _ right: Node, unlessContents differ: (Node, Node) -> Bool) -> Bool {
        if left === right { return true }
        guard left.summary == right.summary else { return false }
        guard left.height == right.height, left.height > 0, left.children.count == right.children.count,
            zip(left.children, right.children).allSatisfy({ $0.summary.length == $1.summary.length })
        else { return !differ(left, right) }
        return zip(left.children, right.children).allSatisfy { same($0.node, $1.node, unlessContents: differ) }
    }
}
