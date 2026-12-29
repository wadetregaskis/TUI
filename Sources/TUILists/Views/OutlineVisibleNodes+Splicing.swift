//  🖥️ TUI — A Terminal UI framework for Swift
//  OutlineVisibleNodes+Splicing.swift
//
//  A kept outline's rows brought up to date for a branch or two opened or
//  closed: that branch's rows put in or taken out, and the rest kept, as a
//  `Table(_:children:)`'s are (`TableOutlineSplice.swift`), rather than the
//  whole open tree walked again for every Left and Right.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIView

extension OutlineVisibleNodes {
    /// The most branches turned by splicing in one change. Each looks through
    /// every node for the ids and moves those after it, so past a few the tree
    /// is as soon walked whole: Option-Right on a folder of folders.
    private static var mostTurned: Int { 8 }

    /// Turns the branches `ids` name, whose membership of the open set
    /// changed, to what `reading` says of them: the nodes a walk of the tree
    /// with `reading` lists, from those one with the reading before it did.
    /// `false`, with `nodes` as they were, where too many change.
    ///
    /// Every node an id names is turned, so ids that several share are no
    /// special case; a leaf's says it is expanded as the walk's does, and puts
    /// nothing in. Turned from the last to the first, so the places of those
    /// still to turn stand, and one beneath a branch that closes goes with it.
    ///
    /// - Parameter beneath: The nodes that show of the branch it is given, as
    ///   a tree of that one root, under `reading`: the root itself first.
    static func splice(
        _ nodes: inout [OutlineNode<Element, ID>], turning ids: [ID], to reading: OutlineExpansion<ID>.Reading,
        beneath: (Element) -> [OutlineNode<Element, ID>]
    ) -> Bool {
        guard ids.count <= mostTurned else { return false }
        let turned = rows(named: ids, in: nodes)
        guard turned.count <= mostTurned else { return false }
        for row in turned.reversed() {
            let opens = reading.contains(nodes[row].id)
            nodes[row].isExpanded = opens
            guard nodes[row].isBranch else { continue }
            if opens {
                let depth = nodes[row].depth
                var added = beneath(nodes[row].element)
                for index in added.indices {
                    added[index].depth += depth
                    // The branch is row 0 of its own tree, and `row` here.
                    added[index].parent += row
                }
                replace(row + 1..<row + 1, of: &nodes, with: added.dropFirst())
            } else {
                replace(row + 1..<endOfRows(beneath: row, in: nodes), of: &nodes, with: [])
            }
        }
        return true
    }

    /// The rows of the nodes `ids` name, in reading order. A plain loop over the
    /// nodes for each id, not a closure asked of each node: generic over the
    /// app's types, that looked its own types up again at every one, half the
    /// time a toggle's frame took in a tree of 50,000 open rows.
    private static func rows(named ids: [ID], in nodes: [OutlineNode<Element, ID>]) -> [Int] {
        nodes.withUnsafeBufferPointer { nodes in
            var rows: [Int] = []
            for id in ids {
                for row in 0..<nodes.count where unsafe nodes[row].id == id { rows.append(row) }
            }
            return rows.sorted()
        }
    }

    /// Where the rows beneath the branch at `row` end: at the next one no
    /// deeper than it.
    private static func endOfRows(beneath row: Int, in nodes: [OutlineNode<Element, ID>]) -> Int {
        nodes.withUnsafeBufferPointer { nodes in
            let depth = unsafe nodes[row].depth
            var end = row + 1
            while end < nodes.count, unsafe nodes[end].depth > depth { end += 1 }
            return end
        }
    }

    /// Puts `added` in place of the nodes `range`, and moves the links to the
    /// parents that move with them. No node after `range` sits under one in it.
    private static func replace(
        _ range: Range<Int>, of nodes: inout [OutlineNode<Element, ID>], with added: ArraySlice<OutlineNode<Element, ID>>
    ) {
        nodes.replaceSubrange(range, with: added)
        let moved = added.count - range.count
        guard moved != 0 else { return }
        let first = range.lowerBound + added.count
        nodes.withUnsafeMutableBufferPointer { nodes in
            for index in first..<nodes.count where unsafe nodes[index].parent >= range.lowerBound {
                unsafe nodes[index].parent += moved
            }
        }
    }
}
