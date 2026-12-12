//  🖥️ TUI — A Terminal UI framework for Swift
//  KeyEventDispatcherTests.swift
//
//  Created by LAYERED.work
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUITestSupport

@MainActor
@Suite("KeyEventDispatcher Tests")
struct KeyEventDispatcherTests {

    @Test("Dispatcher can be created")
    func creation() {
        let dispatcher = KeyEventDispatcher()
        let result = dispatcher.dispatch(KeyEvent(key: .enter))
        #expect(result == false)
    }

    @Test("Dispatcher calls added handler")
    func handlerCalled() {
        let dispatcher = KeyEventDispatcher()
        nonisolated(unsafe) var handledKey: Key?
        dispatcher.addHandler { event in
            unsafe handledKey = event.key
            return true
        }
        let consumed = dispatcher.dispatch(KeyEvent(key: .tab))
        #expect(consumed == true)
        unsafe #expect(handledKey == .tab)
    }

    @Test("Dispatcher processes handlers in reverse order")
    func reverseOrder() {
        let dispatcher = KeyEventDispatcher()
        nonisolated(unsafe) var callOrder: [String] = []

        dispatcher.addHandler { _ in
            unsafe callOrder.append("first")
            return false
        }
        dispatcher.addHandler { _ in
            unsafe callOrder.append("second")
            return true  // consume
        }

        dispatcher.dispatch(KeyEvent(key: .enter))
        // Second (last added) should be called first, and it consumes
        unsafe #expect(callOrder == ["second"])
    }

    @Test("Dispatcher falls through when handler returns false")
    func fallThrough() {
        let dispatcher = KeyEventDispatcher()
        nonisolated(unsafe) var callOrder: [String] = []

        dispatcher.addHandler { _ in
            unsafe callOrder.append("first")
            return true  // consume
        }
        dispatcher.addHandler { _ in
            unsafe callOrder.append("second")
            return false  // pass through
        }

        dispatcher.dispatch(KeyEvent(key: .enter))
        // Second doesn't consume, so first also gets called
        unsafe #expect(callOrder == ["second", "first"])
    }

    @Test("Dispatcher clearHandlers removes all handlers")
    func clearHandlers() {
        let dispatcher = KeyEventDispatcher()
        dispatcher.addHandler { _ in true }
        dispatcher.addHandler { _ in true }

        dispatcher.clearHandlers()
        let consumed = dispatcher.dispatch(KeyEvent(key: .enter))
        #expect(consumed == false)
    }

    @Test("Dispatcher returns false when no handler consumes")
    func noConsumer() {
        let dispatcher = KeyEventDispatcher()
        dispatcher.addHandler { _ in false }
        dispatcher.addHandler { _ in false }

        let consumed = dispatcher.dispatch(KeyEvent(key: .enter))
        #expect(consumed == false)
    }

    @Test("A handler that acts on plain keys never hears a chord; one that hears chords does")
    func chordsReachOnlyChordHandlers() {
        let dispatcher = KeyEventDispatcher()
        nonisolated(unsafe) var chords = 0
        nonisolated(unsafe) var plain = 0
        dispatcher.addHandler(hearsCommandChords: true) { _ in
            unsafe chords += 1
            return false
        }
        dispatcher.addHandler { event in
            unsafe plain += 1
            return event.key == .escape
        }
        #expect(!dispatcher.dispatch(KeyEvent(key: .escape, alt: true)), "Option-Escape closes nothing")
        #expect(!dispatcher.dispatch(KeyEvent(key: .enter, ctrl: true)))
        unsafe #expect(chords == 2)
        unsafe #expect(plain == 0)
        #expect(dispatcher.dispatch(KeyEvent(key: .escape, shift: true)), "Shift is no command modifier")
        unsafe #expect(plain == 1)
    }
}
