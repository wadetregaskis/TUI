//  🖥️ TUI — A Terminal UI framework for Swift
//  StateReleaseTests.swift
//
//  A `@State` lets go of what it held when it is given another value.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIFoundation
import TUITesting
@testable import TUIView

/// An object a state holds for a while.
private final class Held {}

private final class HeldReference: @unchecked Sendable {
    weak var held: Held?
}

private struct Holder: View {
    let reference: HeldReference
    @State private var held: Held?
    @State private var showing = false

    var body: some View {
        VStack {
            Button("make") {
                let made = Held()
                reference.held = made
                held = made
                showing = true
            }
            Button("drop") {
                showing = false
                held = nil
            }
            if showing { Text(verbatim: held == nil ? "nothing" : "something") }
        }
    }
}

@MainActor
@Suite("What a state no longer holds")
struct StateReleaseTests {
    @Test("An object set to nil goes, though no body reads the state again")
    func releases() throws {
        let reference = HeldReference()
        let app = TestApp(width: 30, height: 8) { Holder(reference: reference) }
        app.advance(by: .milliseconds(17))
        app.click(at: try #require(app.screen.location(of: "make")))
        app.advance(by: .milliseconds(17))
        #expect(app.screen.contains("something") && reference.held != nil, "precondition: \(app.screen)")
        app.click(at: try #require(app.screen.location(of: "drop")))
        app.advance(by: .milliseconds(17))
        #expect(reference.held == nil)
    }
}
