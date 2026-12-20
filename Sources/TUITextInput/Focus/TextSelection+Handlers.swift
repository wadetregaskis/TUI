//  🖥️ TUI — A Terminal UI framework for Swift
//  TextSelection+Handlers.swift
//
//  A text field's and a text editor's caret and selection exchanged with the
//  app's `TextSelection` binding: the app's writes move the caret, and the
//  caret's moves are written back.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

extension TextFieldHandler {
    /// The caret and selection as character offsets: the selected range, or
    /// the empty range at the caret.
    var selectionOffsets: Range<Int> {
        selectionRange ?? cursorPosition..<cursorPosition
    }

    /// Adopts a selection the app wrote, if it changed since the last exchange.
    /// Called at render, before the field draws.
    func adoptSelectionFromApp() {
        guard let channel = selectionChannel, let wanted = channel.read(WalkedCharacterOffsets(), text.wrappedValue),
            wanted != exchangedSelection
        else { return }
        let count = text.wrappedValue.count
        let lower = min(max(0, wanted.lowerBound), count)
        let upper = min(max(lower, wanted.upperBound), count)
        block = nil
        selectionAnchor = lower == upper ? nil : lower
        cursorPosition = upper
        // As the macOS text system leans a selection set from outside it.
        caretLean = .upstream
        exchangedSelection = lower..<upper
    }

    /// Writes the caret and selection to the app, if they moved since the last
    /// exchange. Called after every key and pointer event.
    func publishSelection() {
        followAppEdit()
        guard let channel = selectionChannel else { return }
        let current = selectionOffsets
        guard current != exchangedSelection else { return }
        exchangedSelection = current
        channel.write(current, text.wrappedValue, selectionAffinity, WalkedCharacterOffsets())
    }
}

extension TextEditorHandler {
    /// The caret and selection as offsets in the units the app's binding
    /// counts in: characters, found from where the layout's lines start
    /// (``EditorLayout/characterOffset(of:)``), for a `String`'s; UTF-8
    /// bytes, found from the buffer's tree, for a ``TextBuffer``'s.
    var selectionOffsets: Range<Int> {
        let layout = layout()
        let offset: (TextEditorPosition) -> Int =
            layout.storage.isBuffer ? { layout.utf8Offset(of: $0) } : { layout.characterOffset(of: $0) }
        let caret = offset(TextEditorPosition(line: cursorLine, column: cursorColumn))
        guard let anchor = selectionAnchor.map(offset) else { return caret..<caret }
        return min(anchor, caret)..<max(anchor, caret)
    }

    /// Whether the app has a selection binding, which the editor's caret and
    /// selection are exchanged with.
    var hasSelectionChannel: Bool { selectionChannel != nil || bufferSelection != nil }

    /// The app's selection, read in `layout`'s text in the binding's units
    /// (``selectionOffsets``), or `nil` where it holds none or has no binding.
    func appSelection(in layout: EditorLayout) -> Range<Int>? {
        if case .buffer(let buffer) = layout.storage { return bufferSelection?.wrappedValue.utf8Range(in: buffer) }
        return selectionChannel?.read(layout, layout.text)
    }

    /// Adopts a selection the app wrote, if it changed since the last exchange.
    func adoptSelectionFromApp() {
        let layout = layout()
        guard let wanted = appSelection(in: layout), wanted != exchangedSelection else { return }
        let (lower, caret) =
            layout.storage.isBuffer
            ? (layout.positions(ofUTF8: [wanted.lowerBound])[0], layout.positions(ofUTF8: [wanted.upperBound])[0])
            : (layout.position(ofCharacter: wanted.lowerBound), layout.position(ofCharacter: wanted.upperBound))
        selectionAnchor = wanted.isEmpty ? nil : lower
        cursorLine = caret.line
        cursorColumn = caret.column
        syncDesiredColumn(EditedLines(layout.lines))
        // As the macOS text system leans a selection set from outside it.
        caretLean = .upstream
        exchangedSelection = wanted
    }

    /// Writes the caret and selection to the app, if they moved since the last
    /// exchange.
    func publishSelection() {
        if !refusedWrite { followAppEdit() }
        guard hasSelectionChannel else { return }
        let current = selectionOffsets
        guard current != exchangedSelection else { return }
        exchangedSelection = current
        let layout = layout()
        if case .buffer(let buffer) = layout.storage {
            guard let bufferSelection else { return }
            var chosen = TextBufferSelection(range: buffer.index(atUTF8Offset: current.lowerBound)..<buffer.index(atUTF8Offset: current.upperBound))
            // The lean the editor's keys leave, as an attributed editor reports it.
            chosen.lean = selectionAffinity == .automatic ? caretLean : selectionAffinity
            if bufferSelection.wrappedValue != chosen { bufferSelection.wrappedValue = chosen }
        } else {
            selectionChannel?.write(current, layout.text, selectionAffinity, layout)
        }
    }
}
