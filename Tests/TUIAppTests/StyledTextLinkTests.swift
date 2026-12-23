//  🖥️ TUI — A Terminal UI framework for Swift
//  StyledTextLinkTests.swift
//
//  A link with a bold word or a word of code in it is one link.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing
import TUICore

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIFoundation
@testable import TUITerminalHost
import TUITesting
@testable import TUITestSupport

@MainActor
@Suite("A link of several styles inside a Text")
struct StyledTextLinkTests {
    private final class Log: @unchecked Sendable {
        var opened: [URL] = []
        var pressed = 0
    }

    /// "See Read the docs now", the middle three one link and "the" bold. Not
    /// Markdown, which keeps no style inside a link's words.
    private let text: Text = {
        var link = AttributedString("Read the docs")
        link.link = URL(string: "https://swift.org/")
        if let the = link.range(of: "the") { link[the].inlinePresentationIntent = .stronglyEmphasized }
        return Text(AttributedString("See ") + link + AttributedString(" now"))
    }()

    private func page(_ log: Log, _ board: FakeClipboard) -> some View {
        VStack(alignment: .leading) {
            Button("Start") {}
            text
            Button("Next") { log.pressed += 1 }
        }
        .environment(\.clipboardAccess, board.access)
        .environment(\.openURL, OpenURLAction { url in
            log.opened.append(url)
            return .handled
        })
    }

    @Test("Tab stops on it once, and its menu copies all its words")
    func oneStop() throws {
        let (log, board) = (Log(), FakeClipboard())
        let app = TestApp(width: 60, height: 16) { page(log, board) }
        app.advance(by: .milliseconds(17))
        app.press(.tab)
        app.press(KeyEvent(key: .f10, shift: true))
        app.click(at: try #require(app.screen.location(of: "Copy Label")))
        #expect(board.writes == ["Read the docs"])
        app.press(.tab)
        app.press(.enter)
        #expect(log.pressed == 1 && log.opened.isEmpty)
    }

    @Test("All its words breathe together")
    func breathes() throws {
        let (log, board) = (Log(), FakeClipboard())
        let harness = InputChainHarness(width: 60, height: 16)
        harness.frame(page(log, board))
        harness.press(KeyEvent(key: .tab))
        let row = try #require(harness.frame(page(log, board)).animatedCells.first { $0.frames.first?.contains("docs") == true })
        var inks: Set<String> = []
        for frame in row.frames {
            func ink(_ word: String) -> String { "\(String(describing: sgrState(of: word, in: [frame])?.foregroundColour))" }
            #expect(ink("Read") == ink("docs") && ink("the") == ink("docs"))
            inks.insert(ink("docs"))
        }
        #expect(inks.count > 1, "precondition: the ink moves")
    }

    @Test("Its URL is written once")
    func urlOnce() {
        func shown(_ display: LinkDisplay) -> String {
            let lines = renderToBuffer(text.linkDisplay(display), context: makeRenderContext(width: 80, height: 2)).lines
            return (lines.first?.stripped ?? "").trimmingCharacters(in: .whitespaces)
        }
        #expect(shown(.urlOnly) == "See https://swift.org/ now")
        #expect(shown(.urlInParentheses) == "See Read the docs (https://swift.org/) now")
    }

    @Test("The terminal is told its pieces are one link", arguments: [60, 12])
    func oneID(width: Int) {
        let lines = TerminalHyperlink.withSupport(true) {
            renderToBuffer(text, context: makeRenderContext(width: width, height: 4)).lines
        }
        let ids = lines.joined().components(separatedBy: "\u{1B}]8;").dropFirst()
            .map { $0.prefix { $0 != ";" } }.filter { !$0.isEmpty }
        #expect(ids.count >= 3, "a piece for each style: \(ids)")
        #expect(Set(ids).count == 1, "\(ids)")
    }
}
