//  🖥️ TUI — A Terminal UI framework for Swift
//  AppBodyReadTests.swift
//
//  A model's value the `App`'s own body reads reaches what is below however
//  it is handed on: captured in a closure, or as an object in the
//  environment.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIFoundation
import TUITesting
@testable import TUIView

@Observable
private final class Document {
    var name: String

    init(name: String) { self.name = name }
}

@Observable
private final class Session {
    var title = "first"
    var document = Document(name: "first")
}

/// Shows what a closure returns: nothing of the view's own says it changed.
private struct Greeting: View {
    let text: () -> String

    var body: some View { Text(verbatim: text()) }
}

private struct ClosureApp: App {
    let session: Session

    init() { self.init(session: Session()) }
    init(session: Session) { self.session = session }

    var body: some Scene {
        let title = session.title
        WindowGroup {
            VStack { Greeting { "says \(title)" } }
        }
    }
}

private struct Row: View {
    let number: Int
    @Environment(Document.self) private var document

    var body: some View { Text(verbatim: "\(number) \(document.name)") }
}

private struct Rows: View {
    var body: some View {
        VStack { ForEach(0..<3, id: \.self) { Row(number: $0) } }
    }
}

private struct ObjectApp: App {
    let session: Session

    init() { self.init(session: Session()) }
    init(session: Session) { self.session = session }

    var body: some Scene {
        WindowGroup { Rows().environment(session.document) }
    }
}

@MainActor
@Suite("What the app's body reads")
struct AppBodyReadTests {
    /// `app`, drawn until all it can keep is kept.
    private func settled(_ app: some App) -> TestApp {
        let app = TestApp(app, width: 30, height: 8)
        app.renderCache.plainMemo.heavySubtree = .zero
        for _ in 0..<6 { app.advance(by: .milliseconds(17)) }
        return app
    }

    @Test("A closure that captured it is the new one's")
    func closure() {
        let session = Session()
        let app = settled(ClosureApp(session: session))
        #expect(app.screen.contains("says first"), "\(app.screen)")
        session.title = "second"
        app.advance(by: .milliseconds(17))
        #expect(app.screen.contains("says second"), "\(app.screen)")
    }

    @Test("An object it puts in the environment is the new one, in rows too")
    func object() {
        let session = Session()
        let app = settled(ObjectApp(session: session))
        #expect(app.screen.contains("2 first"), "\(app.screen)")
        session.document = Document(name: "second")
        app.advance(by: .milliseconds(17))
        for row in 0..<3 { #expect(app.screen.contains("\(row) second"), "\(app.screen)") }
        session.document.name = "renamed"
        app.advance(by: .milliseconds(17))
        #expect(app.screen.contains("2 renamed"), "\(app.screen)")
    }
}
