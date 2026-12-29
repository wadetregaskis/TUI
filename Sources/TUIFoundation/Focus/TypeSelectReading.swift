//  🖥️ TUI — A Terminal UI framework for Swift
//  TypeSelectReading.swift
//
//  What type select knows of a row's text without drawing the row, and the
//  typed prefix it asks about it (TYPESELECT-FAST).
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

/// What type select knows of a row's text: all of it, or how its drawn line
/// begins, read off the row's view without drawing it
/// (`TypeSelectReading.reading(ofRowValue:context:)`).
///
/// A row of the app's own drawn as a title, a space-filling `Spacer` and a
/// detail draws its line as the title, as many spaces as the row's width
/// leaves, and the detail: the title is known from the view, the rest only
/// from a drawing. A typed prefix is compared with a row's first few
/// characters, so for nearly every prefix the beginning decides
/// (``TypeSelectQuery/answers(beginning:)``), and the row is drawn only for
/// a prefix that reaches past it.
package enum TypeSelectReading: Equatable {
    /// The row's whole type-select text, or `nil` for a row type select
    /// passes over.
    case whole(String?)
    /// How the row's drawn, trimmed first line begins: the same Unicode
    /// scalars, ending where a character of the line ends. What follows is
    /// not known without drawing the row.
    case beginning(String)
}

/// A typed prefix, as type select compares rows' texts with it: with case and
/// accents set aside (``TypeSelectBuffer/folded(_:)``), and its characters
/// counted once for every text it is compared with.
package struct TypeSelectQuery {
    /// The prefix, folded.
    let wanted: String
    /// ``wanted``'s character count.
    let count: Int

    package init(_ prefix: String) {
        wanted = TypeSelectBuffer.folded(prefix[...])
        // Counted once for the search rather than once a text: a `String`'s
        // count walks its characters, which was a tenth of a table's search
        // that reads every cell (TABLE-ANYCOL).
        count = wanted.count
    }

    /// Whether a row whose text is `text` answers to the prefix
    /// (``TypeSelectBuffer/answers(_:to:)``).
    package func answers(_ text: String) -> Bool {
        TypeSelectBuffer.answers(text, to: wanted, count: count)
    }

    // SEARCH-MENU-PERF.
    /// Whether a row whose text begins `beginning` answers to the prefix —
    /// exactly what ``answers(_:)`` says of the whole text — or `nil` where
    /// that depends on what follows.
    ///
    /// ``answers(_:)`` reads the text's first ``count`` characters, and where
    /// the text begins with neither a letter nor a digit, as many from its
    /// first letter or digit (``TypeSelectBuffer/answers(_:to:)``). Where each
    /// of those lies inside `beginning`, with at least one character of it
    /// after them, it reads exactly what it would read of the whole text: a
    /// character's extent is settled by the characters at its two ends, so
    /// the whole text's characters agree with `beginning`'s up to its last,
    /// which a combining mark that follows could still lengthen. So the answer
    /// is the beginning's own. Where the words begin past the beginning, or
    /// run past it, a beginning that starts with the prefix still answers yes;
    /// otherwise the answer is `nil`.
    ///
    /// A beginning whose plain characters already differ from the prefix
    /// answers no however far the prefix runs (``rulesOut(beginning:)``): a
    /// row whose title begins `w` answers no to `abc…` however long its title
    /// is. That is asked first, on the bytes, before the characters are
    /// counted: a row it answers is never upgraded to its whole text
    /// (``answers(_:whole:upgrade:)``), so it is asked again on every key of
    /// a burst, and counting the characters there first was a seventh of a
    /// frame of the Stress case list-typeselect.
    package func answers(beginning: String) -> Bool? {
        if rulesOut(beginning: beginning) { return false }
        guard reaches(beginning[...], from: beginning.startIndex) else { return nil }
        // Every character the whole text's answer reads is the beginning's,
        // so the beginning's answer is the whole text's.
        if let first = beginning.first, first.isLetter || first.isNumber { return answers(beginning) }
        if let words = beginning.firstIndex(where: { $0.isLetter || $0.isNumber }),
            reaches(beginning[...], from: words)
        {
            return answers(beginning)
        }
        // The words begin past the beginning, or run past it: only its start
        // can say yes.
        return TypeSelectBuffer.starts(beginning[...], with: wanted, count: count) ? true : nil
    }

    // SEARCH-MENU-PERF.
    /// Whether no text that begins with `beginning` answers to the prefix,
    /// read off the beginning's plain ASCII bytes: its start differs from the
    /// prefix at a character it holds whole, and so does its first word where
    /// it begins with neither a letter nor a digit.
    ///
    /// Where the prefix runs past the beginning, the answer was left to the
    /// whole text, drawn: on a 10,000-row list of a title, a spacer and a
    /// detail, every row whose title is shorter than a long prefix was drawn
    /// to be read, whatever its first letter.
    ///
    /// A byte of the beginning that is ASCII and no carriage return, with an
    /// ASCII byte after it in the beginning, is a whole character of any text
    /// that begins so, as ``TypeSelectBuffer/asciiAnswer(_:to:count:)`` reads
    /// one; such a character folds to its lowercase, and the folding of the
    /// characters after it moves none before it. So where the prefix is plain
    /// ASCII, one such character that differs from the prefix's character at
    /// its place rules the start out, and where those before it are such
    /// characters but no letter or digit, the words read from the first that
    /// is, too. Anything else is not known: `false`.
    func rulesOut(beginning: String) -> Bool {
        let wantedBytes = wanted.utf8
        let text = beginning.utf8
        guard wantedBytes.count == count, let first = text.first, differs(text, from: text.startIndex) else {
            return false
        }
        // A text that begins with a letter or a digit is read from its start
        // alone.
        if TypeSelectBuffer.isASCIIWordByte(first) { return true }
        // Else from its first letter or digit, which must be among its whole
        // characters.
        var index = text.startIndex
        while let next = Self.wholeCharacterEnd(in: text, at: index) {
            if TypeSelectBuffer.isASCIIWordByte(text[index]) { return differs(text, from: index) }
            index = next
        }
        return false
    }

    /// Whether `text` from `start` holds, before it runs out of whole ASCII
    /// characters, one that differs, lowercased, from the prefix's at its
    /// place.
    private func differs(_ text: String.UTF8View, from start: String.UTF8View.Index) -> Bool {
        var index = start
        for want in wanted.utf8 {
            guard want < 0x80, let next = Self.wholeCharacterEnd(in: text, at: index) else { return false }
            let byte = text[index]
            let lowered = (0x41...0x5A).contains(byte) ? byte | 0x20 : byte
            if lowered != want { return true }
            index = next
        }
        return false
    }

    /// Where the character at `index` ends, if the byte there is a whole
    /// character of any text that begins with `text`: ASCII, no carriage
    /// return, and followed in `text` by another ASCII byte.
    private static func wholeCharacterEnd(in text: String.UTF8View, at index: String.UTF8View.Index) -> String.UTF8View.Index? {
        guard index < text.endIndex else { return nil }
        let byte = text[index]
        let next = text.index(after: index)
        guard byte < 0x80, byte != 0x0D, next < text.endIndex, text[next] < 0x80 else { return nil }
        return next
    }

    /// Whether `text` holds ``count`` characters from `start` and at least
    /// one after them.
    private func reaches(_ text: Substring, from start: Substring.Index) -> Bool {
        guard let end = text.index(start, offsetBy: count, limitedBy: text.endIndex) else { return false }
        return end < text.endIndex
    }

    /// Whether a row read as `reading` answers to the prefix: decided by its
    /// beginning where that can be, else by its whole text, which `whole`
    /// draws and `upgrade` is handed, to keep.
    package func answers(
        _ reading: TypeSelectReading, whole: () -> String?, upgrade: (String?) -> Void
    ) -> Bool {
        switch reading {
        case .whole(let text):
            guard let text, !text.isEmpty else { return false }
            return answers(text)
        case .beginning(let beginning):
            if let decided = answers(beginning: beginning) { return decided }
            let text = whole()
            upgrade(text)
            guard let text, !text.isEmpty else { return false }
            return answers(text)
        }
    }
}
