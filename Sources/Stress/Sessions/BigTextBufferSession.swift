//  🖥️ TUI — A Terminal UI framework for Swift
//  BigTextBufferSession.swift
//
//  `bigtext` and `bigtext-undo` over a `TextBuffer` (TEXT-BINDING-1 (c),
//  stage 4): the same document and the same keys, edited by a TextEditor
//  bound to a buffer, whose key should cost the same at any size.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import TUI
@_spi(TextBuffer) import TUITextInput

// MARK: - The document

/// The buffer the editor edits, and the caret the session puts in it.
@Observable
@MainActor
final class BigTextBufferDocument {
    var text: TextBuffer
    var selection = TextBufferSelection()

    init(text: String) {
        self.text = TextBuffer(text)
    }

    /// Puts the caret at the `offset`th byte, as the app does.
    func placeCaret(at offset: Int) {
        selection = TextBufferSelection(insertionPoint: text.index(atUTF8Offset: offset))
    }
}

// MARK: - The page

/// `bigtext`'s page over the buffer: a status line saying how long the text
/// is, over a `TextEditor` of it, which holds the focus.
struct BigTextBufferPage: View {
    let document: BigTextBufferDocument

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: "\(document.text.utf8Count) bytes")
            TextEditor(
                text: Binding(get: { document.text }, set: { document.text = $0 }),
                selection: Binding(get: { document.selection }, set: { document.selection = $0 }))
        }
    }
}

// MARK: - The sessions

/// `bigtext`'s keys (``BigTextScript``) in its document, held in a buffer.
@MainActor
final class BigTextBufferSession: StressSession {
    private let document: BigTextBufferDocument
    private var script: BigTextScript

    init(config: StressConfig) {
        document = BigTextBufferDocument(text: BigTextSession.documentText(config))
        script = BigTextScript(seed: config.seed, bytes: document.text.utf8Count)
    }

    var page: BigTextBufferPage { BigTextBufferPage(document: document) }

    func step(_ index: Int) -> SessionStep {
        script.step(index, bytes: document.text.utf8Count) { document.placeCaret(at: $0) }
    }

    /// The status line says the length the keys left, and so does the model.
    func check(_ screen: [String], after index: Int) -> String? {
        script.check(screen, bytes: document.text.utf8Count)
    }

    static let descriptor = SessionDescriptor(
        id: "bigtext-buffer",
        summary: "bigtext's typing into its 3.2 MB of JSON, held in a TextBuffer",
        exercises: "a key's edit of a buffer: the chunk spliced, the buffer written back sharing the rest, "
            + "and the layout brought up to date, against the size of the document",
        make: { config, width, height, cold in
            DrivenSession(BigTextBufferSession(config: config), width: width, height: height, cold: cold)
        })
}

/// `bigtext-undo`'s keys (``BigTextUndoScript``) in its document, held in a
/// buffer.
@MainActor
final class BigTextBufferUndoSession: StressSession {
    private let document: BigTextBufferDocument
    private var script: BigTextUndoScript

    init(config: StressConfig) {
        document = BigTextBufferDocument(text: BigTextSession.documentText(config))
        script = BigTextUndoScript(seed: config.seed, bytes: document.text.utf8Count)
    }

    var page: BigTextBufferPage { BigTextBufferPage(document: document) }

    func step(_ index: Int) -> SessionStep {
        script.step(index, bytes: document.text.utf8Count) { document.placeCaret(at: $0) }
    }

    /// The model's text and the status line say the length the keys left.
    func check(_ screen: [String], after index: Int) -> String? {
        script.check(screen, bytes: document.text.utf8Count)
    }

    static let descriptor = SessionDescriptor(
        id: "bigtext-buffer-undo",
        summary: "bigtext-undo's runs undone and redone in a TextBuffer of 3.2 MB",
        exercises: "an undo and a redo of a buffer: the step's byte edit applied to the buffer, "
            + "which shares the rest, against the size of the document",
        make: { config, width, height, cold in
            DrivenSession(BigTextBufferUndoSession(config: config), width: width, height: height, cold: cold)
        })
}
