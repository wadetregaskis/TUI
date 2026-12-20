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

/// The attributed text the timed editor edits, and its selection.
@Observable
@MainActor
final class TimedAttributedDocument {
    var text: AttributedString
    var selection = AttributedTextSelection()

    init(text: AttributedString) {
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

    /// Times each kind of edit in the middle of the document, under
    /// `TUI_EDITOR_TIMING_KEYS=n`, `n` of each (5 if not a number): a
    /// character typed, Backspace, Delete, Return, a paste of a kilobyte, an
    /// undo and a redo. Each line gives the fastest and the median of the `n`,
    /// a frame drawn after each key as in a running app. The editor is bound
    /// to a `String`, or to an `AttributedString` under
    /// `TUI_EDITOR_TIMING_ATTRIBUTED=1`.
    @Test("Each kind of edit in the middle", arguments: documents)
    func editsOfEachKind(spec: String) throws {
        let environment = ProcessInfo.processInfo.environment
        guard let count = environment["TUI_EDITOR_TIMING_KEYS"].map({ max(1, Int($0) ?? 5) }) else { return }
        let plain = try Self.text(spec)
        let middle = plain.utf8.count / 2
        let app: TestApp
        let kind: String
        if environment["TUI_EDITOR_TIMING_ATTRIBUTED"] == "1" {
            let document = TimedAttributedDocument(text: AttributedString(plain))
            let characters = document.text.characters
            // The documents timed are ASCII: a byte is a character.
            let index = characters.index(characters.startIndex, offsetBy: middle)
            document.selection = AttributedTextSelection(insertionPoint: index)
            let text = Binding(get: { document.text }, set: { document.text = $0 })
            let selection = Binding(get: { document.selection }, set: { document.selection = $0 })
            app = TestApp(width: 100, height: 40) { TextEditor(text: text, selection: selection) }
            kind = "AttributedString"
        } else {
            let document = TimedDocument(text: plain)
            let utf8 = document.text.utf8
            document.selection = TextSelection(insertionPoint: utf8.index(utf8.startIndex, offsetBy: middle))
            let text = Binding(get: { document.text }, set: { document.text = $0 })
            let selection = Binding(get: { document.selection }, set: { document.selection = $0 })
            app = TestApp(width: 100, height: 40) { TextEditor(text: text, selection: selection) }
            kind = "String"
        }
        Self.report("EDITOR-TIMING \(spec): \(plain.utf8.count) bytes, a \(kind), \(count) of each edit")
        _ = app.screen
        app.advance(by: .seconds(5))
        Self.timeEdits(count, in: app, label: "\(spec) MB, \(kind)")
    }

    /// Presses each kind of edit `count` times in `app`, and reports the
    /// fastest and the median of each.
    static func timeEdits(_ count: Int, in app: TestApp, label: String) {
        let pasted = String(repeating: "Pasted words, a line of them.\n", count: 34)
        let kinds: [(String, KeyEvent)] = [
            ("a character", KeyEvent(key: .character("x"))),
            ("Backspace", KeyEvent(key: .backspace)),
            ("Delete", KeyEvent(key: .delete)),
            ("Return", KeyEvent(key: .enter)),
            ("a paste of \(pasted.utf8.count) bytes", KeyEvent(key: .paste(pasted))),
            // Each paste above is a step: so many undos, then as many redos.
            ("undo", KeyEvent(key: .character("z"), ctrl: true)),
            ("redo", KeyEvent(key: .character("Z"), ctrl: true, shift: true)),
        ]
        let clock = ContinuousClock()
        let style = Duration.UnitsFormatStyle.units(allowed: [.milliseconds], fractionalPart: .show(length: 2))
        for (name, event) in kinds {
            var times: [Duration] = []
            for _ in 0..<count {
                let start = clock.now
                app.press(event)
                times.append(clock.now - start)
            }
            times.sort()
            report(
                "EDITOR-TIMING \(label), \(name): fastest \(times[0].formatted(style)), "
                    + "median \(times[times.count / 2].formatted(style))")
        }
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
