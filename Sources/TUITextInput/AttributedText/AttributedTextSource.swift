//  🖥️ TUI — A Terminal UI framework for Swift
//  AttributedTextSource.swift
//
//  The `AttributedString` a TextEditor bound to one edits: kept beside the
//  `String` of its characters the editor lays out, edited in place by the
//  editor's own edits, and taken whole when the app writes another (G3 L4).
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIFoundation

/// The bindings an attributed ``TextEditor`` was made with.
struct AttributedTextBinding {
    let text: Binding<AttributedString>
    let selection: Binding<AttributedTextSelection>?
}

// G3 L4, B-ATTRED-1; the editor's own edit: B-ATTRED-3 (staging) and
// B-ATTRED-16 (typing attributes); an app's write: B-ATTRED-4.
/// The `AttributedString` an attributed ``TextEditor`` edits, and the `String`
/// of its characters that the editor's lines are laid out from.
///
/// The editor works on the `String` as a `String`-bound editor does, through
/// ``plainText``, a binding over this source, so the two share every key, the
/// layout and the drawing. What differs is what a write of that binding does:
///
/// - **The editor's own edit** is made in the value in place first
///   (``stage(_:in:)``), the inserted text taking the typing attributes,
///   and the write hands that value to the app.
///   Read back, it is the same storage, and costs nothing to recognise.
/// - **An undo** hands the value the step kept (``stageWhole(_:)``), its
///   attributes with it.
/// - **Any other write** of the editor's — the find bar's Replace — is made
///   as one replacement between the old text's and the new one's common
///   start and end.
///
/// A value the app writes is taken whole (``sync(with:)``): its
/// characters read into a `String` and compared with the editor's, and the
/// lines' styles read afresh. Foundation gives no way to learn that only the
/// attributes changed.
final class AttributedTextSource {
    var binding: Binding<AttributedString>
    var selection: Binding<AttributedTextSelection>?

    /// The value last written or taken.
    private(set) var value: AttributedString
    /// ``value``'s characters.
    private(set) var string: String

    /// The value the next write of ``plainText`` hands the app, made by the
    /// edit that write is for, and whether it was given whole (an undo).
    private var staged: (value: AttributedString, isWhole: Bool)?

    // B-ATTRED-16.
    /// The typing attributes an insertion takes in place of its own: those of
    /// a selection typed over, held from before the selection was removed,
    /// until the next insertion or key.
    var heldTypingAttributes: AttributeContainer?

    /// Text carried somewhere else in the editor — the selection moved by a
    /// drag — with its own runs: an insertion of its characters takes it
    /// whole rather than the typing attributes, as an `NSTextView` keeps the
    /// attributes of the text it moves. Held from before the text is removed
    /// until it is inserted again, and spent by that insertion.
    var heldInsertion: AttributedString?

    /// Told when a value is taken whole, and whether it has the characters of
    /// the one before: the lines' styles are read afresh.
    var onTakenWhole: ((_ sameCharacters: Bool) -> Void)?

    /// The selection last written to the app, and its character offsets: the
    /// app's binding read back as that same selection needs no finding.
    ///
    /// `nil` once the value changes, by the editor's write or the app's: the
    /// selection was made in the value before, and its indices are not valid
    /// in this one (Foundation's `isValid(within:)` compares an index's
    /// version), though `==` on an index compares its offset alone. So the
    /// next selection is written even where it equals the binding's.
    var published: (selection: AttributedTextSelection, offsets: Range<Int>)?

    init(_ bindings: AttributedTextBinding) {
        binding = bindings.text
        selection = bindings.selection
        value = bindings.text.wrappedValue
        string = Self.characters(of: value)
    }

    /// The editor's text as a `String` binding: reading it takes a value the
    /// app wrote since (``sync(with:)``); writing it hands the app the staged
    /// value (``write(_:)``).
    private(set) lazy var plainText = Binding<String>(
        get: { [weak self] in self?.currentString ?? "" },
        set: { [weak self] in self?.write($0) })

    /// ``string``, after taking a value the app wrote since.
    var currentString: String {
        sync(with: binding.wrappedValue)
        return string
    }

    /// ``value``, after taking a value the app wrote since.
    var currentValue: AttributedString {
        sync(with: binding.wrappedValue)
        return value
    }

    /// ``value`` as the undo history keeps it: whichever was last written or
    /// taken, without looking for one the app wrote since.
    var undoText: EditorUndoText { .attributed(.init(value: value, utf8Count: string.utf8.count)) }

    /// The characters of `current`, the value a measure's binding holds.
    func string(for current: AttributedString) -> String {
        sync(with: current)
        return string
    }

    // B-ATTRED-4.
    /// Takes `current` if it is not the value last written or taken: reads its
    /// characters, keeps the `String` the layout was made from if they are the
    /// same, and has the lines' styles read afresh.
    ///
    /// Not an `==` of the values, which compares every character of two equal
    /// values in different storage (360 ns a character, measured; the
    /// initialiser's documentation has the price): the characters are read
    /// through a slice of the character view, which copies the storage's
    /// chunks, at about 0.2 ns a character.
    func sync(with current: AttributedString) {
        if Self.isIdentical(current, value) { return }
        let characters = Self.characters(of: current)
        let same = TextEdit.sameBytes(characters, string)
        value = current
        if !same { string = characters }
        staged = nil
        published = nil
        onTakenWhole?(same)
    }

    /// Hands the app the staged value, or `newString` made as one replacement
    /// of the value's characters.
    func write(_ newString: String) {
        let next: AttributedString
        if let staged {
            next = staged.value
            if staged.isWhole { onTakenWhole?(TextEdit.sameBytes(newString, string)) }
        } else {
            next = replacingCharacters(with: newString)
        }
        staged = nil
        value = next
        string = newString
        // The selection last published is in the value before, so the next
        // one is written though it compares equal (``published``).
        published = nil
        binding.wrappedValue = next
    }

    // MARK: - The editor's edits

    // B-ATTRED-3.
    /// Makes `replacements` in the value, as ``TextEditorReplacement/apply(to:)``
    /// makes them in `layout`'s lines, for the next write to hand the app.
    /// A text with more than one kind of line break is joined
    /// afresh by the editor (``TextEditorHandler/writeReplacing(_:beforeWriting:)``),
    /// which writes every break as the layout's: so each break of another
    /// kind is made that one here too, in its own attributes
    /// (``unifyingLineBreaks(of:to:)``).
    ///
    /// The breaks are made one kind before the replacements, not after. In
    /// the value as it stands a break is one character, as the layout counts
    /// it. An edit can put two breaks side by side, though (Return at the end
    /// of an LF line of a text whose break is CR), and a CR before an LF is
    /// one character: unified after, the pair became one break, and the value
    /// lost a break the editor's text has.
    func stage(_ replacements: [TextEditorReplacement], in layout: EditorLayout) {
        let text = layout.hasOneLineEnding ? value : Self.unifyingLineBreaks(of: value, to: layout.lineEnding)
        staged = (replacing(replacements, in: layout, of: text), false)
    }

    /// `text` with every line break that is not `ending` made `ending`, each
    /// in the attributes it had, and everything between as it was.
    ///
    /// Left to the write, which makes the value's characters the new text's by
    /// one replacement from the first character that differs to the last,
    /// everything from the first break that changed to the last took one
    /// set of attributes: in a long text with one odd break, nearly all of it.
    /// A break is one character whichever it is, so the offsets found in the
    /// characters are the value's.
    private static func unifyingLineBreaks(of text: AttributedString, to ending: String) -> AttributedString {
        let wanted = Character(ending)
        var result = AttributedString()
        var (taken, takenOffset) = (text.startIndex, 0)
        for (offset, character) in characters(of: text).enumerated() where character.isNewline && character != wanted {
            guard character == "\n" || character == "\r" || character == "\r\n" else { continue }
            let lower = text.characters.index(taken, offsetBy: offset - takenOffset)
            let upper = text.characters.index(after: lower)
            result.append(text[taken..<lower])
            result.append(
                AttributedString(ending, attributes: AttributedTextSelection.attributes(ofCharacterAt: lower, in: text)))
            (taken, takenOffset) = (upper, offset + 1)
        }
        guard takenOffset > 0 else { return text }
        result.append(text[taken...])
        return result
    }

    /// `value`, the source's value with its breaks as `layout` counts them,
    /// with `replacements` made in it, each placed by `layout`.
    private func replacing(
        _ replacements: [TextEditorReplacement], in layout: EditorLayout, of value: AttributedString
    ) -> AttributedString {
        if TextEditorReplacement.areDescending(replacements) {
            return replacingDescending(replacements, in: layout, of: value)
        }
        var text = value
        // The lines the replacements before leave, as the handler makes them
        // (``EditedLines``): never every line copied into an array, which
        // read the whole document's lines on every key once the layout's
        // lines were read from its text as asked for.
        var lines = EditedLines(layout.lines)
        for replacement in replacements {
            // One replacement is placed by the layout; several (a block's rows,
            // last first) by the lines the ones before left.
            let start: Int
            let end: Int
            if replacements.count == 1 {
                start = layout.characterOffset(of: replacement.start)
                end = layout.characterOffset(of: replacement.end)
            } else {
                start = lines.characterOffset(of: replacement.start, baseStarts: layout.characterStarts)
                end = lines.characterOffset(of: replacement.end, baseStarts: layout.characterStarts)
                lines.apply(replacement)
            }
            let lower = text.characters.index(text.startIndex, offsetBy: start)
            let upper = text.characters.index(lower, offsetBy: end - start)
            let inserted = replacement.replacement.map(\.string).joined(separator: layout.lineEnding)
            text.replaceSubrange(lower..<upper, with: insertion(inserted, replacing: lower..<upper, in: text))
            // Held for the insertion after a selection's removal, and spent by it.
            if !inserted.isEmpty { (heldTypingAttributes, heldInsertion) = (nil, nil) }
        }
        return text
    }

    /// The value with `replacements`, last in the text first
    /// (``TextEditorReplacement/areDescending(_:)``), made in one pass: the
    /// value between them copied, each in the attributes of what it replaces
    /// (``insertion(_:replacing:in:)``), so a Replace All keeps every run
    /// between its matches. Each is placed in the text before any of them,
    /// by `layout`, and found from the one before it, so the value is walked
    /// once however many there are.
    private func replacingDescending(
        _ replacements: [TextEditorReplacement], in layout: EditorLayout, of text: AttributedString
    ) -> AttributedString {
        var result = AttributedString()
        var (taken, takenOffset) = (text.startIndex, 0)
        for replacement in replacements.reversed() {
            let start = layout.characterOffset(of: replacement.start)
            let end = layout.characterOffset(of: replacement.end)
            let lower = text.characters.index(taken, offsetBy: start - takenOffset)
            let upper = text.characters.index(lower, offsetBy: end - start)
            result.append(text[taken..<lower])
            let inserted = replacement.replacement.map(\.string).joined(separator: layout.lineEnding)
            result.append(insertion(inserted, replacing: lower..<upper, in: text))
            if !inserted.isEmpty { (heldTypingAttributes, heldInsertion) = (nil, nil) }
            (taken, takenOffset) = (upper, end)
        }
        result.append(text[taken...])
        return result
    }

    /// Stages `whole`, an undo's value, for the next write.
    func stageWhole(_ whole: AttributedString) {
        staged = (whole, true)
    }

    // B-ATTRED-16.
    /// `string` with the attributes it takes in place of `range` of `text`:
    /// the typing attributes; and two characters swapped, as
    /// Ctrl-T swaps them, each with its own.
    private func insertion(
        _ string: String, replacing range: Range<AttributedString.Index>, in text: AttributedString
    ) -> AttributedString {
        if !range.isEmpty, string.count == 2 {
            let middle = text.characters.index(after: range.lowerBound)
            if middle < range.upperBound, text.characters.index(after: middle) == range.upperBound,
                String(text[middle..<range.upperBound].characters) + String(text[range.lowerBound..<middle].characters)
                    == string
            {
                var swapped = AttributedString(text[middle..<range.upperBound])
                swapped.append(text[range.lowerBound..<middle])
                return swapped
            }
        }
        guard !string.isEmpty else { return AttributedString() }
        // Moved text keeps its runs.
        if let heldInsertion, Self.characters(of: heldInsertion) == string { return heldInsertion }
        return AttributedString(string, attributes: typingAttributes(replacing: range, in: text))
    }

    // B-ATTRED-16.
    /// What text typed in place of `range` of `text` takes:
    /// those held from a selection typed over; over a range, its first
    /// character's; at an insertion point, those the app's selection gave it
    /// there, else the macOS text system's rule
    /// (``AttributedTextSelection/typingAttributes(in:)``).
    private func typingAttributes(replacing range: Range<AttributedString.Index>, in text: AttributedString) -> AttributeContainer {
        if let heldTypingAttributes { return heldTypingAttributes }
        if !range.isEmpty { return AttributedTextSelection.attributes(ofCharacterAt: range.lowerBound, in: text) }
        let caret = AttributedTextSelection(
            insertionPoint: range.lowerBound, typingAttributes: appTypingAttributes(at: range.lowerBound, in: text))
        return caret.typingAttributes(in: text)
    }

    /// The typing attributes the app's selection holds, where it is an
    /// insertion point at `index` of `text` (the value before the edit).
    private func appTypingAttributes(at index: AttributedString.Index, in text: AttributedString) -> AttributeContainer? {
        guard let chosen = selection?.wrappedValue, let typing = chosen.storedTypingAttributes,
            case .insertionPoint(let caret) = chosen.indices(in: value)
        else { return nil }
        let offset = value.characters.distance(from: value.startIndex, to: caret)
        return text.characters.distance(from: text.startIndex, to: index) == offset ? typing : nil
    }

    // B-ATTRED-16.
    /// The typing attributes for typing over the characters from `offset` on:
    /// the first one's, held while the selection is removed and the typed text
    /// inserted, as two writes.
    func holdTypingAttributes(ofCharacterAt offset: Int) {
        let text = value
        guard let index = text.characters.index(text.startIndex, offsetBy: offset, limitedBy: text.endIndex),
            index < text.endIndex
        else { return }
        heldTypingAttributes = AttributedTextSelection.attributes(ofCharacterAt: index, in: text)
    }

    /// Holds the characters from `offsets` of the value, with their runs, for
    /// their insertion somewhere else (``heldInsertion``).
    func holdInsertion(ofCharacters offsets: Range<Int>) {
        let text = value
        guard let lower = text.characters.index(text.startIndex, offsetBy: offsets.lowerBound, limitedBy: text.endIndex),
            let upper = text.characters.index(lower, offsetBy: offsets.count, limitedBy: text.endIndex)
        else { return }
        heldInsertion = AttributedString(text[lower..<upper])
    }

    /// The value with its characters made `newString`, as one replacement
    /// between their common start and end, the new characters taking the
    /// typing attributes there.
    private func replacingCharacters(with newString: String) -> AttributedString {
        let old = string
        var (oldStart, newStart) = (old.startIndex, newString.startIndex)
        var head = 0
        while oldStart < old.endIndex, newStart < newString.endIndex, old[oldStart] == newString[newStart] {
            old.formIndex(after: &oldStart)
            newString.formIndex(after: &newStart)
            head += 1
        }
        var (oldEnd, newEnd) = (old.endIndex, newString.endIndex)
        var tail = 0
        while oldEnd > oldStart, newEnd > newStart {
            let (oldLast, newLast) = (old.index(before: oldEnd), newString.index(before: newEnd))
            guard old[oldLast] == newString[newLast] else { break }
            (oldEnd, newEnd) = (oldLast, newLast)
            tail += 1
        }
        var text = value
        let lower = text.characters.index(text.startIndex, offsetBy: head)
        let upper = text.characters.index(text.endIndex, offsetBy: -tail)
        text.replaceSubrange(
            lower..<upper, with: insertion(String(newString[newStart..<newEnd]), replacing: lower..<upper, in: text))
        return text
    }

    // MARK: - Reading values

    /// `text`'s characters as a `String`.
    ///
    /// Through a slice of the character view, which Foundation copies a chunk
    /// of its storage at a time: 0.45 ms for 2.4 MB, where `String(text.characters)`
    /// reads it a character at a time, 312 ms (macOS 15.8.3, -O).
    static func characters(of text: AttributedString) -> String {
        readReporter?()
        return String(text.characters[...])
    }

    /// Told of every value whose characters are read whole
    /// (``characters(of:)``), while a task binds it: the test seam that counts
    /// how often a frame reads a document, as `EditorLayout.buildReporter`
    /// counts how often it lays one out.
    @TaskLocal static var readReporter: TaskLocalReporter<Void>?

    // B-ATTRED-4: `==` over different storage is a character at a time.
    /// Whether `a` and `b` are the one value in the one storage.
    ///
    /// Not `==`: a bit comparison of the one reference an `AttributedString`
    /// holds to its storage, where it holds nothing else. Equal bits are the
    /// same storage, so the same value; unequal bits say nothing, and the
    /// caller takes the value as a new one, which is right for an equal one
    /// too. `==` answers two values in the same storage as fast, but two equal
    /// values in different storage a character at a time. Where
    /// Foundation lays the type out otherwise, `==` it is.
    static func isIdentical(_ a: AttributedString, _ b: AttributedString) -> Bool {
        guard unsafe MemoryLayout<AttributedString>.size == MemoryLayout<UnsafeRawPointer>.size else { return a == b }
        // The address of the value's storage, never of a function: no
        // deduplication can make two storages share one.
        // swiftlint:disable:next function_address_identity
        return unsafe unsafeBitCast(a, to: UnsafeRawPointer.self) == unsafeBitCast(b, to: UnsafeRawPointer.self)
    }
}
