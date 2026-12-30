//  🖥️ TUI — A Terminal UI framework for Swift
//  SGRState+Colour.swift
//
//  A colour as SGR spells it, and how each slot spells it again.
//
//  Created by Wade Tregaskis
//  License: MIT

/// A byte destination for spelling SGR parameters without intermediate arrays
/// or strings: `[UInt8]` and `ANSIRenderer`'s stack buffer both conform.
package protocol SGRByteSink {
    mutating func put(_ byte: UInt8)
}

extension SGRByteSink {
    /// Writes `value` (0...255) as ASCII decimal digits without allocating.
    @inlinable
    @inline(__always)
    package mutating func putDecimal(_ value: UInt8) {
        if value >= 100 {
            put(0x30 &+ value / 100)
            let rem = value % 100
            put(0x30 &+ rem / 10)
            put(0x30 &+ rem % 10)
        } else if value >= 10 {
            put(0x30 &+ value / 10)
            put(0x30 &+ value % 10)
        } else {
            put(0x30 &+ value)
        }
    }
}

extension [UInt8]: SGRByteSink {
    @inlinable
    @inline(__always)
    package mutating func put(_ byte: UInt8) {
        append(byte)
    }
}

extension SGRState {
    /// A colour as SGR spells it: a named code as given (`31`, `97`, `44`,
    /// `107`), a 256-colour index, or 24-bit components. Which slot it is in
    /// says whether the extended forms render as 38 or 48.
    ///
    /// `package`, not `private`, so a caller already holding a colour in a
    /// richer form can reduce it to these three shapes ONCE and state the
    /// result. `Color` lives in a sibling module this one cannot see (they are
    /// declared as siblings with no dependency either way), so the reduction
    /// cannot happen in here — it happens above both, and this is the shape it
    /// hands down.
    package enum Colour: Sendable, Equatable {
        case named(UInt8)
        case indexed(UInt8)
        case rgb(UInt8, UInt8, UInt8)

        /// Whether this colour has a valid SGR 58 underline-colour spelling
        /// (named codes outside the sixteen ANSI foreground slots 30...37 and
        /// 90...97, such as 39 for terminal default, have none).
        @inlinable
        package var canSpellUnderline: Bool {
            switch self {
            case .named(let code): (30...37).contains(code) || (90...97).contains(code)
            case .indexed, .rgb: true
            }
        }

        /// Writes this colour's SGR parameters into `sink` (`introducer` is `38`
        /// for foreground or `48` for background).
        @inlinable
        package func spell<S: SGRByteSink>(into sink: inout S, introducer: UInt8) {
            switch self {
            case .named(let code):
                sink.putDecimal(code)
            case .indexed(let index):
                sink.putDecimal(introducer)
                sink.put(0x3B)  // ';'
                sink.put(0x35)  // '5'
                sink.put(0x3B)  // ';'
                sink.putDecimal(index)
            case .rgb(let red, let green, let blue):
                sink.putDecimal(introducer)
                sink.put(0x3B)  // ';'
                sink.put(0x32)  // '2'
                sink.put(0x3B)  // ';'
                sink.putDecimal(red)
                sink.put(0x3B)  // ';'
                sink.putDecimal(green)
                sink.put(0x3B)  // ';'
                sink.putDecimal(blue)
            }
        }

        /// Writes this colour as SGR 58 spells an underline colour into `sink`:
        /// ONE parameter, its arguments after colons (`58:5:n`, `58:2::r:g:b`),
        /// which a terminal that does not colour underlines ignores whole.
        ///
        /// Never the semicolon form `58;5;n`, though most terminals that colour
        /// underlines read both. A terminal that does not know 58 reads that
        /// form's arguments as codes of their own: Apple Terminal blinked text
        /// under `4;58;5;196`, and Warp changed the background under
        /// `4:4;58;5;46` — the 5 read as blink, the 46 as a colour — where the
        /// colon form is one parameter they ignore. There is no named form; a
        /// named colour in 30...37 or 90...97 is spelled by its index, and any
        /// other named code (e.g. 39) writes nothing.
        @inlinable
        package func spellUnderline<S: SGRByteSink>(into sink: inout S) {
            switch self {
            case .named(let code):
                guard (30...37).contains(code) || (90...97).contains(code) else { return }
                sink.put(0x35)  // '5'
                sink.put(0x38)  // '8'
                sink.put(0x3A)  // ':'
                sink.put(0x35)  // '5'
                sink.put(0x3A)  // ':'
                sink.putDecimal(code % 10 + (code >= 90 ? 8 : 0))
            case .indexed(let index):
                sink.put(0x35)  // '5'
                sink.put(0x38)  // '8'
                sink.put(0x3A)  // ':'
                sink.put(0x35)  // '5'
                sink.put(0x3A)  // ':'
                sink.putDecimal(index)
            case .rgb(let red, let green, let blue):
                sink.put(0x35)  // '5'
                sink.put(0x38)  // '8'
                sink.put(0x3A)  // ':'
                sink.put(0x32)  // '2'
                sink.put(0x3A)  // ':'
                sink.put(0x3A)  // ':'
                sink.putDecimal(red)
                sink.put(0x3A)  // ':'
                sink.putDecimal(green)
                sink.put(0x3A)  // ':'
                sink.putDecimal(blue)
            }
        }

        /// These parameters as a single `;`-joined string (`introducer` is `38` or `48`).
        @inlinable
        package func parametersString(introducer: UInt8) -> String {
            var bytes: [UInt8] = []
            bytes.reserveCapacity(16)
            spell(into: &bytes, introducer: introducer)
            return String.utf8Decoded(bytes)
        }

        /// The parameters as `apply` would have been given them.
        func codes(introducer: Int) -> [String] {
            switch self {
            case .named(let code): return [String(code)]
            case .indexed(let index): return [String(introducer), "5", String(index)]
            case .rgb(let red, let green, let blue):
                return [String(introducer), "2", String(red), String(green), String(blue)]
            }
        }

        /// Appends the parameters to a sequence under construction.
        func append(to parameters: inout String, introducer: Int) {
            parameters += parametersString(introducer: UInt8(introducer))
        }

        /// Appends the parameters to a sequence under construction, as UTF-8.
        func append(to bytes: inout [UInt8], introducer: Int) {
            spell(into: &bytes, introducer: UInt8(introducer))
        }

        // Warp's reading of `4:4;58;5;46` was the owner's, 2026-10-18.
        /// Appends the parameter as SGR 58 spells an underline colour: ONE
        /// parameter, its arguments after colons — `58:5:n`, `58:2::r:g:b`.
        package func appendUnderlineColour(to parameters: inout String) {
            var bytes: [UInt8] = []
            bytes.reserveCapacity(18)
            spellUnderline(into: &bytes)
            guard !bytes.isEmpty else { return }
            parameters += String.utf8Decoded(bytes)
        }

        /// `ESC[49m` held as a field of its own — the terminal's, stated — where a
        /// caller tracks one beside the state it nets: `SGRState` itself keeps a
        /// stated 49 and a reset alike, as no background, which is exact for bytes
        /// that go to the terminal as they are and not for a row the writer has yet
        /// to finish, which puts its page back after every reset.
        package static let statedTerminalField = Self.named(49)

        /// `ESC[39m` held as an ink of its own — the terminal's, stated — where a
        /// caller keeps what a painter stated beside what it nets:
        /// ``statedTerminalField``'s twin in the other slot. A reversal of the
        /// terminal's own pair states `39`, and a pass that rewrites colours reads it
        /// as the palette's ink, where an unsaid ink is the terminal's and left alone
        /// (`AnimatedCellRun.groundStyle`).
        package static let statedTerminalInk = Self.named(39)

        /// The terminal's own FOREGROUND held as a field — what a cell reversed on the
        /// terminal's own ink (`ESC[7;39…m`) shows under it — where a caller tracks the
        /// field a cell shows. No background code spells it: only a 7 draws it, over
        /// 39 in the foreground slot, so a field of this kind is painted by reversing
        /// the cell drawn on it (``String/paintedOver(fieldsReversing:)``). 39 is a
        /// foreground code and names no background, so as a field it is unambiguous.
        package static let terminalForegroundField = Self.named(39)

        /// This colour, held as an INK, as the background slot spells it: what a
        /// reversed cell shows as its field. `nil` where it has no such spelling —
        /// a named code outside the sixteen inks.
        package var asFieldFromInk: Self? {
            switch self {
            case .named(let code) where (30...37).contains(code) || (90...97).contains(code):
                return .named(code + 10)
            case .named:
                return nil
            case .indexed, .rgb:
                return self
            }
        }

        /// A colour from a complete parameter list — one named code, or the
        /// three- or five-element extended forms — or `nil` for anything else.
        init?(parameters: [String]) {
            switch parameters.count {
            case 1:
                guard let code = UInt8(parameters[0]) else { return nil }
                self = .named(code)
            case 3:
                guard parameters[1] == "5", let index = UInt8(parameters[2]) else { return nil }
                self = .indexed(index)
            case 5:
                guard parameters[1] == "2", let red = UInt8(parameters[2]), let green = UInt8(parameters[3]),
                    let blue = UInt8(parameters[4])
                else { return nil }
                self = .rgb(red, green, blue)
            default:
                return nil
            }
        }
    }
}
