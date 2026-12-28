//  🖥️ TUI — A Terminal UI framework for Swift
//  IdentityKeyTests.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import Testing

@testable import TUICore

@MainActor
@Suite("identityKey")
struct IdentityKeyTests {

    /// The fast paths must be invisible: the key an element gets is exactly the
    /// key `String(describing:)` produced before, or rows silently change
    /// identity and lose their `@State`, focus and scroll targeting.
    @Test("matches String(describing:) for the types it fast-paths")
    func matchesDescribingForFastPathedTypes() {
        #expect(identityKey(42) == String(describing: 42))
        #expect(identityKey(-7) == String(describing: -7))
        #expect(identityKey(0) == String(describing: 0))
        #expect(identityKey(Int.min) == String(describing: Int.min))
        #expect(identityKey("row") == String(describing: "row"))
        #expect(identityKey("") == String(describing: ""))
        #expect(identityKey("has spaces & (parens)") == String(describing: "has spaces & (parens)"))

        let uuid = UUID(uuidString: "3F2504E0-4F89-41D3-9A0C-0305E82C3301")!
        #expect(identityKey(uuid) == String(describing: uuid))
    }

    /// A dynamic cast looks *through* `Optional` and `AnyHashable`, so a bare
    /// `id as? Int` would re-key every row with an optional id — `"5"` where it
    /// is `"Optional(5)#…"`. The metatype comparison in front of each cast is
    /// what prevents that, and this is the test that would catch its removal.
    @Test("optionals are not unwrapped by the fast path")
    func optionalIdsKeepTheirDescription() {
        let optional: Int? = 5
        #expect(identityKey(optional) == identityKey(Optional(5)))
        #expect(identityKey(optional) != identityKey(5))

        let none: Int? = nil
        #expect(identityKey(none) == identityKey(Int?.none))
        #expect(identityKey(none) != identityKey(optional))

        let optionalString: String? = "row"
        #expect(identityKey(optionalString) == identityKey(Optional("row")))
        #expect(identityKey(optionalString) != identityKey("row"))
    }

    /// An `AnyHashable` id is keyed as the value it wraps, so a scroll target
    /// (an `AnyHashable`) finds the row its value keyed.
    @Test("AnyHashable is keyed as the value it wraps")
    func erasedIdsKeyAsTheirValue() {
        #expect(identityKey(AnyHashable(5)) == "5")
        #expect(identityKey(AnyHashable("row")) == "row")
    }

    /// One loop can hold ids of several types (a `ForEach` whose id type is
    /// `AnyHashable`), so text that spells what another type's id would is
    /// marked as text, and by the value alone: a scroll request, which holds
    /// its id erased, arrives at the key the row has.
    @Test("text that spells another type's id has a key of its own")
    func textIsToldFromOtherTypes() {
        let uuid = UUID(uuidString: "3F2504E0-4F89-41D3-9A0C-0305E82C3301")!
        #expect(identityKey("5") != identityKey(5))
        #expect(identityKey("-7") != identityKey(-7))
        #expect(identityKey("true") != identityKey(true))
        #expect(identityKey(uuid.uuidString) != identityKey(uuid))
        #expect(identityKey("5" as Substring) != identityKey(5))
        #expect(identityKey(Character("5")) != identityKey(5))
        #expect(identityKey("#x") != "#x")
        // The same key however the id is held.
        #expect(identityKey(AnyHashable("5")) == identityKey("5"))
        #expect(identityKey(AnyHashable("5").base) == identityKey("5"))
        #expect(identityKey("5" as Any) == identityKey("5"))
        #expect(identityKey(AnyHashable(5)) == identityKey(5))
        // Integers equal as `AnyHashable`s are one row.
        #expect(identityKey(AnyHashable(Int8(5))) == identityKey(AnyHashable(5)))
        // Distinct text stays distinct, marked or not.
        #expect(identityKey("5") != identityKey("6"))
        #expect(identityKey("5") != identityKey("#text:5"))
        #expect(identityKey("row") == "row" && identityKey("total") == "total" && identityKey("").isEmpty)
    }

    /// A type whose description names each value once is keyed by it alone;
    /// any other by its description and its hash value.
    @Test("one-to-one descriptions are the key; others gain the hash")
    func otherTypes() {
        enum Kind: String { case alpha, beta }
        struct Composite: Hashable {
            let section: Int
            let row: Int
        }

        #expect(identityKey(UInt8(200)) == "200")
        #expect(identityKey(Int64(-3)) == "-3")
        // Spelled directly where the type is known, and the same where it isn't.
        for id in [Int32.min, -7, 0, 41234, .max] as [Int32] { #expect(identityKey(id) == identityKey(id as Any)) }
        for id in [0, .max] as [UInt32] { #expect(identityKey(id) == identityKey(id as Any)) }
        for id in [0, .max] as [UInt64] { #expect(identityKey(id) == identityKey(id as Any)) }
        for id in [Int64.min, 0, .max] as [Int64] { #expect(identityKey(id) == identityKey(id as Any)) }
        #expect(identityKey(true) == "true")
        #expect(identityKey(Character("x")) == "x")

        let alpha = Kind.alpha
        #expect(identityKey(Kind.alpha) == identityKey(alpha))
        #expect(identityKey(Kind.alpha) != identityKey(Kind.beta))
        let composite = Composite(section: 1, row: 2)
        #expect(identityKey(Composite(section: 1, row: 2)) == identityKey(composite))
        #expect(identityKey(Composite(section: 1, row: 2)) != identityKey(Composite(section: 1, row: 3)))
        let half = 3.5
        #expect(identityKey(3.5) == identityKey(half), "a key is stable")
        #expect(identityKey(3.5) != identityKey(3.25))
    }

    @Test("equal Hashable ids with different String(describing:) share one key")
    func equalIdsWithDifferentDescriptionsShareKey() {
        struct Item: Hashable {
            let id: Int
            var title: String
            static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
            func hash(into hasher: inout Hasher) { hasher.combine(id) }
        }
        let before = Item(id: 1, title: "alpha")
        let after = Item(id: 1, title: "beta")
        #expect(String(describing: before) != String(describing: after))
        #expect(identityKey(before) == identityKey(after))
        #expect(identityKey(before) != identityKey(Item(id: 2, title: "alpha")))

        // Equal Sets share one key regardless of insertion/hash order.
        #expect(identityKey(Set([1, 2, 3])) == identityKey(Set([3, 1, 2])))
    }

    /// In an app's table, which is where an app's ids are keyed. (Outside every app there is no table:
    /// `IdentityKeyTableTests`.)
    @Test("unequal Hashable ids with identical hashValue get distinct keys")
    func collidingHashesStayDistinct() {
        struct Colliding: Hashable {
            let value: Int
            func hash(into hasher: inout Hasher) { hasher.combine(0) }
        }
        let table = IdentityKeyTable()
        func key(_ id: Colliding) -> String { table.key(for: AnyHashable(id), type: Colliding.self) }
        let a = Colliding(value: 1)
        let b = Colliding(value: 2)
        #expect(a.hashValue == b.hashValue)
        #expect(key(a) != key(b))
        #expect(key(a) == key(Colliding(value: 1)))
        #expect(key(b) == key(Colliding(value: 2)))
    }

    /// An id that spells its own key is keyed by that spelling, not by its
    /// description: a form's row ids are enums with a payload, which
    /// `String(describing:)` prints by reflection, every row, every pass (13%
    /// of Stress `session/settings`). Erased into an `AnyHashable`, as a
    /// scroll target is, it is keyed alike.
    @Test("an id that spells its own key is keyed by the spelling")
    func spellingIdsAreKeyedBySpelling() {
        #expect(identityKey(Spelled.one(4)) == "one:4")
        #expect(identityKey(AnyHashable(Spelled.one(4))) == "one:4")
        #expect(identityKey(Spelled.one(4) as Any) == "one:4")
    }

    /// Distinct elements must land on distinct keys — the property `ForEach`
    /// row identity depends on.
    @Test("distinct ids give distinct keys")
    func distinctIdsAreDistinct() {
        let keys = (0..<500).map { identityKey($0) }
        #expect(Set(keys).count == keys.count)
    }
}

/// An id that spells its own key.
private enum Spelled: IdentityKeySpelling {
    case one(Int)

    var identityKey: String {
        switch self {
        case .one(let value): "one:" + String(value)
        }
    }
}
