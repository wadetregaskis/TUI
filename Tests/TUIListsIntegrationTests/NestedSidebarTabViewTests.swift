//  🖥️ TUI — A Terminal UI framework for Swift
//  NestedSidebarTabViewTests.swift
//
//  A `.sidebarAdaptable` tab view nested in a tab of another: what it draws of
//  the outer one's sidebar accessories and toolbars, which is what SwiftUI's
//  draws (`Tools/SwiftUIProbes/Nested sidebar tab views (H-91)/nested.out`).
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
import TUITabs

private struct NestedApp<Content: View>: App {
    let content: Content
    // swiftlint:disable:next unavailable_function
    init() { fatalError("built with its content") }
    init(content: Content) { self.content = content }
    var body: some Scene { WindowGroup { content } }
}

/// A sidebar tab view of one tab, `content`.
private struct Inner<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        TabView(selection: .constant(0)) {
            Tab("Ione", value: 0) { content }
        }
        .tabViewStyle(.sidebarAdaptable)
    }
}

@MainActor
@Suite("A sidebar tab view nested in a tab")
struct NestedSidebarTabViewTests {
    private func screen<V: View>(_ content: V) -> String {
        let app = HeadlessApp(NestedApp(content: content), width: 100, height: 14)
        for frame in 0..<3 { app.frame(atNanos: Int64(frame) * 16_700_000) }
        return app.screen.map(\.stripped).joined(separator: "\n")
    }

    /// How many times `word` is drawn.
    private func count(_ word: String, in screen: String) -> Int {
        screen.components(separatedBy: word).count - 1
    }

    @Test("It draws the outer one's header, footer, bottom bar and toolbar where it sets none of its own")
    func inheritsTheOuterOnes() {
        let screen = screen(
            TabView(selection: .constant(0)) {
                Tab("Oone", value: 0) { Inner { Text("IBODY") } }
            }
            .tabViewStyle(.sidebarAdaptable)
            .tabViewSidebarHeader { Text("OHEAD") }
            .tabViewSidebarFooter { Text("OFOOT") }
            .tabViewSidebarBottomBar { Text("OBAR") }
            .contentToolbar(for: .tabViewSidebar) { Text("OTOOL") })
        // nested.out, case 5: each is drawn twice, once in each sidebar. The
        // content toolbar is not measurable on macOS; it is carried as the
        // three are.
        for word in ["OHEAD", "OFOOT", "OBAR", "OTOOL"] {
            #expect(count(word, in: screen) == 2, "\(word):\n\(screen)")
        }
        #expect(count("IBODY", in: screen) == 1, "\(screen)")
    }

    @Test("Each it sets itself is its own, and the rest are still the outer one's")
    func ownWinsEachOnItsOwn() {
        let screen = screen(
            TabView(selection: .constant(0)) {
                Tab("Oone", value: 0) {
                    Inner { Text("IBODY") }
                        .tabViewSidebarHeader { Text("IHEAD") }
                }
            }
            .tabViewStyle(.sidebarAdaptable)
            .tabViewSidebarHeader { Text("OHEAD") }
            .tabViewSidebarFooter { Text("OFOOT") }
            .tabViewSidebarBottomBar { Text("OBAR") })
        // nested.out, case 8: the inner sidebar draws its own header and the
        // outer one's footer and bottom bar.
        #expect(count("OHEAD", in: screen) == 1, "\(screen)")
        #expect(count("IHEAD", in: screen) == 1, "\(screen)")
        #expect(count("OFOOT", in: screen) == 2, "\(screen)")
        #expect(count("OBAR", in: screen) == 2, "\(screen)")
    }

    @Test("Under an outer tab view with no sidebar, it draws the accessories written on the outer one")
    func underAStrip() {
        let screen = screen(
            TabView(selection: .constant(0)) {
                Tab("Oone", value: 0) { Inner { Text("IBODY") } }
            }
            .tabViewSidebarHeader { Text("OHEAD") }
            .tabViewSidebarFooter { Text("OFOOT") }
            .tabViewSidebarBottomBar { Text("OBAR") })
        // nested.out, case 7.
        for word in ["OHEAD", "OFOOT", "OBAR"] {
            #expect(count(word, in: screen) == 1, "\(word):\n\(screen)")
        }
    }

    @Test("The window's toolbar has both tab views' items", arguments: [false, true])
    func windowToolbarHasBoth(outerSidebar: Bool) {
        let outer = TabView(selection: .constant(0)) {
            Tab("Oone", value: 0) {
                Inner { Text("IBODY").toolbar { ToolbarItem { Text("INNER") } } }
            }
        }
        let screen =
            outerSidebar
            ? screen(outer.tabViewStyle(.sidebarAdaptable).toolbar { ToolbarItem { Text("OUTER") } })
            : screen(outer.toolbar { ToolbarItem { Text("OUTER") } })
        // nested.out, cases 1 and 3: OUTER and INNER both in the window's toolbar.
        #expect(count("OUTER", in: screen) == 1, "\(screen)")
        #expect(count("INNER", in: screen) == 1, "\(screen)")
    }
}
