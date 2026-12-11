//  🖥️ TUI — A Terminal UI framework for Swift
//  TextEditorRichClipboardTests.swift
//
//  Styled `TextEditor` copy/cut exports `text/html` alongside `text/plain`
//  over OSC 5522 for `AttributedString` runs, links, syntax-highlighted text,
//  rectangular blocks, and the editing context menu; unstyled `String` editors
//  send `text/plain` alone.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

import TUI
@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
@testable import TUIJSONStyler
@testable import TUITestSupport
@_spi(TextEditorHighlighting) @testable import TUITextInput

@MainActor
@Suite("TextEditor rich HTML clipboard export over OSC 5522")
struct TextEditorRichClipboardTests {
    private static func osc5522Payload(forMime mimeType: String, from sequences: String) -> String? {
        let mimeTag = "mime=" + Data(mimeType.utf8).base64EncodedString()
        var data = Data()
        var found = false
        for packet in sequences.components(separatedBy: "\u{1B}]5522;").dropFirst() {
            let body = packet.components(separatedBy: "\u{1B}\\")[0]
            let parts = body.split(separator: ";", maxSplits: 1, omittingEmptySubsequences: false)
            if parts.count == 2, parts[0].hasSuffix(mimeTag),
                let chunk = Data(base64Encoded: String(parts[1]))
            {
                found = true
                data.append(chunk)
            }
        }
        return found ? String(data: data, encoding: .utf8) : nil
    }

    private static func selectSingleLine(_ harness: InputChainHarness, _ view: some View) {
        _ = harness.press(KeyEvent(key: .character("a"), ctrl: true))
        _ = harness.frame(view)
        _ = harness.press(KeyEvent(key: .end, shift: true))
        _ = harness.frame(view)
    }

    private static func origin(of needle: String, in harness: InputChainHarness, _ view: some View) throws -> (x: Int, y: Int) {
        let lines = harness.frame(view).lines.map(\.stripped)
        let row = try #require(lines.firstIndex { $0.contains(needle) }, "\(lines)")
        let lower = try #require(lines[row].range(of: needle)).lowerBound
        return (lines[row].distance(from: lines[row].startIndex, to: lower), row)
    }

    private static var sampleAttributedText: AttributedString {
        var rich = AttributedString("Hello ")
        var boldWord = AttributedString("world")
        boldWord.foregroundColor = .rgb(220, 60, 40)
        boldWord.backgroundColor = .rgb(10, 20, 30)
        boldWord.font = .headline
        boldWord.underlineStyle = .single
        boldWord.strikethroughStyle = .single
        var link = AttributedString("docs")
        link.link = URL(string: "https://swift.org/?a=1&b=2")
        rich += boldWord
        rich += AttributedString(" ")
        rich += link
        return rich
    }

    @Test("Ctrl-C on a styled AttributedString TextEditor exports HTML runs and links alongside plain text")
    func attributedCopyAndCutExportHTML() throws {
        var value = Self.sampleAttributedText
        let binding = Binding(get: { value }, set: { value = $0 })
        let writer = ClipboardWriter.stated(terminal: .honoured, isLocal: false, mime: true)
        let harness = InputChainHarness(width: 40, height: 6) { env in
            env.clipboardAccess = ClipboardAccess(writer: writer)
        }
        let editor = TextEditor(text: binding).frame(width: 40, height: 6)

        _ = harness.frame(editor)
        _ = harness.frame(editor)

        Self.selectSingleLine(harness, editor)
        #expect(harness.press(KeyEvent(key: .character("c"), ctrl: true)))
        _ = harness.frame(editor)

        let copySequences = writer.takePendingSequences()
        #expect(copySequences.contains("\u{1B}]5522;type=write"))
        #expect(Self.osc5522Payload(forMime: "text/plain", from: copySequences) == "Hello world docs")
        let html = try #require(Self.osc5522Payload(forMime: "text/html", from: copySequences))
        #expect(html.hasPrefix("<pre style=\"font-family: ui-monospace, Menlo, monospace\">"))
        #expect(html.contains("color: #dc3c28"))
        #expect(html.contains("background-color: #0a141e"))
        #expect(html.contains("font-weight: bold"))
        #expect(html.contains("underline"))
        #expect(html.contains("line-through"))
        #expect(html.contains("<a href=\"https://swift.org/?a=1&amp;b=2\""))
        #expect(html.hasSuffix("</pre>"))

        // Ctrl-X also exports HTML before removing the selection.
        Self.selectSingleLine(harness, editor)
        #expect(harness.press(KeyEvent(key: .character("x"), ctrl: true)))
        _ = harness.frame(editor)
        let cutSequences = writer.takePendingSequences()
        #expect(Self.osc5522Payload(forMime: "text/plain", from: cutSequences) == "Hello world docs")
        #expect(Self.osc5522Payload(forMime: "text/html", from: cutSequences)?.contains("color: #dc3c28") == true)
        #expect(String(value.characters).isEmpty)
    }

    @Test("Context menu Copy on a styled TextEditor exports HTML alongside plain text")
    func contextMenuCopyExportsHTML() throws {
        var value = Self.sampleAttributedText
        let binding = Binding(get: { value }, set: { value = $0 })
        let writer = ClipboardWriter.stated(terminal: .honoured, isLocal: false, mime: true)
        let harness = InputChainHarness(width: 40, height: 10) { env in
            env.clipboardAccess = ClipboardAccess(writer: writer)
        }
        let editor = TextEditor(text: binding).frame(width: 40, height: 10)

        _ = harness.frame(editor)
        _ = harness.frame(editor)
        let start = try Self.origin(of: "Hello", in: harness, editor)
        Self.selectSingleLine(harness, editor)

        // Open editing context menu via right-click inside editor, then step to Cut -> Copy.
        harness.mouse(MouseEvent(button: .right, phase: .pressed, x: start.x + 1, y: start.y))
        harness.mouse(MouseEvent(button: .right, phase: .released, x: start.x + 1, y: start.y))
        _ = harness.frame(editor)
        _ = harness.press(KeyEvent(key: .down))
        _ = harness.frame(editor)
        _ = harness.press(KeyEvent(key: .down))
        _ = harness.frame(editor)
        _ = harness.press(KeyEvent(key: .enter))
        _ = harness.frame(editor)

        let sequences = writer.takePendingSequences()
        #expect(Self.osc5522Payload(forMime: "text/plain", from: sequences) == "Hello world docs")
        #expect(Self.osc5522Payload(forMime: "text/html", from: sequences)?.contains("color: #dc3c28") == true)
    }

    @Test("Rectangular Option-drag block copy in a styled TextEditor exports styled block rows as HTML")
    func blockSelectionCopyExportsHTML() throws {
        var first = AttributedString("ABCD\n")
        first.foregroundColor = .rgb(255, 0, 0)
        var second = AttributedString("EFGH")
        second.foregroundColor = .rgb(0, 0, 255)
        var value = first + second
        let binding = Binding(get: { value }, set: { value = $0 })
        let writer = ClipboardWriter.stated(terminal: .honoured, isLocal: false, mime: true)
        let harness = InputChainHarness(width: 20, height: 6) { env in
            env.clipboardAccess = ClipboardAccess(writer: writer)
        }
        let editor = TextEditor(text: binding).frame(width: 20, height: 6)

        _ = harness.frame(editor)
        _ = harness.frame(editor)
        let start = try Self.origin(of: "ABCD", in: harness, editor)

        // Option-drag columns 1..<3 across rows 0...1 ("BC\nFG").
        harness.mouse(MouseEvent(button: .left, phase: .pressed, x: start.x + 1, y: start.y, meta: true))
        _ = harness.frame(editor)
        harness.mouse(MouseEvent(button: .left, phase: .dragged, x: start.x + 3, y: start.y + 1, meta: true))
        _ = harness.frame(editor)
        harness.mouse(MouseEvent(button: .left, phase: .released, x: start.x + 3, y: start.y + 1, meta: true))
        _ = harness.frame(editor)
        #expect(harness.press(KeyEvent(key: .character("c"), ctrl: true)))
        _ = harness.frame(editor)

        let sequences = writer.takePendingSequences()
        #expect(Self.osc5522Payload(forMime: "text/plain", from: sequences) == "BC\nFG")
        let html = try #require(Self.osc5522Payload(forMime: "text/html", from: sequences))
        #expect(html.contains("#ff0000") && html.contains("BC"))
        #expect(html.contains("#0000ff") && html.contains("FG"))
    }

    @Test("Syntax-highlighted TextEditor copy exports token styles as HTML")
    func highlightedTextEditorCopyExportsHTML() async throws {
        var text = #"{"k": 42}"#
        let writer = ClipboardWriter.stated(terminal: .honoured, isLocal: false, mime: true)
        let harness = InputChainHarness(width: 40, height: 6) { env in
            env.clipboardAccess = ClipboardAccess(writer: writer)
        }
        let view = TextEditor(text: Binding(get: { text }, set: { text = $0 }))
            .textEditorHighlighter(
                JSONHighlighter(),
                style: { token in
                    var container = AttributeContainer()
                    if token == .key { container.foregroundColor = .rgb(0, 180, 220) }
                    if token == .number { container.foregroundColor = .rgb(230, 170, 20) }
                    return container
                })
            .frame(width: 40, height: 6)

        await settle(until: {
            harness.frame(view)
            Self.selectSingleLine(harness, view)
            _ = harness.press(KeyEvent(key: .character("c"), ctrl: true))
            let sent = writer.takePendingSequences()
            return Self.osc5522Payload(forMime: "text/html", from: sent)?.contains("#00b4dc") == true
        })

        Self.selectSingleLine(harness, view)
        #expect(harness.press(KeyEvent(key: .character("c"), ctrl: true)))
        _ = harness.frame(view)
        let sequences = writer.takePendingSequences()
        #expect(Self.osc5522Payload(forMime: "text/plain", from: sequences) == #"{"k": 42}"#)
        let html = try #require(Self.osc5522Payload(forMime: "text/html", from: sequences))
        #expect(html.contains("#00b4dc"))
        #expect(html.contains("#e6aa14"))
    }

    @Test("Plain unstyled TextEditor copy emits text/plain without text/html")
    func unstyledEditorEmitsNoHTML() {
        var text = "plain text"
        let writer = ClipboardWriter.stated(terminal: .honoured, isLocal: false, mime: true)
        let harness = InputChainHarness(width: 30, height: 6) { env in
            env.clipboardAccess = ClipboardAccess(writer: writer)
        }
        let editor = TextEditor(text: Binding(get: { text }, set: { text = $0 })).frame(width: 30, height: 6)
        _ = harness.frame(editor)
        _ = harness.frame(editor)
        Self.selectSingleLine(harness, editor)
        #expect(harness.press(KeyEvent(key: .character("c"), ctrl: true)))
        _ = harness.frame(editor)

        let sequences = writer.takePendingSequences()
        #expect(Self.osc5522Payload(forMime: "text/plain", from: sequences) == "plain text")
        #expect(Self.osc5522Payload(forMime: "text/html", from: sequences) == nil)
    }
}
