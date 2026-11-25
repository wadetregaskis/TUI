//  🖥️ TUI — A Terminal UI framework for Swift
//  GlassContainerMemoTests.swift
//
//  A `GlassEffectContainer` puts a new gathering in the environment each time
//  it draws; compared by what a render below reads of it, an app composite
//  inside the container beside its glass is served as one outside is
//  (H-91, BLEND-8).
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUI
@testable import TUIApp
@testable import TUIAppTestSupport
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
    var body: some Scene { WindowGroup { content } }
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

@MainActor
@Suite("An app composite beside glass in a container is served", .serialized)
struct GlassContainerMemoTests {
    @Test("A plain composite beside a glass in a container runs no body when a leaf outside it changes")
    func besideGlassServed() {
        Probe.reset()
        let page = VStack {
            Leaf()
            GlassEffectContainer {
                VStack {
                    Text("GLASS").padding(.horizontal).glassEffect()
                    Counted(tag: "plain")
                }
            }
        }
        let app = HeadlessApp(ProbeApp(content: page), width: 40, height: 10)
        app.renderCache.plainMemo.isOn = true
        var nanos: Int64 = 0
        for _ in 0..<3 {
            app.frame(atNanos: nanos)
            nanos += 16_700_000
        }
        _ = Probe.take("plain")
        let cooled = app.renderCache.plainMemo.counts.cooled
        for expected in 1...2 {
            Probe.write?()
            app.frame(atNanos: nanos)
            nanos += 16_700_000
            let screen = app.screen.map(\.stripped).joined(separator: "\n")
            #expect(screen.contains("leaf=\(expected)") && screen.contains("GLASS") && screen.contains("plain"))
        }
        #expect(Probe.take("plain") == 0)
        #expect(app.renderCache.plainMemo.counts.cooled == cooled)
    }
}
