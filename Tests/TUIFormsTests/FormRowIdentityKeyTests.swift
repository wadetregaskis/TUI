//  🖥️ TUI — A Terminal UI framework for Swift
//  FormRowIdentityKeyTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIForms
@testable import TUIFoundation

/// A form keys each row it draws by a `_FormRowID`, and spells that key from
/// the id's parts rather than describing the enum: described, it was printed
/// by reflection for every row of every form on every pass, 13% of Stress
/// `session/settings`'s main thread (PROFILE-ROUND-3). The spelling must stay
/// one-to-one, or two rows share a row's `@State` (`FormLoopRowIdentityTests`
/// holds the rows to their elements).
@MainActor
@Suite("A form row's identity key")
struct FormRowIdentityKeyTests {
    @Test("is spelled from the id's parts")
    func spelledFromParts() {
        #expect(identityKey(_FormRowID.position(3)) == "p3")
        #expect(identityKey(_FormRowID.element(slot: 2, id: AnyHashable(7), part: 1)) == "e2.1.7")
        #expect(identityKey(_FormRowID.element(slot: 0, id: AnyHashable("a.b"), part: 0)) == "e0.0.a.b")
    }

    /// Element ids chosen to collide if the spelling were ambiguous: ids with
    /// the separator in them, and ids that look like other rows' keys. (An
    /// `Int` and a `String` of the same digits are keyed alike, as they are in
    /// any loop, so the list holds one of each spelling.)
    @Test("is distinct for distinct ids, whatever the element's id holds")
    func distinctForDistinctIds() {
        var ids: [_FormRowID] = (0..<20).map { .position($0) }
        let elementIDs: [AnyHashable] = [1, 12, "1.2", "2.1", ".", "", "p1", "e1.1.1", "2.", ".2"]
        for slot in 0..<3 {
            for part in 0..<3 {
                for id in elementIDs { ids.append(.element(slot: slot, id: id, part: part)) }
            }
        }
        let keys = Set(ids.map { identityKey($0) })
        #expect(keys.count == ids.count)
    }
}
