//  🖥️ TUI — A Terminal UI framework for Swift
//  ListCopyRowMenuTests.swift
//
//  A list's Copy (`listCopyCommands(_:)`) beside a row's own `.contextMenu`:
//  the row's menu opens in place of the list's, from the pointer and from
//  Shift+F10, as it does in a list that offers no Copy.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
import TUILists
import TUIMenus
import TUITesting
@testable import TUITestSupport

private struct RowMenuPage: View {
    @State private var selection: Int? = 0

    var body: some View {
        List(selection: $selection) {
            Text(verbatim: "plain").tag(0)
            Text(verbatim: "menued").tag(1)
                .contextMenu { Button("own item") {} }
        }
        .listCopyCommands(.visible)
    }
}

private struct RowMenuApp: App {
    var body: some Scene {
        WindowGroup { RowMenuPage() }
    }
}

@MainActor
@Suite("A list's Copy beside a row's own menu")
struct ListCopyRowOwnMenuTests {
    private static func shows(_ app: TestApp, _ text: String) -> Bool {
        app.screen.lines.contains { $0.contains(text) }
    }

    @Test("A row's own context menu opens in place of the list's, from the pointer and from Shift+F10")
    func rowOwnMenuFirst() throws {
        let app = TestApp(RowMenuApp(), width: 40, height: 10)
        var now: Int64 = 16_666_667
        func frame() {
            app.frame(atNanos: now)
            now += 16_666_667
        }
        frame()
        frame()
        let y = try #require(app.screen.lines.firstIndex { $0.contains("menued") })
        let line = app.screen.lines[y]
        let x = line.distance(from: line.startIndex, to: try #require(line.range(of: "menued")).lowerBound)
        app.send(MouseEvent(button: .right, phase: .pressed, x: x, y: y))
        app.send(MouseEvent(button: .right, phase: .released, x: x, y: y))
        frame()
        #expect(Self.shows(app, "own item") && !Self.shows(app, "Copy"), "\(app.screen.lines.joined(separator: "\n"))")
        app.send(KeyEvent(key: .escape))
        frame()
        // The plain row has the list's menu, Copy.
        app.send(KeyEvent(key: .f10, shift: true))
        frame()
        #expect(Self.shows(app, "Copy") && !Self.shows(app, "own item"), "\(app.screen.lines.joined(separator: "\n"))")
        app.send(KeyEvent(key: .escape))
        frame()
        app.send(KeyEvent(key: .down))
        frame()
        app.send(KeyEvent(key: .f10, shift: true))
        frame()
        #expect(Self.shows(app, "own item") && !Self.shows(app, "Copy"), "\(app.screen.lines.joined(separator: "\n"))")
    }
}
