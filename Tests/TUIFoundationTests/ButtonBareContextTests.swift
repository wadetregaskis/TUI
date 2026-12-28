//  🖥️ TUI — A Terminal UI framework for Swift
//  ButtonBareContextTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUIView

/// A control that keeps something between frames (its focus id, its handler,
/// its hover) needs the pass's state storage. In a context that has none it
/// stops, and does not keep them in a storage made for the one call.
@Suite("A stateful control in a context with no state storage")
struct ButtonBareContextTests {
    #if !os(WASI)  // An exit test needs a child process, which WASI cannot start.
        @Test("A Button drawn in a bare context stops the program")
        func buttonInABareContextStops() async {
            await #expect(processExitsWith: .failure) {
                await MainActor.run {
                    let context = RenderContext(availableWidth: 40, availableHeight: 10)
                    _ = renderToBuffer(Button("Go") {}, context: context)
                }
            }
        }
    #endif

    @Test("The same Button draws in a context that has one")
    @MainActor
    func buttonInAFullContextDraws() {
        let context = RenderContext(availableWidth: 40, availableHeight: 10, tuiContext: TUIContext())
        let buffer = renderToBuffer(Button("Go") {}, context: context)
        #expect(buffer.lines.contains { $0.stripped.contains("Go") })
    }
}
