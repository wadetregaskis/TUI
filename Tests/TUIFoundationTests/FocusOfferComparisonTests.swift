//  🖥️ TUI — A Terminal UI framework for Swift
//  FocusOfferComparisonTests.swift
//
//  Created by LAYERED.work
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation
import TUITesting
@testable import TUITestSupport

/// `.focused(_:)`, `.prefersDefaultFocus(_:in:)` and `.focusHandoff(_:_:)` put a new object in the environment at every
/// render. It says what the last one said, so an equal view inside one is kept; and what a control claims from it stays
/// that control's.
@MainActor
@Suite("A focus offer is compared by what it offers")
struct FocusOfferComparisonTests {
    @MainActor final class Tally {
        var draws = 0
    }

    /// A drawing that counts how often it is drawn, equal to any other of its name.
    struct Drawing: View, Equatable {
        let name: String
        let tally: Tally

        nonisolated static func == (lhs: Self, rhs: Self) -> Bool { lhs.name == rhs.name }

        var body: some View {
            Canvas { _, _ in tally.draws += 1 }.frame(width: 4, height: 1)
        }
    }

    /// What is put round the drawings.
    enum Wrapper: CaseIterable {
        case focused, focusedByValue, handoff, preference
    }

    struct Page: View {
        let wrapper: Wrapper
        let tally: Tally
        @State private var count = 0
        @FocusState private var isFocused: Bool
        @FocusState private var field: Int?
        @Namespace private var namespace

        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: "count \(count)")
                switch wrapper {
                case .focused: drawings.focusable().focused($isFocused)
                case .focusedByValue: drawings.focused($field, equals: 1)
                case .handoff: drawings.focusHandoff($field, 1)
                case .preference: drawings.prefersDefaultFocus(in: namespace)
                }
                Button("More") { count += 1 }.keyboardShortcut("m", modifiers: [])
            }
        }

        private var drawings: some View {
            VStack(spacing: 0) {
                ForEach(0..<4) { Drawing(name: "\($0)", tally: tally).equatable() }
            }
        }
    }

    @Test("Equal views inside it are kept when something beside it changes", arguments: Wrapper.allCases)
    func equalViewsAreKept(wrapper: Wrapper) {
        let tally = Tally()
        let app = TestApp(width: 30, height: 8) { Page(wrapper: wrapper, tally: tally) }
        app.type("m")
        #expect(app.screen.contains("count 1"), "\(app.screen)")
        let settled = tally.draws
        #expect(settled > 0)
        app.type("mmm")
        #expect(app.screen.contains("count 4"), "\(app.screen)")
        #expect(tally.draws == settled, "\(tally.draws - settled) drawings of the same thing")
    }

    /// A row with a button in it, equal to any other of its name, so that it is kept if anything lets it be.
    struct ButtonRow: View, Equatable {
        let name: String
        let pressed: Presses

        nonisolated static func == (lhs: Self, rhs: Self) -> Bool { lhs.name == rhs.name }

        var body: some View {
            Button(name) { pressed.names.append(name) }
        }
    }

    @MainActor final class Presses {
        var names: [String] = []
    }

    struct Rows: View {
        let pressed: Presses
        @State private var count = 0
        @FocusState private var field: Int?

        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: "count \(count), field \(field ?? 0)")
                VStack(spacing: 0) {
                    ButtonRow(name: "First", pressed: pressed).equatable()
                    ButtonRow(name: "Second", pressed: pressed).equatable()
                }
                .focused($field, equals: 1)
                Text("").keyboardShortcutButton("m") { count += 1 }
                Text("").keyboardShortcutButton("f") { field = 1 }
                Text("").keyboardShortcutButton("n") { field = nil }
            }
        }
    }

    @Test("The first control inside keeps the id it claimed, frame after frame, and the second never has it")
    func theClaimantKeepsItsID() {
        let pressed = Presses()
        let app = TestApp(width: 40, height: 10) { Rows(pressed: pressed) }
        for round in 1...4 {
            app.type("m")
            #expect(app.screen.contains("count \(round)"), "\(app.screen)")
            app.type("f")
            #expect(app.screen.contains("field 1"), "round \(round): \(app.screen)")
            app.press(.enter)
            #expect(pressed.names == Array(repeating: "First", count: round))
            app.type("n")
            #expect(app.screen.contains("field 0"), "round \(round): \(app.screen)")
        }
        app.type("f")
        app.press(.tab)
        #expect(app.screen.contains("field 0"), "the second control isn't the field: \(app.screen)")
        app.press(.enter)
        #expect(pressed.names.last == "Second")
    }
}

extension View {
    /// A button of its own beside the view, pressed by `key` alone wherever the focus is.
    fileprivate func keyboardShortcutButton(_ key: KeyEquivalent, action: @escaping () -> Void) -> some View {
        background { Button("", action: action).keyboardShortcut(key, modifiers: []).focusable(false).hidden() }
    }
}
