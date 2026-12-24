//  🖥️ TUI — A Terminal UI framework for Swift
//  KeptControlFocusTests.swift
//
//  A control kept from the focus, by `.focusable(false)` or `.hidden()`, stays
//  out of it on every frame, not only the ones it's drawn on. A row of a
//  `ForEach` that hasn't changed is served from the cache, which makes its
//  controls' focus registrations again; it made these, though nothing had been
//  registered as they were drawn, so from the second frame a hidden button had
//  the focus and Return pressed it. (Found by remora, 2026-12-24.)
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Observation
import Testing

import TUIApp
import TUIFoundation
import TUITesting

@MainActor
@Suite("A control kept from the focus stays out of it when its row is served")
struct KeptControlFocusTests {
    enum Keeping: CaseIterable {
        case focusableFalse, hidden
    }

    @Observable @MainActor
    final class Model {
        var pressed: [Int] = []
        var isKept = true
        @ObservationIgnored var frames = 0
    }

    struct Buttons: View {
        let keeping: Keeping
        let model: Model
        /// Whether the modifier is on each button, or on the `ForEach`.
        var isInside = true

        var body: some View {
            if isInside {
                ForEach(0..<3, id: \.self) { index in
                    Kept(keeping: keeping, isKept: true) { NumberButton(index: index, model: model) }
                }
            } else {
                Kept(keeping: keeping, isKept: model.isKept) {
                    VStack { ForEach(0..<3, id: \.self) { index in NumberButton(index: index, model: model) } }
                }
            }
        }
    }

    struct NumberButton: View {
        let index: Int
        let model: Model

        var body: some View { Button("Go \(index)") { model.pressed.append(index) } }
    }

    struct Kept<Content: View>: View {
        let keeping: Keeping
        let isKept: Bool
        @ViewBuilder var content: Content

        var body: some View {
            switch keeping {
            case .focusableFalse: content.focusable(!isKept)
            case .hidden: if isKept { content.hidden() } else { content }
            }
        }
    }

    @Test("Return presses none of them, and nothing asks for frame after frame", arguments: Keeping.allCases)
    func alone(_ keeping: Keeping) {
        let model = Model()
        let app = TestApp(width: 40, height: 6) {
            model.frames += 1
            return VStack { Buttons(keeping: keeping, model: model) }
        }
        _ = app.screen
        for _ in 0..<4 {
            app.advance(by: .seconds(1))
            app.press(.enter)
        }
        #expect(app.focusedID == nil)
        #expect(model.pressed.isEmpty)
        let before = model.frames
        app.advance(by: .seconds(1))
        #expect(model.frames - before <= 1)
    }

    @Test("Tab from a button beside them comes back to it", arguments: Keeping.allCases)
    func beside(_ keeping: Keeping) {
        let model = Model()
        let app = TestApp(width: 40, height: 6) {
            VStack {
                Button("Beside") { model.pressed.append(-1) }
                Buttons(keeping: keeping, model: model)
            }
        }
        app.advance(by: .seconds(1))
        for _ in 0..<3 {
            app.press(.tab)
            app.advance(by: .seconds(1))
            app.press(.enter)
        }
        #expect(model.pressed == [-1, -1, -1])
    }

    /// The other way round: what kept them from it was outside the rows, and has gone.
    @Test("Let have the focus again, they take it", arguments: Keeping.allCases)
    func letAgain(_ keeping: Keeping) {
        let model = Model()
        let app = TestApp(width: 40, height: 6) {
            VStack { Buttons(keeping: keeping, model: model, isInside: false) }
        }
        app.advance(by: .seconds(1))
        app.press(.enter)
        #expect(model.pressed.isEmpty)
        model.isKept = false
        app.advance(by: .seconds(1))
        for _ in 0..<4 {
            app.press(.enter)
            app.press(.tab)
        }
        #expect(Set(model.pressed) == [0, 1, 2])
        model.pressed = []
        model.isKept = true
        app.advance(by: .seconds(1))
        app.press(.enter)
        #expect(model.pressed.isEmpty)
    }
}
