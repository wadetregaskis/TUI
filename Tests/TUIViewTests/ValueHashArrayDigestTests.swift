//  🖥️ TUI — A Terminal UI framework for Swift
//  ValueHashArrayDigestTests.swift
//
//  An array is hashed by its elements (`ValueHashArrayTests`), and a view's
//  value is hashed for its measure key at every modifier around it: a sidebar
//  whose tabs and sections are arrays under six of them had each array's every
//  element hashed six times a measure, a third of its frame (CHAT-SHAPES). The
//  digest of an array's elements is kept for the pass, by where they lie, with
//  the array itself, so no other array can come to lie there while it is kept.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIView

/// `array`'s elements in a buffer of their own.
private func copied<Element>(_ array: [Element]) -> [Element] {
    array.indices.map { array[$0] }
}

/// Elements the hash steps into one by one: an existential each.
private func words(_ count: Int, from first: Int = 0) -> [AnyHashable] {
    (first..<(first + count)).map { AnyHashable("w\($0)") }
}

/// A view holding an array, as a sidebar holds its tabs.
private struct Holder: View {
    let items: [AnyHashable]
    var extra = 0
    var body: some View { EmptyView() }
}

@MainActor
@Suite("An array's elements are hashed once a pass")
struct ValueHashArrayDigestTests {
    private let plans = ValueHashPlans()

    private func hash(_ items: [AnyHashable], extra: Int = 0, leavingOutActions: Bool = false) -> Int? {
        viewValueHash(Holder(items: items, extra: extra), plans: plans, leavingOutActions: leavingOutActions)
    }

    @Test("The same array hashed again is served its elements' digest, and hashes the same")
    func sameArrayServed() {
        let array = words(20)
        let first = hash(array)
        #expect(first != nil)
        #expect(plans.elementDigestCounts == ElementDigestCounts(kept: 1, served: 0))
        let wrapped = hash(array, extra: 7)
        #expect(hash(array) == first)
        #expect(wrapped != nil && wrapped != first)
        #expect(plans.elementDigestCounts == ElementDigestCounts(kept: 1, served: 2))
    }

    @Test("Equal arrays apart hash alike; arrays that differ do not")
    func digestFollowsTheElements() {
        let array = words(20)
        let twin = copied(array)
        #expect(hash(array) == hash(twin))
        #expect(plans.elementDigestCounts.kept == 2, "two buffers, two digests")
        #expect(hash(array) != hash(words(20, from: 1)))
        #expect(hash(array) != hash(words(21)))
    }

    @Test("A short array is hashed element by element, and kept nowhere")
    func shortArraysAreNotKept() {
        _ = hash(words(ValueHashPlans.elementsDigestedFrom - 1))
        #expect(plans.elementDigestCounts == ElementDigestCounts(kept: 0, served: 0))
    }

    @Test("A new pass hashes the elements again; so does a measure's hash, which leaves out actions")
    func forgottenAndKeptApart() {
        let array = words(20)
        let first = hash(array)
        _ = hash(array, leavingOutActions: true)
        #expect(plans.elementDigestCounts == ElementDigestCounts(kept: 2, served: 0))
        plans.forgetElementDigests()
        #expect(hash(array) == first)
        #expect(plans.elementDigestCounts == ElementDigestCounts(kept: 3, served: 0))
    }
}
