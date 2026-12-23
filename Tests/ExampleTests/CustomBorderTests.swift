//  🖥️ TUI — A Terminal UI framework for Swift
//  CustomBorderTests.swift
//
//  The Theme page's custom border: the keys that choose another.
//
//  Created by Wade Tregaskis
//  License: MIT

// Only where the package can depend on the app (see Package.swift).
#if canImport(Example)

import Testing

@testable import Example
import TUI
import TUITesting

@MainActor
@Suite("The Theme page's custom border")
struct CustomBorderTests {
    /// The Example on the Theme page, with its Stars border on.
    private func starred() throws -> TestApp {
        let app = TestApp(ExampleApp(), width: 160, height: 200)
        app.press(.character("t"))
        try app.click("page.theme.borderStars")
        #expect(app.screen.contains("****"), "sanity: drawn in stars: \(app.screen)")
        return app
    }

    /// A custom border is laid over the built-in ones, so stepping through
    /// those alone changed nothing on the screen.
    @Test("F3 goes on to a built-in border")
    func nextBorder() throws {
        let app = try starred()
        app.press(.f3)
        #expect(!app.screen.contains("****"), "\(app.screen)")
    }

    @Test("So do b and B on the Containers page, whose bar names the border drawn", arguments: ["b", "B"])
    func containersPage(key: Character) throws {
        let app = try starred()
        app.press(.escape)
        app.press(.character("3"))
        #expect(app.screen.contains("page.containers.info"), "sanity: on the Containers page: \(app.screen)")
        #expect(app.screen.contains("****"), "sanity: in stars there too: \(app.screen)")
        #expect(app.screen.contains("Custom"), "the border drawn: \(app.screen)")
        app.press(.character(key))
        #expect(!app.screen.contains("****"), "\(app.screen)")
        #expect(!app.screen.contains("Custom"), "the border drawn: \(app.screen)")
    }
}

#endif
