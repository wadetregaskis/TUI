//  🖥️ TUI — A Terminal UI framework for Swift
//  TextUndoHistory.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIFoundation

// The owner's ruling EDITOR-UNDO, 2026-12-06: undo steps back through time.
// Typing runs measured with the INPUT lane's probes,
// `Tools/SwiftUIProbes/Undo and the pointer leaving (INPUT)/`; decisions-D1K
// B-D1K-6. Owner ruling B-PASTE-1-EDITOR, 2026-10-26: edits, not snapshots.
// Decisions G3 and B-ATTRED-1: attributed steps.
/// What a text control's undo puts back: the text as it was before each edit,
/// and where the caret was then, newest last.
///
/// Generic over the caret, which the field and the editor both keep as a byte
/// of the text (UTF-8, `Caret == Int`), so it moves with the edits the history
/// is carried through; a test may keep anything. Everything else about undo
/// is the same in both controls, so it is kept once, here.
///
/// The history describes the text the control itself produced. The bound text
/// can also be written from outside: the app loads another document into the
/// same editor, clears a field on submit, upper-cases what was typed. So the
/// control tells the history what it writes (``noteWritten(_:)``), and at every
/// render and before the history is used again a text that is not the one last
/// written is the app's write, which the history follows: undo steps back
/// through time, and never brings back a text that never was. A write in the
/// update of the person's edit is folded into it, one the app registered a step
/// of its own for is that step, one under `Transaction.preservesTextUndo` keeps
/// the steps, moved around it, and any other is a barrier
/// (``followAppWrite(to:drawnInPass:preserving:in:caret:)``).
///
/// One step per edit, except a run of typing, which is one step, as the macOS
/// text system makes it (measured on macOS 15.8, `NSTextView`): characters
/// typed — a space, a newline and a tab among them, Option-Return's and
/// Option-Tab's too — and Backspace, each at the caret the edit before it left,
/// with no selection; Ctrl-O's newline joins the run, but the caret it leaves
/// behind ends it. A caret moved elsewhere ends the run (one moved away and
/// back does not), as does any other edit: Delete, a word's deletion, a paste,
/// a cut, an undo. A pause does not. Typing or Backspace over a selection
/// starts a new run. So typing a word, a mistake rubbed out, and the rest of
/// the sentence is one undo (``record(text:caret:continuingTyping:)``,
/// ``noteTyped(text:caret:)``). Inside a running app the app's undo manager
/// groups each event's steps into one undo too, as it does on macOS — see
/// ``TextUndoBridge``; a key that continues a run registers nothing there, and
/// a step registered there by anything else since the run's own ends the run,
/// as it does on macOS (``endTypingRun(unlessNewestIn:)``), so the undos come
/// back in the order of the edits. The focus moving away and back with nothing
/// registered meanwhile does not end it.
///
/// It keeps redo as well: an undo puts the state it replaces on the redo
/// stack, a redo puts it back, and a new edit forgets redo.
///
/// **Edits, not snapshots.** A step is kept as the edit it made — where the
/// text changed, the bytes it lost and the bytes it gained (``TextEdit``) — not
/// as the whole text before it: fifty steps over a 16 MiB document held 800 MiB
/// of copies. Only the newest step keeps its text whole, until the step after
/// it is recorded and shows where it ended; then it too becomes an edit. Undo
/// splices the lost bytes back over the gained ones, and redo the other way, so
/// either gives back exactly the bytes there were. A text that does not hold
/// the bytes an edit expects is one the history did not produce, and the
/// history forgets itself rather than splice into it (``undo(from:mark:)``).
/// Texts are compared by their bytes (``TextEdit/sameBytes(_:_:)``), not by
/// `==`, which takes canonically equivalent texts for one. The snapshot history
/// this replaced is the reference `TextUndoHistoryDifferentialTests` checks
/// this one against.
///
/// Generic over the text too (``UndoableText``), for the editor bound to an
/// `AttributedString`, whose steps have to give back its attributes as well
/// as its characters. A `String`'s edit is ``TextEdit``.
struct TextUndoHistory<Text: UndoableText, Caret: Equatable> {
    // The members below are internal, not private, for the carrying through
    // an app's write, in a file of its own (`TextUndoHistory+AppWrite.swift`).

    /// What a recorded state keeps of its text: the text whole, while it is
    /// the newest step and nothing has shown where it ended; else the edit
    /// from it to the state after it.
    enum Kept {
        case text(Text)
        case edit(Text.UndoEdit)
    }

    /// One recorded state, and the mark its step in the app's undo manager is
    /// registered against.
    struct Entry {
        var kept: Kept
        var caret: Caret
        let mark: TextUndoMark
        // EDITOR-UNDO case 3.
        /// Whether this is a step of the app's own, registered with the app's
        /// undo manager in the update of the person's edit it rewrote: its mark
        /// is in no manager, and its undo and redo are the app's
        /// (`followAppStep(to:)`).
        var isAppStep = false

        /// Whether this state's step, recorded before a change to `text`,
        /// would record the same state again: its text is `text`. Kept as an
        /// edit, that is an edit that changed nothing, since `text` is then
        /// the text it left.
        func leaves(unchanged text: Text) -> Bool {
            switch kept {
            case .text(let kept): Text.sameContent(kept, text)
            case .edit(let edit): edit.changesNothing
            }
        }
    }

    /// The recorded states, oldest first.
    var states: [Entry] = []

    /// The states undo replaced, newest last, each under the mark of the step
    /// that undid it.
    var redoStates: [Entry] = []

    /// The text the control last wrote, as its binding read it back, or `nil`
    /// before it has written anything.
    var written: Text?

    /// The render pass that first drew ``written``, `nil` until one has: an
    /// app's write drawn in that pass is in the update of the control's
    /// (``followAppWrite(to:drawnInPass:preserving:in:caret:)``).
    var writtenPass: UInt32?

    /// The marks of states let go of since the last ``takeDroppedMarks()``.
    var dropped: [TextUndoMark] = []

    /// The text and caret the last edit of a run of typing left, while that
    /// run may go on: a typing edit made from exactly this state is part of
    /// the same step (``record(text:caret:continuingTyping:)``). With them,
    /// the mark of that step, which the app's undo manager is asked about
    /// (``endTypingRun(unlessNewestIn:)``).
    var typingRun: (text: Text, caret: Caret, mark: TextUndoMark?)?

    /// How many states are kept. Recording one more drops the oldest.
    let limit: Int

    init(limit: Int = 50) {
        self.limit = limit
    }

    // What the controls did with every write of the app's until EDITOR-UNDO.
    /// Forgets the history if `current`, the bound text, is not the text the
    /// control last wrote.
    ///
    /// What the controls do with most writes of the app's
    /// (``followAppWrite(to:drawnInPass:preserving:in:caret:)``); kept for the
    /// snapshot history `TextUndoHistoryDifferentialTests` checks this one
    /// against. Comparing strings is cheap when nothing replaced the text: the
    /// binding hands back the storage the control wrote.
    ///
    /// - Returns: Whether it forgot.
    @discardableResult
    mutating func forgetIfReplaced(current: Text) -> Bool {
        guard let written, !Text.sameContent(written, current) else { return false }
        forget()
        return true
    }

    /// Forgets every state, undo and redo alike.
    mutating func forget() {
        dropped += heldMarks
        states.removeAll()
        redoStates.removeAll()
        written = nil
        writtenPass = nil
        typingRun = nil
    }

    /// Lets go of the state at `index` and every older one.
    mutating func dropStates(through index: Int) {
        dropped += states[...index].map(\.mark)
        states.removeSubrange(...index)
    }

    /// Lets go of the redo state at `index` and every one after it, the
    /// redos that would follow it.
    mutating func dropRedoStates(through index: Int) {
        dropped += redoStates[...index].map(\.mark)
        redoStates.removeSubrange(...index)
    }

    /// Records the state before an edit, and forgets redo: a new edit is a
    /// new branch.
    ///
    /// A state whose text is the newest one's is not recorded again, so an
    /// edit that pushes before a change it then does not make costs no undo
    /// step.
    ///
    /// An edit that continues a run of typing — `continuingTyping`, made
    /// from the state the run's last edit left — is part of that run's step,
    /// and records nothing. Any other ends the run; a typing edit then starts
    /// one, once it has noted the state it leaves (``noteTyped(text:caret:)``).
    ///
    /// - Parameter continuingTyping: Whether the edit is typing — a character,
    ///   or Backspace — with no selection, so it may continue a run.
    /// - Returns: The mark of the state recorded, to register its step
    ///   against; `nil` when nothing was recorded.
    @discardableResult
    mutating func record(
        text: Text, caret: Caret, continuingTyping: Bool = false, canReuseLastStep: Bool = true
    ) -> TextUndoMark? {
        if continuingTyping, let run = typingRun, run.caret == caret, Text.sameContent(run.text, text) {
            return nil
        }
        typingRun = nil
        if canReuseLastStep, let last = states.indices.last, states[last].leaves(unchanged: text) {
            // The step is not recorded again, and the newest takes in the edit
            // about to be made, as a snapshot's did: so it keeps its text whole
            // again — it is `text` — until the next step shows where it ends.
            // That edit is still a new branch, so redo goes: a redo after it
            // would bring back a text without it. (The snapshot history kept
            // redo here, and a redo then threw the edit away.)
            states[last].kept = .text(text)
            dropped += redoStates.map(\.mark)
            redoStates.removeAll()
            return nil
        }
        dropped += redoStates.map(\.mark)
        redoStates.removeAll()
        // The newest step ended in `text`, the state before this edit: it can
        // be kept as its edit now.
        if let last = states.indices.last, case .text(let before) = states[last].kept {
            states[last].kept = .edit(Text.UndoEdit(from: before, to: text))
        }
        let mark = TextUndoMark()
        append(Entry(kept: .text(text), caret: caret, mark: mark))
        return mark
    }

    /// Adds a state, dropping the oldest past ``limit``.
    private mutating func append(_ entry: Entry) {
        states.append(entry)
        if states.count > limit {
            dropped.append(states.removeFirst().mark)
        }
    }

    /// Notes the state a typing edit — a character, or Backspace — has just
    /// left, so a typing edit made from it next continues the same step.
    mutating func noteTyped(text: Text, caret: Caret) {
        typingRun = (text, caret, states.last?.mark)
    }

    /// Ends the run of typing unless its step is still the newest in the
    /// app's undo manager, `manager`: a step registered there since — another
    /// control's typing, an action of the app's — leaves the run's below it,
    /// and the next key continuing the run would be undone after that step,
    /// though typed after it. Measured on macOS 15.8: `NSTextView` makes the
    /// typing after such a step a step of its own. So does an undo of that
    /// step (`TextUndoBridge.mayJoin(_:on:)`). Nothing to ask with no
    /// manager.
    @MainActor
    mutating func endTypingRun(unlessNewestIn manager: UndoManager?) {
        guard let manager, let mark = typingRun?.mark, !TextUndoBridge.mayJoin(mark, on: manager) else { return }
        typingRun = nil
    }

    /// Whether the newest recorded step is still the newest in `manager` (or
    /// there is no manager), so an edit starting from that step's text may
    /// reuse it instead of registering a fresh step.
    @MainActor
    func lastStepIsNewest(in manager: UndoManager?) -> Bool {
        guard let manager else { return true }
        guard let mark = states.last?.mark else { return false }
        return TextUndoBridge.isNewestStep(mark, on: manager)
    }

    /// Notes the text the control has just written, as its binding reads it
    /// back, so a binding that rewrites what it is given is not taken for a
    /// replacement.
    mutating func noteWritten(_ text: Text) {
        written = text
        writtenPass = nil
    }

    // H-87: the edit returned for splicing.
    /// Takes the newest state back for an undo, keeping `current` — the
    /// state it replaces — for redo under the same mark; `nil` when there is
    /// nothing to undo.
    ///
    /// - Parameter mark: The mark of the step doing the undo, or `nil` for
    ///   the control's own undo. Given, only that step's state is taken back,
    ///   so a step that has fallen out of step with the history does nothing
    ///   rather than undo another's state.
    ///
    /// The step's edit is taken back off `current`, which is the text the step
    /// left; one that does not hold the bytes the edit put there was not
    /// produced by this history, and it forgets itself and answers `nil`
    /// rather than splice into it.
    ///
    /// - Returns: The state, and the edit that turns `current`'s text into
    ///   its text: what an editor splices into its layout, as a key's edit.
    mutating func undo(
        from current: (text: Text, caret: Caret), mark: TextUndoMark? = nil
    ) -> (text: Text, caret: Caret, edit: Text.UndoEdit)? {
        guard let previous = states.last, mark.map({ $0 === previous.mark }) ?? true else { return nil }
        let edit: Text.UndoEdit
        let before: Text
        switch previous.kept {
        case .text(let text):
            edit = Text.UndoEdit(from: text, to: current.text)
            before = text
        case .edit(let kept):
            guard let undone = kept.reverted(current.text) else {
                forget()
                return nil
            }
            edit = kept
            before = undone
        }
        typingRun = nil
        states.removeLast()
        redoStates.append(Entry(kept: .edit(edit), caret: current.caret, mark: previous.mark))
        return (before, previous.caret, edit.reversed)
    }

    /// Takes the newest undone state back for a redo, keeping `current` for
    /// undo again under the same mark; `nil` when there is nothing to redo.
    /// `mark`, and what it returns, as for ``undo(from:mark:)``.
    mutating func redo(
        from current: (text: Text, caret: Caret), mark: TextUndoMark? = nil
    ) -> (text: Text, caret: Caret, edit: Text.UndoEdit)? {
        guard let next = redoStates.last, mark.map({ $0 === next.mark }) ?? true,
            case .edit(let edit) = next.kept
        else { return nil }
        guard let redone = edit.applied(current.text) else {
            forget()
            return nil
        }
        typingRun = nil
        redoStates.removeLast()
        append(Entry(kept: .edit(edit), caret: current.caret, mark: next.mark))
        return (redone, next.caret, edit)
    }

    /// The marks of the states let go of since the last call — dropped past
    /// ``limit``, forgotten, or a redo a new edit discarded — whose steps
    /// should leave the app's undo manager too, or it would offer an undo that
    /// does nothing.
    mutating func takeDroppedMarks() -> [TextUndoMark] {
        defer { dropped.removeAll() }
        return dropped
    }

    /// The mark of the newest state undo would take back, and of the newest
    /// redo would bring back: the steps the app's undo manager would run
    /// next, if they are the newest there.
    var newestMarks: (undo: TextUndoMark?, redo: TextUndoMark?) {
        (states.last?.mark, redoStates.last?.mark)
    }

    /// Every mark the history still holds, undo and redo, and those let go of
    /// and not yet taken: what a control going away takes out of the app's
    /// undo manager.
    var allMarks: [TextUndoMark] {
        heldMarks + dropped
    }

    /// The bytes the history holds: whole texts and edits, undo and redo —
    /// for the tests that check it holds edits, not copies.
    var keptBytes: Int {
        (states + redoStates).reduce(0) { sum, entry in
            switch entry.kept {
            case .text(let text): sum + text.undoKeptBytes
            case .edit(let edit): sum + edit.keptBytes
            }
        }
    }

    /// The marks of the states held, undo and redo.
    private var heldMarks: [TextUndoMark] {
        states.map(\.mark) + redoStates.map(\.mark)
    }
}

/// A text a ``TextUndoHistory`` can keep: one that states the edit between
/// two of its values, and gives either back from the other.
protocol UndoableText {
    /// The edit from one value to another (``TextEdit`` for a `String`).
    associatedtype UndoEdit: UndoableTextEdit where UndoEdit.Text == Self

    /// Whether `a` and `b` are the same text unit for unit: never a looser
    /// equality, such as `String`'s canonical equivalence, since a history of
    /// edits has to see the very text it left.
    static func sameContent(_ a: Self, _ b: Self) -> Bool

    /// What the history holds while it keeps this text whole, in bytes.
    var undoKeptBytes: Int { get }

    /// The edit from this text to `other` as the bytes it changed, where
    /// the steps of a text like these can be moved around an app's edit as
    /// byte edits, under `Transaction.preservesTextUndo`
    /// (``TextUndoHistory/followAppWrite(to:drawnInPass:preserving:in:caret:)``);
    /// `nil` for one whose can't.
    func byteEdit(to other: Self) -> TextEdit?

    /// This text with `edit` made, where it is the text the edit was made
    /// to and its steps can be byte edits (``byteEdit(to:)``); else `nil`.
    func applying(_ edit: TextEdit) -> Self?
}

/// An edit between two values of a text (``UndoableText``).
protocol UndoableTextEdit {
    associatedtype Text

    /// The edit that turns `before` into `after`.
    init(from before: Text, to after: Text)

    /// `after` with the edit taken back, or `nil` where `after` is not the text
    /// the edit left.
    func reverted(_ after: Text) -> Text?

    /// `before` with the edit made again, or `nil` where `before` is not the
    /// text the edit was made to.
    func applied(_ before: Text) -> Text?

    /// The edit the other way: from the text this one leaves to the text it
    /// was made to.
    var reversed: Self { get }

    /// Whether the edit leaves its text as it was.
    var changesNothing: Bool { get }

    /// What the history holds while it keeps this edit, in bytes.
    var keptBytes: Int { get }

    /// The edit as a ``TextEdit``, where it is one; `nil` for one that isn't.
    var plainEdit: TextEdit? { get }

    /// The edit that is `plainEdit`.
    init(plainEdit: TextEdit)
}

extension String: UndoableText {
    typealias UndoEdit = TextEdit

    static func sameContent(_ a: String, _ b: String) -> Bool { TextEdit.sameBytes(a, b) }

    var undoKeptBytes: Int { utf8.count }

    func byteEdit(to other: String) -> TextEdit? { TextEdit(from: self, to: other) }

    func applying(_ edit: TextEdit) -> String? { edit.applied(self) }
}
