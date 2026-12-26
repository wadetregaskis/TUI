//  🖥️ TUI — A Terminal UI framework for Swift
//  FocusSectionFiledIDTests.swift
//
//  A section checks a registration for a duplicate against its count of the
//  ids it holds, not by a scan of the ring (H-99, FOCUS-7). These pin that the
//  count answers as the scan did: a duplicate is dropped, a taken-back or
//  unregistered id may be filed again, and a handler repointed after it was
//  filed answers to its new id, not its old one.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUITestSupport

/// A persisted handler: one object across frames, whose id the control may
/// repoint.
private final class Repointable: PersistedFocusable {
    private(set) var focusID: String
    var canBeFocused: Bool { true }

    init(_ focusID: String) { self.focusID = focusID }

    func repoint(focusID: String) { self.focusID = focusID }
    func handleKeyEvent(_ event: KeyEvent) -> Bool { false }
    func onFocusReceived() {}
    func onFocusLost() {}
}

@MainActor
@Suite("A focus section's count of filed ids")
struct FocusSectionFiledIDTests {
    private func ids(_ section: FocusSection) -> [String] { section.focusables.map(\.focusID) }

    @Test("A duplicate id is filed once, in the place it was first filed")
    func duplicateFiledOnce() {
        let section = FocusSection(id: "s")
        for id in ["a", "b", "a", "c", "b"] { section.register(MockFocusable(id: id)) }
        #expect(ids(section) == ["a", "b", "c"])
    }

    @Test("An id taken back, unregistered or cleared can be filed again")
    func removedIDsFileAgain() {
        let section = FocusSection(id: "s")
        let b = MockFocusable(id: "b")
        for element in [MockFocusable(id: "a"), b, MockFocusable(id: "c")] { section.register(element) }

        section.unfile(2..<3)
        section.register(MockFocusable(id: "c"))
        #expect(ids(section) == ["a", "b", "c"])

        section.unregister(b)
        section.register(MockFocusable(id: "b"))
        #expect(ids(section) == ["a", "c", "b"])

        section.clearFocusables()
        section.register(MockFocusable(id: "a"))
        #expect(ids(section) == ["a"])
    }

    @Test("A reserved place holds its id until its owner registers into it")
    func reservationHoldsItsID() {
        let section = FocusSection(id: "s")
        section.reserve(MockFocusable(id: "r"))
        section.register(MockFocusable(id: "a"))
        #expect(section.holdsReservation)
        section.register(MockFocusable(id: "r"))
        #expect(!section.holdsReservation)
        #expect(ids(section) == ["r", "a"])
    }

    @Test("A filed handler repointed this pass answers to its new id, not its old one")
    func repointedHandlerAnswersToItsNewID() {
        let manager = FocusManager()
        var environment = EnvironmentValues()
        environment.focusManager = manager
        let context = RenderContext(
            availableWidth: 10, availableHeight: 1, environment: environment, tuiContext: TUIContext())
        let handler = Repointable("old")
        FocusRegistration.register(context: context, handler: handler, focusID: "old")

        // The control declares another id later in the same pass: the one
        // handler is re-pointed, and stays the one element in the ring.
        FocusRegistration.register(context: context, handler: handler, focusID: "new")
        #expect(manager.focusableIDs == ["new"])

        // So the new id is taken, and the old one free again.
        manager.register(MockFocusable(id: "new"))
        manager.register(MockFocusable(id: "old"))
        #expect(manager.focusableIDs == ["new", "old"])
    }

    @Test("reservePlace repoints a persisted handler to its declared focusID")
    func reservePlaceRepointsPersistedHandler() {
        let manager = FocusManager()
        var environment = EnvironmentValues()
        environment.focusManager = manager
        let context = RenderContext(
            availableWidth: 10, availableHeight: 1, environment: environment, tuiContext: TUIContext())
        // An earlier control holds the old id that the persisted handler used last frame.
        manager.register(MockFocusable(id: "old"))
        let handler = Repointable("old")

        FocusRegistration.reservePlace(context: context, handler: handler, focusID: "new")
        #expect(handler.focusID == "new")
        #expect(manager.focusableIDs == ["old", "new"])

        // A child registers before the container's own register call.
        manager.register(MockFocusable(id: "child"))
        FocusRegistration.register(context: context, handler: handler, focusID: "new")
        #expect(manager.focusableIDs == ["old", "new", "child"])
        #expect(manager.sections.allSatisfy { !$0.holdsReservation })
    }

    @Test("Unregistering, clearing, or repointing a reserved element keeps reservation state consistent")
    func reservationClearedByUnregisterClearAndReindex() {
        let section = FocusSection(id: "s")
        let reserved = MockFocusable(id: "r")
        section.reserve(reserved)
        #expect(section.holdsReservation)
        section.unregister(reserved)
        #expect(!section.holdsReservation)

        section.reserve(MockFocusable(id: "r2"))
        #expect(section.holdsReservation)
        section.clearFocusables()
        #expect(!section.holdsReservation)

        let repointable = Repointable("before")
        section.reserve(repointable)
        #expect(section.holdsReservation)
        repointable.repoint(focusID: "after")
        section.reindex()
        section.register(repointable)
        #expect(!section.holdsReservation)
    }

    @Test("Previous-walk fast path deduplicates on mismatch, unfile, reserve, and reindex")
    func previousWalkFastPathHandlesMutations() {
        let prev = (0..<12).map { "btn-\($0)" }

        // Steady-state exact match reuses the ring and produces identical IDs.
        let steady = FocusSection(id: "s", expecting: prev.count, previousUniqueIDs: prev)
        for id in prev { steady.register(MockFocusable(id: id)) }
        #expect(ids(steady) == prev)
        #expect(steady.uniqueFiledIDsForNextWalk == prev)

        // Mismatch + duplicate of an earlier prefix ID must still be dropped.
        let mismatched = FocusSection(id: "s", expecting: prev.count, previousUniqueIDs: prev)
        for id in prev.prefix(5) { mismatched.register(MockFocusable(id: id)) }
        mismatched.register(MockFocusable(id: "btn-2"))  // duplicate of prefix
        mismatched.register(MockFocusable(id: "inserted"))
        mismatched.register(MockFocusable(id: "inserted"))  // duplicate after materialise
        #expect(ids(mismatched) == ["btn-0", "btn-1", "btn-2", "btn-3", "btn-4", "inserted"])

        // Unfile mid-prefix frees that ID for re-registration.
        let unfiled = FocusSection(id: "s", expecting: prev.count, previousUniqueIDs: prev)
        for id in prev.prefix(4) { unfiled.register(MockFocusable(id: id)) }
        unfiled.unfile(2..<4)
        unfiled.register(MockFocusable(id: "btn-2"))
        unfiled.register(MockFocusable(id: "btn-1"))  // still taken
        #expect(ids(unfiled) == ["btn-0", "btn-1", "btn-2"])

        // Reserve mid-prefix materialises cleanly.
        let reserved = FocusSection(id: "s", expecting: prev.count, previousUniqueIDs: prev)
        for id in prev.prefix(3) { reserved.register(MockFocusable(id: id)) }
        reserved.reserve(MockFocusable(id: "btn-1"))  // already filed, ignored
        reserved.reserve(MockFocusable(id: "new-r"))
        #expect(reserved.holdsReservation)
        reserved.register(MockFocusable(id: "new-r"))
        #expect(!reserved.holdsReservation)
        #expect(ids(reserved) == ["btn-0", "btn-1", "btn-2", "new-r"])
    }
}
