//  🖥️ TUI — A Terminal UI framework for Swift
//  OutlineSplicingTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

@testable import TUIFoundation
@testable import TUILists
import TUITesting
@testable import TUITestSupport
@testable import TUIView

@MainActor
@Observable
private final class SplicingModel {
    var open: Set<Int> = []
}

/// A list's outline puts a branch's rows in, or takes them out, where a few
/// branches open or close (`OutlineVisibleNodes.splice`): what it is left with
/// is held here to what a walk of the whole tree lists.
@MainActor
@Suite("An outline's rows, spliced")
struct OutlineSplicingTests {
    private struct Node: Identifiable, Equatable {
        let id: Int
        var children: [Self]?
    }

    /// What of a node is compared: everything but its element's children.
    private struct Row: Equatable {
        let id: Int
        let depth: Int
        let isBranch: Bool
        let isExpanded: Bool
        let parent: Int

        init(_ node: OutlineNode<Node, Int>) {
            (id, depth, isBranch) = (node.id, node.depth, node.isBranch)
            (isExpanded, parent) = (node.isExpanded, node.parent)
        }
    }

    private func outline(_ roots: [Node]) -> OutlineGroup<[Node], Int, Text> {
        OutlineGroup(roots, children: \.children) { Text(verbatim: "\($0.id)") }
    }

    /// A tree of about `count` nodes: branches, empty branches and leaves, with
    /// some ids given out twice where `sharing`.
    private func tree(_ count: Int, sharing: Bool, using random: inout SplitMix64) -> [Node] {
        var made = 0
        func level(_ depth: Int) -> [Node] {
            (0..<Int.random(in: 0..<5, using: &random)).map { _ in
                made += 1
                let id = sharing ? Int.random(in: 0..<max(2, count / 2), using: &random) : made
                let isBranch = made < count && depth < 6 && Int.random(in: 0..<3, using: &random) > 0
                return Node(id: id, children: isBranch ? level(depth + 1) : nil)
            }
        }
        var roots: [Node] = []
        while made < count { roots += level(0) }
        return roots
    }

    @Test("Branches opened and closed at random leave the rows a walk of the tree lists", arguments: [false, true])
    func matchesAWalk(sharing: Bool) {
        var random = SplitMix64(seed: sharing ? 7 : 11)
        var spliced = 0
        for _ in 0..<60 {
            let roots = tree(60, sharing: sharing, using: &random)
            let outline = outline(roots)
            let kept = OutlineVisibleNodes<Node, Int>()
            var open: Set<Int> = []
            for step in 0..<25 {
                let previousOpen = open
                // Ids of branches, of leaves, of rows not shown and of none.
                for _ in 0...Int.random(in: 0..<4, using: &random) {
                    let id = Int.random(in: 0..<70, using: &random)
                    if open.remove(id) == nil { open.insert(id) }
                }
                var flattened = false
                let version = kept.version
                let reading = OutlineExpansion.Reading.app(open)
                let nodes = kept.nodes(
                    roots: roots, keyPaths: [\Node.id, \Node.children], comparesByStorage: true, expansion: reading,
                    isSameRoot: { _, _ in false }, beneath: { outline.visibleNodes(of: [$0], expanded: open) },
                    flatten: {
                        flattened = true
                        return outline.visibleNodes(expanded: open)
                    })
                let walked = outline.visibleNodes(expanded: open)
                #expect(nodes.map(Row.init) == walked.map(Row.init), "step \(step), open \(open)")
                #expect(nodes.map(\.element) == walked.map(\.element))
                #expect(kept.version != version || open == previousOpen)
                if !flattened { spliced += 1 }
                // A row is found by its id where the first that has it is.
                for id in Set(walked.map(\.id)) {
                    #expect(
                        kept.index(of: AnyHashable(id), names: OutlineRowNames<Int>()) == walked.firstIndex { $0.id == id })
                }
                #expect(kept.index(of: AnyHashable(1_000), names: OutlineRowNames<Int>()) == nil)
                #expect(kept.index(of: AnyHashable("1"), names: OutlineRowNames<Int>()) == nil)
            }
        }
        #expect(spliced > 1_000, "only \(spliced) of 1,500 changes were spliced")
    }

    @Test("Opening and closing branches in a list walks no other branch, and draws as a list made afresh")
    func listDrawsAsAfresh() {
        func list(_ roots: [Node], _ open: Binding<Set<Int>>) -> some View {
            List { OutlineGroup(roots, children: \.children, expansion: open) { Text(verbatim: "row \($0.id)") } }
        }
        var random = SplitMix64(seed: 3)
        let roots = tree(80, sharing: false, using: &random)
        let model = SplicingModel()
        let app = TestApp(width: 40, height: 30) {
            list(roots, Binding(get: { model.open }, set: { model.open = $0 }))
        }
        for _ in 0..<40 {
            let id = Int.random(in: 0..<80, using: &random)
            if model.open.remove(id) == nil { model.open.insert(id) }
            app.advance(by: .milliseconds(20))
            let open = model.open
            #expect(app.screen.lines == TestApp(width: 40, height: 30) { list(roots, .constant(open)) }.screen.lines)
        }
    }
}
