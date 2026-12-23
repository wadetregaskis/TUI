//  🖥️ TUI — A Terminal UI framework for Swift
//  ShortcutAndHoverDispatchTests.swift
//
//  Created by Testing
//  License: MIT

import Testing

import TUICore
@testable import TUIFoundation
@testable import TUIView

@MainActor
@Suite("Section-partitioned shortcuts and hover/pointer StateRegistration.dispatching", .serialized)
struct ShortcutAndHoverDispatchTests {

    @Test("Section-scoped shortcut is not shadowed by a later global shortcut on the same trigger")
    func sectionShortcutSurvivesLaterGlobalRegistration() {
        let registry = KeyboardShortcutRegistry()
        var modalFired = 0
        var globalFired = 0
        let shortcut = KeyboardShortcut("n", modifiers: .control)

        registry.register(shortcut, section: "modal") { modalFired += 1 }
        registry.register(shortcut, section: nil) { globalFired += 1 }

        let event = KeyEvent(key: .character("n"), ctrl: true)
        let handled = registry.trigger(for: event, activePane: nil, reachesPage: false, modalSection: "modal")
        #expect(handled, "modal section shortcut must still fire even after a global shortcut registered on the same key")
        #expect(modalFired == 1)
        #expect(globalFired == 0)
    }

    @Test("A modal's shortcut in a live pane is not shadowed by one the pane registers later", arguments: [false, true])
    func sectionShortcutSurvivesLaterPaneRegistration(asDefault: Bool) {
        let registry = KeyboardShortcutRegistry()
        var fired: [String] = []
        func register(_ section: String) {
            if asDefault {
                registry.registerDefault(.defaultAction, holdsFocus: section == "live", section: section) {
                    fired.append(section)
                }
            } else {
                registry.register(.defaultAction, section: section) { fired.append(section) }
            }
        }
        registry.currentPane = "live"
        register("modal")
        register("live")
        registry.currentPane = nil

        let handled = registry.trigger(
            for: KeyEvent(key: .enter), activePane: "live", reachesPage: false, modalSection: "modal")
        #expect(handled)
        #expect(fired == ["modal"])
    }

    @Test("Hover entered, moved, and exited handlers run inside StateRegistration.dispatching with owner identity")
    func hoverHandlersRunWithDispatchingIdentity() throws {
        let dispatcher = MouseEventDispatcher()
        dispatcher.setActiveSupport(.full)
        dispatcher.beginRenderPass()
        var seenPhases: [(MousePhase, ViewIdentity?, Int, Int)] = []

        var context = RenderContext(availableWidth: 40, availableHeight: 10)
        var env = context.environment
        env.mouseEventDispatcher = dispatcher
        context = context.withEnvironment(env)
        let ownedContext = context.withChildIdentity(type: Text.self, index: 5)
        let owner = ownedContext.identity

        let id = dispatcher.register(in: ownedContext) { event in
            seenPhases.append((event.phase, StateRegistration.dispatchingIdentity, event.x, event.y))
            return true
        }
        let region = HitTestRegion(offsetX: 10, offsetY: 4, width: 8, height: 2, handlerID: id)
        dispatcher.setRegions([region])

        // Enter at (12, 5) -> local (2, 1)
        _ = dispatcher.dispatch(MouseEvent(button: .none, phase: .moved, x: 12, y: 5))
        // Move inside to (13, 5) -> local (3, 1)
        _ = dispatcher.dispatch(MouseEvent(button: .none, phase: .moved, x: 13, y: 5))
        // Move outside to (0, 0) -> exit localizes against slot.region origin (10, 4) -> (-10, -4)
        _ = dispatcher.dispatch(MouseEvent(button: .none, phase: .moved, x: 0, y: 0))

        try #require(seenPhases.count == 3, "expected enter, move, exit; got \(seenPhases)")
        #expect(seenPhases[0].0 == .entered && seenPhases[0].1 == owner)
        #expect(seenPhases[1].0 == .moved && seenPhases[1].1 == owner)
        #expect(seenPhases[2].0 == .exited && seenPhases[2].1 == owner)
        #expect(seenPhases[2].2 == -10 && seenPhases[2].3 == -4, "exit should localize using slot.region origin")
    }
}
