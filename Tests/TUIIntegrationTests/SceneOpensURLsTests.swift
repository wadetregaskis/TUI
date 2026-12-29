//  🖥️ TUI — A Terminal UI framework for Swift
//  SceneOpensURLsTests.swift
//
//  `Scene.opensURLs(_:)` and `\.opensURLs`: what the app says about opening
//  links and what the person says, put together, in force by the first frame and
//  asked again whenever a link is opened. Nothing here launches a browser: a
//  test's app keeps the links it is handed.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
@testable import TUIFoundation
@testable import TUITerminalHost
import TUITesting

// MARK: - Fixtures

/// What a page saw of the answer, and what became of the links it opened.
@MainActor
private final class Record {
    /// `\.opensURLs` at each run of the page's body.
    var answers: [Bool] = []
    /// Whether each link opened was taken, in order.
    var taken: [Bool] = []
    /// What a ``PlainlyChangingApp`` says.
    var opens = false

    /// `answer`, kept in ``answers``.
    func noting(_ answer: Bool) -> Bool {
        answers.append(answer)
        return answer
    }
}

private let page = URL(string: "https://example.invalid/page")!

/// Opens a link as it appears, on the first frame, and on Return.
private struct LinkPage: View {
    let record: Record
    @Environment(\.opensURLs) private var opensURLs
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading) {
            Text(verbatim: record.noting(opensURLs) ? "links open" : "links stay shut")
            Button("Open") { openURL(page) { record.taken.append($0) } }
        }
        .onAppear { openURL(page) { record.taken.append($0) } }
    }
}

/// An app that says nothing about links.
private struct SilentApp: App {
    let record: Record

    init() { record = Record() }
    init(_ record: Record) { self.record = record }

    var body: some Scene {
        WindowGroup { LinkPage(record: record) }
    }
}

/// An app that says whether links open.
private struct SayingApp: App {
    let record: Record
    let opens: Bool

    init() { (record, opens) = (Record(), false) }
    init(_ record: Record, opens: Bool) { (self.record, self.opens) = (record, opens) }

    var body: some Scene {
        WindowGroup { LinkPage(record: record) }.opensURLs(opens)
    }
}

/// An app whose answer is its state, with a page kept between frames.
private struct ChangingApp: App {
    let record: Record
    @State private var opens = false

    init() { record = Record() }
    init(_ record: Record) { self.record = record }

    var body: some Scene {
        WindowGroup {
            VStack(alignment: .leading) {
                KeptPage(record: record).equatable()
                Button("Change") { opens.toggle() }
            }
        }
        .opensURLs(opens)
    }
}

/// An app whose answer is a plain variable of its own, which clears nothing TUI
/// keeps as it changes.
private struct PlainlyChangingApp: App {
    let record: Record

    init() { record = Record() }
    init(_ record: Record) { self.record = record }

    var body: some Scene {
        WindowGroup { KeptAnswer(record: record).equatable() }.opensURLs(record.opens)
    }
}

/// A view of the answer alone, which TUI keeps between frames.
private struct KeptAnswer: View, @MainActor Equatable {
    let record: Record
    @Environment(\.opensURLs) private var opensURLs

    var body: some View { Text(verbatim: record.noting(opensURLs) ? "links open" : "links stay shut") }

    static func == (lhs: Self, rhs: Self) -> Bool { true }
}

/// A page that is the same as itself whatever the app says.
private struct KeptPage: View, @MainActor Equatable {
    let record: Record

    var body: some View { LinkPage(record: record) }

    static func == (lhs: Self, rhs: Self) -> Bool { true }
}

/// An app that opens a link itself, as its scene first appears, with the action
/// the app's body read, before its scenes had said anything.
private struct AppOpeningApp: App {
    let record: Record
    @Environment(\.openURL) private var openURL

    init() { record = Record() }
    init(_ record: Record) { self.record = record }

    var body: some Scene {
        WindowGroup { Text("Hello") }
            .onChange(of: 1, initial: true) { [openURL] in openURL(page) { record.taken.append($0) } }
            .opensURLs()
    }
}

/// An app of two windows, of which only the second scene says that links open.
private struct TwoSceneApp: App {
    let record: Record
    let first: Bool?

    init() { (record, first) = (Record(), nil) }
    init(_ record: Record, first: Bool?) { (self.record, self.first) = (record, first) }

    var body: some Scene {
        // A write of the scene's half as `opensURLs(_:)` makes it, or none.
        _EnvironmentScene(content: WindowGroup { LinkPage(record: record) }, isAppWide: true) {
            if let first { $0.urlOpening.app = first }
        }
        Window("Second", id: "second") { Text("Second") }.opensURLs()
    }
}

// MARK: - Tests

@MainActor
@Suite("Whether links open, as the scene and the person say", .serialized)
struct SceneOpensURLsTests {

    /// `app`, with what `TUI_OPEN_URLS` says as a running app reads it, drawn.
    private func launched<A: App>(_ app: A, variable: String? = nil) -> TestApp {
        let test = TestApp(app, width: 40, height: 8)
        test.headless.urlOpeningRequested = URLOpeningChoice.person(
            environment: variable.map { ["TUI_OPEN_URLS": $0] } ?? [:])
        test.advance(by: .milliseconds(20))
        return test
    }

    /// The links `test`'s opener was handed.
    private func opened(in test: TestApp) throws -> [URL] {
        try #require(test.headless.services.urlOpener.backend as? InMemoryURLOpener).opened
    }

    @Test("The scene's yes is in force the first time a view's body runs, and for a link opened as the view appears")
    func inForceByTheFirstFrame() throws {
        let record = Record()
        let test = launched(SayingApp(record, opens: true))
        #expect(record.answers.first == true)
        #expect(!record.answers.contains(false))
        #expect(record.taken == [true])
        #expect(try opened(in: test) == [page])
        #expect(test.screen.contains("links open"))
    }

    @Test("An app that says nothing opens nothing, and says so")
    func silence() throws {
        let record = Record()
        let test = launched(SilentApp(record))
        #expect(record.taken == [false])
        #expect(!record.answers.contains(true))
        #expect(try opened(in: test).isEmpty)
        #expect(!EnvironmentValues().opensURLs)
    }

    /// The person's `0` beats the app, the app beats their `1`, and any other
    /// value is as if unset.
    @Test(
        "What a view reads is the app's answer and the person's together, and what opens is what it reads",
        arguments: [
            (nil, "0", false), (nil, "1", true), (nil, "yes", false), (nil, "", false),
            (true, "0", false), (true, "1", true), (true, "yes", true), (true, nil, true),
            (false, "0", false), (false, "1", false), (false, "yes", false), (false, nil, false),
        ] as [(Bool?, String?, Bool)])
    func together(app: Bool?, variable: String?, expected: Bool) throws {
        let record = Record()
        let test =
            if let app { launched(SayingApp(record, opens: app), variable: variable) } else {
                launched(SilentApp(record), variable: variable)
            }
        #expect(record.answers.allSatisfy { $0 == expected } && !record.answers.isEmpty)
        #expect(record.taken == [expected])
        #expect(try opened(in: test) == (expected ? [page] : []))
    }

    @Test("An answer that changes as the app runs reaches a view TUI had kept, and the link it opens")
    func changing() throws {
        let record = Record()
        let test = launched(ChangingApp(record))
        #expect(test.screen.contains("links stay shut"))
        try test.click("Change")
        test.advance(by: .milliseconds(20))
        #expect(test.screen.contains("links open"), "\(test.screen)")
        try test.click("Open")
        #expect(record.taken == [false, true])
        try test.click("Change")
        test.advance(by: .milliseconds(20))
        #expect(test.screen.contains("links stay shut"), "\(test.screen)")
        try test.click("Open")
        #expect(record.taken == [false, true, false])
        #expect(try opened(in: test) == [page])
    }

    @Test("A kept view reads a changed answer though nothing else changed")
    func changingAlone() {
        let record = Record()
        let test = launched(PlainlyChangingApp(record))
        test.advance(by: .milliseconds(20))
        #expect(test.screen.contains("links stay shut"))
        let runs = record.answers.count
        test.advance(by: .milliseconds(20))
        #expect(record.answers.count == runs, "the fixture: a frame of nothing new draws the kept view")
        record.opens = true
        test.advance(by: .milliseconds(20))
        #expect(test.screen.contains("links open"), "\(test.screen)")
    }

    @Test("A link opened with the action the app's own body read goes by the scene's answer")
    func openedByTheApp() throws {
        let record = Record()
        let test = launched(AppOpeningApp(record))
        #expect(record.taken == [true])
        #expect(try opened(in: test) == [page])
        let refused = Record()
        _ = launched(AppOpeningApp(refused), variable: "0")
        #expect(refused.taken == [false])
    }

    @Test("One scene's answer is the whole app's, and the first scene to give one counts")
    func severalScenes() {
        for (first, expected) in [(nil, true), (false, false), (true, true)] as [(Bool?, Bool)] {
            let record = Record()
            _ = launched(TwoSceneApp(record, first: first))
            #expect(record.taken == [expected], "the first scene says \(String(describing: first))")
        }
    }
}
