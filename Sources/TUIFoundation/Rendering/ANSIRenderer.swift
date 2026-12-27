//  🖥️ TUI — A Terminal UI framework for Swift
//  ANSIRenderer.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation

// Made `@usableFromInline` in module split step A3.
/// Generates ANSI escape codes for terminal formatting.
///
/// `ANSIRenderer` translates `TextStyle` and `Color` into the corresponding
/// ANSI escape sequences that are understood by most terminals.
///
/// `@usableFromInline`, with ``reset`` and
/// ``colorize(_:foreground:background:bold:underline:faint:inverted:)``: the
/// `@inlinable` members of `ClaimingRow` call them.
@usableFromInline
package enum ANSIRenderer {
    /// The escape character for ANSI sequences.
    static let escape = "\u{1B}"

    /// The Control Sequence Introducer (CSI).
    static let csi = "\(escape)["

    /// Reset code that clears all formatting.
    @usableFromInline package static let reset = "\(csi)0m"

    /// SGR 39: the terminal's own foreground again, everything else left in
    /// force — what closes a run of ink without ending the background it is
    /// drawn over, as a ``reset`` would.
    package static let defaultForeground = "\(csi)39m"

    /// Dim/faint text style code.
    static let dim = "\(csi)2m"

    /// Bold text style code.
    static let bold = "\(csi)1m"

    // MARK: - SGR Style Codes

    /// Named constants for ANSI SGR (Select Graphic Rendition) attribute codes.
    ///
    /// These replace bare string literals like `"1"`, `"7"` in `styleSequence(for:)`.
    private enum StyleCode {
        static let bold = "1"
        static let dim = "2"
        static let italic = "3"
        static let underline = "4"
        static let blink = "5"
        static let inverse = "7"
        static let strikethrough = "9"
    }

    // MARK: - Cursor Control

    /// Hides the cursor.
    package static let hideCursor = "\(csi)?25l"

    /// Shows the cursor.
    package static let showCursor = "\(csi)?25h"

    // MARK: - Alternate Screen Buffer

    /// Enters the alternate screen buffer.
    package static let enterAlternateScreen = "\(csi)?1049h"

    /// Exits the alternate screen buffer.
    package static let exitAlternateScreen = "\(csi)?1049l"
}

// MARK: - Internal API

extension ANSIRenderer {
    /// Renders text with the specified style.
    ///
    /// - Parameters:
    ///   - text: The text to render.
    ///   - style: The TextStyle to apply.
    /// - Returns: The formatted string with ANSI codes.
    package static func render(_ text: String, with style: TextStyle) -> String {
        wrap(text, in: styleSequence(for: style))
    }

    /// `text` styled by an introducer already derived with
    /// ``styleSequence(for:)``: `sequence + text + reset`, or `text` untouched
    /// when there is no sequence — byte for byte what ``render(_:with:)``
    /// produces for the style the sequence was derived from, because `render`
    /// is this.
    ///
    /// For a caller drawing several strings in one style, which derives the
    /// sequence once instead of once per string.
    package static func wrap(_ text: String, in sequence: String?) -> String {
        guard let sequence else { return text }
        return "\(sequence)\(text)\(reset)"
    }

    /// The SGR introducer ``render(_:with:)`` would emit for `style`, or `nil`
    /// when the style is empty — the case where `render` returns its text
    /// untouched.
    ///
    /// Exposed so a caller styling **many** strings the same way can build the
    /// sequence once and wrap each of them as `sequence + text + reset`, which
    /// is byte-for-byte what `render` produces. Every `render` call otherwise
    /// rebuilds the identical `TextStyle`, re-derives its codes and re-joins
    /// them: a `Table` row colours every cell with the same foreground, so a
    /// 6-column table did that six times per row, per frame.
    ///
    /// Written straight into one string, parameter by parameter: the same codes
    /// in the same order — the attributes, then the foreground, then the
    /// background — `;`-separated inside `ESC[`…`m`, which is byte for byte the
    /// `csi + codes.joined(separator: ";") + "m"` this used to build. What it no
    /// longer builds is that codes array, the colour's own array it grew by, the
    /// join and the interpolation: four or five allocations per call, 4.5% of a
    /// `menus` frame and 4.3% of a `markdown` one. `SGRStyleSequenceTests` pins
    /// the two spellings equal.
    package static func styleSequence(for style: TextStyle) -> String? {
        // Max possible length for any TextStyle is 70 bytes (`ESC[` + all 7
        // attributes + 24-bit fg + 24-bit bg + 24-bit underline colour + `m`).
        // Writing into a stack buffer avoids `String(UInt8)` and repeated
        // `String.+=` calls while keeping `<= 15`-byte sequences as inline
        // small Strings (zero heap allocations) and allocating exact size once
        // for longer truecolour sequences.
        withUnsafeTemporaryAllocation(of: UInt8.self, capacity: 80) { buffer in
            var writer = unsafe SGRByteWriter(buffer)
            if style.isBold == true { unsafe writer.addASCII(0x31) }  // "1"
            if style.isDim == true { unsafe writer.addASCII(0x32) }  // "2"
            if style.isItalic == true { unsafe writer.addASCII(0x33) }  // "3"
            if let line = style.underline.flatMap({ $0 }) { unsafe writer.addUTF8(line.underlineParameter) }
            if style.isBlink { unsafe writer.addASCII(0x35) }  // "5"
            if style.isInverted { unsafe writer.addASCII(0x37) }  // "7"
            if style.isStrikethrough == true { unsafe writer.addASCII(0x39) }  // "9"
            // The depth read once a run, and only by a style with a colour. Read per
            // colour, as each emitter's default argument reads it, a run with a
            // foreground and a background read it twice, and `ColorDepth.current` is
            // two task-local reads and two atomic loads (hunt H-93, STYLE-4).
            if style.foregroundColor != nil || style.backgroundColor != nil || style.lineColour != nil {
                let depth = ColorDepth.current
                if let foreground = style.foregroundColor {
                    checkOpaque(foreground)
                    unsafe writer.add(foreground.uncheckedForegroundParameters(depth: depth), extendedTens: 0x33)
                }
                if let background = style.backgroundColor {
                    checkOpaque(background)
                    unsafe writer.add(background.uncheckedBackgroundParameters(depth: depth), extendedTens: 0x34)
                }
                // A line's colour needs no check: `Text.LineStyle` keeps it without
                // its alpha, as SGR states it, so it is opaque however it was written.
                if let lineColour = style.lineColour {
                    unsafe writer.addUnderlineColour(lineColour.uncheckedForegroundParameters(depth: depth))
                }
            }
            return unsafe writer.finish()
        }
    }

    /// Reports `colour` if it is translucent: a view painted it without
    /// carrying its alpha to the compositor, so it is about to be drawn opaque.
    ///
    /// The colour emitters assert the same thing, but an assertion is gone from
    /// a release build, where an unmigrated path then drew a translucent colour
    /// at full strength without a word. This is the release build's word: one
    /// report per distinct message through `SoftTrap`, which a debug build stops
    /// at instead. It sits here rather than beside the assertion because
    /// TUIStyling has nothing below it that holds `SoftTrap`, and here is
    /// where every styled run is spelled. Having checked, the renderer spells
    /// the colour through the emitters' unchecked twins
    /// (`Color.uncheckedForegroundParameters(depth:)`), so a test that binds
    /// ``translucentReporter`` sees what a release build draws.
    ///
    /// The test is a byte compare on a branch that is never taken, and the
    /// report sits out of line, so a frame of opaque colours pays only the
    /// compare. (Returning no parameters for alpha 0 instead was measured at
    /// +0.9% to +3.3%; see `Color.foregroundParameters(depth:)`.)
    @inline(__always)
    static func checkOpaque(_ colour: Color) {
        if _slowPath(!colour.isOpaque) { reportTranslucent(colour) }
    }

    /// Where ``reportTranslucent(_:)`` sends a report instead of `SoftTrap`,
    /// while a task binds it: the emitter's test seam.
    ///
    /// A debug build stops at `SoftTrap`'s assertion, so without it no test
    /// could take the path a release build takes — the report, then the colour
    /// spelled at full strength — through ``styleSequence(for:)`` and
    /// ``backgroundCode(for:)`` themselves. Task-local, as the render path's
    /// other reporters are (`AlignmentGuideRun.guideErrorReporter`), so suites
    /// running in parallel do not see each other's reports.
    @TaskLocal static var translucentReporter: TaskLocalReporter<String>?

    /// The out-of-line half of ``checkOpaque(_:)``: the report, to
    /// ``translucentReporter`` when a task binds one, and otherwise through
    /// `SoftTrap`.
    ///
    /// - Parameter colour: The translucent colour.
    @inline(never)
    static func reportTranslucent(_ colour: Color) {
        let message = colour.translucentEmissionMessage
        if let reporter = translucentReporter {
            reporter(message)
        } else {
            SoftTrap.report(message)
        }
    }

    /// Generates the ANSI escape sequence for a background color.
    ///
    /// Use this to set only the background color without other styles.
    ///
    /// - Parameter color: The background color.
    /// - Returns: The ANSI escape sequence.
    package static func backgroundCode(for color: Color) -> String {
        checkOpaque(color)
        let params = color.uncheckedBackgroundParameters()
        guard params != .none else { return "" }
        return withUnsafeTemporaryAllocation(of: UInt8.self, capacity: 24) { buffer in
            var writer = unsafe SGRByteWriter(buffer)
            unsafe writer.add(params, extendedTens: 0x34)
            return unsafe writer.finish() ?? ""
        }
    }

    /// Applies foreground color to a string using `TextStyle` + `render()`.
    ///
    /// This is the centralized replacement for the many per-file
    /// `colorize` / `colorizeBorder` / `colorizeWithForeground` helpers.
    ///
    /// - Parameters:
    ///   - string: The text to colorize.
    ///   - foreground: Optional foreground color.
    ///   - background: Optional background color.
    ///   - bold: Whether to apply bold.
    ///   - underline: Whether to apply underline.
    ///   - faint: Whether to draw it faint (SGR 2).
    ///   - inverted: Whether to reverse the pair (SGR 7). The two colours are STATED
    ///     beside the 7 rather than swapped here, so what the terminal exchanges is
    ///     exactly this pair and not whatever is in force — the reason
    ///     ``applyPersistentReverse(_:ink:field:)`` restates them after every reset.
    ///     That wrapper is for a whole LINE, which has a reset per styled run inside
    ///     it; a run of plain characters has none to survive, so a reversed run comes
    ///     through here and the two spell the same bytes.
    /// - Returns: The ANSI-formatted string.
    @usableFromInline
    package static func colorize(
        _ string: String,
        foreground: Color? = nil,
        background: Color? = nil,
        bold: Bool = false,
        underline: Bool = false,
        faint: Bool = false,
        inverted: Bool = false
    ) -> String {
        var style = TextStyle()
        style.foregroundColor = foreground
        style.backgroundColor = background
        style.isBold = bold
        style.isUnderlined = underline
        if faint { style.isDim = true }
        style.isInverted = inverted
        return render(string, with: style)
    }

    /// Wraps a string in a background color that persists across ANSI resets.
    ///
    /// Every reset inside `string` — however it is spelled, see
    /// ``restating(_:afterResetsIn:)`` — is followed by `bgCode`, so the
    /// background "survives" foreground-color resets.
    /// This is necessary for container backgrounds where inner content contains
    /// its own ANSI reset sequences.
    ///
    /// - Parameters:
    ///   - string: The text to wrap.
    ///   - color: The background color.
    ///   - padding: Spaces to append inside the background — what wrapping
    ///     `string` padded by that many spaces draws, without the padded copy.
    /// - Returns: The string with persistent background applied.
    package static func applyPersistentBackground(_ string: String, color: Color, padding: Int = 0) -> String {
        let bgCode = backgroundCode(for: color)
        return wrapping(string, restoring: bgCode, opening: bgCode, padding: padding, closing: "") ?? string
    }

    /// Wraps a string in faint (SGR 2) that persists across ANSI resets.
    ///
    /// The dim twin of ``applyPersistentBackground(_:color:)``, and needed for
    /// the same reason: a styled line already contains a reset per run, and a
    /// bare `dim … reset` wrapper dies at the first of them. A Table row begins
    /// with a one-cell selection indicator, so the naive wrapper cancelled
    /// itself before a single character of text and the row drew at full
    /// intensity — the "`.dimmed` does not dim" bug.
    ///
    /// - Parameter string: The text to draw faint.
    /// - Returns: The string with persistent dim applied.
    package static func applyPersistentDim(_ string: String) -> String {
        wrapping(string, restoring: dim, opening: dim, padding: 0, closing: reset) ?? string
    }

    /// Wraps a string in bold (SGR 1) that persists across ANSI resets: the
    /// bold twin of ``applyPersistentDim(_:)``, for the same reason.
    ///
    /// What a control that draws its own text — a field's contents, a status
    /// bar's items — does with that text under ``LegibilityWeight/bold``
    /// (`\.legibilityWeight`): its lines of TEXT, never its chrome, so a border
    /// or a bar beside them is not drawn heavier. A run inside that was faint
    /// as a weight should be stepped where it is drawn instead; this only adds.
    ///
    /// - Parameter string: The text to draw bold.
    /// - Returns: The string with persistent bold applied.
    package static func applyPersistentBold(_ string: String) -> String {
        wrapping(string, restoring: bold, opening: bold, padding: 0, closing: reset) ?? string
    }

    // What each host paints for SGR 7: Documentation/Terminals/Terminal compatibility
    // survey.md, "Reverse video (SGR 7)".
    /// Wraps a string in reverse video (SGR 7) over a stated pair, restated after
    /// every reset, and closes it with a reset.
    ///
    /// The reverse twin of ``applyPersistentDim(_:)``, with one difference that is
    /// the point of it: the ink and the field are restated along with the 7, as
    /// `ESC[7;<ink>;<field>m`. A bare 7 exchanges the colours in force, and after a
    /// reset those are the TERMINAL's defaults, not the palette's. A row's padding
    /// is plain spaces after its content's last reset, so restating only the 7
    /// would fill those cells with the terminal's own foreground on a page the
    /// palette paints, and the bar would come out in two colours. With the pair
    /// restated, the 7 exchanges exactly `ink` and `field`, and a 39 or 49 is
    /// emitted only where one of them is the terminal's own colour. Terminals
    /// differ in what they paint for SGR 7.
    ///
    /// A child that states its own colours still reverses its own pair: the
    /// restatement comes before whatever follows the reset.
    ///
    /// - Parameters:
    ///   - string: The text to draw reversed.
    ///   - ink: The colour the text would be drawn in, which reverse video paints
    ///     as the cell.
    ///   - field: The colour the cell would be filled with, which reverse video
    ///     draws the glyph in.
    ///   - padding: Spaces to append inside the reversal, before its closing
    ///     reset — what reversing `string` padded by that many spaces draws,
    ///     without the padded copy.
    /// - Returns: The string with persistent reverse video applied.
    static func applyPersistentReverse(
        _ string: String, ink: Color, field: Color, bold: Bool = false, padding: Int = 0
    ) -> String {
        var style = TextStyle()
        style.isInverted = true
        style.isBold = bold
        style.foregroundColor = ink
        style.backgroundColor = field
        // Never nil: the 7 alone is a code, whatever the depth makes of the colours.
        let opening = styleSequence(for: style) ?? "\(csi)\(StyleCode.inverse)m"
        return wrapping(string, restoring: opening, opening: opening, padding: padding, closing: reset) ?? string
    }

    /// `string` in reverse video over the palette's pair and nothing else: every
    /// colour its own content states is dropped first, so each cell draws `field`'s
    /// colour on `ink`'s — text, secondary text, marks and badges alike.
    ///
    /// The frame a 16-colour row's breath shows where it has run out of colours to
    /// tell its states apart (`RowFills`). ``applyPersistentReverse(_:ink:field:)``
    /// alone reverses each child's OWN pair, so a label in the accent became an
    /// accent-coloured block and the row several colours at once; here the row is one
    /// colour, as a fill would make it, with its content in one other.
    ///
    /// `bold` emboldens every cell as well: the other frame of a cursor row breath on
    /// a terminal that draws no colour (`RowBackground`).
    static func applyReversedPair(_ string: String, ink: Color, field: Color, bold: Bool = false) -> String {
        applyPersistentReverse(droppingColours(string), ink: ink, field: field, bold: bold)
    }

    /// `string` with every colour its SGR sequences state removed — foreground,
    /// background and underline colours, and reverse video — and every other
    /// attribute (bold, dim, italic, underline, resets) kept where it was.
    ///
    /// A sequence left with nothing to say is removed whole: an empty `ESC[m` would be
    /// a reset.
    static func droppingColours(_ string: String) -> String {
        guard string.utf8.contains(0x1B) else { return string }
        func scan(_ bytes: UnsafeBufferPointer<UInt8>) -> String {
            var output: [UInt8] = []
            output.reserveCapacity(bytes.count)
            var index = 0
            while index < bytes.count {
                let plainStart = index
                while index < bytes.count, unsafe bytes[index] != 0x1B {
                    index += 1
                }
                if plainStart < index {
                    unsafe output.append(contentsOf: bytes[plainStart..<index])
                }
                guard index < bytes.count else { break }
                let (end, isSGR) = unsafe String.escapeSequenceEnd(startingAt: index, in: bytes)
                if isSGR, index + 2 < end - 1 {
                    let body = unsafe String(bytes: bytes[(index + 2)..<(end - 1)], encoding: .utf8) ?? ""
                    let kept = keptAttributes(body.split(separator: ";", omittingEmptySubsequences: false))
                    if !kept.isEmpty {
                        output.append(0x1B)
                        output.append(0x5B)
                        for (offset, param) in kept.enumerated() {
                            if offset > 0 { output.append(0x3B) }
                            output.append(contentsOf: param.utf8)
                        }
                        output.append(0x6D)
                    }
                } else {
                    unsafe output.append(contentsOf: bytes[index..<end])
                }
                index = end
            }
            return String(bytes: output, encoding: .utf8) ?? string
        }
        if let contiguous = string.utf8.withContiguousStorageIfAvailable({ unsafe scan($0) }) {
            return contiguous
        }
        return Array(string.utf8).withUnsafeBufferPointer { unsafe scan($0) }
    }

    /// The SGR parameters of `parameters` that are not colours.
    private static func keptAttributes(_ parameters: [Substring]) -> [Substring] {
        var kept: [Substring] = []
        var index = 0
        while index < parameters.count {
            let parameter = parameters[index]
            index += 1
            // `38:2::r:g:b` and its kin: one parameter, its arguments after colons.
            if let colon = parameter.firstIndex(of: ":") {
                if !["38", "48", "58"].contains(parameter[..<colon]) { kept.append(parameter) }
                continue
            }
            let code = Int(parameter) ?? 0
            switch code {
            case 38, 48, 58:
                // `38;5;n` or `38;2;r;g;b`: the arguments are parameters of their own.
                let form = index < parameters.count ? Int(parameters[index]) : nil
                index += form == 5 ? 2 : form == 2 ? 4 : 0
            case 7, 27, 30...37, 39, 40...47, 49, 59, 90...97, 100...107:
                continue
            default:
                kept.append(parameter)
            }
        }
        return kept
    }

    // Until 2026-11-22 only the literal `ESC[0m` and the collapsed `ESC[0;` were seen, so a
    // list row's highlight stopped mid-row after a kept `ESC[m`.
    /// `string` with `restore` re-stated after every reset it contains, in one
    /// pass over the bytes, since it runs once per rebuilt row and once per
    /// animated run patched on every tick (8% of a live frame between them).
    ///
    /// A reset is SGR 0 wherever `SGRState` reads one: `ESC[0m`, git's and
    /// grep's bare `ESC[m`, `ESC[00m`, an empty first slot (`ESC[;1m`), and a
    /// reset in a later parameter (`ESC[1;0m`). A sequence holding one is
    /// rewritten as `ESC[0m`, `restore`, then the parameters after its LAST
    /// reset as a sequence of their own — `ESC[0;31m` as `ESC[0m`, `restore`,
    /// `ESC[31m` — so what the sequence states after the reset still overrides
    /// what is restored, and the parameters before it, which the reset undoes,
    /// are dropped. `collapsingAdjacentSGR()` nets a reset and the styling
    /// after it into that collapsed spelling, and opacity resolution collapses
    /// the rows it rebuilds, so a row through a fade begins its faded span with
    /// it. Every other sequence, the non-SGR ones and a reset's look-alike
    /// inside a hyperlink's payload included, is copied as it is.
    ///
    /// Every spelling counts: were only the literal `ESC[0m` and the collapsed
    /// `ESC[0;` seen, then after a kept `ESC[m` (`.textKeepsEscapeSequences()`
    /// over git's output) a list row's highlight would stop mid-row and the row
    /// builder leave the rest of the row on the terminal's own background.
    /// `RestatingAfterResetsTests` pins this walk to a reference built on the
    /// segment walker.
    ///
    /// - Parameters:
    ///   - string: A styled line or fragment.
    ///   - restore: The sequence to re-state after each reset (a background,
    ///     a dim) — appended verbatim.
    package static func restating(_ restore: String, afterResetsIn string: String) -> String {
        guard !restore.isEmpty else { return string }
        return wrapping(string, restoring: restore, opening: "", padding: 0, closing: "") ?? string
    }

    // Tables stripe by default: decisions A29.
    /// `opening`, then `string` with `restore` re-stated after every reset in
    /// it — ``restating(_:afterResetsIn:)``'s rule, byte for byte — then
    /// `padding` spaces, then `closing`: written into ONE buffer of exactly
    /// that length.
    ///
    /// What every persistent wrapper is (a background, a dim, a reversal), and
    /// those wrap a whole line of a row painted every frame — a selected row,
    /// and, since tables stripe by default, every other row of
    /// a table. Assembled in pieces, as it was, one painted line cost a copy of
    /// the line into a byte array, another of the sequence, an output array
    /// that regrew past four resets, a decode back into a `String` and a
    /// concatenation per piece: nine allocations per striped row of a table
    /// composed cold, by a `malloc_logger` count. Now one, plus the sequence.
    ///
    /// - Parameters:
    ///   - string: A styled line or fragment.
    ///   - restore: What to re-state after each reset; empty re-states nothing
    ///     and leaves a collapsed `ESC[0;…m` whole, as `restating` does.
    ///   - opening: What goes first.
    ///   - padding: How many spaces follow the restated string.
    ///   - closing: What goes last.
    /// - Returns: `nil` when the result would be `string` itself — nothing to
    ///   open, pad or close with, and no reset to restate after — so the
    ///   caller hands back the string it already has, uncopied.
    static func wrapping(
        _ string: String, restoring restore: String, opening: String, padding: Int, closing: String
    ) -> String? {
        var string = string
        var restore = restore
        var opening = opening
        var closing = closing
        let padding = max(0, padding)
        return string.withUTF8 { input in
            restore.withUTF8 { restoreBytes -> String? in
                // Whether any reset was found, not whether the length moved: a
                // reset whose dropped parameters weigh what the restoration does
                // (`ESC[0;000m` restoring `ESC[2m`) is the same length rewritten.
                let (body, rewritten) =
                    unsafe restoreBytes.isEmpty ? (input.count, false) : restated(input, restoring: restoreBytes, into: nil)
                guard rewritten || !opening.isEmpty || padding > 0 || !closing.isEmpty else { return nil }
                return opening.withUTF8 { openingBytes in
                    closing.withUTF8 { closingBytes in
                        let length = openingBytes.count + body + padding + closingBytes.count
                        return String(unsafeUninitializedCapacity: length) { buffer in
                            guard let base = buffer.baseAddress else { return 0 }
                            var cursor = unsafe base
                            func put(_ bytes: UnsafeBufferPointer<UInt8>) {
                                guard let from = bytes.baseAddress, !bytes.isEmpty else { return }
                                unsafe cursor.initialize(from: from, count: bytes.count)
                                unsafe cursor += bytes.count
                            }
                            unsafe put(openingBytes)
                            if restoreBytes.isEmpty {
                                unsafe put(input)
                            } else {
                                unsafe cursor += restated(input, restoring: restoreBytes, into: cursor).length
                            }
                            unsafe cursor.initialize(repeating: 0x20, count: padding)
                            unsafe cursor += padding
                            unsafe put(closingBytes)
                            return length
                        }
                    }
                }
            }
        }
    }

    /// `input` with `restore` written after every reset it contains — the walk
    /// both halves of ``wrapping(_:restoring:opening:padding:closing:)`` share,
    /// so the length it sizes the buffer with and the bytes it writes cannot
    /// disagree: with no `output` it only counts. What a reset is, and what
    /// replaces it, is ``restating(_:afterResetsIn:)``'s rule.
    ///
    /// - Returns: How many bytes the result takes — written to `output` when
    ///   there is one — and whether any reset was rewritten.
    private static func restated(
        _ input: UnsafeBufferPointer<UInt8>, restoring restore: UnsafeBufferPointer<UInt8>,
        into output: UnsafeMutablePointer<UInt8>?
    ) -> (length: Int, rewritten: Bool) {
        var written = 0
        func put(_ bytes: UnsafeBufferPointer<UInt8>) {
            if let output = unsafe output, let from = bytes.baseAddress, !bytes.isEmpty {
                unsafe (output + written).initialize(from: from, count: bytes.count)
            }
            written += bytes.count
        }
        func put(_ first: UInt8, _ second: UInt8) {
            if let output = unsafe output {
                unsafe output[written] = first
                unsafe output[written + 1] = second
            }
            written += 2
        }
        let count = input.count
        var index = 0
        var runStart = 0
        while index < count {
            guard unsafe input[index] == 0x1B else {
                index += 1
                continue
            }
            // The segment walker's rule for where an escape ends, so a
            // hyperlink's payload is stepped over whole.
            let (end, isSGR) = unsafe String.escapeSequenceEnd(startingAt: index, in: input)
            // An SGR is at least `ESC [ m`; its parameters lie between.
            guard isSGR,
                let afterReset = unsafe SGRState.endOfLastReset(
                    inParameters: UnsafeBufferPointer(rebasing: input[(index + 2)..<(end - 1)]))
            else {
                index = end
                continue
            }
            unsafe put(UnsafeBufferPointer(rebasing: input[runStart..<index]))
            put(0x1B, 0x5B)  // ESC [
            put(0x30, 0x6D)  // 0 m
            unsafe put(restore)
            // What the sequence states after its last reset, in a sequence of
            // its own, its `m` included.
            let rest = index + 2 + afterReset
            if rest < end - 1 {
                put(0x1B, 0x5B)
                unsafe put(UnsafeBufferPointer(rebasing: input[rest..<end]))
            }
            index = end
            runStart = end
        }
        unsafe put(UnsafeBufferPointer(rebasing: input[runStart..<count]))
        return (written, runStart > 0)
    }

    // Profiled (Stress app-shapes/pixel-timeline-hover, 200 × 50, release): a
    // canvas's cells spelled as Strings, each number made a String of its own
    // (`swift_int64ToString`) and appended, were 27% of a frame.
    /// Appends the SGR colour introducer for `foreground` and `background` at
    /// `depth` to `output`, a row's UTF-8, as bytes.
    ///
    /// - Returns: `true` if an introducer was written (so the caller must emit
    ///   ``reset`` before changing styles or ending the line), `false` if no
    ///   colour codes apply at `depth`.
    package static func appendColorIntroducer(
        foreground: Color?, background: Color?, depth: ColorDepth, to output: inout [UInt8]
    ) -> Bool {
        guard depth != .noColor else { return false }
        let fgParams: SGRColourParameters
        if let foreground {
            checkOpaque(foreground)
            fgParams = foreground.uncheckedForegroundParameters(depth: depth)
        } else {
            fgParams = .none
        }
        let bgParams: SGRColourParameters
        if let background {
            checkOpaque(background)
            bgParams = background.uncheckedBackgroundParameters(depth: depth)
        } else {
            bgParams = .none
        }
        var opened = false
        appendColourParameters(fgParams, extendedTens: 0x33, opened: &opened, to: &output)  // '3'8
        appendColourParameters(bgParams, extendedTens: 0x34, opened: &opened, to: &output)  // '4'8
        if opened { output.append(0x6D) }  // 'm'
        return opened
    }

    /// Appends one colour's parameters, `extendedTens` the first digit of its
    /// channel's extended introducer (`3` for 38, `4` for 48).
    private static func appendColourParameters(
        _ colour: SGRColourParameters, extendedTens: UInt8, opened: inout Bool, to output: inout [UInt8]
    ) {
        func open() {
            if opened {
                output.append(0x3B)  // ';'
            } else {
                output.append(0x1B)  // ESC
                output.append(0x5B)  // '['
            }
            opened = true
        }
        switch colour {
        case .none:
            return
        case .code(let code):
            open()
            output.appendDecimal(code)
        case .indexed(let index):
            open()
            output.append(contentsOf: [extendedTens, 0x38, 0x3B, 0x35, 0x3B])  // x8;5;
            output.appendDecimal(index)
        // A pattern over parameters already decided, not a colour drawn.
        // swiftlint:disable:next framework_colour_literal
        case .rgb(let red, let green, let blue):
            open()
            output.append(contentsOf: [extendedTens, 0x38, 0x3B, 0x32, 0x3B])  // x8;2;
            output.appendDecimal(red)
            output.append(0x3B)
            output.appendDecimal(green)
            output.append(0x3B)
            output.appendDecimal(blue)
        }
    }

    /// Moves the cursor to the specified position.
    ///
    /// - Parameters:
    ///   - row: The row (1-based).
    ///   - column: The column (1-based).
    /// - Returns: The ANSI escape sequence.
    package static func moveCursor(toRow row: Int, column: Int) -> String {
        "\(csi)\(row);\(column)H"
    }
}

// MARK: - Private Helpers

/// An SGR introducer being written: `ESC[`, then each parameter, `;` between
/// them, and an `m` when it is finished — or nothing at all if no parameter was
/// ever added, which is the `nil` ``ANSIRenderer/styleSequence(for:)`` returns.
///
/// A value with mutating methods rather than a local function capturing the
/// string and a count: a nested function that captures mutable locals is an
/// exclusivity-checked access per call in this codebase's hot paths (the
/// fragments' nested `flush` shows `swift_beginAccess` under it).
///
/// Deliberately NOT `reserveCapacity`d. A bold-only or 16-colour introducer is
/// a few bytes and stays a small string with no allocation at all; a reserve
/// would force it onto the heap (the `Table.alignText` lesson: +2.1% on
/// `table`). A truecolour one outgrows the small form as it is written, which
/// is the one allocation it needs anyway.
/// An SGR introducer written directly into a caller-supplied stack byte buffer:
/// `ESC[`, then each parameter separated by `;`, and a closing `m` on `finish()`.
@unsafe
private struct SGRByteWriter {
    private let buffer: UnsafeMutableBufferPointer<UInt8>
    private var length = 0

    init(_ buffer: UnsafeMutableBufferPointer<UInt8>) {
        unsafe self.buffer = buffer
    }

    @inline(__always)
    private mutating func put(_ byte: UInt8) {
        unsafe buffer[length] = byte
        unsafe length += 1
    }

    @inline(__always)
    private mutating func openParameter() {
        if unsafe length == 0 {
            unsafe put(0x1B)  // ESC
            unsafe put(0x5B)  // '['
        } else {
            unsafe put(0x3B)  // ';'
        }
    }

    @inline(__always)
    private mutating func putUInt8(_ value: UInt8) {
        if value >= 100 {
            unsafe put(0x30 &+ value / 100)
            let rem = value % 100
            unsafe put(0x30 &+ rem / 10)
            unsafe put(0x30 &+ rem % 10)
        } else if value >= 10 {
            unsafe put(0x30 &+ value / 10)
            unsafe put(0x30 &+ value % 10)
        } else {
            unsafe put(0x30 &+ value)
        }
    }

    @inline(__always)
    mutating func addASCII(_ byte: UInt8) {
        unsafe openParameter()
        unsafe put(byte)
    }

    mutating func addUTF8(_ parameter: String) {
        unsafe openParameter()
        for byte in parameter.utf8 {
            unsafe put(byte)
        }
    }

    /// Appends a colour's parameters on the channel `extendedTens` introduces
    /// (`0x33` for `'3'8` foreground, `0x34` for `'4'8` background).
    mutating func add(_ colour: SGRColourParameters, extendedTens: UInt8) {
        switch colour {
        case .none:
            break
        case .code(let code):
            unsafe openParameter()
            unsafe putUInt8(code)
        case .indexed(let index):
            unsafe openParameter()
            unsafe put(extendedTens)
            unsafe put(0x38)  // '8'
            unsafe put(0x3B)  // ';'
            unsafe put(0x35)  // '5'
            unsafe put(0x3B)  // ';'
            unsafe putUInt8(index)
        // A pattern over parameters already decided, not a colour drawn.
        // swiftlint:disable:next framework_colour_literal
        case .rgb(let red, let green, let blue):
            unsafe openParameter()
            unsafe put(extendedTens)
            unsafe put(0x38)  // '8'
            unsafe put(0x3B)  // ';'
            unsafe put(0x32)  // '2'
            unsafe put(0x3B)  // ';'
            unsafe putUInt8(red)
            unsafe put(0x3B)  // ';'
            unsafe putUInt8(green)
            unsafe put(0x3B)  // ';'
            unsafe putUInt8(blue)
        }
    }

    /// Appends a colour as SGR 58 states an underline's: one parameter, its
    /// arguments after colons (`58:5:n`, `58:2::r:g:b`), which a terminal that
    /// does not colour underlines ignores whole — see
    /// `SGRState.Colour.appendUnderlineColour(to:)`.
    mutating func addUnderlineColour(_ colour: SGRColourParameters) {
        switch colour {
        case .none:
            break
        case .code(let code):
            guard (30...37).contains(code) || (90...97).contains(code) else { break }
            unsafe openParameter()
            unsafe put(0x35)  // '5'
            unsafe put(0x38)  // '8'
            unsafe put(0x3A)  // ':'
            unsafe put(0x35)  // '5'
            unsafe put(0x3A)  // ':'
            unsafe putUInt8(code % 10 + (code >= 90 ? 8 : 0))
        case .indexed(let index):
            unsafe openParameter()
            unsafe put(0x35)  // '5'
            unsafe put(0x38)  // '8'
            unsafe put(0x3A)  // ':'
            unsafe put(0x35)  // '5'
            unsafe put(0x3A)  // ':'
            unsafe putUInt8(index)
        // A pattern over parameters already decided, not a colour drawn.
        // swiftlint:disable:next framework_colour_literal
        case .rgb(let red, let green, let blue):
            unsafe openParameter()
            unsafe put(0x35)  // '5'
            unsafe put(0x38)  // '8'
            unsafe put(0x3A)  // ':'
            unsafe put(0x32)  // '2'
            unsafe put(0x3A)  // ':'
            unsafe put(0x3A)  // ':'
            unsafe putUInt8(red)
            unsafe put(0x3A)  // ':'
            unsafe putUInt8(green)
            unsafe put(0x3A)  // ':'
            unsafe putUInt8(blue)
        }
    }

    /// The finished sequence, or `nil` when no parameter was added.
    mutating func finish() -> String? {
        guard unsafe length > 0 else { return nil }
        unsafe put(0x6D)  // 'm'
        return unsafe String.utf8Decoded(UnsafeBufferPointer(start: buffer.baseAddress, count: length))
    }
}
