//  🖥️ TUI — A Terminal UI framework for Swift
//  ListCarryAutoScrollTests.swift
//
//  A drag carried from the keyboard does not auto-scroll the list it rests
//  at (hunt DND-8): where a carry's pointer is, Tab put it, and a scrolled
//  list ran to its top a second after a carry arrived at its first row. The
//  paging keys scroll what a carry is over instead.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIDragAndDrop
@testable import TUIFoundation
import TUILists
import TUITesting
@testable import TUITestSupport

private let pickUp = KeyEvent(key: .character("r"), ctrl: true)

/// A card to carry, and a list of sixty rows below it that takes it.
private struct Probe: View {
    @State private var selection: String?
    var body: some View {
        VStack(alignment: .leading) {
            Text("card").draggable("zzz")
            List(selection: $selection) {
                ForEach((0..<60).map { "row\($0)" }, id: \.self) { Text($0) }
                    .dropDestination(for: String.self) { _, _ in }
            }
            .frame(height: 8)
        }
    }
}

@MainActor
@Suite("A keyboard carry at a scrolled list")
struct ListCarryAutoScrollTests {
    /// The list's rows as drawn, top to bottom.
    private func rows(_ app: TestApp) -> [String] {
        app.screen.lines.compactMap { line in
            line.split(separator: " ").first { $0.hasPrefix("row") }.map(String.init)
        }
    }

    @Test("A carry resting at a scrolled list's edge row leaves the list where it is, and so does a paging key")
    func carryDoesNotAutoScroll() {
        let app = TestApp(width: 40, height: 12) { Probe() }
        // Scrolled to its end by its own keys, then back to the card.
        app.press(.tab)
        app.press(.end)
        app.press(.tab, modifiers: .shift)
        #expect(rows(app).first != "row0", "the list scrolled away from its top: \(app.screen)")
        app.press(pickUp)
        app.press(.tab)
        let arrived = rows(app)
        app.advance(by: .seconds(2))
        #expect(rows(app) == arrived, "the list held still under the carry: \(app.screen)")

        // A paging key scrolls it, and then it holds again.
        app.press(.pageUp)
        let paged = rows(app)
        #expect(paged != arrived, "Page Up scrolled the list")
        app.advance(by: .seconds(2))
        #expect(rows(app) == paged, "the list held still after Page Up: \(app.screen)")
    }
}
