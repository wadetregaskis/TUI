//  🖥️ TUI — A Terminal UI framework for Swift
//  TextEditorLargeTextTimingTests.swift
//
//  How long an editor takes over a very large text: its first frame, broken
//  down into the passes over the whole text, and a key typed near its start,
//  its middle and its end. Opt-in (`TUI_EDITOR_TIMING=1,8`, the sizes in MB,
//  or paths of files to read): it reports, and asserts nothing about time, so
//  a debug run can measure what it has to.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Observation
import Testing

@testable import TUIFoundation
import TUIJSONStyler
@_spi(TextEditorHighlighting) import TUITesting
@testable import TUITestSupport
@_spi(TextEditorHighlighting) @testable import TUITextInput
import TUIView

/// The text the timed editor edits, and its caret.
@Observable
@MainActor
final class TimedDocument {
    var text: String
    var selection: TextSelection?

    init(text: String) {
        self.text = text
    }
}

@MainActor
@Suite(
    "Text editor: how long a very large text takes",
    .enabled(if: ProcessInfo.processInfo.environment["TUI_EDITOR_TIMING"] != nil))
struct TextEditorLargeTextTimingTests {
    /// The documents asked for: sizes in MB, or paths of files.
    nonisolated static var documents: [String] {
        (ProcessInfo.processInfo.environment["TUI_EDITOR_TIMING"] ?? "1")
            .split(separator: ",").map(String.init)
    }

    /// The document `spec` names: a file's text, or Markdown-like prose of so
    /// many MB, lines of about fifty bytes.
    static func text(_ spec: String) throws -> String {
        if let megabytes = Int(spec) {
            var text = ""
            text.reserveCapacity(megabytes << 20 + 64)
            var line = 0
            while text.utf8.count < megabytes << 20 {
                text += line.isMultiple(of: 7) ? "## Section \(line)\n" : "The quick brown fox \(line) jumps over a lazy dog.\n"
                line += 1
            }
            return text
        }
        return try String(contentsOfFile: (spec as NSString).expandingTildeInPath, encoding: .utf8)
    }

    /// Writes `line` to the standard error, unbuffered, so a sampler started
    /// on a line sees it as it is written.
    static func report(_ line: String) {
        FileHandle.standardError.write(Data((line + "\n").utf8))
        // A sampler waits for this file to name its first line.
        if let mark = ProcessInfo.processInfo.environment["TUI_EDITOR_TIMING_MARK"] {
            try? Data((line + "\n").utf8).write(to: URL(fileURLWithPath: mark))
        }
    }

    /// Runs `work`, prints how long it took under `label`, and returns its
    /// result.
    @discardableResult
    static func timed<T>(_ label: String, _ work: () throws -> T) rethrows -> T {
        let clock = ContinuousClock()
        let start = clock.now
        let result = try work()
        let elapsed = clock.now - start
        report("EDITOR-TIMING \(label): \(elapsed.formatted(.units(allowed: [.milliseconds], fractionalPart: .show(length: 1))))")
        return result
    }

    /// Times the passes over the whole of `text` a first frame makes.
    static func timePasses(of text: String) {
        let breaks = timed("lineBreaks(in:)") { EditorLayout.lineBreaks(in: text) }
        report("EDITOR-TIMING \(breaks.starts.count) lines")
        let lines = timed("lines(of:startingAt:)") { EditorLayout.lines(of: text, startingAt: breaks.starts) }
        let layout = timed("EditorLayout(text:)") { EditorLayout(text: text) }
        let rows = timed("WrappedRows at 99 cells, a line at a time") {
            WrappedRows(lines: layout.lines, width: 99, tabWidth: .periodic(4))
        }
        let counted = timed("the layout's rows at 99 cells, from its bytes") {
            layout.rowStarts(width: 99, tabWidth: .periodic(4))
        }
        #expect(counted == rows.rowStarts)
        withExtendedLifetime((lines, layout, rows)) {}
    }

    @Test("The passes of a first frame, and a key near the start, middle and end", arguments: documents)
    func firstFrameAndKeys(spec: String) throws {
        let document = TimedDocument(text: try Self.text(spec))
        let bytes = document.text.utf8.count
        Self.report("EDITOR-TIMING \(spec): \(bytes) bytes")
        // The passes alone, unless `TUI_EDITOR_TIMING_PASSES=0`.
        if ProcessInfo.processInfo.environment["TUI_EDITOR_TIMING_PASSES"] != "0" {
            Self.timePasses(of: document.text)
        }

        let text = Binding(get: { document.text }, set: { document.text = $0 })
        let selection = Binding(get: { document.selection }, set: { document.selection = $0 })
        // Highlighted as JSON, under `TUI_EDITOR_TIMING_HIGHLIGHT=1`: the
        // highlighter's session given the text, as an app's highlighter's is.
        let highlights = ProcessInfo.processInfo.environment["TUI_EDITOR_TIMING_HIGHLIGHT"] == "1"
        let app = Self.timed("TestApp + first frame\(highlights ? ", highlighted" : "")") { () -> TestApp in
            let app = highlights
                ? TestApp(width: 100, height: 40) {
                    TextEditor(text: text, selection: selection)
                        .textEditorHighlighter(JSONHighlighter(), style: JSONLineStyler.style)
                }
                : TestApp(width: 100, height: 40) { TextEditor(text: text, selection: selection) }
            _ = app.screen
            return app
        }
        // The rows the first frame left to count, a slice a frame
        // (`TextEditor+Slices.swift`), then a frame with nothing left.
        Self.timed("the frames after it, counting the rest") { app.advance(by: .seconds(5)) }
        Self.timed("an idle frame") { app.advance(by: .milliseconds(500)) }
        for (label, fraction) in [("start", 0.0), ("middle", 0.5), ("end", 1.0)] {
            let utf8 = document.text.utf8
            // The documents timed are ASCII: any byte is a character's start.
            let index = utf8.index(utf8.startIndex, offsetBy: Int(Double(utf8.count) * fraction))
            Self.timed("selection written at the \(label)") {
                document.selection = TextSelection(insertionPoint: index)
                app.advance(by: .milliseconds(20))
            }
            Self.timed("a key at the \(label)") { app.press(.character("x")) }
            Self.timed("a second key at the \(label)") { app.press(.character("y")) }
        }
        Self.timed("undo") { app.press(.character("z"), modifiers: .control) }
        #expect(document.text.utf8.count > bytes)
        if ProcessInfo.processInfo.environment["TUI_EDITOR_TIMING_FIND"] == "1" { Self.timeFind(in: document) }
    }

    /// Times a find bar's query typed a key at a time over `document`, and
    /// a step to the next match, under `TUI_EDITOR_TIMING_FIND=1`.
    static func timeFind(in document: TimedDocument) {
        let text = Binding(get: { document.text }, set: { document.text = $0 })
        let app = timed("TestApp + first frame, find bar up") { () -> TestApp in
            let app = TestApp(width: 100, height: 40) { TextEditor(text: text).findNavigator(isPresented: .constant(true)) }
            _ = app.screen
            return app
        }
        for character in "dog" { timed("the query's \(character)") { app.type(String(character)) } }
        // The matches the query's last key left to find, a slice a frame.
        timed("the frames after it, searching the rest") { app.advance(by: .seconds(5)) }
        timed("the next match") { app.press(.enter) }
    }
}
