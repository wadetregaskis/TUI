//  🖥️ TUI — A Terminal UI framework for Swift
//  NavigationLinkDismissTests.swift
//
//  `dismiss()` in an action on a screen a view destination pushed goes back to
//  the screen before it, whatever is around the stack.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUIFoundation
import TUINavigation
import TUITesting
import TUIView

/// A pushed screen whose button dismisses it.
private struct Detail: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Button("leave") { dismiss() }
    }
}

/// A stack in another, which measures it before it is drawn and after.
private struct Page: View {
    let bindsPath: Bool
    @State private var path = NavigationPath()

    var body: some View {
        VStack {
            if bindsPath {
                NavigationStack(path: $path) { root }
            } else {
                NavigationStack { root }
            }
        }
    }

    private var root: some View {
        VStack {
            Text("the root")
            NavigationLink("go") { Detail() }
        }
    }
}

@MainActor
@Suite("dismiss() on a screen a link's view pushed")
struct NavigationLinkDismissTests {
    @Test("It goes back to the root, however often", arguments: [true, false])
    func goesBack(bindsPath: Bool) throws {
        let app = TestApp(width: 40, height: 10) { Page(bindsPath: bindsPath) }
        app.advance(by: .milliseconds(16))
        for time in 1...2 {
            app.click(at: try #require(app.screen.location(of: "go"), "time \(time): \(app.screen)"))
            app.advance(by: .milliseconds(100))
            #expect(!app.screen.contains("the root"), "precondition: pushed")
            app.click(at: try #require(app.screen.location(of: "leave"), "time \(time): \(app.screen)"))
            app.advance(by: .milliseconds(100))
            #expect(app.screen.contains("the root"), "time \(time): \(app.screen)")
        }
    }
}
