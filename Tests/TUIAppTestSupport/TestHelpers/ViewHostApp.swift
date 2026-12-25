//  🖥️ TUI — A Terminal UI framework for Swift
//  ViewHostApp.swift
//
//  Generic single-WindowGroup `App` wrapper for tests that drive an arbitrary
//  view through `HeadlessApp`, `AppRunner`, or `TestApp`.
//
//  Created by LAYERED.work
//  License: MIT

// Built for tests only: a plain `swift build -c release` compiles this file empty (see TUIAppTestSupport in Package.swift).
#if TUI_TEST_SUPPORT && canImport(Testing)

@testable import TUIApp
@testable import TUIView

/// Wraps any `View` in a single `WindowGroup` `App` for harness-driven tests.
struct ViewHostApp<Content: View>: App {
    let makeContent: @MainActor () -> Content

    init() {
        self.makeContent = { fatalError("ViewHostApp requires explicit content") }
    }

    init(_ content: Content) {
        self.makeContent = { content }
    }

    init(@ViewBuilder _ makeContent: @escaping @MainActor () -> Content) {
        self.makeContent = makeContent
    }

    var body: some Scene {
        WindowGroup { makeContent() }
    }
}

#endif
