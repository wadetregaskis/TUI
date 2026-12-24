//  🖥️ TUI — A Terminal UI framework for Swift
//  KeepsStateWhileHiddenTests.swift
//
//  `.keepsStateWhileHidden()`: a page a `switch` leaves keeps its `@State`
//  while another is shown, and has it back when it returns — where SwiftUI's
//  rule, which TUI keeps everywhere else, gives it fresh state.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing
import TUICore

@testable import TUIAppTestSupport
@testable import TUIFoundation
import TUITesting
@testable import TUITestSupport

@MainActor
@Suite("keepsStateWhileHidden")
struct KeepsStateWhileHiddenTests {
    // Observed, as an app's model would be: the page switch reaches the view
    // through observation, not a frame that happens to redraw everything. A
    // plain class written behind TUI's back is not an input the render memo
    // can see, as it is not one SwiftUI's diffing can see either.
    @Observable
    final class Box: @unchecked Sendable {
        var page = 0
        /// The entry of the menu last opened.
        var last = 0
    }

    private struct Counter: View {
        @State private var count = 0
        var body: some View {
            Button("count \(count)") { count += 1 }
        }
    }

    private struct Pages: View {
        let box: Box
        let keeps: Bool
        var body: some View {
            VStack {
                switch box.page {
                case 0: Counter()
                default: Text("elsewhere")
                }
            }
            .keepsStateWhileHidden(keeps)
        }
    }

    /// Counts twice on page 0, visits page 1, and comes back: what it shows then.
    private func roundTrip(keeps: Bool) -> String? {
        let box = Box()
        let app = TestApp(width: 40, height: 12) { Pages(box: box, keeps: keeps) }
        app.press(.enter, times: 2)
        box.page = 1
        app.advance(by: .zero)
        box.page = 0
        app.advance(by: .zero)
        return app.screen.line(containing: "count")
    }

    @Test("A page left and come back to has its state, where it would have started afresh")
    func keepsAPagesState() {
        #expect(roundTrip(keeps: true)?.contains("count 2") == true)
        #expect(roundTrip(keeps: false)?.contains("count 0") == true, "SwiftUI's rule, without it")
    }

    private struct Entries: View {
        let box: Box
        @FocusState private var focused: Int?
        var body: some View {
            VStack {
                ForEach(0..<4) { entry in
                    Button("entry \(entry)") { box.page = entry + 1 }.focused($focused, equals: entry)
                }
            }
            .defaultFocus($focused, max(0, box.last - 1))
        }
    }

    private struct Menu: View {
        let box: Box
        let isSwitch: Bool
        var body: some View {
            VStack {
                if isSwitch {
                    switch box.page {
                    case 0: Entries(box: box)
                    default: Text("page \(box.page)")
                    }
                } else {
                    Text("page \(box.page)")
                    if box.page == 0 { Entries(box: box) }
                }
            }
            .keepsStateWhileHidden()
        }
    }

    /// A menu whose pages come and go: `.defaultFocus` puts the cursor back on
    /// the entry left from each time the menu is back.
    @Test("A view come back to has its default focus again", arguments: [true, false])
    func defaultFocusAgain(isSwitch: Bool) {
        let box = Box()
        let app = TestApp(width: 40, height: 12) { Menu(box: box, isSwitch: isSwitch) }
        for entry in 1...3 {
            app.press(.down)
            app.press(.enter)
            #expect(box.page == entry + 1, "down one from the entry left: \(app.screen)")
            box.last = box.page
            box.page = 0
            app.advance(by: .zero)
        }
    }
}
