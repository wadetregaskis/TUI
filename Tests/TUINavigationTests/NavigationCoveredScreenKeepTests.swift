//  🖥️ TUI — A Terminal UI framework for Swift
//  NavigationCoveredScreenKeepTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
@testable import TUINavigation
@testable import TUITestSupport

/// A covered screen, the root included, is left alone on a frame where nothing
/// it was rendered from has changed, and loses nothing by it.
///
/// Every frame of a stack ran every covered screen's body, so a still stack
/// eight deep cost more than twice what its top screen did.
@MainActor
@Suite("NavigationStack: a covered screen rests while nothing changes")
struct NavigationCoveredScreenKeepTests {

    /// What the screens read. `path` is the stack's, root first.
    @Observable
    final class Model {
        var path: [Int] = []
        var rootOnly = 0
        var caption = "first"
    }

    /// What the screens did: not observed, so counting changes nothing.
    final class Log {
        var bodies: [Int: Int] = [:]
        var started = 0
        var cancelled = 0
        var disappeared = 0
        var published: [String] = []
        /// Writes the first pushed screen's own state.
        var write: (String) -> Void = { _ in }

        func ran(_ level: Int) { bodies[level, default: 0] += 1 }
    }

    struct NoteKey: PreferenceKey {
        static var defaultValue: String { "" }
        static func reduce(value: inout String, nextValue: () -> String) { value += nextValue() }
    }

    struct Root: View {
        let model: Model
        let log: Log

        var body: some View {
            log.ran(0)
            let writes = model.rootOnly
            return Text("root \(writes)")
                .navigationTitle("Home")
                .preference(key: NoteKey.self, value: "root;")
                .onDisappear { [log] in log.disappeared += 1 }
                .navigationDestination(for: Int.self) { level in
                    if level < 10 {
                        Screen(level: level, log: log)
                    } else if level < 20 {
                        Captioned(caption: "caption \(model.caption)", log: log)
                    } else {
                        // What it shows is in a closure and nothing else.
                        Held(log: log) { "held \(writes)" }
                    }
                }
        }
    }

    /// A pushed screen with state and a task of its own, which declares the
    /// screen over it from its state.
    struct Screen: View {
        let level: Int
        let log: Log
        @State private var own = "own"

        var body: some View {
            log.ran(level)
            let own = own
            return Text("screen \(level) \(own)")
                .navigationTitle("Level \(level)")
                .preference(key: NoteKey.self, value: "\(level);")
                .task { [log] in
                    log.started += 1
                    log.write = { self.own = $0 }
                    // Ends only when it is cancelled.
                    let (never, _) = AsyncStream<Void>.makeStream()
                    for await _ in never {}
                    log.cancelled += 1
                }
                .onDisappear { [log] in log.disappeared += 1 }
                .navigationDestination(for: String.self) { Text("\($0) over \(own)") }
        }
    }

    struct Captioned: View {
        let caption: String
        let log: Log

        var body: some View {
            log.ran(10)
            let caption = caption
            return Text(caption).navigationDestination(for: String.self) { Text("\($0) over \(caption)") }
        }
    }

    struct Held: View {
        let log: Log
        let text: () -> String

        var body: some View {
            log.ran(20)
            let shown = text()
            return Text(shown).navigationDestination(for: String.self) { Text("\($0) over \(shown)") }
        }
    }

    /// The stack in an app's root view, which reads the path and nothing else.
    struct Page: View {
        let model: Model
        let log: Log
        let top: [String]

        var body: some View {
            NavigationStack(
                path: Binding(
                    get: {
                        var path = NavigationPath(model.path)
                        for value in top { path.append(value) }
                        return path
                    },
                    set: { _ in })
            ) { Root(model: model, log: log) }
            .onPreferenceChange(NoteKey.self) { [log] in log.published.append($0) }
        }
    }

    @MainActor
    private struct Fixture {
        let model = Model()
        let log = Log()
        let harness = InputChainHarness(width: 60, height: 8)
        var top: [String] = []

        /// A frame of the page, as text.
        @discardableResult
        func frame() -> String {
            harness.frame(Page(model: model, log: log, top: top)).lines.map(\.stripped).joined(separator: "\n")
        }

        /// The page drawn until it is still, its counts begun again there.
        @discardableResult
        func settle() -> String {
            for _ in 0..<4 { frame() }
            defer { log.bodies = [:] }
            return frame()
        }
    }

    private func fixture(_ path: [Int], top: [String] = []) -> Fixture {
        var fixture = Fixture()
        fixture.model.path = path
        fixture.top = top
        return fixture
    }

    /// Lets the tasks the frames started run until `condition` holds, or
    /// until they have had every chance to.
    private func run(until condition: () -> Bool) async {
        for _ in 0..<200 where !condition() { await Task.yield() }
    }

    @Test("Nothing under the top screen runs on a frame where nothing changed", arguments: [2, 4, 8])
    func stillStackRunsNoCoveredBody(depth: Int) {
        let fixture = fixture(Array(1...depth))
        #expect(fixture.settle().contains("screen \(depth) own"))
        for _ in 0..<5 { fixture.frame() }
        #expect(!fixture.log.bodies.contains { $0.key < depth }, "bodies run: \(fixture.log.bodies)")
    }

    @Test("A write only the root reads runs the root's body, and no pushed screen's")
    func rootWriteRunsTheRoot() {
        let fixture = fixture([1, 2, 3])
        fixture.settle()
        fixture.model.rootOnly += 1
        fixture.frame()
        #expect(fixture.log.bodies[0] == 1, "the covered root did not follow: \(fixture.log.bodies)")
        #expect(fixture.log.bodies[1] == nil && fixture.log.bodies[2] == nil, "\(fixture.log.bodies)")
        for _ in 0..<3 { fixture.frame() }
        #expect(fixture.log.bodies[0] == 1, "one write ran it more than once: \(fixture.log.bodies)")
    }

    @Test("What a covered root's destination builds follows what the closure read")
    func builtScreenFollows() {
        let fixture = fixture([10], top: ["top"])
        #expect(fixture.settle().contains("top over caption first"))
        fixture.model.caption = "second"
        fixture.frame()
        let shown = fixture.frame()
        #expect(shown.contains("top over caption second"), "\(shown)")
    }

    @Test("A covered screen that differs only in a closure is built again when its declaration was")
    func closureOnlyScreenFollows() {
        let fixture = fixture([20], top: ["top"])
        #expect(fixture.settle().contains("top over held 0"))
        fixture.model.rootOnly = 7
        fixture.frame()
        let shown = fixture.frame()
        #expect(shown.contains("top over held 7"), "\(shown)")
    }

    @Test("A screen on top that differs only in a closure follows too")
    func closureOnlyTopFollows() {
        let fixture = fixture([20])
        #expect(fixture.settle().contains("held 0"))
        fixture.model.rootOnly = 7
        fixture.frame()
        let shown = fixture.frame()
        #expect(shown.contains("held 7"), "\(shown)")
    }

    @Test("A covered screen follows its own state")
    func ownStateFollows() async {
        let fixture = fixture([1], top: ["top"])
        #expect(fixture.settle().contains("top over own"))
        await run { fixture.log.started == 1 }
        for _ in 0..<3 { fixture.frame() }
        fixture.log.write("written")
        fixture.frame()
        let shown = fixture.frame()
        #expect(shown.contains("top over written"), "\(shown)")
    }

    @Test("A resting screen keeps its task, its state and its place in the trail, and has not disappeared")
    func restingScreenKeepsWhatItHas() async {
        var fixture = fixture([1], top: ["top"])
        fixture.settle()
        await run { fixture.log.started == 1 }
        fixture.log.write("kept")
        fixture.settle()
        for _ in 0..<5 { fixture.frame() }
        await run { fixture.log.cancelled > 0 }
        #expect(fixture.log.bodies.isEmpty, "the screens did not rest: \(fixture.log.bodies)")
        #expect(fixture.log.started == 1 && fixture.log.cancelled == 0, "a resting screen's task ended")
        #expect(fixture.log.disappeared == 0, "a resting screen disappeared")
        #expect(fixture.frame().contains("Home › Level 1"))

        fixture.top = []
        fixture.frame()
        let shown = fixture.frame()
        #expect(shown.contains("screen 1 kept"), "its state went: \(shown)")
    }

    @Test("What a resting screen published above the stack stands")
    func publishedPreferenceStands() {
        let fixture = fixture([1, 2, 3])
        fixture.settle()
        #expect(fixture.log.published.last == "root;1;2;3;", "\(fixture.log.published)")
        fixture.log.published = []
        for _ in 0..<5 { fixture.frame() }
        #expect(fixture.log.published.isEmpty, "a preference came and went: \(fixture.log.published)")
    }
}
