//  🖥️ TUI — A Terminal UI framework for Swift
//  RetainedSubtreeIndexTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore

/// `RetainedSubtreeIndex.retains` must answer exactly what
/// `roots.contains { $0.isAncestor(of:) }` answers — the walk it replaces —
/// on trees with shared prefixes, keyed and branched steps, roots at several
/// depths, and identities equal to a root (not retained: strict ancestry).
@Suite("The retained-subtree index answers the ancestor walk")
struct RetainedSubtreeIndexTests {

    private enum Alpha {}
    private enum Beta {}
    private enum Gamma {}

    /// A little forest: every identity reachable in a few steps from one root.
    private static func forest() -> [ViewIdentity] {
        let root = ViewIdentity(rootType: Alpha.self)
        var all: [ViewIdentity] = [root]
        for index in 0..<4 {
            let child = root.child(type: Beta.self, index: index)
            all.append(child)
            for key in ["x", "y", "z"] {
                let keyed = child.child(erasedType: Gamma.self, key: key)
                all.append(keyed)
                all.append(keyed.branch("true"))
                all.append(keyed.child(type: Alpha.self, index: 0).child(type: Beta.self, index: 1))
            }
        }
        return all
    }

    @Test("Every (roots, identity) pair agrees with the naive walk")
    func agreesWithTheWalk() {
        let forest = Self.forest()
        var generator = SplitMix(seed: 0x5EED)
        for _ in 0..<40 {
            let roots = forest.filter { _ in generator.next().isMultiple(of: 5) }
            var index = RetainedSubtreeIndex(roots: roots)
            for identity in forest {
                let expected = roots.contains { $0.isAncestor(of: identity) }
                let actual = index.retains(identity)
                #expect(actual == expected, "\(roots.map(\.path)) vs \(identity.path)")
            }
        }
        var empty = RetainedSubtreeIndex(roots: [])
        let emptyAnswer = empty.retains(forest[3])
        #expect(!emptyAnswer)

        // Raw-rooted identities: ancestry is a path prefix, and the index
        // must answer as the walk does for them too.
        let raw = ["a", "a/b", "a/b/c", "a/bc", "x/b/c"].map { ViewIdentity(path: $0) }
        for root in raw {
            var index = RetainedSubtreeIndex(roots: [root])
            for identity in raw {
                let actual = index.retains(identity)
                #expect(actual == root.isAncestor(of: identity), "\(root.path) vs \(identity.path)")
            }
        }
        #expect(RetainedSubtreeIndex(roots: []).isEmpty)
    }

    /// Past eight roots a hash hit is confirmed against the roots of that
    /// hash, not by a scan of them all: an open menu serves one root a row.
    @Test("Many roots, past the scan, agree with the naive walk")
    func manyRootsAgreeWithTheWalk() {
        let forest = Self.forest()
        for stride in [1, 2, 3] {
            let roots = forest.enumerated().filter { $0.offset.isMultiple(of: stride) }.map(\.element)
            #expect(roots.count > 8)
            var index = RetainedSubtreeIndex(roots: roots)
            for identity in forest {
                let expected = roots.contains { $0.isAncestor(of: identity) }
                #expect(index.retains(identity) == expected, "every \(stride): \(identity.path)")
            }
        }
    }

    /// A still frame's prune skips its walk and asks of nothing, so the index
    /// makes its tables at the first ask, not when it is made — sized then for
    /// the checks it was told to expect — and answers as one made at once.
    @Test("The index makes its tables at the first ask, and answers the same")
    func tablesAreMadeAtTheFirstAsk() {
        let forest = Self.forest()
        let roots = [forest[1], forest[14]]
        let unasked = RetainedSubtreeIndex(roots: roots, expectedChecks: 4_096)
        #expect(!unasked.isBuilt)
        #expect(!unasked.isEmpty)
        var asked = RetainedSubtreeIndex(roots: roots, expectedChecks: 4_096)
        var sized = RetainedSubtreeIndex(roots: roots)
        for identity in forest {
            let expected = roots.contains { $0.isAncestor(of: identity) }
            let answer = asked.retains(identity)
            let sizedAnswer = sized.retains(identity)
            #expect(answer == expected, "\(identity.path)")
            #expect(sizedAnswer == expected, "\(identity.path)")
        }
        #expect(asked.isBuilt)
        // No roots: nothing to climb against, and nothing made to ask it.
        var empty = RetainedSubtreeIndex(roots: [], expectedChecks: 4_096)
        let emptyAnswer = empty.retains(forest[5])
        #expect(!emptyAnswer)
        #expect(!empty.isBuilt)
    }

    /// A tiny deterministic generator, so the forests are the same each run.
    private struct SplitMix {
        var state: UInt64
        init(seed: UInt64) { state = seed }
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }
}
