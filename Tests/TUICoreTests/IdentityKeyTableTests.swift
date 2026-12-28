//  🖥️ TUI — A Terminal UI framework for Swift
//  IdentityKeyTableTests.swift
//
//  The table that tells apart two unequal ids that hash alike belongs to an
//  app: there is none for the process. A key it gives is the id's for good,
//  however full the table gets, and it never holds more than its bound.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore

@MainActor
@Suite("The identity key table")
struct IdentityKeyTableTests {
    /// Unequal values that all hash alike.
    private struct Colliding: Hashable {
        let value: Int
        func hash(into hasher: inout Hasher) { hasher.combine(0) }
    }

    /// Values that hash as themselves.
    private struct Plain: Hashable {
        let value: Int
    }

    private func key(_ id: some Hashable, in table: IdentityKeyTable) -> String {
        table.key(for: AnyHashable(id), type: type(of: id))
    }

    @Test("Outside every app an id is keyed by its type and hash alone, the same in any order")
    func detachedKeysAreAFunctionOfTheID() {
        let first = Colliding(value: 1)
        let second = Colliding(value: 2)
        // No table: the two share a key, whichever is asked first, and it is the key a table gives the first
        // id it meets with that hash.
        let asked = (identityKey(second), identityKey(first), identityKey(second))
        #expect(asked.0 == asked.1 && asked.1 == asked.2)
        #expect(asked.0 == key(first, in: IdentityKeyTable()))
        #expect(identityKey(Plain(value: 1)) != identityKey(Plain(value: 2)))
        #expect(identityKey(Plain(value: 1)) != identityKey(first), "another type's id is another key")
        #expect(identityKey(Plain(value: 1)) == key(Plain(value: 1), in: IdentityKeyTable()))
    }

    @Test("Two tables share nothing: each numbers the ids it met, in the order it met them")
    func tablesAreIndependent() {
        let one = IdentityKeyTable()
        let other = IdentityKeyTable()
        let first = Colliding(value: 1)
        let second = Colliding(value: 2)
        let inOne = (key(first, in: one), key(second, in: one))
        let inOther = (key(second, in: other), key(first, in: other))
        #expect(inOne.0 != inOne.1 && inOther.0 != inOther.1)
        #expect(inOne.0 == inOther.0, "the first id each met has the plain key")
        // Asked again, in the other order, each id has the key it was given.
        #expect(key(second, in: one) == inOne.1 && key(first, in: one) == inOne.0)
    }

    @Test("Ids past the bound change no key already given, and the table stays within its bound")
    func fullTableKeepsItsKeys() {
        let table = IdentityKeyTable(limit: 8)
        let first = Colliding(value: 1)
        let second = Colliding(value: 2)
        let given = (key(first, in: table), key(second, in: table))
        let plain = (0..<6).map { key(Plain(value: $0), in: table) }
        #expect(table.heldCount == 8)
        // Many more than the table holds: each has the key it had, asked once and asked again.
        for value in 6..<100 {
            let asked = key(Plain(value: value), in: table)
            #expect(key(Plain(value: value), in: table) == asked)
            #expect(table.heldCount <= 8)
        }
        // The two that hash alike were asked in one order, and answer the same in the other.
        #expect(key(second, in: table) == given.1)
        #expect(key(first, in: table) == given.0)
        // And an id the table forgot is given the key it had.
        #expect((0..<6).map { key(Plain(value: $0), in: table) } == plain)
        #expect(table.heldCount <= 8)
    }

    @Test("A second id of a hash that arrives as the table fills does not take the first one's key")
    func firstCollisionAtTheBound() {
        let table = IdentityKeyTable(limit: 4)
        let first = Colliding(value: 1)
        let firstKey = key(first, in: table)
        for value in 0..<3 { _ = key(Plain(value: value), in: table) }
        #expect(table.heldCount == 4)
        let secondKey = key(Colliding(value: 2), in: table)
        #expect(secondKey != firstKey)
        #expect(key(first, in: table) == firstKey)
        #expect(key(Colliding(value: 2), in: table) == secondKey)
    }

    @Test("A table full of ids that hash alike holds no more, and still answers the same each time")
    func fullOfCollisions() {
        let table = IdentityKeyTable(limit: 4)
        let held = (0..<4).map { key(Colliding(value: $0), in: table) }
        #expect(Set(held).count == 4)
        let late = (key(Colliding(value: 10), in: table), key(Colliding(value: 11), in: table))
        #expect(table.heldCount == 4)
        #expect(late.0 == late.1, "latecomers to a full hash share one key")
        #expect(!held.contains(late.0))
        #expect(key(Colliding(value: 10), in: table) == late.0)
        #expect((0..<4).map { key(Colliding(value: $0), in: table) } == held)
        // An id that hashes like none held has its plain key, which no id held has.
        let plain = key(Plain(value: 5), in: table)
        #expect(plain == identityKey(Plain(value: 5)))
        #expect(table.heldCount == 4)
    }
}
