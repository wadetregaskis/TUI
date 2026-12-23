//  🖥️ TUI — A Terminal UI framework for Swift
//  FocusStateReplacedControlTests.swift
//
//  A `@FocusState` value bound to whichever control is shown, as a window
//  swaps one list for another: set as the new one appears, it goes there,
//  and not to the control that has just left.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing
import TUIFoundation
import TUITesting
import TUITextInput
import TUIView

@MainActor
@Suite("A FocusState value bound to whichever control is shown")
struct FocusStateReplacedControlTests {
    @Observable final class Model {
        var showsSecond = false
        var first = ""
        var second = ""
        var above = ""
        /// What the state read as the controls were swapped.
        @ObservationIgnored var focusedAtSwap: Bool?
    }

    private struct Page: View {
        @Bindable var model: Model
        @FocusState private var focused: Bool

        var body: some View {
            VStack {
                if model.showsSecond {
                    // Above it, and so where the keyboard goes when nothing says.
                    TextField("Above", text: $model.above)
                    TextField("Second", text: $model.second).focused($focused)
                } else {
                    TextField("First", text: $model.first).focused($focused)
                }
            }
            .onChange(of: model.showsSecond) {
                model.focusedAtSwap = focused
                focused = true
            }
        }
    }

    @Test("Set as one control takes another's place, it moves to the new one, both ways")
    func replaced() {
        let model = Model()
        let app = TestApp(width: 40, height: 10) { Page(model: model) }
        app.type("a")
        #expect(model.first == "a", "precondition")
        model.showsSecond = true
        app.type("b")
        #expect(model.second == "b" && model.above.isEmpty, "\(app.screen)")
        #expect(model.focusedAtSwap == false, "the control that had the focus has gone")
        model.showsSecond = false
        app.type("c")
        #expect(model.first == "ac" || model.first == "ca", "\(app.screen)")
    }
}
