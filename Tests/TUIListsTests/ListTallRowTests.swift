//  🖥️ TUI — A Terminal UI framework for Swift
//  ListTallRowTests.swift
//
//  A row taller than its list. The rows were drawn in the list's own height,
//  so a `Text` of thirty lines in a list of ten drew its first ten, the last
//  ending in "…", and the list scrolled by the height of what it drew: the
//  other twenty lines were shown at no offset. A row is its own height, and
//  the wheel, the keys and the scrollbar each reach its last line.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUIApp
@testable import TUICore
@testable import TUIFoundation
import TUILists
import TUITesting

@MainActor
@Suite("A list row taller than the list is drawn whole and scrolled to its end")
struct ListTallRowTests {
    private struct Message: Identifiable {
        let id: Int
        let body: String
    }

    /// Thirty lines, "line 0" to "line 29".
    private static let long = (0..<30).map { "line \($0)" }.joined(separator: "\n")

    /// A list twelve lines tall, ten of them rows, of a short row, the long
    /// one and another short one — or with the long one last.
    private func app(longLast: Bool = false) -> TestApp {
        let messages =
            longLast
            ? [Message(id: 0, body: "head"), Message(id: 1, body: Self.long)]
            : [Message(id: 0, body: "head"), Message(id: 1, body: Self.long), Message(id: 2, body: "tail")]
        return TestApp(width: 30, height: 12) {
            List(selection: .constant(Int?.none)) {
                ForEach(messages) { Text($0.body) }
            }
        }
    }

    /// The long row's lines on the screen, by their numbers.
    private func shown(_ app: TestApp) -> Set<Int> {
        Set(
            app.screen.lines.compactMap { line -> Int? in
                guard let range = line.range(of: "line ") else { return nil }
                return Int(line[range.upperBound...].prefix { $0.isNumber })
            })
    }

    @Test("The wheel shows every line of the row, and the row after it", arguments: [false, true])
    func wheel(longLast: Bool) {
        let app = app(longLast: longLast)
        var seen = shown(app)
        #expect(!app.screen.contains("…"), "the row is not cut to the list: \(app.screen)")
        for _ in 0..<45 {
            app.scroll(.down)
            seen.formUnion(shown(app))
        }
        #expect(seen == Set(0..<30), "missing \(Set(0..<30).subtracting(seen).sorted())\n\(app.screen)")
        #expect(shown(app).contains(29), "the list ends on the row's last line: \(app.screen)")
        if !longLast { #expect(app.screen.contains("tail"), "\(app.screen)") }
    }

    @Test("Down shows every line of the row before the cursor leaves it", arguments: [false, true])
    func downArrow(longLast: Bool) {
        let app = app(longLast: longLast)
        app.press(.tab)
        var seen = shown(app)
        for _ in 0..<45 {
            app.press(.down)
            seen.formUnion(shown(app))
            if shown(app).contains(29) { break }
        }
        #expect(seen == Set(0..<30), "missing \(Set(0..<30).subtracting(seen).sorted())\n\(app.screen)")
    }

    @Test("Up from the row after shows every line of the row on the way back")
    func upArrow() {
        let app = app()
        app.press(.tab)
        app.press(.end)
        #expect(app.screen.contains("tail"), "\(app.screen)")
        var seen = shown(app)
        for _ in 0..<45 {
            app.press(.up)
            seen.formUnion(shown(app))
            if app.screen.contains("head") { break }
        }
        #expect(seen == Set(0..<30), "missing \(Set(0..<30).subtracting(seen).sorted())\n\(app.screen)")
        #expect(app.screen.contains("head"), "\(app.screen)")
    }

    @Test("Page Down reaches the row's last line without passing over any")
    func pageDown() {
        let app = app()
        app.press(.tab)
        var seen = shown(app)
        for _ in 0..<8 {
            app.press(.pageDown)
            seen.formUnion(shown(app))
        }
        #expect(seen == Set(0..<30), "missing \(Set(0..<30).subtracting(seen).sorted())\n\(app.screen)")
        #expect(app.screen.contains("tail"), "\(app.screen)")
    }

    @Test("The scrollbar's arrow reaches the row's last line")
    func scrollbarArrow() throws {
        let app = app()
        // The list holds the focus, so its bar is beside its rows.
        app.press(.tab)
        let arrow = try #require(app.screen.location(of: "▼"), "\(app.screen)")
        var seen = shown(app)
        for _ in 0..<45 {
            app.click(at: arrow)
            seen.formUnion(shown(app))
        }
        #expect(seen == Set(0..<30), "missing \(Set(0..<30).subtracting(seen).sorted())\n\(app.screen)")
        #expect(app.screen.contains("tail"), "\(app.screen)")
    }

    @Test("A row of several views taller than the list is drawn whole too")
    func stackOfTexts() {
        let app = TestApp(width: 30, height: 12) {
            List {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(0..<30, id: \.self) { Text(verbatim: "line \($0)") }
                }
                Text("tail")
            }
        }
        var seen = shown(app)
        for _ in 0..<45 {
            app.scroll(.down)
            seen.formUnion(shown(app))
        }
        #expect(seen == Set(0..<30), "missing \(Set(0..<30).subtracting(seen).sorted())\n\(app.screen)")
        #expect(app.screen.contains("tail"), "\(app.screen)")
    }

    @Test("A row that fills its height is still as tall as the list offers")
    func flexibleRowKeepsTheOffer() {
        let app = TestApp(width: 30, height: 12) {
            List {
                VStack(spacing: 0) {
                    Text("top")
                    Spacer()
                    Text("bottom")
                }
                Text("tail")
            }
        }
        // Drawn as it was before rows took their own height: in the height the
        // list was offered, twelve lines, two more than its rows get. So
        // "bottom" is the row's twelfth line, and the row after is the
        // thirteenth of thirteen.
        #expect(app.screen.contains("top"), "\(app.screen)")
        for _ in 0..<4 { app.scroll(.down) }
        #expect(app.screen.contains("bottom") && app.screen.contains("tail"), "\(app.screen)")
        #expect(!app.screen.contains("top"), "three lines up, and no more: \(app.screen)")
    }
}
