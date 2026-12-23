//  🖥️ TUI — A Terminal UI framework for Swift
//  TextUndoHistory+AppWrite.swift
//
//  A text control's undo history through an edit the app made to its text:
//  the owner's model, ruling EDITOR-UNDO, 2026-12-06 (deviation T18).
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIFoundation

extension TextUndoHistory where Caret == Int {
    // The owner's ruling EDITOR-UNDO, 2026-12-06; deviation T18 in
    // `Documentation/SwiftUI parity/Deliberate deviations from SwiftUI.md`.
    /// Follows the edit the app has made to the text since the control last
    /// wrote it, if it has.
    ///
    /// Undo steps back through time: it never brings back a text that never
    /// was, and never ends the app. So the app's write is one of four things:
    ///
    /// 1. **Made in the update of the person's edit** — drawn in the pass that
    ///    first drew the control's own write, as an `onChange` that
    ///    upper-cases or checks what was typed is — with no step of the app's
    ///    own: folded into the person's step, whose undo gives back the text
    ///    before the key. A run of typing goes on through it.
    /// 2. **Any other write** — a document loaded, a sync, an append, a
    ///    reformat — is a barrier: the history forgets every step, undo and
    ///    redo, so an undo stops at it.
    /// 3. **Made in the update of the person's edit, with a step the app
    ///    registered with `\.undoManager`** (an autocorrection's): its own step
    ///    in the one timeline the app's undo manager keeps. The history keeps
    ///    an entry for it (``Entry/isAppStep``), whose step is the app's: undone
    ///    there, the text goes back to the one the person's step left, and the
    ///    next undo goes on into the person's steps; redone, it comes back. A
    ///    later write that takes the text one such step back or forward is that
    ///    step's undo or redo (``followAppStep(to:)``).
    /// 4. **Made under `Transaction.preservesTextUndo`**: the person's steps
    ///    are kept, each moved by the bytes the edit put in or took away before
    ///    it; one whose text the edit reached goes, with every one before it
    ///    (``carryUndo(through:leaving:)``). Only a plain text's steps can be moved: an
    ///    `AttributedString`'s, kept whole, take the barrier.
    ///
    /// - Parameters:
    ///   - current: The bound text now.
    ///   - pass: The render pass drawing `current` (`StateStorage.currentPass`),
    ///     or `nil` where the control is not drawing: what tells a write in the
    ///     update of the person's edit from a later one.
    ///   - preserving: Whether the frame drawing `current` was made under
    ///     `Transaction.preservesTextUndo`.
    ///   - manager: The app's undo manager, asked whether the app registered a
    ///     step since the person's.
    ///   - caret: The control's caret, after it followed the edit: where a run
    ///     of typing goes on from. Read only for a folded write.
    /// - Returns: Whether the history let go of any step, whose mark is then
    ///   to be taken out of the app's undo manager (``takeDroppedMarks()``).
    @MainActor
    @discardableResult
    mutating func followAppWrite(
        to current: Text, drawnInPass pass: UInt32? = nil, preserving: Bool = false,
        in manager: UndoManager? = nil, caret: @autoclosure () -> Int = 0
    ) -> Bool {
        guard let written else { return false }
        let pass = pass == 0 ? nil : pass
        guard !Text.sameContent(written, current) else {
            if writtenPass == nil { writtenPass = pass }
            return false
        }
        let dropping = dropped.count
        if followAppStep(to: current) {
            self.written = current
            writtenPass = pass
            return false
        }
        let answering = pass != nil && (writtenPass == nil || writtenPass == pass)
        let run = typingRun.flatMap { Text.sameContent($0.text, written) ? $0 : nil }
        typingRun = nil
        self.written = current
        writtenPass = pass
        if answering, let last = states.indices.last, !states[last].isAppStep {
            if let manager, !TextUndoBridge.isNewestStep(states[last].mark, on: manager) {
                noteAppStep(over: written, caret: caret())
            } else {
                fold(current, into: last, leaving: written, run: run, caret: caret)
            }
        } else if preserving, let edit = written.byteEdit(to: current) {
            carryRedo(through: edit)
            carryUndo(through: edit, leaving: written)
        } else {
            forget()
            // The barrier: nothing before it to undo, and the text it left is
            // the one the next of the control's own writes is told from.
            self.written = current
            writtenPass = pass
        }
        return dropped.count != dropping
    }

    /// Case 1: takes the app's write into the newest step, the person's, which
    /// left `written`. Its undo gives back the text before it whole, whatever
    /// the app made of what it left; a step the app took all the way back is
    /// nothing to undo, and goes.
    ///
    /// Where what it left was an undo's text, the steps undone go too: each
    /// redoes an edit of the text the app has now written over, and made in
    /// the app's would make a text that never was.
    private mutating func fold(
        _ current: Text, into last: Int, leaving written: Text,
        run: (text: Text, caret: Int, mark: TextUndoMark?)?, caret: () -> Int
    ) {
        guard let before = text(before: last, leaving: written) else {
            forget()
            return
        }
        dropped += redoStates.map(\.mark)
        redoStates.removeAll()
        if Text.sameContent(before, current) {
            dropped.append(states.removeLast().mark)
            return
        }
        states[last].kept = .text(before)
        if let run, let mark = run.mark, mark === states[last].mark {
            typingRun = (current, caret(), mark)
        }
    }

    /// Case 3: the app's write over `written`, the text the person's step
    /// left, is a step of the app's: kept as an entry of its own above the
    /// person's, which now shows where it ended.
    private mutating func noteAppStep(over written: Text, caret: Int) {
        let last = states.count - 1
        if case .text(let before) = states[last].kept {
            states[last].kept = .edit(Text.UndoEdit(from: before, to: written))
        }
        dropped += redoStates.map(\.mark)
        redoStates.removeAll()
        // Its mark is in no undo manager: the app's step is its own.
        states.append(Entry(kept: .text(written), caret: caret, mark: TextUndoMark(), isAppStep: true))
        if states.count > limit { dropped.append(states.removeFirst().mark) }
    }

    /// Whether `current` is the text one of the app's own steps (case 3) gives
    /// back undone or redone: the newest state's undo, or the next redo's,
    /// from the text the control last wrote. If it is, that step moves to redo
    /// or back.
    private mutating func followAppStep(to current: Text) -> Bool {
        guard let written else { return false }
        if let last = states.indices.last, states[last].isAppStep,
            let before = text(before: last, leaving: written), Text.sameContent(before, current)
        {
            typingRun = nil
            let entry = states.removeLast()
            redoStates.append(
                Entry(kept: .edit(Text.UndoEdit(from: before, to: written)), caret: entry.caret, mark: entry.mark, isAppStep: true))
            return true
        }
        if let next = redoStates.last, next.isAppStep, case .edit(let edit) = next.kept,
            let after = edit.applied(written), Text.sameContent(after, current)
        {
            typingRun = nil
            redoStates.removeLast()
            states.append(next)
            return true
        }
        return false
    }

    /// The text before the state at `index`, given `leaving`, the text its
    /// step left; `nil` for a text it did not leave.
    private func text(before index: Int, leaving: Text) -> Text? {
        switch states[index].kept {
        case .text(let text): text
        case .edit(let edit): edit.reverted(leaving)
        }
    }
}

// MARK: - Case 4: the steps moved through the app's edit

extension TextUndoHistory where Caret == Int {
    /// Carries the undo states through `appEdit`, made to `written`, the text
    /// the newest step left, newest first, until one's text was reached: that
    /// state goes, and every older one with it.
    private mutating func carryUndo(through appEdit: TextEdit, leaving written: Text) {
        var edit: TextEdit? = appEdit
        var index = states.count - 1
        while index >= 0, let app = edit {
            edit = carryState(at: index, through: app, leaving: written)
            if edit == nil { dropStates(through: index) }
            index -= 1
        }
    }

    /// Carries the state at `index` through `app`, made to the text its step
    /// left (`written` for the newest), and answers the edit as made to its
    /// own text; `nil` where the edit reached its text, or it is not a plain
    /// text's.
    private mutating func carryState(at index: Int, through app: TextEdit, leaving written: Text) -> TextEdit? {
        // The step from this state's text to the next one's; for the newest,
        // kept whole, that text too.
        let step: TextEdit
        var whole: Text?
        switch states[index].kept {
        case .text(let text):
            guard let plain = text.byteEdit(to: written) else { return nil }
            (step, whole) = (plain, text)
        case .edit(let kept):
            guard let plain = kept.plainEdit else { return nil }
            step = plain
        }
        // The undo of the step, and the app's edit, are two edits of the same
        // text: each moved past the other.
        guard case .moved(let undo, let past) = step.reversed.rebased(over: app) else { return nil }
        if let whole {
            guard let carried = whole.applying(past) else { return nil }
            states[index].kept = .text(carried)
        } else {
            states[index].kept = .edit(Text.UndoEdit(plainEdit: undo.reversed))
        }
        states[index].caret = past.carried(states[index].caret)
        return past
    }

    /// Carries the redo states through `appEdit`, made to the text the next
    /// redo is made to, nearest first, until one's text was reached: that one
    /// goes, and every one after it.
    private mutating func carryRedo(through appEdit: TextEdit) {
        var edit: TextEdit? = appEdit
        var index = redoStates.count - 1
        while index >= 0, let app = edit {
            if case .edit(let kept) = redoStates[index].kept, let redo = kept.plainEdit,
                case .moved(let carried, let past) = redo.rebased(over: app)
            {
                redoStates[index].kept = .edit(Text.UndoEdit(plainEdit: carried))
                redoStates[index].caret = past.carried(redoStates[index].caret)
                edit = past
            } else {
                dropRedoStates(through: index)
                edit = nil
            }
            index -= 1
        }
    }
}

extension TextEdit {
    /// What two edits of one text become when each is made after the other
    /// (``rebased(over:)``).
    enum Rebased: Equatable {
        /// Apart: this edit as made after the other, and the other as made
        /// after this one.
        case moved(TextEdit, past: TextEdit)
        /// Each reaches into the bytes the other changes.
        case conflicting
    }

    /// This edit, made to the text `other` was made to too, as made after
    /// `other`, and `other` as made after this one.
    ///
    /// Apart where one ends at or before the other starts: an insertion at the
    /// start of what this one takes away is before it, one where it ends,
    /// after it, as are two insertions at one place.
    func rebased(over other: TextEdit) -> Rebased {
        let end = offset + removed.count
        if other.offset >= end {
            let shifted = other.offset - removed.count + inserted.count
            return .moved(self, past: TextEdit(offset: shifted, removed: other.removed, inserted: other.inserted))
        }
        if other.offset + other.removed.count <= offset {
            let shifted = offset + other.inserted.count - other.removed.count
            return .moved(TextEdit(offset: shifted, removed: removed, inserted: inserted), past: other)
        }
        return .conflicting
    }

    /// `caret`, a byte of the text this edit was made to, in the text it
    /// leaves: moved where the edit is wholly before it (an insertion at it
    /// included), left where the edit is after it, and at the end of what the
    /// edit put in where the edit reached it, as ``AppTextEdit`` moves a
    /// control's caret.
    func carried(_ caret: Int) -> Int {
        if offset + removed.count <= caret { return caret + inserted.count - removed.count }
        if offset > caret { return caret }
        return offset + inserted.count
    }
}
