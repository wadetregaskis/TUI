//  🖥️ TUI — A Terminal UI framework for Swift
//  EditorLayoutTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUITextInput

@MainActor
@Suite("Editor layout: the document split once per text")
struct EditorLayoutTests {
    final class Box: @unchecked Sendable {
        var value: String
        init(_ value: String) { self.value = value }
    }

    @Test("Lines, an empty text, and a trailing newline")
    func lines() {
        #expect(Array(EditorLayout(text: "a\nbc").lines) == [["a"], ["b", "c"]] as [TextCharacters])
        #expect(EditorLayout(text: "").lines == [[]])
        #expect(Array(EditorLayout(text: "a\n").lines) == [["a"], []] as [TextCharacters])
    }

    @Test("CRLF and lone CR split into lines correctly and preserve line separator")
    func crlfAndLoneCR() {
        let crlf = EditorLayout(text: "line1\r\nline2\r\n")
        #expect(Array(crlf.lines) == [["l", "i", "n", "e", "1"], ["l", "i", "n", "e", "2"], []] as [TextCharacters])
        #expect(crlf.lineEnding == "\r\n")

        let cr = EditorLayout(text: "alpha\rbeta")
        #expect(Array(cr.lines) == [["a", "l", "p", "h", "a"], ["b", "e", "t", "a"]] as [TextCharacters])
        #expect(cr.lineEnding == "\r")
    }

    /// Texts whose lines a split on bytes could cut differently from a split
    /// on characters: every kind of break, mixed, at the ends and doubled;
    /// a combining mark after a break; empty lines; multi-byte characters
    /// either side of a break.
    nonisolated static let splitTexts = [
        "", "\n", "\r", "\r\n", "\n\n", "\r\r", "\r\n\r\n", "\n\r", "a", "a\n", "\na",
        "a\r\nb\rc\nd", "x\r\n\u{301}y", "\u{1F1EF}\u{1F1F5}\r\u{4E2D}\n", "e\u{301}\r\n\r\n\u{05E9}", "\t\r\n\t",
    ]

    @Test("The lines are the text split on its line-break characters, byte for byte", arguments: splitTexts)
    func linesAreTheCharacterSplit(_ text: String) {
        let split = text.split(omittingEmptySubsequences: false) { $0 == "\n" || $0 == "\r\n" || $0 == "\r" }
        let lines = EditorLayout(text: text).lines
        #expect(lines.map(\.string) == split.map(String.init))
        #expect(lines.map { Array($0) } == split.map { Array($0) })
    }

    @Test("Editing text with CRLF preserves the CRLF line endings")
    func editPreservesCRLF() {
        let box = Box("first\r\nsecond")
        let handler = TextEditorHandler(
            focusID: "e", text: Binding(get: { box.value }, set: { box.value = $0 }))
        #expect(handler.lineCount == 2)
        handler.moveCursor(toLine: 0, column: 5)
        handler.insert("!")
        #expect(box.value == "first!\r\nsecond")
    }

    @Test("An untouched document is laid out once")
    func reusedWhileUnchanged() {
        let box = Box("one\ntwo")
        let handler = TextEditorHandler(
            focusID: "e", text: Binding(get: { box.value }, set: { box.value = $0 }))
        let first = handler.layout()
        #expect(handler.layout() === first)
        box.value = "three"
        #expect(handler.layout() !== first)
        #expect(handler.readLines() == [["t", "h", "r", "e", "e"]])
    }

    /// The measure runs before the render hands the handler this frame's
    /// binding, so a measure that read the handler's binding sized the editor
    /// for the PREVIOUS document. A binding that is not a live reference — a
    /// `.constant`, `$notes[selected]` — holds what its frame was built with.
    @Test("The editor is measured for the text its binding holds now, not the text it last drew")
    func measuresTheCurrentText() {
        for wraps in [true, false] {
            let tui = TUIContext()
            var environment = EnvironmentValues()
            environment.focusManager = FocusManager()
            environment.applyRuntimeServices(from: tui)
            let context = RenderContext(
                availableWidth: 30, availableHeight: 12, environment: environment, tuiContext: tui)
            func pass<T>(_ body: () -> T) -> T {
                tui.stateStorage.beginRenderPass()
                tui.renderCache.beginRenderPass()
                defer { tui.stateStorage.endRenderPass() }
                return body()
            }
            func editor(_ text: String) -> some View {
                TextEditor(text: .constant(text)).textEditorWrapsLines(wraps)
            }
            // The first frame makes the handler, holding the one-line text.
            _ = pass { renderToBuffer(editor("a"), context: context) }
            let size = pass {
                measureChild(
                    editor("1\n2\n3\n4\n5\n6"), proposal: ProposedViewSize(width: 30, height: nil), context: context)
            }
            #expect(size.height == 6, "wrapping: \(wraps)")
        }
    }

    /// A self-built frame loop, for the tests that measure between frames.
    struct Frames {
        let tui = TUIContext()
        let focus = FocusManager()
        let context: RenderContext

        init(width: Int, height: Int) {
            var environment = EnvironmentValues()
            environment.focusManager = focus
            environment.applyRuntimeServices(from: tui)
            context = RenderContext(
                availableWidth: width, availableHeight: height, environment: environment, tuiContext: tui)
        }

        func pass<T>(_ body: () -> T) -> T {
            tui.stateStorage.beginRenderPass()
            tui.renderCache.beginRenderPass()
            focus.beginRenderPass()
            defer {
                focus.endRenderPass()
                tui.stateStorage.endRenderPass()
            }
            return body()
        }

        var handler: TextEditorHandler? { focus.currentFocused as? TextEditorHandler }
    }

    nonisolated static let longDocument = Array(repeating: "aaaa bbbb cccc dddd eeee ffff gggg", count: 30)
        .joined(separator: "\n")

    struct Beside: View {
        let text: Box
        var body: some View {
            HStack(spacing: 1) {
                Text("1\n2\n3")
                TextEditor(text: Binding(get: { text.value }, set: { text.value = $0 }))
            }
        }
    }

    /// Three lines of 100 characters: fewer lines than the view has rows,
    /// more rows than that once wrapped.
    nonisolated static let wideDocument = Array(repeating: String(repeating: "abcd ", count: 20), count: 3)
        .joined(separator: "\n")

    /// An editor wraps its document at the width it is given and, once its
    /// rows overflow the view, a cell narrower for its scroll bar: two widths
    /// a frame, and one kept meant the whole document wrapped twice on every
    /// idle frame. A document with more lines than the view has rows
    /// overflows at any width, and is wrapped at the narrower one alone: kept
    /// at both, a 10 MB text of 30-byte lines held 168 bytes a line more, of
    /// 889 (measured 2026-11-22).
    @Test(
        "An editor laid out at several widths a frame wraps its document once for each, not every frame",
        arguments: [(longDocument, 1...1), (wideDocument, 2...8)])
    func idleFramesWrapNothing(document: String, widths: ClosedRange<Int>) throws {
        let frames = Frames(width: 30, height: 6)
        let page = Beside(text: Box(document))
        for _ in 0..<2 { _ = frames.pass { renderToBuffer(page, context: frames.context) } }
        let layout = try #require(frames.handler).layout()
        let made = layout.wrapsMade
        for _ in 0..<3 { _ = frames.pass { renderToBuffer(page, context: frames.context) } }
        #expect(layout.wrapsMade == made)
        #expect(widths.contains(layout.wrappings.count), "the widths a frame asks for are kept, and no others")
    }

    @Test("A width no frame asks for any more is forgotten")
    func staleWidthsGo() throws {
        let layout = EditorLayout(text: Self.longDocument)
        _ = layout.wrapped(width: 10, tabWidth: .periodic(4))
        _ = layout.wrapped(width: 12, tabWidth: .periodic(4))
        layout.endFrame()
        _ = layout.wrapped(width: 12, tabWidth: .periodic(4))
        layout.endFrame()
        #expect(layout.wrappings.map(\.rows.width) == [12])
        #expect(layout.wrapsMade == 2)
    }

    /// Asked its ideal width, a filling view answers 0, as SwiftUI's editor's
    /// does; wrapping at one cell to answer it laid out a row per character
    /// and pushed a drawn width out of the cache.
    @Test("Asked its ideal width, a wrapping editor wraps nothing")
    func idealWidthAskWrapsNothing() throws {
        let frames = Frames(width: 20, height: 6)
        let editor = TextEditor(text: .constant(Self.longDocument))
        _ = frames.pass { renderToBuffer(editor, context: frames.context) }
        let layout = try #require(frames.handler).layout()
        let made = layout.wrapsMade
        let size = frames.pass {
            measureChild(editor, proposal: .unspecified, context: frames.context.askingIdealWidth())
        }
        #expect(size.width == 0)
        #expect(layout.wrapsMade == made)
    }

    /// The keys between frames move by rows at the width the editor drew, so a
    /// measure that renders — at a probe's width — must not change it.
    @Test("A measuring render leaves the width the keys move by alone")
    func measureLeavesTheWrapWidth() throws {
        let frames = Frames(width: 20, height: 6)
        let editor = TextEditor(text: .constant(Self.longDocument))
        _ = frames.pass { renderToBuffer(editor, context: frames.context) }
        let handler = try #require(frames.handler)
        let drawn = handler.wrapWidth
        var probe = frames.context.withAvailableSize(width: 9, height: 6)
        probe.isMeasuring = true
        _ = frames.pass { renderToBuffer(editor, context: probe) }
        #expect(handler.wrapWidth == drawn)
    }

    /// Page Down steps by the height the editor drew, so a measure that
    /// renders — at a probe's height — must not change it either.
    @Test("A measuring render leaves the height Page Down steps by alone")
    func measureLeavesTheViewportHeight() throws {
        let frames = Frames(width: 20, height: 20)
        let document = (0..<60).map { "line \($0)" }.joined(separator: "\n")
        let editor = TextEditor(text: .constant(document))
        _ = frames.pass { renderToBuffer(editor, context: frames.context) }
        let handler = try #require(frames.handler)
        var probe = frames.context.withAvailableSize(width: 20, height: 3)
        probe.isMeasuring = true
        _ = frames.pass { renderToBuffer(editor, context: probe) }
        #expect(handler.handleKeyEvent(KeyEvent(key: .pageDown)))
        #expect(handler.cursorLine == 19)
    }

    /// A vertical field's Up and Down move by rows at the width it drew; a
    /// measure that renders at a probe's width must leave that alone.
    @Test("A measuring render leaves the width a vertical field's keys move by alone")
    func measureLeavesTheVerticalFieldsWrapWidth() throws {
        let frames = Frames(width: 20, height: 6)
        let field = TextField("", text: .constant("aaaa bbbb cccc dddd eeee ffff"), axis: .vertical)
        _ = frames.pass { renderToBuffer(field, context: frames.context) }
        let handler = try #require(frames.focus.currentFocused as? TextFieldHandler)
        let drawn = try #require(handler.wrapWidth)
        var probe = frames.context.withAvailableSize(width: 9, height: 6)
        probe.isMeasuring = true
        _ = frames.pass { renderToBuffer(field, context: probe) }
        #expect(handler.wrapWidth == drawn)
    }

    @Test("An edit hands its lines over with its text")
    func editKeepsItsLines() {
        let box = Box("ab\ncd")
        let handler = TextEditorHandler(
            focusID: "e", text: Binding(get: { box.value }, set: { box.value = $0 }))
        _ = handler.handleKeyEvent(KeyEvent(key: .end))
        _ = handler.handleKeyEvent(KeyEvent(key: .character("e")))
        let layout = handler.layout()
        #expect(layout.text == "ab\ncde")
        #expect(Array(layout.lines) == [["a", "b"], ["c", "d", "e"]] as [TextCharacters])
        #expect(handler.layout() === layout)
    }

    @Test("A binding that keeps something else is laid out from what it keeps")
    func transformingBinding() {
        let box = Box("ab")
        let handler = TextEditorHandler(
            focusID: "e", text: Binding(get: { box.value }, set: { box.value = $0.uppercased() }))
        _ = handler.handleKeyEvent(KeyEvent(key: .end))
        _ = handler.handleKeyEvent(KeyEvent(key: .character("c")))
        #expect(handler.readLines() == [["A", "B", "C"]])
    }

    @Test("Equal text in distinct storage reuses the layout and adopts the new buffer address")
    func equalTextInNewStorageAdoptsAddress() {
        var first = String(repeating: "a", count: 64)
        first.makeContiguousUTF8()
        var second = String(repeating: "a", count: 63) + "a"
        second.makeContiguousUTF8()

        let box = Box(first)
        let handler = TextEditorHandler(
            focusID: "e", text: Binding(get: { box.value }, set: { box.value = $0 }))
        let initial = handler.layout()
        let firstAddress = unsafe initial.storage.withContiguousBytes { UInt(bitPattern: $0.baseAddress) }

        box.value = second
        let reused = handler.layout()
        #expect(reused === initial)
        let adoptedAddress = unsafe reused.storage.withContiguousBytes { UInt(bitPattern: $0.baseAddress) }
        let secondAddress = second.utf8.withContiguousStorageIfAvailable { UInt(bitPattern: $0.baseAddress) }
        #expect(adoptedAddress == secondAddress)
        #expect(adoptedAddress != firstAddress)
    }

    // Only Apple platforms bridge an `NSString` to a `String` without copying it.
    #if canImport(ObjectiveC)
        /// `text` as a `String` that is an `NSString` still, an object of its own.
        private static func bridged(_ text: String) -> String {
            let string = NSMutableString(string: text).copy() as? NSString
            return string.map { $0 as String } ?? text
        }

        private static func address(of storage: EditorStorage) -> UInt? {
            unsafe storage.withContiguousBytes { UInt(bitPattern: $0.baseAddress) }
        }

        @Test("A text that is an NSString still is copied once, and the copy read while the binding holds that text")
        func bridgedTextIsCopiedOnce() throws {
            let native = String(repeating: "un café, naïvement\n", count: 100)
            let box = Box(Self.bridged(native))
            #expect(!EditorStorage.string(box.value).isContiguous, "precondition: the string is not native")
            let handler = TextEditorHandler(
                focusID: "e", text: Binding(get: { box.value }, set: { box.value = $0 }))
            let initial = handler.layout()
            let address = try #require(Self.address(of: initial.storage), "the layout kept the bridged string for its bytes")
            #expect(initial.lines[99].string == "un café, naïvement")
            #expect(Self.address(of: handler.boundText) == address)
            #expect(Self.address(of: handler.selectionText) == address)

            // The same text in an `NSString` of its own, as each read of `UserDefaults` may give.
            box.value = Self.bridged(native)
            #expect(Self.address(of: handler.boundText) == address)
            #expect(handler.layout() === initial)
            #expect(Self.address(of: handler.layout().storage) == address)
        }

        @Test("Another text, a canonically equal one among them, is read afresh; so is a native one")
        func anotherBridgedText() {
            let box = Box(Self.bridged("un caf\u{E9}\nnoir"))
            let handler = TextEditorHandler(
                focusID: "e", text: Binding(get: { box.value }, set: { box.value = $0 }))
            for text in ["un cafe\u{301}\nnoir", "un caf\u{E9}\nnoir", "", "un thé", "un caf\u{E9}\nnoir\u{0}"] {
                for value in [Self.bridged(text), text] {
                    box.value = value
                    #expect(Array(handler.boundText.string.utf8) == Array(text.utf8))
                    #expect(Array(handler.layout().text.utf8) == Array(text.utf8))
                    #expect(handler.layout().lines == EditorLayout(text: text).lines)
                }
            }
        }

        @Test("Keys edit a text that is an NSString still as they edit a native one")
        func keysOverBridgedText() {
            let text = "un café\r\nnaïf 語\r\n"
            let keys: [KeyEvent] = [
                KeyEvent(key: .down), KeyEvent(key: .end), KeyEvent(key: .character("é")), KeyEvent(key: .backspace),
                KeyEvent(key: .backspace), KeyEvent(key: .enter), KeyEvent(key: .character("z"), ctrl: true),
            ]
            let boxes = [Box(Self.bridged(text)), Box(text)]
            let handlers = boxes.map { box in
                TextEditorHandler(focusID: "e", text: Binding(get: { box.value }, set: { box.value = $0 }))
            }
            for key in keys {
                for handler in handlers { _ = handler.handleKeyEvent(key) }
                #expect(Array(boxes[0].value.utf8) == Array(boxes[1].value.utf8), "\(key)")
                #expect(handlers[0].cursor == handlers[1].cursor, "\(key)")
            }
        }
    #endif
}
