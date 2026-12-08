//  🖥️ TUI — A Terminal UI framework for Swift
//  PlainTerminalText.swift
//
//  The best we can do for a terminal that truly can't show anything but ASCII, in
//  the same place as what's done for a terminal's other shortcomings: a matter of
//  degrading gracefully, not a look to choose (the owner's ruling, 2026-11-01, that
//  an ASCII-only mode makes no sense). `TUI_PLAIN_TEXT`, which the person sets for
//  such a terminal, is a supported option since 2026-11-19.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUICore
import TUIFoundation
import TUITerminalHost

/// Turns a row on its way to the terminal into ASCII, cell for cell.
///
/// Cell for cell because the frame is already laid out: every view has been measured,
/// and the diff, the mouse and the hit tests all go by those cells. So a character
/// keeps the cells it had, which makes `好`, two cells wide, `ha` rather than `hao`.
package enum PlainTerminalText {
    /// Whether this terminal needs it: `TUI_PLAIN_TEXT` if set to `1`, `transliterate`
    /// or `0`, or else whether the locale names a character set that isn't UTF-8.
    ///
    /// Only one it names. `C` and `POSIX` name none, and are what an `ssh` session to a
    /// box with no locale installed often has, in front of a terminal showing UTF-8
    /// perfectly well.
    static func isNeeded(in environment: [String: String]) -> Bool {
        switch environment["TUI_PLAIN_TEXT"] {
        case "1", "transliterate": return true
        case "0": return false
        default: break
        }
        let locale = ["LC_ALL", "LC_CTYPE", "LANG"].lazy.compactMap { environment[$0] }.first { !$0.isEmpty }
        guard let locale, let dot = locale.firstIndex(of: ".") else { return false }
        let charset = locale[locale.index(after: dot)...].prefix { $0 != "@" }.lowercased()
        return !charset.isEmpty && charset != "utf-8" && charset != "utf8"
    }

    // `TUI_PLAIN_TEXT=transliterate` was built 2026-11-08 and a supported option since 2026-11-19.
    /// Whether text is spelled in ASCII before it's laid out, as well as folded here:
    /// `TUI_PLAIN_TEXT=transliterate`, so only when asked for by name. `你好` is then `ni hao`, six cells, which layout makes room for,
    /// where folding here can only make it `niha`, in the four it was given.
    ///
    /// A value of the same variable rather than one of its own: it's the same question,
    /// what to send a terminal that shows only ASCII, and a second variable would leave
    /// `TUI_PLAIN_TEXT=0` with the transliteration on, which means nothing.
    package static func transliterates(in environment: [String: String]) -> Bool {
        environment["TUI_PLAIN_TEXT"] == "transliterate"
    }

    /// How words are spelled before layout for this terminal: all in ASCII where the
    /// person asked for the transliteration by name; only the key symbols where the
    /// terminal needs plain text otherwise (``isNeeded(in:)``), so `⌥F` is `Alt-F`,
    /// which the folding here, in the one cell `⌥` was laid out in, can't write, or
    /// where its font cannot be relied on for them (``spellsKeysForItsFont(in:)``); as
    /// written everywhere else.
    package static func respelling(in environment: [String: String]) -> Respelling {
        if transliterates(in: environment) { return .all }
        return isNeeded(in: environment) || spellsKeysForItsFont(in: environment) ? .keys : .none
    }

    // The question-mark box: build 26300, read 2026-11-16; see *Terminal compatibility
    // survey*, "Windows Terminal and the classic console".
    /// Whether the key symbols are spelled in ASCII for this terminal's font, though it
    /// shows Unicode: the classic Windows console, unless `TUI_PLAIN_TEXT=0`.
    ///
    /// Its default font, Consolas, has none of `⌃ ⌥ ⇧ ⌘ ↩ ⎋ ⌫`, and the console draws a
    /// glyph its font lacks only from a run of text that has characters the font has
    /// in it: a symbol in a colour of its own, as a shortcut hint draws its key, is a
    /// box with a question mark in it (Windows build 26300). The words themselves draw, so it is only the keys, as for a terminal that shows only ASCII.
    ///
    /// Read from the environment, where the Device Attributes that name the console
    /// are put at startup (`App.seedDiscoveredHost(_:)`).
    static func spellsKeysForItsFont(in environment: [String: String]) -> Bool {
        environment["TUI_PLAIN_TEXT"] != "0" && TerminalHost.detectProgram(environment: environment) == .windowsConsole
    }

    /// What ``respelling(in:)`` answers.
    package enum Respelling: Sendable {
        /// Words as written.
        case none
        /// Only the key symbols spelled in ASCII (``TextSpelling/asciiKeys``).
        case keys
        /// All words spelled in ASCII (``TextSpelling/ascii(_:)``).
        case all
    }

    /// `row` with every character that isn't ASCII replaced by ASCII of the same width.
    /// What isn't a character, the escape sequences, is passed along untouched.
    static func folding(_ row: String) -> String {
        replacingCharacters(in: row) { $0.isASCII ? nil : folded($0) }
    }

    /// `row` with each character `replacement` answers for replaced by what it
    /// answers, and the escape sequences passed along untouched, so a link's
    /// address or a colour is never rewritten as if it were text. A row that is
    /// all ASCII comes back without a walk: what is replaced is never ASCII.
    ///
    /// The walk ``folding(_:)`` makes, and the classic Windows console's stand-ins
    /// for glyphs its font lacks (`FrameDiffWriter.glyphStandIns`).
    static func replacingCharacters(in row: String, _ replacement: (Character) -> String?) -> String {
        guard row.utf8.contains(where: { $0 >= 0x80 }) else { return row }
        var result = ""
        result.reserveCapacity(row.utf8.count)
        var escape = EscapeState.none
        for character in row {
            if !escape.consumes(character), let replaced = replacement(character) {
                result += replaced
            } else {
                result.append(character)
            }
        }
        return result
    }

    /// The ASCII for one character, in exactly the cells it takes.
    static func folded(_ character: Character) -> String {
        let cells = character.terminalWidth
        guard cells > 0 else { return "" }
        // The framework's shapes first, in their one table, then letters.
        let shape = character.unicodeScalars.first.flatMap(TerminalSymbols.ASCII.spelling(of:))
        let spelled = shape ?? letters(character) ?? ""
        return String(spelled.prefix(cells)).padding(toLength: cells, withPad: " ", startingAt: 0)
    }

    /// Letters: `é` to `e`, `ß` to `ss`, and, where Foundation has them, other scripts
    /// to Latin (`你` to `ni`). ICU's rules, which Foundation carries anyway.
    ///
    /// Decomposing first: that's the standard library's own data, so `é` comes out right
    /// whatever a platform's Foundation can do with a transform.
    private static func letters(_ character: Character) -> String? {
        let bare = String(character).decomposedStringWithCanonicalMapping.unicodeScalars.filter(\.isASCII)
        if !bare.isEmpty { return String(String.UnicodeScalarView(bare)) }
        let latin = String(character).applyingTransform(StringTransform("Any-Latin; Latin-ASCII"), reverse: false)
        guard let latin, latin.utf8.allSatisfy({ $0 < 0x80 }) else { return nil }
        return latin
    }

    /// Where the walk is in an escape sequence: CSI up to its final byte; OSC, DCS and
    /// APC up to BEL or ST.
    private enum EscapeState {
        case none, introduced, control, string, stringEscape

        /// Whether `character` is part of a sequence, moving on through it if so.
        mutating func consumes(_ character: Character) -> Bool {
            switch self {
            case .none:
                guard character == "\u{1B}" else { return false }
                self = .introduced
            case .introduced:
                switch character {
                case "[": self = .control
                case "]", "P", "_": self = .string
                default: self = .none
                }
            case .control:
                if let byte = character.asciiValue, (0x40...0x7E).contains(byte) { self = .none }
            case .string:
                if character == "\u{07}" { self = .none } else if character == "\u{1B}" { self = .stringEscape }
            case .stringEscape:
                self = .none
            }
            return true
        }
    }
}

extension EnvironmentValues {
    /// Has the words below spelled as `respelling` says: what a root does with
    /// ``PlainTerminalText/respelling(in:)`` — the app's render loop, a one-off
    /// render's, a headless app's — after the services that publish the locale,
    /// which the transliteration reads.
    package mutating func respell(_ respelling: PlainTerminalText.Respelling) {
        switch respelling {
        case .none: break
        case .keys: spellKeysInASCII()
        case .all: spellTextInASCII()
        }
    }
}
