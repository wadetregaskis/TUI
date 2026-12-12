//  🖥️ TUI — A Terminal UI framework for Swift
//  TabBarToolbarVisibilityTests.swift
//
//  `.toolbar(.hidden, for: .tabBar)`: a view in a tab hides its tab view's
//  strip while it is on the screen, as a pushed screen hides iOS's tab bar,
//  and `.visible` or `.automatic` bring it back.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

import TUINavigation
import TUITabs
import TUITesting

@Observable
private final class Model: @unchecked Sendable {
    var path: [Int] = []
    var detailVisibility = Visibility.hidden
    var tab = 0
}

/// Two tabs, the first a navigation stack whose pushed screen states the
/// strip's visibility.
private struct Tabs: View {
    let model: Model

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.tab) {
            Tab("Home", value: 0) {
                NavigationStack(path: $model.path) {
                    Text("ROOT")
                        .navigationDestination(for: Int.self) { number in
                            VStack {
                                Text("DETAIL \(number)")
                                Button("Act") {}
                            }
                            .toolbar(model.detailVisibility, for: .tabBar)
                        }
                }
            }
            Tab("Elsewhere", value: 1) { Text("ELSEWHERE") }
        }
    }
}

@MainActor
@Suite("A view in a tab hides its tab view's strip while it is shown")
struct TabBarToolbarVisibilityTests {
    private func app(_ model: Model) -> TestApp {
        TestApp(width: 50, height: 12) { Tabs(model: model) }
    }

    @Test("A pushed screen that hides the tab bar takes the strip away, and popping it brings it back")
    func pushedScreenHidesTheStrip() {
        let model = Model()
        let app = app(model)
        #expect(app.screen.contains("Elsewhere"), "\(app.screen.text)")
        model.path = [1]
        #expect(app.screen.contains("DETAIL 1"), "\(app.screen.text)")
        #expect(!app.screen.contains("Elsewhere"), "the strip is still drawn:\n\(app.screen.text)")
        model.path = []
        #expect(app.screen.contains("ROOT") && app.screen.contains("Elsewhere"), "\(app.screen.text)")
    }

    @Test("Escape, the keyboard's way back, brings the strip back with the root")
    func escapeBringsTheStripBack() {
        let model = Model()
        let app = app(model)
        model.path = [1]
        #expect(!app.screen.contains("Elsewhere"), "\(app.screen.text)")
        app.press(.escape)
        #expect(model.path.isEmpty)
        #expect(app.screen.contains("Elsewhere"), "\(app.screen.text)")
    }

    @Test("Visible and automatic leave the strip shown")
    func visibleAndAutomaticShowIt() {
        for visibility in [Visibility.visible, .automatic] {
            let model = Model()
            model.detailVisibility = visibility
            let app = app(model)
            model.path = [1]
            #expect(app.screen.contains("DETAIL 1") && app.screen.contains("Elsewhere"), "\(app.screen.text)")
        }
    }

    @Test("The strip comes back when the screen changes its statement to visible")
    func changingTheStatementRestoresIt() {
        let model = Model()
        let app = app(model)
        model.path = [1]
        #expect(!app.screen.contains("Elsewhere"), "\(app.screen.text)")
        model.detailVisibility = .visible
        #expect(app.screen.contains("Elsewhere"), "\(app.screen.text)")
    }

    @Test("The focus on the strip moves into the page when the strip goes")
    func focusLeavesTheHiddenStrip() {
        let model = Model()
        let app = app(model)
        app.press(.tab)
        let strip = app.focusedID
        #expect(strip != nil)
        model.path = [1]
        #expect(!app.screen.contains("Elsewhere"), "\(app.screen.text)")
        #expect(app.focusedID != nil && app.focusedID != strip, "focused \(String(describing: app.focusedID))")
        // And ← and → no longer reach a strip that is not there.
        app.press(.right)
        #expect(model.tab == 0)
    }

    @Test("A foreground style on the tab view still reaches the page once the strip is hidden")
    func foregroundStyleReachesThePage() {
        let model = Model()
        let app = TestApp(width: 50, height: 12) { Tabs(model: model).foregroundStyle(Color.rgb(200, 10, 10)) }
        model.path = [1]
        #expect(app.screen.style(of: "DETAIL 1")?.foreground == .rgb(red: 200, green: 10, blue: 10))
    }

    @Test("A statement for the tab bar outside any tab view, or for another bar, changes nothing and does not crash")
    func otherPlacementsDoNotCrash() {
        let app = TestApp(width: 50, height: 12) {
            VStack {
                Text("ALONE")
                    .toolbar(.hidden, for: .tabBar)
                    .toolbarBackground(Color.rgb(200, 10, 10), for: .tabBar)
                    .toolbarBackgroundVisibility(.hidden, for: .tabBar)
                Text("BARS").toolbar(.hidden, for: .bottomBar, .windowToolbar, .automatic)
            }
        }
        #expect(app.screen.contains("ALONE") && app.screen.contains("BARS"), "\(app.screen.text)")
    }
}
