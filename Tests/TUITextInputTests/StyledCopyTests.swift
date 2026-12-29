//  🖥️ TUI — A Terminal UI framework for Swift
//  StyledCopyTests.swift
//
//  A styled TextEditor's copy: its HTML made only where the clipboard may take
//  it, and written a run at a time, held to the walk of its characters it
//  took the place of.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Synchronization
import Testing

@testable import TUIApp
@testable import TUICore
@testable import TUIFoundation
@testable import TUIStyling
@testable import TUITerminalHost
@testable import TUITestSupport
@testable import TUITextInput

@MainActor
@Suite("TextEditor: a styled copy's HTML")
struct StyledCopyTests {
    private typealias Link = (columns: Range<Int>, url: URL)

    /// How many lines' styles a copy of all of a three-line text reads, and
    /// what it left on `clipboard`.
    private static func linesRead(copyingTo clipboard: ClipboardAccess, block: Bool = false) -> Int {
        let read = Mutex(0)
        let handler = TextEditorHandler(focusID: "editor", text: .constant("one\ntwo\nthree"))
        handler.clipboard = clipboard
        handler.replaceLineStyler { _ in
            read.withLock { $0 += 1 }
            return [EditorStyledRun(columns: 0..<2, foreground: .rgb(1, 2, 3))]
        }
        if block {
            handler.block = TextEditorBlock(anchor: CellPoint(x: 0, y: 0), head: CellPoint(x: 2, y: 2))
        } else {
            handler.selectAll()
        }
        #expect(handler.handleKeyEvent(KeyEvent(key: .character("c"), ctrl: true)))
        return read.withLock { $0 }
    }

    @Test("A clipboard of text alone has no line styled for it; one that takes more has each", arguments: [false, true])
    func stylesOnlyWhatIsTaken(block: Bool) {
        let taking = FakeClipboard()
        #expect(Self.linesRead(copyingTo: taking.access, block: block) == 3)
        #expect(taking.representations.first?["text/html"]?.contains("#010203") == true)

        let written = Mutex("")
        let textAlone = ClipboardAccess(
            put: { text, _ in
                written.withLock { $0 = text }
                return .copied
            }, read: { nil })
        #expect(Self.linesRead(copyingTo: textAlone, block: block) == 0)
        #expect(written.withLock { $0 } == taking.contents)
    }

    @Test("The writer says whether a copy's other forms may go anywhere")
    func writerSaysWhatItTakes() {
        /// This machine's clipboard through a helper that takes text, as `pbcopy` does.
        struct TextHelper: ClipboardBackend {
            var isAvailable: Bool { true }
            func write(_ text: String) -> Bool { true }
            func read() -> String? { nil }
        }
        func access(mime: Bool, system: any ClipboardBackend = TextHelper()) -> ClipboardAccess {
            ClipboardAccess(
                writer: ClipboardWriter(
                    terminal: { TerminalClient.ClipboardDelivery(.honoured) }, isLocal: { false }, mimeSupport: { mime },
                    system: system))
        }
        #expect(!access(mime: false).takesRepresentations())
        #expect(access(mime: true).takesRepresentations())
        #expect(access(mime: false, system: InMemoryClipboard()).takesRepresentations())
        #expect(!ClipboardAccess.unavailable.takesRepresentations())
    }

    // MARK: The HTML

    /// A row's HTML as it was written: the style asked of every character,
    /// and each character escaped by itself.
    private static func characterWalk(
        line: TextCharacters, characters range: Range<Int>, styledRuns: [EditorStyledRun], linkRuns: [Link]
    ) -> String {
        struct Style: Equatable {
            var foreground: Color?
            var background: Color?
            var decoration = CellDecoration()
            var link: URL?
        }
        func style(at column: Int) -> Style {
            let run = styledRuns.first { $0.columns.contains(column) }
            return Style(
                foreground: run?.foreground, background: run?.background, decoration: run?.decoration ?? CellDecoration(),
                link: linkRuns.first { $0.columns.contains(column) }?.url)
        }
        var out = ""
        var column = range.lowerBound
        while column < range.upperBound {
            let current = style(at: column)
            var text = ""
            while column < range.upperBound, style(at: column) == current {
                text += RichTextHTML.escaped(line[column])
                column += 1
            }
            let css = RichTextHTML.css(
                foreground: current.foreground.flatMap(\.rgbComponents).map(RichTextHTML.hex),
                background: current.background.flatMap(\.rgbComponents).map(RichTextHTML.hex),
                isBold: current.decoration.isBold, isDim: current.decoration.isDim, isItalic: current.decoration.isItalic,
                isUnderlined: current.decoration.underline != nil, isStruckThrough: current.decoration.strikethrough != nil)
            if let url = current.link {
                let href = RichTextHTML.attributeEscaped(url.absoluteString)
                out += "<a href=\"\(href)\"\(css.isEmpty ? "" : " style=\"\(css)\"")>\(text)</a>"
            } else if css.isEmpty {
                out += text
            } else {
                out += "<span style=\"\(css)\">\(text)</span>"
            }
        }
        return out
    }

    /// Ranges ascending and apart in a line of `count` characters, some of
    /// them side by side.
    private static func columns(in count: Int, _ random: inout SplitMix64) -> [Range<Int>] {
        var ranges: [Range<Int>] = []
        var lower = Int.random(in: 0...3, using: &random)
        while lower < count {
            let upper = min(count, lower + Int.random(in: 1...5, using: &random))
            ranges.append(lower..<upper)
            lower = upper + Int.random(in: 0...3, using: &random)
        }
        return ranges
    }

    @Test("A run at a time writes what a character at a time did, byte for byte")
    func runsMatchTheCharacterWalk() throws {
        let ascii: [Character] = ["a", "b", " ", "<", ">", "&", "\"", "\t", "\u{1B}"]
        let wide: [Character] = ascii + ["é", "e\u{301}", "<\u{338}", "&\u{301}", "語", "👩‍👩‍👧", "🇦🇺", "\u{200B}"]
        let urls = try ["https://swift.org/?a=1&b=2", "https://example.org/x"].map { try #require(URL(string: $0)) }
        let colors: [Color?] = [nil, .rgb(1, 2, 3), .rgb(200, 100, 50), .red]
        var random = SplitMix64(seed: 0x47_4D_4C)
        for round in 0..<2_000 {
            let pieces = round.isMultiple(of: 2) ? ascii : wide
            let line = TextCharacters(
                (0..<Int.random(in: 0...30, using: &random)).map { _ in pieces.randomElement(using: &random)! })
            let styles = Self.columns(in: line.count, &random).map { columns in
                var run = EditorStyledRun(
                    columns: columns, foreground: colors.randomElement(using: &random)!,
                    background: colors.randomElement(using: &random)!)
                run.decoration.isBold = Bool.random(using: &random)
                return run
            }
            let links: [Link] = Self.columns(in: line.count, &random).map { ($0, urls.randomElement(using: &random)!) }
            let lower = Int.random(in: 0...line.count, using: &random)
            let range = lower..<Int.random(in: lower...line.count, using: &random)
            let made = TextEditorHandler.htmlRow(line: line, characters: range, styledRuns: styles, linkRuns: links)
            let walked = Self.characterWalk(line: line, characters: range, styledRuns: styles, linkRuns: links)
            #expect(Array(made.utf8) == Array(walked.utf8), "round \(round): \(line.string.debugDescription) \(range)")
        }
    }
}
