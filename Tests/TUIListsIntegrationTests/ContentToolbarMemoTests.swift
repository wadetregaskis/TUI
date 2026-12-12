//  🖥️ TUI — A Terminal UI framework for Swift
//  ContentToolbarMemoTests.swift
//
//  A `.sidebarAdaptable` tab view's content toolbar and sidebar accessories
//  are views, which no environment stamp can compare: the sidebar clears them
//  for what it draws, so every tab's content keeps its memos (H-91, FSTY-4),
//  and what is between the modifier and the sidebar never serves an old one;
//  nor does what is between the sidebar and one nested in a tab, which draws
//  them too.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
import TUITabs
@testable import TUIView

@MainActor
private enum Probe {
    static var runs: [String: Int] = [:]
    static var write: (() -> Void)?
    static func note(_ tag: String) { runs[tag, default: 0] += 1 }
    static func take(_ tag: String) -> Int {
        defer { runs[tag] = 0 }
        return runs[tag] ?? 0
    }
    static func reset() {
        runs = [:]
        write = nil
    }
}

private struct ProbeApp<Content: View>: App {
    let content: Content
    // swiftlint:disable:next unavailable_function
    init() { fatalError("built with its content") }
    init(content: Content) { self.content = content }
    // Regular size classes in any terminal, so the tab bar is the bar it was.
    var body: some Scene { WindowGroup { content }.inRegularSizeClasses() }
}

/// An app composite whose body runs are counted.
private struct Counted: View {
    let tag: String
    var body: some View {
        Probe.note(tag)
        return Text(verbatim: tag)
    }
}

/// A leaf whose state a test writes, to make a frame render.
private struct Leaf: View {
    @State private var count = 0
    var body: some View {
        Probe.write = { count += 1 }
        return Text(verbatim: "leaf=\(count)")
    }
}

/// A sidebar tab view with a toolbar, a header and a footer, its one tab
/// holding a counted composite beside a leaf.
private struct ToolbarPage: View {
    var body: some View {
        TabView(selection: .constant(0)) {
            Tab("One", value: 0) {
                VStack {
                    Counted(tag: "content")
                    Leaf()
                }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .tabViewSidebarHeader { Text("HEAD") }
        .tabViewSidebarFooter { Text("FOOT") }
        .contentToolbar(for: .tabViewSidebar) { Text("TOOL") }
    }
}

/// An app composite holding a sidebar tab view, between the toolbar's
/// modifier and the sidebar.
private struct Middle: View {
    var body: some View {
        TabView(selection: .constant(0)) {
            Tab("One", value: 0) { Text("BODY") }
        }
        .tabViewStyle(.sidebarAdaptable)
    }
}

/// A toolbar drawn from state, with an app composite between its modifier and
/// the sidebar.
private struct StatefulToolbar: View {
    @State private var count = 0
    var body: some View {
        Probe.write = { count += 1 }
        return Middle().contentToolbar(for: .tabViewSidebar) { Text(verbatim: "tool=\(count)") }
    }
}

/// A sidebar tab view whose header and toolbar are drawn from state, its tab
/// an app composite holding a sidebar tab view of its own, which draws them
/// too (`Tools/SwiftUIProbes/Nested sidebar tab views (H-91)/nested.out`).
private struct NestedStatefulAccessories: View {
    @State private var count = 0
    var body: some View {
        Probe.write = { count += 1 }
        return TabView(selection: .constant(0)) {
            Tab("Outer", value: 0) { Middle() }
        }
        .tabViewStyle(.sidebarAdaptable)
        .tabViewSidebarHeader { Text(verbatim: "head=\(count)") }
        .contentToolbar(for: .tabViewSidebar) { Text(verbatim: "tool=\(count)") }
    }
}

@MainActor
@Suite("A content toolbar keeps the memos of the tab view's content", .serialized)
struct ContentToolbarMemoTests {
    private func app<V: View>(_ content: V) -> HeadlessApp {
        Probe.reset()
        let app = HeadlessApp(ProbeApp(content: content), width: 60, height: 12)
        app.renderCache.plainMemo.isOn = true
        return app
    }

    private func settle(_ app: HeadlessApp, nanos: inout Int64, frames: Int = 3) {
        for _ in 0..<frames {
            app.frame(atNanos: nanos)
            nanos += 16_700_000
        }
    }

    private func text(_ app: HeadlessApp) -> String { app.screen.map(\.stripped).joined(separator: "\n") }

    @Test("Every environment in a tab view with a content toolbar and accessories can be stamped")
    func contentStamped() {
        let app = app(ToolbarPage())
        // Counted from the first frame: a composite that misses twice running
        // is left out of the memo for a while, and asks for no stamp then.
        let stamps = app.renderCache.revalidation.stamps
        let before = stamps.counts.uncomparable
        var nanos: Int64 = 0
        settle(app, nanos: &nanos)
        let screen = text(app)
        #expect(screen.contains("TOOL") && screen.contains("HEAD") && screen.contains("FOOT"), "\(screen)")
        _ = Probe.take("content")
        Probe.write?()
        settle(app, nanos: &nanos, frames: 1)
        #expect(text(app).contains("leaf=1"))
        let keys = stamps.uncomparableKeys.keys.map(EnvironmentStamps.debugName(of:))
        #expect(stamps.counts.uncomparable == before, "uncomparable: \(keys)")
        // Served: its sibling's write is no change of its.
        #expect(Probe.take("content") == 0)
    }

    @Test("A toolbar drawn from state follows it, through an app composite between its modifier and the sidebar")
    func toolbarFollowsState() {
        let app = app(StatefulToolbar())
        var nanos: Int64 = 0
        settle(app, nanos: &nanos)
        #expect(text(app).contains("tool=0"), "\(text(app))")
        for expected in 1...2 {
            Probe.write?()
            settle(app, nanos: &nanos, frames: 1)
            #expect(text(app).contains("tool=\(expected)"), "\(text(app))")
        }
    }

    @Test("A sidebar tab view nested in a tab draws the outer one's accessories as they change, through an app composite")
    func nestedFollowsState() {
        let app = app(NestedStatefulAccessories())
        var nanos: Int64 = 0
        settle(app, nanos: &nanos)
        func drawn(_ word: String) -> Int { text(app).components(separatedBy: word).count - 1 }
        // Twice each: in the outer sidebar and in the nested one.
        #expect(drawn("head=0") == 2 && drawn("tool=0") == 2, "\(text(app))")
        for expected in 1...2 {
            Probe.write?()
            settle(app, nanos: &nanos, frames: 1)
            #expect(drawn("head=\(expected)") == 2 && drawn("tool=\(expected)") == 2, "\(text(app))")
        }
    }
}
