//  🖥️ TUI — A Terminal UI framework for Swift
//  ControlGroupMenuSectionTests.swift
//
//  Verifies ControlGroup renders as a vertical menu section inside Menu
//  and collapses to zero size when empty outside menus.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation
import TUIMenus
import TUITesting
@testable import TUITestSupport

@MainActor
private final class MenuActionLog {
    var items: [String] = []
}

@MainActor
@Suite("ControlGroup inside and outside Menu")
struct ControlGroupMenuSectionTests {
    @Test("ControlGroup inside an open Menu acts as a vertical menu section with clickable items")
    func controlGroupInsideMenuActsAsSection() throws {
        let log = MenuActionLog()
        let app = TestApp(width: 40, height: 16) {
            Menu("Edit") {
                ControlGroup("Format") {
                    Button("First") { log.items.append("first") }
                    Button("Second") { log.items.append("second") }
                }
            }
        }
        try app.click("Edit")
        let firstLoc = try #require(app.screen.location(of: "First"), "\(app.screen.text)")
        let secondLoc = try #require(app.screen.location(of: "Second"), "\(app.screen.text)")
        #expect(app.screen.contains("Format"), "section header should appear:\n\(app.screen.text)")
        #expect(secondLoc.y > firstLoc.y, "items inside a Menu ControlGroup should stack vertically:\n\(app.screen.text)")
        try app.click("Second")
        #expect(log.items == ["second"])

        try app.click("Edit")
        app.press(.down)
        app.press(.down)
        app.press(.enter)
        #expect(log.items == ["second", "second"], "keyboard selection should reach individual ControlGroup items")
    }

    @Test("Empty ControlGroup outside a menu collapses to zero size without bare caps")
    func emptyControlGroupCollapses() {
        let empty = ControlGroup {}
        let buffer = renderToBuffer(empty, context: makeBareRenderContext(width: 30, height: 5))
        let stripped = buffer.lines.map(\.stripped).joined()
        #expect(buffer.width == 0 || stripped.trimmingCharacters(in: .whitespaces).isEmpty, "\(buffer.lines.map(\.stripped))")
        #expect(!stripped.contains("▐") && !stripped.contains("▌"), "no bare caps: \(stripped)")
    }
}
