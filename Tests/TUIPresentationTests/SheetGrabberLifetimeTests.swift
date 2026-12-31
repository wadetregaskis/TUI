//  🖥️ TUI — A Terminal UI framework for Swift
//  SheetGrabberLifetimeTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUIPresentation
@testable import TUITestSupport

@MainActor
@Suite("SheetGrabber lifetime")
struct SheetGrabberLifetimeTests {
    @Test("MouseEventDispatcher deallocates after SheetGrabber registers wheel and drag handlers")
    func dispatcherDeallocatesAfterAttach() throws {
        weak var weakDispatcher: MouseEventDispatcher?
        do {
            let tuiContext = TUIContext()
            let dispatcher = tuiContext.mouseEventDispatcher
            weakDispatcher = dispatcher
            let context = RenderContext(availableWidth: 40, availableHeight: 12, tuiContext: tuiContext)
            let view = Text("Sheet").presentationDetents([.medium, .large])
            let detents = try #require(
                PresentedDetents(of: view, extent: 12, environment: context.environment, state: SheetDetentState()))
            let buffer = FrameBuffer(lines: ["╭──────────╮", "│  Sheet   │", "╰──────────╯"])
            let attached = SheetGrabber.attach(
                to: buffer, detents: detents, contentInteraction: .resizes,
                inTopBorder: true, sectionID: "sheet", focusIDIndex: 0, handlerIndex: 1, context: context)
            #expect(attached.hitTestRegions.count == 3)
            #expect(dispatcher.handlers.count == 3)
        }
        #expect(weakDispatcher == nil, "SheetGrabber wheel/drag closures retained MouseEventDispatcher")
    }
}
