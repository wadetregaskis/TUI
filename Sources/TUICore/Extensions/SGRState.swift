//  🖥️ TUI — A Terminal UI framework for Swift
//  SGRState.swift
//
//  Created by Wade Tregaskis
//  License: MIT

/// The styling a run of SGR escapes leaves a terminal in, and the shortest
/// sequence that reproduces it.
///
/// ## Why this exists
///
/// "Restore the styling in force at column N" was answered by CONCATENATING
/// every SGR escape before that column and letting the terminal net them. That
/// is correct — an open and its reset cancel — and it is catastrophic when the
/// answer is itself written back into the line.
///
/// `FrameBuffer.insertOverlay` does exactly that: it rebuilds a row as
/// `prefix + overlay + <style at the suffix> + suffix`. Composite a second
/// child into the same row and the style it replays now includes the first
/// child's replay; a third includes the second's, which included the first's.
/// The row DOUBLES per child. Measured on the Example's Layout page, whose
/// custom `Flow` packs ~19 chips onto one line: **1,015,906 bytes for 129
/// visible cells** — 3,942 bytes per cell, against 3.8 for the same chips one
/// per row. A megabyte of escapes for one row is why that page could be watched
/// painting cell by cell.
///
/// Netting the escapes into a state and emitting it once bounds the replay to a
/// handful of codes no matter how many children a row carries.
///
/// ## What is preserved
///
/// The contract is terminal-state equivalence, not byte equality: feeding a
/// terminal the original run and feeding it ``rendered`` must leave the same
/// styling. Everything SGR can express and TUI emits is modelled — the
/// on/off attributes, the 16 foreground and background colours in both
/// brightness ranges, the 256-colour and 24-bit forms of each, and an
/// underline's shape (`4:n`) and colour (SGR 58).
///
/// A code outside that set is passed through verbatim, in order, ahead of the
/// netted state: unknown means "not safe to reason about", and dropping a code
/// is worse than emitting one too many. A colour in ITU T.416's colon form
/// (`38:5:n`, `38:2::r:g:b`, and the same for 48) is not such a code: it is
/// read into the colour it names and spelled again in the semicolon form, which
/// every terminal reads. Passed through, it was a code only a reset ended, and
/// the `39` or `49` after it changed nothing this model held, so it was netted
/// away and the colour ran on.
///
/// ## Representation
///
/// A bitmask, two small colour values and a (nearly always empty) array — no
/// `Set`, no `[String]` per colour. This state is parsed and compared once per
/// CELL by the cell diff, the overlay split, the SGR collapse and the opacity
/// blend, on every frame; with a `Set<Int>` of attributes and parameter lists
/// of strings, every copy retained three heap objects and every `apply` split
/// the sequence into strings and parsed each. Numerals are spelled
/// canonically on the way out (`07` in reads back as `7`), which a terminal
/// cannot tell apart; every test model compares the state, not the spelling.
package struct SGRState: Sendable, Equatable {

    /// The on/off attributes: bit `n` is set when attribute `n` (1...9) is on.
    /// Rendered in ascending order, which is bit order.
    private var attributes: UInt16 = 0

    /// The foreground, or `nil` for the terminal's default.
    private var foreground: Colour?

    /// The background, or `nil` for the terminal's default.
    private var background: Colour?

    /// How an underline in force is drawn, as SGR `4:n` numbers it: 2 double,
    /// 3 curly, 4 dotted, 5 dashed — and 0 for the plain single line of SGR 4.
    /// Always 0 while no underline is in force, so equal states compare equal.
    private var underlineShape: UInt8 = 0

    /// The underline's colour (SGR 58), or `nil` for the text's own (SGR 59).
    /// It outlives the underline, as a terminal's does: SGR 24 ends the line,
    /// not its colour.
    package var underlineColour: Colour?

    /// Codes this model does not understand, kept verbatim and in order.
    /// Readable in the module for the tests that compare two states up to a
    /// code repeated, as a replay repeats one and a netting does not.
    private(set) var passthrough: [String] = []

    /// Whether the state is the terminal's default — nothing to emit.
    package var isDefault: Bool {
        attributes == 0 && foreground == nil && background == nil && underlineColour == nil && passthrough.isEmpty
    }

    package init() {}

    /// The bits each off-code clears.
    ///
    /// 21 is included alongside 22 for bold: ECMA-48 assigns 21 to
    /// double-underline and many terminals treat it as bold-off, so honouring
    /// both is the conservative reading — this is netting, and treating an
    /// off-code as a no-op would leave styling ON that the original cleared.
    private static func attributesOff(by code: Int) -> UInt16 {
        switch code {
        case 21: return bit(1)
        case 22: return bit(1) | bit(2)  // normal intensity: clears bold and dim
        case 23: return bit(3)
        case 24: return bit(4)
        case 25: return bit(5) | bit(6)
        case 27: return bit(7)
        case 28: return bit(8)
        case 29: return bit(9)
        default: return 0
        }
    }

    private static func bit(_ attribute: Int) -> UInt16 { 1 << UInt16(attribute) }

    /// The attributes that put ink on a cell holding nothing but a space:
    /// underline, blink (both), reverse, strike.
    private static let visibleOnBlankCell: UInt16 = bit(4) | bit(5) | bit(6) | bit(7) | bit(9)

    /// Sets the foreground to a colour's SGR parameters — `["31"]`,
    /// `["38", "5", "n"]`, `["38", "2", "r", "g", "b"]` — or to the terminal's
    /// default for `nil` (what SGR 39 does).
    ///
    /// The same state ``apply(_:)`` reaches for `ESC[<parameters>m`. The parse
    /// is the way to learn a colour from text; this is the way to state one
    /// you already hold — `apply` rebuilt and re-split the sequence per cell
    /// of a translucent overlay, 17% of that page's frame. A list that is not
    /// a complete colour is applied as the sequence it spells.
    ///
    /// - Parameter parameters: A well-formed colour parameter list, or `nil`.
    package mutating func setForeground(parameters: [String]?) {
        guard let parameters else {
            foreground = nil
            return
        }
        // An EMPTY list says nothing, and must therefore do nothing. It is not
        // a colour, so it falls to the `apply` below — where it spells
        // `ESC[m`, a bare SGR 0, which resets the WHOLE state. `Color
        // .foregroundCodes()` returns `[]` at `ColorDepth.noColor`, so at the
        // one depth whose entire contract is "emit no colour", asking for a
        // colour stripped the bold, underline and inverse off the cell —
        // `.opacity()` composites through these setters, so a faded heading
        // came back unemphasised. `backgroundEscape(depth:)` already guards the
        // same emptiness on its own path.
        guard !parameters.isEmpty else { return }
        if let colour = Colour(parameters: parameters) {
            foreground = colour
        } else {
            let joined: String = parameters.joined(separator: ";")
            apply("\u{1B}[" + joined + "m")
        }
    }

    /// The background twin of ``setForeground(parameters:)`` (SGR 49 for `nil`).
    package mutating func setBackground(parameters: [String]?) {
        guard let parameters else {
            background = nil
            return
        }
        // See ``setForeground(parameters:)``: an empty list is not a sequence.
        guard !parameters.isEmpty else { return }
        if let colour = Colour(parameters: parameters) {
            background = colour
        } else {
            let joined: String = parameters.joined(separator: ";")
            apply("\u{1B}[" + joined + "m")
        }
    }

    /// Sets the foreground to a colour already reduced to the form this state
    /// keeps, or to the terminal's default (SGR 39) for `nil`.
    ///
    /// The third and last way in, and the cheapest: ``apply(_:)`` is for a
    /// colour that arrives as SGR TEXT, ``setForeground(parameters:)`` for one
    /// that arrives as a parameter LIST, and this for one the caller already
    /// holds as the numbers. Reaching the same state through the list costs an
    /// array and a `String` per code on the way out and an `Int` parse per code
    /// on the way back in — for values that were in hand. The opacity blend
    /// pays that once or twice per CELL of every translucent overlay, which is
    /// what this exists for.
    ///
    /// There is deliberately no depth and no "draw no colour" case here: at
    /// `ColorDepth.noColor` the answer is *change nothing*, which no colour
    /// value can say, so the caller decides before calling. `Color
    /// .foregroundCodes()` says the same thing by returning `[]`, which is why
    /// ``setForeground(parameters:)`` guards emptiness rather than applying it.
    ///
    /// - Parameter colour: The colour, or `nil` for the terminal's default.
    package mutating func setForeground(_ colour: Colour?) {
        foreground = colour
    }

    /// The background twin of ``setForeground(_:)`` (SGR 49 for `nil`).
    ///
    /// - Parameter colour: The colour, or `nil` for the terminal's default.
    package mutating func setBackground(_ colour: Colour?) {
        background = colour
    }

    /// Sets the underline colour (SGR 58, or SGR 59 for `nil`).
    ///
    /// - Parameter colour: The colour, or `nil` for the text's own colour.
    package mutating func setUnderlineColour(_ colour: Colour?) {
        underlineColour = colour
    }

    /// Sets or clears on/off SGR attribute `code` (`1...9`) directly without
    /// formatting or parsing an escape sequence. Setting or clearing underline
    /// (`4`) resets `underlineShape` to a plain single line, matching SGR `4`
    /// and `24`.
    ///
    /// Clearing ends what the attribute's off code (`20 + code`) ends: blink's,
    /// SGR 25, ends rapid blink (`6`) too. Bold and faint share theirs (22),
    /// yet clearing faint here keeps bold, as clearing bold (21) keeps faint.
    package mutating func setAttribute(_ code: Int, enabled: Bool) {
        let bit = Self.bit(code)
        if enabled {
            attributes |= bit
        } else {
            attributes &= ~(code == 2 ? bit : bit | Self.attributesOff(by: 20 + code))
        }
        if code == 4 { underlineShape = 0 }
    }

    /// Folds one complete escape sequence into the state.
    ///
    /// Non-SGR sequences (anything not ending in `m`) are ignored: they move the
    /// cursor or clear the screen, and neither is "styling in force".
    ///
    /// Walks the bytes and folds each parameter into the state as it is read:
    /// no list of parameters, no `String` per code. A parameter that is not a
    /// number, and not a colon form this model reads, is passed through as the
    /// text it was.
    ///
    /// - Parameter sequence: A full escape, `ESC [ … m`.
    package mutating func apply(_ sequence: String) {
        var writes = Writes()
        apply(sequence, noting: &writes)
    }

    /// What an SGR sequence said about the background.
    package enum BackgroundStatement: Sendable, Equatable {
        /// SGR 0 (or an empty parameter): the background back to the terminal's
        /// default, along with everything else.
        case reset
        /// SGR 49: the terminal's own field, stated as a field.
        case terminalDefault
        /// A colour: a named, 256-colour or 24-bit background.
        case colour
    }

    /// Folds `sequence` into the state exactly as ``apply(_:)`` does, and says
    /// what it said about the background — its LAST statement about it, since a
    /// later parameter overrides an earlier one — or `nil` if it said nothing.
    ///
    /// For a caller that tracks one more background than this state holds — the
    /// one its own output has in force — and would otherwise parse every sequence
    /// twice to keep the two in step: after a sequence that said something the
    /// output has exactly this state's background, and after one that said
    /// nothing it has whatever it had.
    ///
    /// - Parameter sequence: A full escape, `ESC [ … m`.
    /// - Returns: What the sequence last said about the background.
    @discardableResult
    package mutating func applyReportingBackground(_ sequence: String) -> BackgroundStatement? {
        var writes = Writes()
        return apply(sequence, noting: &writes)
    }

    /// Folds one complete escape sequence from a contiguous UTF-8 buffer into
    /// the state without allocating a `String`.
    package mutating func apply(utf8 bytes: UnsafeBufferPointer<UInt8>) {
        var writes = Writes()
        _ = unsafe fold(bytes, noting: &writes)
    }

    /// Folds one complete escape sequence from a UTF-8 substring view into
    /// the state without allocating a `String` when storage is contiguous.
    package mutating func apply(utf8 slice: Substring.UTF8View) {
        var writes = Writes()
        let handled = unsafe slice.withContiguousStorageIfAvailable { bytes in
            _ = unsafe fold(bytes, noting: &writes)
        } != nil
        if !handled {
            Array(slice).withUnsafeBufferPointer { _ = unsafe fold($0, noting: &writes) }
        }
    }

    /// Folds `bytes` into the state as ``applyReportingBackground(_:)`` does,
    /// without allocating a `String`.
    @discardableResult
    package mutating func applyReportingBackground(utf8 bytes: UnsafeBufferPointer<UInt8>) -> BackgroundStatement? {
        var writes = Writes()
        return unsafe fold(bytes, noting: &writes)
    }

    /// Whether `bytes` is an SGR reset sequence — `ESC[0m`, `ESC[m`, or any
    /// parameter list whose `;`-separated codes are all empty or zero.
    package static func isReset(utf8 bytes: UnsafeBufferPointer<UInt8>) -> Bool {
        let count = bytes.count
        guard count >= 3, unsafe bytes[0] == 0x1B, unsafe bytes[1] == 0x5B,
            unsafe bytes[count - 1] == 0x6D
        else { return false }
        var cursor = 2
        let end = count - 1
        while cursor < end {
            let byte = unsafe bytes[cursor]
            if byte != 0x30 && byte != 0x3B { return false }  // '0' or ';'
            cursor += 1
        }
        return true
    }

    /// The parameter slice of `bytes` between `ESC[` and `m`, or `nil` when
    /// `bytes` is not framed as an SGR sequence.
    package static func sgrParameters(utf8 bytes: UnsafeBufferPointer<UInt8>) -> UnsafeBufferPointer<UInt8>? {
        let count = bytes.count
        guard count >= 3, unsafe bytes[0] == 0x1B, unsafe bytes[1] == 0x5B,
            unsafe bytes[count - 1] == 0x6D
        else { return nil }
        return unsafe UnsafeBufferPointer(rebasing: bytes[2..<(count - 1)])
    }

    /// Folds `sequence` into the state as ``applyReportingBackground(_:)`` does,
    /// and notes in `writes` what it wrote that the state cannot show: a reset,
    /// and the slots it turned off (``Writes``).
    @discardableResult
    mutating func apply(_ sequence: String, noting writes: inout Writes) -> BackgroundStatement? {
        // Read in place. Until 2026-11-24 every sequence was first parsed into
        // an array of parameters — one allocation per escape, in the collapse,
        // the cell diff, the overlay split and the painters, 2,565 of them in a
        // 120×40 frame — and a colon-form parameter into a `String` and a split
        // (CORE1-10, WRITER-10).
        unsafe sequence.withUTF8Buffer { unsafe fold($0, noting: &writes) }
    }

    /// A `38`, `48` or `58` in the `;` form, whose arguments are the
    /// parameters after it: a selector (`5` or `2`), then one index or three
    /// channels. Held while they are read, so a parameter can be folded the
    /// moment it is parsed.
    private struct ExtendedColour {
        /// The introducer, or 0 when no colour is being read.
        var introducer = 0
        /// `5` or `2` once read; 0 while the selector is awaited.
        var selector = 0
        /// The arguments read after the selector, and how many it takes.
        var count = 0
        var needed = 0
        /// False once an argument is not a number: the group is consumed and
        /// ignored, as a malformed colour is.
        var valid = true
        var first = 0
        var second = 0
        var third = 0
    }

    /// One parameter, as the walk reads it: a number (an empty one is 0), or
    /// the bytes of one that is not.
    private enum Parameter {
        case number(Int)
        case text(Range<Int>)
    }

    /// Folds the parameters of `bytes`, a whole `ESC [ … m`, and returns what
    /// they last said about the background.
    private mutating func fold(
        _ bytes: UnsafeBufferPointer<UInt8>, noting writes: inout Writes
    ) -> BackgroundStatement? {
        let count = bytes.count
        guard count >= 3, unsafe bytes[0] == 0x1B, unsafe bytes[1] == 0x5B,
            unsafe bytes[count - 1] == 0x6D
        else { return nil }
        // CSI private-parameter sequences (e.g. `ESC[>4;2m`, `ESC[?4m`) are
        // not SGR and must not mutate styling state.
        if count > 3 {
            let first = unsafe bytes[2]
            if first >= 0x3C && first <= 0x3F { return nil }
        }
        var cursor = 2
        let end = count - 1
        var statement: BackgroundStatement?
        var group = ExtendedColour()
        while true {
            let start = cursor
            let (value, numeric, fieldEnd) =
                unsafe Self.decimalField(bytes, from: start, to: end, endedBy: 0x3B)  // ';'
            cursor = fieldEnd
            // An empty parameter — a bare ESC[m, an empty slot — is 0.
            let parameter: Parameter = cursor == start || numeric ? .number(value) : .text(start..<cursor)
            unsafe fold(parameter, of: bytes, group: &group, statement: &statement, noting: &writes)
            guard cursor < end else { break }
            cursor += 1
            if cursor == end {  // a trailing ';'
                unsafe fold(.number(0), of: bytes, group: &group, statement: &statement, noting: &writes)
                break
            }
        }
        // A colour still awaiting arguments is incomplete, and ignored.
        return statement
    }

    /// Folds one parameter, in the context of the `;`-form colour, if any, it
    /// belongs to.
    private mutating func fold(
        _ parameter: Parameter, of bytes: UnsafeBufferPointer<UInt8>, group: inout ExtendedColour,
        statement: inout BackgroundStatement?, noting writes: inout Writes
    ) {
        if group.introducer != 0 {
            if group.selector == 0 {
                // The selector, or not a colour: an introducer followed by
                // anything else is consumed alone, and what follows it is a
                // parameter of its own.
                if case .number(let selector) = parameter, selector == 5 || selector == 2 {
                    group.selector = selector
                    group.needed = selector == 5 ? 1 : 3
                    return
                }
                group = ExtendedColour()
            } else {
                // An argument, whatever it holds: the colour's span is its
                // selector's, so a malformed argument is consumed with it.
                if case .number(let value) = parameter {
                    switch group.count {
                    case 0: group.first = value
                    case 1: group.second = value
                    default: group.third = value
                    }
                } else {
                    group.valid = false
                }
                group.count += 1
                guard group.count == group.needed else { return }
                if group.valid {
                    if group.selector == 5, let index = UInt8(exactly: group.first) {
                        setExtendedColour(.indexed(index), introducer: group.introducer, statement: &statement, noting: &writes)
                    } else if group.selector == 2,
                        let red = UInt8(exactly: group.first), let green = UInt8(exactly: group.second),
                        let blue = UInt8(exactly: group.third)
                    {
                        setExtendedColour(
                            .rgb(red, green, blue), introducer: group.introducer, statement: &statement, noting: &writes)
                    }
                }
                group = ExtendedColour()
                return
            }
        }
        switch parameter {
        case .text(let range):
            guard unsafe !applySubparameters(bytes, range, statement: &statement, noting: &writes) else { return }
            passthrough.append(unsafe String.utf8Decoded(UnsafeBufferPointer(rebasing: bytes[range])))
        case .number(let value):
            apply(value, group: &group, statement: &statement, noting: &writes)
        }
    }

    /// Folds one numeric parameter.
    private mutating func apply(
        _ value: Int, group: inout ExtendedColour, statement: inout BackgroundStatement?, noting writes: inout Writes
    ) {
        switch value {
        case 0:
            self = Self()
            statement = .reset
            writes = Writes(reset: true)
        case 1...9, 21, 22, 23, 24, 25, 27, 28, 29, 59:
            applyAttribute(value, noting: &writes)
        case 30...37, 90...97:
            foreground = .named(UInt8(value))
            writes.foreground = false
        case 39:
            foreground = nil
            writes.foreground = true
        case 40...47, 100...107:
            background = .named(UInt8(value))
            statement = .colour
            writes.background = false
        case 49:
            background = nil
            statement = .terminalDefault
            writes.background = true
        case 38, 48, 58:
            group = ExtendedColour()
            group.introducer = value
        default:
            passthrough.append(String(value))
        }
    }

    /// Puts a colour read from a 38, 48 or 58 in its slot.
    private mutating func setExtendedColour(
        _ colour: Colour, introducer: Int, statement: inout BackgroundStatement?, noting writes: inout Writes
    ) {
        switch introducer {
        case 38:
            foreground = colour
            writes.foreground = false
        case 48:
            background = colour
            statement = .colour
            writes.background = false
        default:
            underlineColour = colour
            writes.underlineColour = false
        }
    }

    /// Folds an attribute's on or off code, or 59, which clears the
    /// underline's colour. A plain 4 is a single line, whatever shape one
    /// before it had, and 24 ends the line in every shape.
    private mutating func applyAttribute(_ code: Int, noting writes: inout Writes) {
        switch code {
        case 1...9:
            attributes |= Self.bit(code)
            writes.attributes &= ~Self.bit(code)
            if code == 4 { underlineShape = 0 }
        case 59:
            underlineColour = nil
            writes.underlineColour = true
        default:
            attributes &= ~Self.attributesOff(by: code)
            writes.attributes |= Self.attributesOff(by: code)
            if code == 24 { underlineShape = 0 }
        }
    }

    /// Folds one parameter with colon-separated arguments that this model
    /// reads — an underline's shape, `4:n`, or a colour: the underline's,
    /// `58:5:n`, `58:2::r:g:b` (or `58:2:r:g:b`, without the colour-space
    /// slot), and the foreground's and background's in the same forms, `38:…`
    /// and `48:…` — and says whether it was one. Any other is left for the
    /// passthrough.
    ///
    /// Read in place, as the `;` parameters are. An argument is a number when
    /// it is digits and nothing else: a sign is not an SGR parameter byte, so
    /// `4:+3` is a code this model does not read, where `UInt8("+3")` once
    /// read it as 3.
    ///
    /// - Parameter statement: Set as ``apply(_:)``'s `;` form sets it, when the
    ///   parameter states a background.
    private mutating func applySubparameters(
        _ bytes: UnsafeBufferPointer<UInt8>, _ range: Range<Int>, statement: inout BackgroundStatement?,
        noting writes: inout Writes
    ) -> Bool {
        // The leading field names the attribute, spelled exactly: `04:3` is not
        // an underline's shape.
        let (lead, leadEnd) = unsafe Self.colonField(bytes, from: range.lowerBound, to: range.upperBound)
        guard let lead, leadEnd < range.upperBound,
            leadEnd - range.lowerBound == (lead == 4 ? 1 : 2),
            lead == 4 || lead == 38 || lead == 48 || lead == 58
        else { return false }
        guard let arguments = unsafe ColonArguments(bytes, from: leadEnd, to: range.upperBound) else { return false }
        if lead == 4 { return applyUnderlineShape(arguments, noting: &writes) }
        guard let colour = arguments.colour else { return false }
        setExtendedColour(colour, introducer: lead, statement: &statement, noting: &writes)
        return true
    }

    /// Folds `4:n`, an underline's shape, and says whether it was one: a single
    /// argument, 0 (none) to 5.
    private mutating func applyUnderlineShape(_ arguments: ColonArguments, noting writes: inout Writes) -> Bool {
        guard arguments.count == 1, let shape = arguments.values.0, shape <= 5 else { return false }
        if shape == 0 {
            attributes &= ~Self.bit(4)
            writes.attributes |= Self.bit(4)
            underlineShape = 0
        } else {
            attributes |= Self.bit(4)
            writes.attributes &= ~Self.bit(4)
            underlineShape = shape == 1 ? 0 : UInt8(shape)
        }
        return true
    }

    /// The arguments after a colon-form parameter's leading field, read in
    /// place: at most five (`2::r:g:b`), each a number or `nil`.
    private struct ColonArguments {
        var values: (Int?, Int?, Int?, Int?, Int?) = (nil, nil, nil, nil, nil)
        var count = 0

        /// The arguments from `start`, the `:` after the leading field, to
        /// `end`, or `nil` when there are more than five.
        init?(_ bytes: UnsafeBufferPointer<UInt8>, from start: Int, to end: Int) {
            var cursor = start
            while cursor < end {
                guard count < 5 else { return nil }
                let (value, fieldEnd) = unsafe SGRState.colonField(bytes, from: cursor + 1, to: end)
                switch count {
                case 0: values.0 = value
                case 1: values.1 = value
                case 2: values.2 = value
                case 3: values.3 = value
                default: values.4 = value
                }
                count += 1
                cursor = fieldEnd
            }
        }

        /// The colour they name after a 38, 48 or 58 — `5:i`, `2::r:g:b` or
        /// `2:r:g:b` — or `nil` for one this model does not read.
        var colour: Colour? {
            switch (values.0, count) {
            case (5, 2):
                guard let raw = values.1, let index = UInt8(exactly: raw) else { return nil }
                return .indexed(index)
            case (2, 4):
                guard let rawRed = values.1, let rawGreen = values.2, let rawBlue = values.3,
                    let red = UInt8(exactly: rawRed), let green = UInt8(exactly: rawGreen),
                    let blue = UInt8(exactly: rawBlue)
                else { return nil }
                return .rgb(red, green, blue)
            case (2, 5):
                guard let rawRed = values.2, let rawGreen = values.3, let rawBlue = values.4,
                    let red = UInt8(exactly: rawRed), let green = UInt8(exactly: rawGreen),
                    let blue = UInt8(exactly: rawBlue)
                else { return nil }
                return .rgb(red, green, blue)
            default:
                return nil
            }
        }
    }

    /// The colon-separated field starting at `start`: its value, or `nil` when
    /// it is empty or not all digits, and the offset of the `:` that ends it
    /// (or `end`).
    private static func colonField(
        _ bytes: UnsafeBufferPointer<UInt8>, from start: Int, to end: Int
    ) -> (value: Int?, end: Int) {
        let (value, numeric, cursor) = unsafe decimalField(bytes, from: start, to: end, endedBy: 0x3A)  // ':'
        return (numeric && cursor > start ? value : nil, cursor)
    }

    /// The field of an SGR's parameters that starts at `start`: the bytes up to the next `terminator` (`;`
    /// between parameters, `:` between a colon form's fields) or to `end`. Its value where it is a number,
    /// which an empty field is (0); `numeric` false where any byte of it is not a digit, or where it runs past
    /// nine digits, when it is read as text and never as a number; and the offset of what ended it.
    ///
    /// The one reading of a decimal that ``apply(_:)``, a colon form's fields and the last reset's search
    /// (`endOfLastReset`) share, so that what is a number to one is a number to all three.
    @inline(__always)
    static func decimalField(
        _ bytes: UnsafeBufferPointer<UInt8>, from start: Int, to end: Int, endedBy terminator: UInt8
    ) -> (value: Int, numeric: Bool, end: Int) {
        var cursor = start
        var value = 0
        var numeric = true
        while cursor < end, unsafe bytes[cursor] != terminator {
            let byte = unsafe bytes[cursor]
            if numeric, byte >= 0x30, byte <= 0x39, value < 100_000_000 {
                value = value * 10 + Int(byte - 0x30)
            } else {
                numeric = false
            }
            cursor += 1
        }
        return (value, numeric, cursor)
    }

    /// The shortest sequence that puts a default terminal into this state, or
    /// the empty string for the default state.
    package var rendered: String {
        guard !isDefault else { return "" }
        return "\u{1B}[" + parameters + "m"
    }

    /// The netted parameters, `;`-separated: passthrough first, then the
    /// attributes, then the colours.
    ///
    /// Ascending attribute order, so the same state always renders identically
    /// — an unstable rendering would make buffers that ARE equal compare
    /// unequal and defeat the render memo.
    package var parameters: String {
        var bytes: [UInt8] = []
        appendParameters(to: &bytes)
        return String.utf8Decoded(bytes)
    }

    /// Appends ``parameters`` to `bytes`, as UTF-8.
    private func appendParameters(to bytes: inout [UInt8]) {
        let start = bytes.count
        for (index, code) in passthrough.enumerated() {
            if index > 0 { bytes.append(0x3B) }
            bytes.append(contentsOf: code.utf8)
        }
        var attribute = 1
        while attribute <= 9 {
            if attributes & Self.bit(attribute) != 0 {
                if bytes.count > start { bytes.append(0x3B) }
                appendAttribute(attribute, to: &bytes)
            }
            attribute += 1
        }
        if let foreground {
            if bytes.count > start { bytes.append(0x3B) }
            foreground.append(to: &bytes, introducer: 38)
        }
        if let background {
            if bytes.count > start { bytes.append(0x3B) }
            background.append(to: &bytes, introducer: 48)
        }
        if let underlineColour {
            if bytes.count > start { bytes.append(0x3B) }
            var code = ""
            underlineColour.appendUnderlineColour(to: &code)
            bytes.append(contentsOf: code.utf8)
        }
    }

    /// Appends the code that turns `attribute` on: its number, and for an
    /// underline drawn other than single, `4:n`.
    private func appendAttribute(_ attribute: Int, to bytes: inout [UInt8]) {
        if attribute == 4, underlineShape != 0 {
            bytes.append(contentsOf: [0x34, 0x3A])  // 4:
            bytes.appendDecimal(Int(underlineShape))
        } else {
            bytes.appendDecimal(attribute)
        }
    }

    /// The shortest sequence that takes a terminal from `previous` to this
    /// state, or the empty string when they are the same.
    ///
    /// A delta — only the components that changed — where one can be spelled:
    /// attributes that went OFF use standard ECMA-48 off-codes (`22` for bold
    /// and/or faint, `23`, `24`, `25`, `27`, `28`, `29` — never `21`) when
    /// shorter than a reset-prefixed absolute, keeping the reset whenever
    /// passthrough codes differ or an underline colour is in play (Apple
    /// Terminal's `58;2;...` stray-faint quirk).
    package func rendered(changingFrom previous: Self) -> String {
        var bytes: [UInt8] = []
        appendRendered(changingFrom: previous, to: &bytes)
        return String.utf8Decoded(bytes)
    }

    // Profiled (Stress app-shapes/pixel-timeline-scroll, 200 × 50, release): the
    // writer's collapse of a row whose colour changes at every cell spelled each
    // change as Strings, a String a number, joined and copied into its bytes:
    // 16.2% of a frame under `rendered(changingFrom:)`.
    /// Appends ``rendered(changingFrom:)`` to `bytes`, as UTF-8, with no String
    /// made on the way.
    package func appendRendered(changingFrom previous: Self, to bytes: inout [UInt8]) {
        guard self != previous else { return }
        let turnedOff = previous.attributes & ~attributes
        // Keep a reset when unknown passthrough codes change, or when an
        // attribute turns off while an underline colour is active (Apple
        // Terminal leaves a stray faint latched after `58;2;...` unless reset).
        guard previous.passthrough == passthrough,
            turnedOff == 0 || (previous.underlineColour == nil && underlineColour == nil)
        else {
            appendFromAReset(to: &bytes)
            return
        }

        let start = bytes.count
        bytes.append(contentsOf: [0x1B, 0x5B])  // ESC[
        let codes = bytes.count
        var turnedOn = attributes & ~previous.attributes
        if turnedOff != 0 {
            appendAttributeOffCodes(turnedOff, restatingInto: &turnedOn, to: &bytes, codesFrom: codes)
        }
        // An underline that stays on in another shape is stated again.
        if underlineShape != previous.underlineShape { turnedOn |= attributes & Self.bit(4) }
        var attribute = 1
        while attribute <= 9 {
            if turnedOn & Self.bit(attribute) != 0 {
                if bytes.count > codes { bytes.append(0x3B) }
                appendAttribute(attribute, to: &bytes)
            }
            attribute += 1
        }
        let clearsAColour = appendColourChanges(from: previous, to: &bytes, codesFrom: codes)
        // Unreachable — equal attributes, shape and colours with equal
        // passthrough IS equality — but a delta that says nothing would silently
        // leave the previous styling in force, so spend the bytes rather than
        // trust the reasoning.
        guard bytes.count > codes else {
            bytes.removeSubrange(start...)
            appendFromAReset(to: &bytes)
            return
        }
        bytes.append(0x6D)  // m
        // A delta that only turns things on names a subset of what the absolute
        // names, spelled the same, without the absolute's `0;`: it is shorter,
        // and the absolute need not be built to find that out.
        guard turnedOff != 0 || clearsAColour else { return }
        // Otherwise it is usually shorter, but not always: going back to the
        // default spells out `ESC[22;39;49m` where `ESC[0m` says the same in
        // four bytes. Both are correct, so take whichever is smaller.
        var absolute: [UInt8] = []
        appendFromAReset(to: &absolute)
        if bytes.count - start > absolute.count {
            bytes.removeSubrange(start...)
            bytes.append(contentsOf: absolute)
        }
    }

    /// Appends ECMA-48 off-codes (`22`, `23`, `24`, `25`, `27`, `28`, `29` —
    /// never `21`) for every attribute bit in `turnedOff`. Where an off-code
    /// clears a pair (`22` clears bold + faint; `25` clears blink + rapid blink)
    /// and the sibling remains on in `self`, marks that sibling in `turnedOn`
    /// so it is restated right after.
    private func appendAttributeOffCodes(
        _ turnedOff: UInt16, restatingInto turnedOn: inout UInt16, to bytes: inout [UInt8], codesFrom codes: Int
    ) {
        func emit(_ code: Int) {
            if bytes.count > codes { bytes.append(0x3B) }
            bytes.appendDecimal(code)
        }
        let intensity = Self.bit(1) | Self.bit(2)
        if turnedOff & intensity != 0 {
            emit(22)
            turnedOn |= attributes & intensity
        }
        if turnedOff & Self.bit(3) != 0 { emit(23) }
        if turnedOff & Self.bit(4) != 0 { emit(24) }
        let blink = Self.bit(5) | Self.bit(6)
        if turnedOff & blink != 0 {
            emit(25)
            turnedOn |= attributes & blink
        }
        if turnedOff & Self.bit(7) != 0 { emit(27) }
        if turnedOff & Self.bit(8) != 0 { emit(28) }
        if turnedOff & Self.bit(9) != 0 { emit(29) }
    }

    /// Appends this state as spelled from a reset: `ESC[0m`, or `ESC[0;` and its
    /// parameters, for a terminal in a state nobody has established.
    package func appendFromAReset(to bytes: inout [UInt8]) {
        if isDefault {
            bytes.append(contentsOf: [0x1B, 0x5B, 0x30, 0x6D])  // ESC[0m
        } else {
            bytes.append(contentsOf: [0x1B, 0x5B, 0x30, 0x3B])  // ESC[0;
            appendParameters(to: &bytes)
            bytes.append(0x6D)
        }
    }

    /// Appends the codes for each colour that differs from `previous`'s: the
    /// colour, or its slot's default code (39, 49, 59) where it went, each after
    /// a `;` where `bytes` has codes past `codes` already.
    ///
    /// - Returns: Whether any of them went — a code the absolute does not name.
    private func appendColourChanges(from previous: Self, to bytes: inout [UInt8], codesFrom codes: Int) -> Bool {
        var clears = false
        if foreground != previous.foreground {
            if bytes.count > codes { bytes.append(0x3B) }
            if let foreground {
                foreground.append(to: &bytes, introducer: 38)
            } else {
                bytes.append(contentsOf: [0x33, 0x39])  // 39
                clears = true
            }
        }
        if background != previous.background {
            if bytes.count > codes { bytes.append(0x3B) }
            if let background {
                background.append(to: &bytes, introducer: 48)
            } else {
                bytes.append(contentsOf: [0x34, 0x39])  // 49
                clears = true
            }
        }
        if underlineColour != previous.underlineColour {
            if bytes.count > codes { bytes.append(0x3B) }
            if let underlineColour {
                var code = ""
                underlineColour.appendUnderlineColour(to: &code)
                bytes.append(contentsOf: code.utf8)
            } else {
                bytes.append(contentsOf: [0x35, 0x39])  // 59
                clears = true
            }
        }
        return clears
    }

    /// ``rendered(changingFrom:)`` for bytes a row has yet to be finished with —
    /// where a field is put back after every reset, as the row builder puts the
    /// page back (`FrameDiffWriter.buildLine`) and a painter's persistent fill its
    /// colour.
    ///
    /// There a reset and `ESC[49m` are two fields: the one around the row, and the
    /// terminal's own — on a page with an RGB, two colours. A state with no
    /// background after one that named some is a cell on the field around the row,
    /// so the change is spelled from a reset, never as the delta's `49`, which is
    /// shorter wherever only the field moves and puts the terminal's own there.
    /// Every other change is the shortest, as ``rendered(changingFrom:)`` spells it.
    ///
    /// A cell that states the terminal's own field keeps it as a background of its
    /// own (`.named(49)`, the opacity blend's spelling of a stated 49), so the cell
    /// after it that names none is a change from a field too.
    ///
    /// - Parameters:
    ///   - previous: The state the row is in.
    ///   - resetRestoresAField: Whether a reset here will have a field put back
    ///     after it; without, exactly ``rendered(changingFrom:)``.
    /// - Returns: The escape that takes the row to this state.
    package func rendered(changingFrom previous: Self, resetRestoresAField: Bool) -> String {
        guard resetRestoresAField, background == nil, previous.background != nil else {
            return rendered(changingFrom: previous)
        }
        return isDefault ? "\u{1B}[0m" : "\u{1B}[0;" + parameters + "m"
    }

    /// Whether a cell holding nothing but a space looks the same under this
    /// state as under `other`: the background, the attributes that put ink on
    /// a blank cell, and — only when one of those is on — the foreground they
    /// draw in. A passthrough code is unknown and might draw, so it counts.
    package func paintsBlankCellsIdentically(to other: Self) -> Bool {
        guard background == other.background,
            passthrough.isEmpty, other.passthrough.isEmpty
        else { return false }
        let mine = attributes & Self.visibleOnBlankCell
        guard mine == other.attributes & Self.visibleOnBlankCell else { return false }
        // An underline on a blank cell is drawn in its shape and its colour.
        if mine & Self.bit(4) != 0,
            underlineShape != other.underlineShape || underlineColour != other.underlineColour
        {
            return false
        }
        // Those attributes draw in the foreground colour (or, for reverse, AS
        // the background), so with any of them in force the foreground is as
        // visible as the background is.
        return mine == 0 || foreground == other.foreground
    }

    /// Whether reverse video (SGR 7) is in force.
    package var reversesVideo: Bool { attributes & Self.bit(7) != 0 }

    /// Whether bold (SGR 1) is in force.
    package var isBold: Bool { attributes & Self.bit(1) != 0 }

    /// Whether faint (SGR 2) is in force.
    package var isFaint: Bool { attributes & Self.bit(2) != 0 }

    /// Whether italic (SGR 3) is in force.
    package var isItalic: Bool { attributes & Self.bit(3) != 0 }

    /// Whether strikethrough (SGR 9) is in force.
    package var isStruckThrough: Bool { attributes & Self.bit(9) != 0 }

    /// The underline in force, as SGR `4:n` numbers its shape (1 single, 2
    /// double, 3 curly, 4 dotted, 5 dashed), or `nil` for none.
    package var underline: Int? {
        guard attributes & Self.bit(4) != 0 else { return nil }
        return underlineShape == 0 ? 1 : Int(underlineShape)
    }

    /// Whether an attribute in force draws in the foreground colour on a blank
    /// cell — underline, blink, strike — so the foreground is visible there.
    package var paintsInkOnBlankCell: Bool {
        attributes & (Self.bit(4) | Self.bit(5) | Self.bit(6) | Self.bit(9)) != 0
    }

    /// Whether a background colour is in force (as opposed to the default).
    package var namesBackground: Bool { background != nil }

    /// The background in force, or `nil` for the terminal's default — the value
    /// ``renderedBackground`` spells, for a caller that compares backgrounds
    /// cell by cell and would otherwise build a `String` per cell to do it.
    package var backgroundColour: Colour? { background }

    /// The foreground in force, or `nil` for the terminal's default — the ink
    /// twin of ``backgroundColour``, for the same kind of caller.
    package var foregroundColour: Colour? { foreground }

    /// The underline colour in force, where it is a palette index, which is how
    /// a Kitty placeholder cell names a placement.
    package var underlineColourIndex: Int? {
        if case .indexed(let index)? = underlineColour { return Int(index) }
        return nil
    }

    /// `colour` as the escape that puts it in force as the background: what
    /// ``renderedBackground`` spells for a state holding it, and `ESC[49m` for
    /// `nil`, which the rendered form spells as nothing because it starts from
    /// the default and this may not.
    static func backgroundEscape(_ colour: Colour?) -> String {
        guard let colour else { return "\u{1B}[49m" }
        var escape = "\u{1B}["
        colour.append(to: &escape, introducer: 48)
        return escape + "m"
    }

    /// Just the background, as a sequence — what a padded run needs restored
    /// under it — or the empty string when the default is in force.
    package var renderedBackground: String {
        guard let background else { return "" }
        var parameters = ""
        background.append(to: &parameters, introducer: 48)
        return "\u{1B}[" + parameters + "m"
    }
}

// MARK: - Reading the state

extension SGRState {
    /// Whether the attribute SGR `code` turns on is in force: 1 bold, 2 dim,
    /// 3 italic, 4 underline, 5 and 6 blink, 7 reverse, 8 hidden, 9 strike.
    package func isOn(_ code: Int) -> Bool {
        (1...9).contains(code) && attributes & Self.bit(code) != 0
    }
}
