//  🖥️ TUI — A Terminal UI framework for Swift
//  TabSizeMemoRedrawTests.swift
//
//  A tab view remembers each tab's natural size, per extent, and re-measures
//  the selected one every pass. The memo was a `StateBox` written whenever the
//  selected tab's size moved: a `@State` write, so the next pass dropped every
//  buffer at, above and below the tab view and drew the whole tab again, for
//  nothing it had not drawn already. On `session/notes` that was its 35 links,
//  a frame after each walk of the focus down the list and each alert
//  (TABMEMO). The memo is now written without writing the box.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIFoundation
import TUITabs
import TUITesting
@testable import TUITestSupport
@testable import TUIView

/// What the tab shows: a heading whose width grows with its count.
@Observable
private final class Heading {
    var count = 1
}

/// How many times the rows' bodies ran: a row drawn rather than served.
private final class Draws {
    var count = 0
}

private struct Row: View {
    let index: Int
    let draws: Draws

    var body: some View {
        draws.count += 1
        return Text(verbatim: "row \(index)")
    }
}

/// A heading over rows, in a tab: a wider heading is a wider tab.
private struct Page: View {
    let heading: Heading
    let draws: Draws

    var body: some View {
        TabView(selection: .constant(0)) {
            Tab("One", value: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: "count \(heading.count)")
                    ForEach(0..<Self.rows, id: \.self) { Row(index: $0, draws: draws) }
                }
            }
            Tab("Two", value: 1) { Text(verbatim: "two") }
        }
    }

    static let rows = 5
}

@MainActor
@Suite("A tab view's size memo redraws nothing")
struct TabSizeMemoRedrawTests {
    @Test("A tab whose size changed is not drawn again the frame after")
    func noRedrawAfterSizeChange() {
        let heading = Heading()
        let draws = Draws()
        let app = TestApp(width: 40, height: 12) { Page(heading: heading, draws: draws) }
        var now: Int64 = 0
        let frame = {
            now += 16_666_667
            app.frame(atNanos: now)
        }
        frame()
        frame()
        var drawn: [Int] = []
        for count in [10, 100, 1_000] {
            heading.count = count
            frame()
            let before = draws.count
            frame()
            drawn.append(draws.count - before)
        }
        #expect(app.screen.styledLines.map(\.stripped).joined().contains("count 1000"))
        #expect(drawn == [0, 0, 0])
    }
}
