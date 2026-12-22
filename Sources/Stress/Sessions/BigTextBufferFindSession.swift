//  🖥️ TUI — A Terminal UI framework for Swift
//  BigTextBufferFindSession.swift
//
//  A `TextBuffer`'s two edits that reach further than a key's (TEXT-BINDING-1
//  (c), stage 5): `bigtext-find` over a buffer, whose every match is brought
//  up to date with each key, and a kilobyte of lines pasted, undone and
//  pasted again.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUI
@_spi(TextBuffer) import TUITextInput

// MARK: - Typing with the bar up

/// ``BigTextBufferPage`` with its editor's find bar up from the first frame.
struct BigTextBufferFindPage: View {
    let document: BigTextBufferDocument

    var body: some View {
        BigTextBufferPage(document: document).findNavigator(isPresented: .constant(true))
    }
}

/// `bigtext-find`'s keys (``BigTextFindScript``) in its document, held in a
/// buffer: a key should cost the same however many matches there are.
@MainActor
final class BigTextBufferFindSession: StressSession {
    private let document: BigTextBufferDocument
    private var script: BigTextFindScript

    init(config: StressConfig) {
        document = BigTextBufferDocument(text: BigTextSession.documentText(config))
        script = BigTextFindScript(config: config, bytes: document.text.utf8Count)
    }

    var page: BigTextBufferFindPage { BigTextBufferFindPage(document: document) }

    func step(_ index: Int) -> SessionStep {
        script.step(index, bytes: document.text.utf8Count) { document.placeCaret(at: $0) }
    }

    /// `bigtext-find`'s check.
    func check(_ screen: [String], after index: Int) -> String? {
        script.check(screen, after: index, bytes: document.text.utf8Count)
    }

    static let descriptor = SessionDescriptor(
        id: "bigtext-buffer-find",
        summary: "bigtext-find's typing with the find bar up, over a TextBuffer of 3.2 MB",
        exercises: "a key in a buffer with every match tinted and counted: the lines it touched searched again, "
            + "the tree of matches changed where they lie, against how many matches there are",
        make: { config, width, height, cold in
            DrivenSession(BigTextBufferFindSession(config: config), width: width, height: height, cold: cold)
        },
        // Keys as a person types them, ten a second.
        stepNanos: 100_000_000)
}

// MARK: - Pasting

/// A kilobyte of `bigtext`'s records pasted into its document, held in a
/// buffer, at one place after another: undone, redone and typed after.
@MainActor
final class BigTextBufferPasteSession: StressSession {
    private let document: BigTextBufferDocument
    private var random: SessionRandom
    /// What is pasted: whole records' lines, about a kilobyte of them.
    private let pasted: String
    /// How long the text should be, in bytes, from the keys sent.
    private var expectedBytes: Int

    init(config: StressConfig) {
        document = BigTextBufferDocument(text: BigTextSession.documentText(config))
        random = SessionRandom(seed: config.seed)
        var lines = ""
        for record in BigTextSession.documentRecords(config, count: 40) where lines.utf8.count < 1_024 { lines += record.line + "\n" }
        pasted = lines
        expectedBytes = document.text.utf8Count
    }

    var page: BigTextBufferPage { BigTextBufferPage(document: document) }

    /// A cycle of six: the caret put somewhere in the middle half, the
    /// lines pasted there, a letter typed, both undone, and the paste redone.
    func step(_ index: Int) -> SessionStep {
        switch index % 6 {
        case 0:
            document.placeCaret(at: document.text.utf8Count / 4 + random.below(document.text.utf8Count / 2))
            return SessionStep(action: "jump")
        case 1:
            expectedBytes += pasted.utf8.count
            return SessionStep(action: "paste", keys: [KeyEvent(key: .paste(pasted))])
        case 2:
            expectedBytes += 1
            return SessionStep(action: "type", keys: [KeyEvent(key: .character("x"))])
        case 3:
            expectedBytes -= 1
            return SessionStep(action: "undo", keys: [KeyEvent(key: .character("z"), ctrl: true)])
        case 4:
            expectedBytes -= pasted.utf8.count
            return SessionStep(action: "undo-paste", keys: [KeyEvent(key: .character("z"), ctrl: true)])
        default:
            expectedBytes += pasted.utf8.count
            return SessionStep(action: "redo-paste", keys: [KeyEvent(key: .character("Z"), ctrl: true, shift: true)])
        }
    }

    /// The status line says the length the keys left, and so does the model.
    func check(_ screen: [String], after index: Int) -> String? {
        let bytes = document.text.utf8Count
        guard bytes == expectedBytes else { return "the text is \(bytes) bytes, not the \(expectedBytes) the keys left" }
        guard screen.first?.hasPrefix("\(bytes) bytes") == true else {
            return "the status line does not say \(bytes) bytes"
        }
        return nil
    }

    static let descriptor = SessionDescriptor(
        id: "bigtext-buffer-paste",
        summary: "a kilobyte of lines pasted into a TextBuffer of 3.2 MB, undone and redone",
        exercises: "a paste of a dozen lines into a buffer, and its undo and redo: the lines spliced in, laid out "
            + "and their rows put among the rest, against the size of the document",
        make: { config, width, height, cold in
            DrivenSession(BigTextBufferPasteSession(config: config), width: width, height: height, cold: cold)
        })
}
