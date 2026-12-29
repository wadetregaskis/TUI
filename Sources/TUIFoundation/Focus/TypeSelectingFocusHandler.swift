//  🖥️ TUI — A Terminal UI framework for Swift
//  TypeSelectingFocusHandler.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUICore

// Owner's ruling B77-KEYTIME, 2026-10-23.
/// A focused control that finds its rows by typed characters (type select).
///
/// Where one holds the focus, it takes every character type select takes
/// (``TypeSelectBuffer/takes(_:)``), whether or not a row answers to it, and
/// no bare-key binding hears one: not the status bar's items, an app's bare
/// `.keyboardShortcut`, nor TUI's own quit, theme, appearance and help keys.
/// The status bar leaves out
/// the items it would advertise for them meanwhile
/// (`StatusBarState.currentItems`).
///
/// The help key is the one exception: it comes first where the control has
/// something to show for it (`TooltipState.showsHelpAheadOfTypeSelect(for:focusManager:screen:)`).
package protocol TypeSelectingFocusHandler: AnyObject {
    /// Whether it takes typed characters now: a list's or table's always, a
    /// `Picker`'s only while its drop-down is open — and neither where
    /// `.typeSelectDisabled()` turned type select off (``TypeSelectBuffer/isEnabled``).
    var takesTypedCharacters: Bool { get }

    /// Whether a prefix is part-way typed: the next character carries it on.
    var isTypingPrefix: Bool { get }
}

/// The type select of something that holds the keyboard WITHOUT holding the
/// focus — an open pop-up menu, whose rows report to its highlight rather than
/// to the focus ring — published for the frame on the key dispatcher
/// (``KeyEventDispatcher/setTypeSelectTarget(_:sectionID:)``), where the input
/// handler asks it as it asks a focused ``TypeSelectingFocusHandler``: it takes
/// every character type select takes.
///
/// A closure, as a key handler is one: made where the menu draws, and called
/// by the input handler, between frames, on the same thread.
package struct TypeSelectTarget {
    /// Takes a key for type select, if it is a character it takes, moving the
    /// highlight to the row the prefix names; answers whether it was taken —
    /// whether or not a row matched.
    package let typeSelect: (KeyEvent) -> Bool

    package init(typeSelect: @escaping (KeyEvent) -> Bool) {
        self.typeSelect = typeSelect
    }
}

// MARK: - The typed prefix

/// What a control that finds its rows by typed characters has been typed:
/// the prefix, and when its last character came — a gap of a second starts a
/// new one, as macOS's type select forgets what was typed after about a
/// second.
///
/// One rule for every control that type-selects — a `List`, a `Table`
/// (TUILists), a `Picker`'s drop-down, a pop-up menu — so each takes the
/// same characters and forgets them on the same clock.
package struct TypeSelectBuffer {
    /// The characters typed so far.
    package private(set) var prefix = ""

    /// When the last of them came, on ``clock``.
    private var lastKey: UInt64?

    /// How long a pause starts a new prefix — a second — in the nanoseconds
    /// ``clock`` reads.
    private static let timeoutNanos: UInt64 = 1_000_000_000

    /// The clock the pause is measured on, in nanoseconds: the one input
    /// arrives on (``EnvironmentValues/eventClockNanos``), set where the control
    /// is drawn (``sync(with:)``). In a running app that is the monotonic
    /// clock; a `TestApp`'s moves only as the test moves it, so a test's
    /// `advance(by:)` between two characters is the pause that parts them.
    /// It read the machine's clock until then, which a test could not move.
    private var clock: () -> UInt64 = { MonotonicClock.nowNanoseconds }

    /// Whether type select is on where the control is drawn
    /// (``EnvironmentValues/isTypeSelectEnabled``, `.typeSelectDisabled(_:)`):
    /// set by the control's render, for event time. Off, ``take(_:)`` takes
    /// nothing, so a typed character goes on to the next handler, and the
    /// control does not hold typed keys (``TypeSelectingFocusHandler``).
    /// Turning it off forgets what was typed.
    package var isEnabled = true {
        didSet { if !isEnabled { reset() } }
    }

    package init() {}

    /// Takes what the environment where the control is drawn says of type
    /// select: whether it is on, and the clock a pause is measured on.
    package mutating func sync(with environment: EnvironmentValues) {
        isEnabled = environment.isTypeSelectEnabled
        clock = environment.eventClockNanos ?? { MonotonicClock.nowNanoseconds }
    }

    /// Forgets what was typed: the next character starts a new prefix.
    package mutating func reset() {
        prefix = ""
        lastKey = nil
    }

    /// Whether the typing burst is over: nothing has been typed, or long
    /// enough ago that the next character starts a new prefix.
    package var burstHasEnded: Bool {
        guard let lastKey else { return true }
        return clock() &- lastKey > Self.timeoutNanos
    }

    /// Whether type select takes `event`: any printable character but Space,
    /// with no Control, Option or ⌘ held — nor one Option composed (`ƒ` for
    /// ⌥F, `KeyEvent.optionComposedKey`), which is the Option chord's to take
    /// where the terminal does not send Option as Alt.
    package static func takes(_ event: KeyEvent) -> Bool {
        guard case .character(let character) = event.key, !event.ctrl, !event.alt, !event.command,
            event.optionComposedKey == nil,
            character != " ", !character.isNewline
        else { return false }
        return character.unicodeScalars.allSatisfy { !$0.properties.isDefaultIgnorableCodePoint && $0.value >= 0x20 }
    }

    /// Takes `event` into the prefix — starting a new one after a pause — if
    /// it is a character type select takes (``takes(_:)``) and type select is
    /// on (``isEnabled``).
    ///
    /// - Returns: Whether the key was taken.
    package mutating func take(_ event: KeyEvent) -> Bool {
        guard isEnabled, Self.takes(event), case .character(let character) = event.key else { return false }
        let now = clock()
        if let lastKey, now &- lastKey > Self.timeoutNanos { prefix = "" }
        lastKey = now
        prefix.append(character)
        return true
    }

    /// The text a menu row or a drop-down option is found by, from its drawn
    /// line: what is written there from its first letter or digit — so not
    /// the space before it, nor a mark or an icon drawn ahead of the title
    /// (a toggle row's `[■]`, a picker option's ✓, an SF Symbol's glyph), as
    /// a desktop menu's type select matches an item's title.
    package static func title(ofDrawn line: String) -> String {
        words(of: line.stripped).map(String.init) ?? ""
    }

    /// `plain` from its first letter or digit, or `nil` where it has none.
    private static func words(of plain: String) -> Substring? {
        plain.firstIndex(where: { $0.isLetter || $0.isNumber }).map { plain[$0...] }
    }

    /// The row `prefix` names among `count` rows: the first, starting at
    /// `current` for a prefix of more than one character (still typing the
    /// same name) and after it for a first character (the next match),
    /// wrapping round, whose text answers to the prefix (``answers(_:to:)``).
    /// `nil` when none does.
    ///
    /// - Parameters:
    ///   - current: The row the cursor or highlight is on, or `nil` for none
    ///     (a first character then starts at the top).
    ///   - text: A row's type-select text, or `nil` for a row type select
    ///     passes over.
    package static func match(
        _ prefix: String, count: Int, current: Int?, text: (Int) -> String?
    ) -> Int? {
        match(prefix, count: count, current: current, columns: 1) { row, _ in text(row) }
    }

    // Probe: Tools/SwiftUIProbes/Type select by a row's text (HUNT-TYPESELECT)/typeselect.swift.
    /// The row `prefix` names among `count` rows of `columns` texts each, a
    /// table's: as ``match(_:count:current:text:)`` takes the rows, a row
    /// answering where any of its texts does, read in column order (`text`'s
    /// second argument). So the rows are taken in turn, each with all its
    /// columns, and a later row's first column never comes before an earlier
    /// row's second: as a macOS table's type select matches any column, row
    /// by row (measured: from the last row of alpha/Bonn, bravo/Rome,
    /// charlie/Oslo, `b` finds Bonn's row before bravo's). A text
    /// that is `nil` or empty takes only its own cell out.
    ///
    /// A prefix no text answers to reads every column of every row; a row
    /// stops at its first column that answers.
    package static func match(
        _ prefix: String, count: Int, current: Int?, columns: Int, text: (_ row: Int, _ column: Int) -> String?
    ) -> Int? {
        match(prefix, count: count, current: current, columns: columns) { row, column, query in
            guard let cellText = text(row, column), !cellText.isEmpty else { return false }
            return query.answers(cellText)
        }
    }

    /// ``match(_:count:current:columns:text:)``, with each cell asked itself
    /// whether it answers to the prefix — as `query` puts it — so a cell
    /// whose text is only partly known can answer from what is known
    /// (``TypeSelectQuery/answers(_:whole:upgrade:)``).
    package static func match(
        _ prefix: String, count: Int, current: Int?, columns: Int,
        answers: (_ row: Int, _ column: Int, _ query: TypeSelectQuery) -> Bool
    ) -> Int? {
        guard count > 0, columns > 0, !prefix.isEmpty else { return nil }
        let query = TypeSelectQuery(prefix)
        let start = current.map { prefix.count > 1 ? $0 : $0 + 1 } ?? 0
        for step in 0..<count {
            let index = (start + step) % count
            for column in 0..<columns where answers(index, column, query) {
                return index
            }
        }
        return nil
    }

    // HUNT-TYPESELECT, 2026-11-30. Probe: Tools/SwiftUIProbes/Type select by a row's text
    // (HUNT-TYPESELECT)/typeselect.swift.
    /// Whether a row whose text is `rowText` answers to `wanted`, a prefix
    /// ``folded(_:)``: its text starts with it, ignoring case and accents —
    /// or, where the text begins with something other than a letter or digit,
    /// its words do (``title(ofDrawn:)``).
    ///
    /// A row that is not a plain `Text` is read as it draws, and its line can
    /// begin with what draws round or ahead of its words: a `Label`'s icon,
    /// an `Image` in a stack, a `Toggle`'s box, a `Button`'s face (`▐ bravo ▌`).
    /// Read whole, no letter would find one, where a macOS list finds each of
    /// these rows by its title (measured).
    /// The line itself still answers, so a name that begins with a mark is
    /// found by the mark too (`#general` by `#`).
    static func answers(_ rowText: String, to wanted: String) -> Bool {
        answers(rowText, to: wanted, count: wanted.count)
    }

    /// ``answers(_:to:)``, with `wanted`'s count, `wantedCount`, counted once
    /// by the caller for every text it asks about.
    static func answers(_ rowText: String, to wanted: String, count wantedCount: Int) -> Bool {
        if let answer = asciiAnswer(rowText, to: wanted, count: wantedCount) { return answer }
        return foldedAnswer(rowText, to: wanted, count: wantedCount)
    }

    // TYPESELECT-FAST.
    /// ``answers(_:to:count:)`` read off the bytes, where every byte it reads
    /// is ASCII: `nil` where one is not, or `wanted` is not.
    ///
    /// The same answer, byte for byte. An ASCII character other than a
    /// carriage return is one byte and one `Character` — so long as the byte
    /// after it is ASCII too, as no combining mark or variation selector is —
    /// and folds to its lowercase (``folded(_:)``), and two ASCII characters
    /// are the same character exactly where they are the same byte. So where
    /// the first `wantedCount` bytes of the text, and the one after them, are
    /// such bytes, the text starts with `wanted` exactly where those bytes,
    /// lowercased, are `wanted`'s; and a letter or a digit is ASCII's
    /// `[A-Za-z0-9]`. A table's search with no match asks every cell of every
    /// row and, kept from key to key (`TypeSelectMemo`), asks nothing else:
    /// folding each cell's first characters into a new string was most of it.
    static func asciiAnswer(_ rowText: String, to wanted: String, count wantedCount: Int) -> Bool? {
        let wantedBytes = wanted.utf8
        guard wantedBytes.count == wantedCount else { return nil }
        let text = rowText.utf8
        // Fewer bytes than `wanted` has characters is fewer characters, and
        // folding makes no more of them (a lowercase mapping is one character,
        // `İ`'s an `i` and a combining dot; accents set aside are marks within
        // one): no text this short starts with `wanted`, nor do its words.
        // Read in constant time, where a burst typed on past every row's
        // words read each row whole.
        if text.count < wantedCount { return false }
        guard let first = text.first else { return nil }
        // The text from its start; then, where it begins with neither a
        // letter nor a digit, from its first that is.
        switch asciiStarts(text, at: text.startIndex, with: wantedBytes) {
        case nil: return nil
        case true?: return true
        case false?: break
        }
        guard Self.isASCIIOther(first) else { return Self.isASCIIWordByte(first) ? false : nil }
        var index = text.startIndex
        while index < text.endIndex {
            let byte = text[index]
            guard byte < 0x80, byte != 0x0D else { return nil }
            if Self.isASCIIWordByte(byte) { return asciiStarts(text, at: index, with: wantedBytes) }
            index = text.index(after: index)
        }
        return false
    }

    /// Whether `text` from `start` starts with `wanted`, lowercased, byte for
    /// byte, or `nil` where a byte read — `wanted`'s count of them and the
    /// one after — is not ASCII or is a carriage return.
    private static func asciiStarts(
        _ text: String.UTF8View, at start: String.UTF8View.Index, with wanted: String.UTF8View
    ) -> Bool? {
        var index = start
        // Read to the end of `wanted` whatever a byte says, so a byte that is
        // not plain ASCII further on still sends the text to the fold.
        var matches = true
        for want in wanted {
            // Shorter than `wanted`, every byte of it read and plain: it
            // cannot start with it.
            guard index < text.endIndex else { return false }
            let byte = text[index]
            guard byte < 0x80, byte != 0x0D, want < 0x80 else { return nil }
            let lowered = (0x41...0x5A).contains(byte) ? byte | 0x20 : byte
            if lowered != want { matches = false }
            index = text.index(after: index)
        }
        if index < text.endIndex {
            let after = text[index]
            guard after < 0x80, after != 0x0D else { return nil }
        }
        return matches
    }

    /// Whether `byte` is an ASCII letter or digit.
    static func isASCIIWordByte(_ byte: UInt8) -> Bool {
        (0x30...0x39).contains(byte) || (0x41...0x5A).contains(byte) || (0x61...0x7A).contains(byte)
    }

    /// Whether `byte` is ASCII, neither a letter nor a digit, and no carriage
    /// return.
    private static func isASCIIOther(_ byte: UInt8) -> Bool {
        byte < 0x80 && byte != 0x0D && !isASCIIWordByte(byte)
    }

    /// ``answers(_:to:count:)`` by folding the text's first characters.
    static func foldedAnswer(_ rowText: String, to wanted: String, count wantedCount: Int) -> Bool {
        if starts(rowText[...], with: wanted, count: wantedCount) { return true }
        guard let first = rowText.first, !first.isLetter, !first.isNumber, let words = words(of: rowText)
        else { return false }
        return starts(words, with: wanted, count: wantedCount)
    }

    /// Whether `text` starts with `wanted`, a prefix ``folded(_:)`` of
    /// `wantedCount` characters: only as many of its characters are folded as
    /// `wanted` has, which no folding makes fewer, so a long row costs no more
    /// than a short one.
    static func starts(_ text: Substring, with wanted: String, count wantedCount: Int) -> Bool {
        folded(text.prefix(wantedCount)).hasPrefix(wanted)
    }

    // Probe: Tools/SwiftUIProbes/Type select by a row's text (HUNT-TYPESELECT)/typeselect.swift.
    // Until HUNT-TYPESELECT (2026-11-30) only case was set aside, and "Ölberg" was found by `ö` alone.
    /// `text` with case and accents set aside, as type select compares a typed
    /// prefix with a row: `é` finds "echo" and `o` finds "Ölberg", as a macOS
    /// list's type select finds them (measured). ASCII text, which has no
    /// accents, is lowercased
    /// without asking Foundation.
    static func folded(_ text: Substring) -> String {
        if text.utf8.allSatisfy({ $0 < 0x80 }) { return text.lowercased() }
        return text.folding(options: .diacriticInsensitive, locale: nil).lowercased()
    }
}
