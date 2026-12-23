//  🖥️ TUI — A Terminal UI framework for Swift
//  MemoServedArrivalTests.swift
//
//  A branch in a row a memo serves fades in every time it is shown: what the
//  last arrival left in the animation store, which the memo keeps, is no part
//  of the next.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

import TUIApp
import TUICore
import TUIFoundation
import TUITesting
import TUIView

private struct Entry: Identifiable, Equatable {
    let id: Int
}

/// Whether the row is open, set from outside between frames.
@Observable
private final class Openness {
    var isOpen = false
}

/// A row whose detail stands in for its summary while it is open.
private struct EntryRow: View {
    let entry: Entry
    @Environment(Openness.self) private var openness

    var body: some View {
        if openness.isOpen { Text("DETAIL") } else { Text("SUMMARY") }
    }
}

private struct Entries: View {
    let entries = [Entry(id: 1)]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(entries) { EntryRow(entry: $0) }
        }
    }
}

@MainActor
@Suite("A branch in a memoized row fades in each time it is shown")
struct MemoServedArrivalTests {
    @Test("The second arrival is as faint as the first was")
    func secondArrivalFades() throws {
        let openness = Openness()
        let app = TestApp(width: 20, height: 3) { Entries().environment(openness) }
        #expect(app.screen.contains("SUMMARY"), "shown before the change, which is what an arrival needs")
        /// The detail's colour a fifth of the way in, and once it has landed.
        func open() throws -> (part: TestScreen.CellStyle.Colour?, landed: TestScreen.CellStyle.Colour?) {
            withAnimation(.linear(duration: 1)) { openness.isOpen = true }
            app.advance(by: .milliseconds(17))
            app.advance(by: .milliseconds(700))
            let part = app.screen.style(of: "DETAIL")?.foreground
            app.advance(by: .seconds(1))
            // Frames the memo serves the row on.
            for _ in 0..<4 { app.advance(by: .milliseconds(17)) }
            return (part, app.screen.style(of: "DETAIL")?.foreground)
        }
        let first = try open()
        #expect(first.part != nil && first.part != first.landed, "part-way: \(first)")
        openness.isOpen = false
        app.advance(by: .milliseconds(17))
        #expect(app.screen.contains("SUMMARY"))
        let second = try open()
        #expect(second.part == first.part, "\(second), was \(first)")
    }
}
