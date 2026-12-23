//  🖥️ TUI — A Terminal UI framework for Swift
//  NavigationPageTests.swift
//
//  The ways back to the root of the Navigation page's stack.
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
@Suite("Going back to the Navigation page's root")
struct NavigationPageTests {
    private func page() -> TestApp { TestApp(width: 100, height: 40) { NavigationPage() } }

    @Test("A screen a value pushed goes back to the root")
    func fromAPlanet() throws {
        let app = page()
        try app.click("Earth")
        app.advance(by: .seconds(1))  // Its screen zooms out of the row.
        #expect(!app.screen.contains("page.navigation.root.instruction"), "sanity: a screen deep: \(app.screen)")
        try app.click("page.navigation.backToRoot")
        app.advance(by: .seconds(1))
        #expect(app.screen.contains("page.navigation.root.instruction"), "\(app.screen)")
    }

    /// Its link names the screen itself rather than a value, and such a screen
    /// is not on the bound path: the button stood there disabled, the path
    /// being empty.
    @Test("About this demo, which no value pushed, has no button for it, and Escape goes back")
    func fromAbout() throws {
        let app = page()
        try app.click("page.navigation.about")
        #expect(app.screen.contains("page.navigation.aboutBody"), "sanity: a screen deep: \(app.screen)")
        #expect(!app.screen.contains("page.navigation.backToRoot"), "\(app.screen)")
        app.press(.escape)
        app.advance(by: .seconds(1))
        #expect(app.screen.contains("page.navigation.root.instruction"), "\(app.screen)")
    }
}

#endif
