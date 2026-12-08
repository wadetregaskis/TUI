//  🖥️ TUI — A Terminal UI framework for Swift
//  Transaction+PreservesTextUndo.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

/// The key of ``Transaction/preservesTextUndo``.
private struct PreservesTextUndoKey: TransactionKey {
    static let defaultValue = false
}

extension Transaction {
    // The owner's ruling EDITOR-UNDO (2026-12-06); Deliberate deviations T18.
    /// Whether a text field or editor whose bound text this change writes
    /// keeps the person's undo steps, moved around the app's edit, instead of
    /// stopping undo at it.
    ///
    /// TUI's own: SwiftUI has no such property. Undo in a `TextField` or a
    /// `TextEditor` steps back through time, and never brings back a text that
    /// never was.
    /// The app's write to the bound text is one of four things:
    ///
    /// 1. Made in the update of the person's edit, as an `onChange` that
    ///    normalises or checks it is: folded into the person's step. Undo
    ///    gives back the text before the key.
    ///
    ///    ```swift
    ///    TextField("Code", text: $code)
    ///        .onChange(of: code) { _, new in code = new.uppercased() }
    ///    ```
    ///
    /// 2. Any other write — a document loaded, a sync, an append, a reformat —
    ///    is a barrier: undo stops at it, and the steps before it, and any
    ///    redo, cannot be reached.
    ///
    ///    ```swift
    ///    Button("Open") { notes.text = try load(file) }
    ///    ```
    ///
    /// 3. Made in the update of the person's edit with a step the app
    ///    registers itself with `\.undoManager`, as an autocorrection does: its
    ///    own step in the app's one undo history. Undo takes back just it,
    ///    leaving the person's typing; the next undo goes on into the person's
    ///    steps.
    ///
    ///    ```swift
    ///    .onChange(of: notes.text) { old, new in
    ///        guard new == old + " ", let fixed = autocorrected(new) else { return }
    ///        notes.set(fixed, undoManager: undoManager)  // registers its inverse
    ///    }
    ///    ```
    ///
    /// 4. Made under this property: the person's steps are kept, each moved
    ///    around the app's edit, as a merge from another device wants. A step
    ///    whose text the edit changed goes, with every one before it, so undo
    ///    never brings back text the app replaced. A text field's and a plain
    ///    `TextEditor`'s steps can be moved; an `AttributedString` editor's are
    ///    kept whole, and it takes this as a barrier.
    ///
    ///    ```swift
    ///    withTransaction(\.preservesTextUndo, true) {
    ///        notes.text = merged
    ///    }
    ///    ```
    ///
    /// A control reads it from the transaction its update is drawn under, so
    /// set on a subtree with `View.transaction(_:)` it keeps the steps through
    /// every write of the app's drawn there.
    public var preservesTextUndo: Bool {
        get { self[PreservesTextUndoKey.self] }
        set { self[PreservesTextUndoKey.self] = newValue }
    }
}
