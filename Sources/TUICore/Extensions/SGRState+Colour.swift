//  🖥️ TUI — A Terminal UI framework for Swift
//  SGRState+Colour.swift
//
//  A colour as SGR spells it, and how each slot spells it again.
//
//  Created by Wade Tregaskis
//  License: MIT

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
    /// hands down. The CASES are the whole of the package surface; every method
    /// below stays internal to this module.
    package enum Colour: Sendable, Equatable {
        case named(Int)
        case indexed(Int)
        case rgb(Int, Int, Int)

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
            var bytes: [UInt8] = []
            append(to: &bytes, introducer: introducer)
            // swiftlint:disable:next optional_data_string_conversion - no `Data`; ASCII
            parameters += String(decoding: bytes, as: UTF8.self)
        }

        /// Appends the parameters to a sequence under construction, as UTF-8.
        func append(to bytes: inout [UInt8], introducer: Int) {
            switch self {
            case .named(let code):
                bytes.appendDecimal(code)
            case .indexed(let index):
                bytes.appendDecimal(introducer)
                bytes.append(contentsOf: [0x3B, 0x35, 0x3B])  // ;5;
                bytes.appendDecimal(index)
            case .rgb(let red, let green, let blue):
                bytes.appendDecimal(introducer)
                bytes.append(contentsOf: [0x3B, 0x32, 0x3B])  // ;2;
                bytes.appendDecimal(red)
                bytes.append(0x3B)
                bytes.appendDecimal(green)
                bytes.append(0x3B)
                bytes.appendDecimal(blue)
            }
        }

        // Warp's reading of `4:4;58;5;46` was the owner's, 2026-10-18.
        /// Appends the parameter as SGR 58 spells an underline colour: ONE
        /// parameter, its arguments after colons — `58:5:n`, `58:2::r:g:b`.
        ///
        /// Never the semicolon form `58;5;n`, though most terminals that colour
        /// underlines read both. A terminal that does not know 58 reads that
        /// form's arguments as codes of their own: Apple Terminal blinked text
        /// under `4;58;5;196`, and Warp changed the background under
        /// `4:4;58;5;46` — the 5 read as blink,
        /// the 46 as a colour — where the colon form is one parameter they
        /// ignore. There is no named form; a named colour is spelled by its
        /// index, which is what it is.
        package func appendUnderlineColour(to parameters: inout String) {
            switch self {
            case .named(let code):
                parameters += "58:5:"
                parameters += String(code % 10 + (code >= 90 ? 8 : 0))
            case .indexed(let index):
                parameters += "58:5:"
                parameters += String(index)
            case .rgb(let red, let green, let blue):
                parameters += "58:2::"
                parameters += String(red)
                parameters += ":"
                parameters += String(green)
                parameters += ":"
                parameters += String(blue)
            }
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
                guard let code = Int(parameters[0]) else { return nil }
                self = .named(code)
            case 3:
                guard parameters[1] == "5", let index = Int(parameters[2]) else { return nil }
                self = .indexed(index)
            case 5:
                guard parameters[1] == "2", let red = Int(parameters[2]), let green = Int(parameters[3]),
                    let blue = Int(parameters[4])
                else { return nil }
                self = .rgb(red, green, blue)
            default:
                return nil
            }
        }
    }
}
