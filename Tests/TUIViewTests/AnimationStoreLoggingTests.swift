//  🖥️ TUI — A Terminal UI framework for Swift
//  AnimationStoreLoggingTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIView

/// What a memo's log keeps of the records its render declared: what the
/// entries it keeps from inside it declare is theirs, not its own as well
/// (REPLAY-EFFECTS).
@Suite("AnimationStore logs")
struct AnimationStoreLoggingTests {

    private struct Owner {}

    private func key(_ name: String) -> AnimationStore.Key {
        AnimationStore.Key(identity: ViewIdentity(path: "Root/\(name)"), owner: ObjectIdentifier(Owner.self))
    }

    private func ask(_ store: AnimationStore, _ key: AnimationStore.Key) {
        _ = store.value(for: key, target: 0.0, animation: nil, nowNanos: 0, isMeasuring: false)
    }

    @Test("A memo's log leaves out what an inner memo's entry it keeps declares, and keeps the rest")
    func innerEntryIsLeftOut() throws {
        let store = AnimationStore()
        let (a, b, c) = (key("a"), key("b"), key("c"))
        store.beginRenderPass()
        let outer = store.beginLogging()
        ask(store, a)
        let inner = store.beginLogging()
        ask(store, b)
        let declared = try #require(store.endLogging(from: inner))
        #expect(declared.keys == [b])
        ask(store, c)
        #expect(store.endLogging(from: outer) { [declared] }?.keys == [a, c])

        // Kept by no entry (the outer memo dropped it): its keys stay the outer's.
        let again = store.beginLogging()
        ask(store, a)
        let nested = store.beginLogging()
        ask(store, b)
        _ = store.endLogging(from: nested)
        #expect(store.endLogging(from: again)?.keys == [a, b])
    }

    @Test("Nested memos each hold their own records, and an outer one that holds none makes no entry")
    func nestedChainHoldsEachRecordOnce() throws {
        let store = AnimationStore()
        let keys = (0..<4).map { key("level\($0)") }
        store.beginRenderPass()
        var starts: [AnimationStore.LogStart] = []
        for key in keys {
            starts.append(store.beginLogging())
            ask(store, key)
        }
        var made: [AnimationStore.DeclaredRecords] = []
        for start in starts.reversed() {
            let carried = made
            made.append(try #require(store.endLogging(from: start) { carried }))
        }
        #expect(made.map(\.keys) == keys.reversed().map { [$0] })

        // Everything inside carried: nothing of its own to declare.
        let around = store.beginLogging()
        let inside = store.beginLogging()
        ask(store, keys[0])
        let only = try #require(store.endLogging(from: inside))
        #expect(store.endLogging(from: around) { [only] } == nil)
    }

    @Test("A served entry's keys are left out of the memo drawn around the serve")
    func servedEntryIsLeftOut() throws {
        let store = AnimationStore()
        let (a, served) = (key("a"), key("served"))
        store.beginRenderPass()
        let first = store.beginLogging()
        ask(store, served)
        let declared = try #require(store.endLogging(from: first))
        store.endRenderPass()

        store.beginRenderPass()
        let outer = store.beginLogging()
        ask(store, a)
        store.declareAgain(declared)
        #expect(store.endLogging(from: outer) { [declared] }?.keys == [a])
    }

    @Test("A place noted in an earlier logging, or in another store, leaves nothing out")
    func stalePlacesLeaveNothingOut() throws {
        let store = AnimationStore()
        let (a, b) = (key("a"), key("b"))
        store.beginRenderPass()
        let first = store.beginLogging()
        ask(store, b)
        let earlier = try #require(store.endLogging(from: first))

        // The same keys again, logged afresh: the earlier logging's place names
        // nothing here.
        let second = store.beginLogging()
        ask(store, b)
        ask(store, a)
        #expect(store.endLogging(from: second) { [earlier] }?.keys == [b, a])

        // Another store's entry, made during this store's logging.
        let other = AnimationStore()
        other.beginRenderPass()
        let third = store.beginLogging()
        let elsewhere = other.beginLogging()
        ask(other, b)
        ask(store, b)
        let theirs = try #require(other.endLogging(from: elsewhere))
        #expect(store.endLogging(from: third) { [theirs] }?.keys == [b])
    }

    @Test("Triggers an inner memo's entry holds are left out too")
    func innerTriggersAreLeftOut() throws {
        let store = AnimationStore()
        let (a, b) = (key("a"), key("b"))
        store.beginRenderPass()
        let outer = store.beginLogging()
        _ = store.triggerChanged(0, for: a, isMeasuring: false)
        let inner = store.beginLogging()
        _ = store.triggerChanged(0, for: b, isMeasuring: false)
        let declared = try #require(store.endLogging(from: inner))
        #expect(declared.triggers == [b])
        let made = try #require(store.endLogging(from: outer) { [declared] })
        #expect(made.triggers == [a])
        #expect(made.keys.isEmpty)
    }
}
