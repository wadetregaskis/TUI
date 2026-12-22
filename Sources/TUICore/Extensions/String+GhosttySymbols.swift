//  🖥️ TUI — A Terminal UI framework for Swift
//  String+GhosttySymbols.swift
//
//  Ghostty draws a symbol over the blank cell after it. A no-break space
//  there keeps the symbol in the one cell it was laid out in.
//
//  Created by Wade Tregaskis
//  License: MIT

extension String {
    // Ghostty 1.4.0, read 2026-12-21: `constraintWidth` in src/renderer/cell.zig, and `is_symbol` in
    // src/build/uucode_config.zig. See Documentation/Terminals/Terminal compatibility survey.md, "Ghostty".
    /// This terminal row with a no-break space for the space after each symbol one cell wide, for Ghostty.
    ///
    /// Ghostty lets a symbol grow over the cell to its right when that cell is empty, a space or an en space, so a `♥`
    /// its font has no narrow glyph for is drawn two cells wide, and one cell wide as soon as something stands
    /// beside it: over a playing card's edge, or a different size in every row. A no-break space is as blank, in the
    /// same colours, and stops it.
    ///
    /// A symbol of two cells (an emoji, or a glyph TUI gives two cells) is left the cells it has. The whole row has
    /// to be passed, padding included: the blank after a symbol is what decides.
    package func keepingSymbolsInTheirCells() -> String {
        guard utf8MayHoldSpillingSymbol else { return self }
        var spaces: [Int] = []
        let bytes = Array(utf8)
        var index = 0
        while index < bytes.count {
            let length = Self.scalarLength(bytes[index])
            defer { index += length }
            guard bytes[index] >= 0xE2, index + length <= bytes.count,
                let scalar = Self.scalar(at: index, length: length, of: bytes), scalar.isGhosttySymbol,
                let space = Self.spaceAfter(index + length, in: bytes), Character(scalar).terminalWidth == 1
            else { continue }
            spaces.append(space)
        }
        guard !spaces.isEmpty else { return self }
        var out: [UInt8] = []
        out.reserveCapacity(bytes.count + spaces.count)
        var copied = 0
        for space in spaces {
            out += bytes[copied..<space]
            out += [0xC2, 0xA0]
            copied = space + 1
        }
        out += bytes[copied...]
        // swiftlint:disable:next optional_data_string_conversion - no `Data`; spaces replaced in valid UTF-8
        return String(decoding: out, as: UTF8.self)
    }

    /// Whether a byte here could begin a symbol ``keepingSymbolsInTheirCells()`` looks for: most rows have none.
    private var utf8MayHoldSpillingSymbol: Bool {
        utf8.withContiguousStorageIfAvailable { buffer in
            for index in buffer.indices {
                switch unsafe buffer[index] {
                case 0xE2:
                    // Arrows (86, 87), Enclosed Alphanumerics (91–93), Miscellaneous Symbols and Dingbats (98–9E).
                    guard index + 1 < buffer.count else { return false }
                    let next = unsafe buffer[index + 1]
                    if (0x86...0x87).contains(next) || (0x91...0x93).contains(next) || (0x98...0x9E).contains(next) {
                        return true
                    }
                case 0xEE, 0xEF, 0xF0, 0xF3: return true
                default: break
                }
            }
            return false
        } ?? true
    }

    /// The bytes of the scalar `lead` begins.
    private static func scalarLength(_ lead: UInt8) -> Int {
        switch lead {
        case ..<0xC0: 1
        case ..<0xE0: 2
        case ..<0xF0: 3
        default: 4
        }
    }

    private static func scalar(at index: Int, length: Int, of bytes: [UInt8]) -> Unicode.Scalar? {
        guard length >= 3 else { return nil }
        var value = UInt32(bytes[index]) & (length == 3 ? 0x0F : 0x07)
        for byte in bytes[(index + 1)..<(index + length)] { value = value << 6 | UInt32(byte & 0x3F) }
        return Unicode.Scalar(value)
    }

    /// The place of the space in the cell after a symbol that ends at `index`: past the selector that asks for its
    /// text form and any change of style, and `nil` where anything else comes first (another character, a cursor
    /// move, or a mark that makes the symbol a cluster of its own).
    private static func spaceAfter(_ index: Int, in bytes: [UInt8]) -> Int? {
        var index = index
        if index + 2 < bytes.count, bytes[index] == 0xEF, bytes[index + 1] == 0xB8, bytes[index + 2] == 0x8E {
            index += 3
        }
        while index + 1 < bytes.count, bytes[index] == 0x1B, bytes[index + 1] == 0x5B {
            var end = index + 2
            while end < bytes.count, !(0x40...0x7E).contains(bytes[end]) { end += 1 }
            guard end < bytes.count, bytes[end] == 0x6D else { return nil }
            index = end + 1
        }
        return index < bytes.count && bytes[index] == 0x20 ? index : nil
    }
}

extension Unicode.Scalar {
    /// Whether Ghostty counts this as a symbol, which may spill into a blank cell after it. The private use of plane
    /// 16 is left out: SF Symbols, which have two cells already, and the placeholder of a picture's cell.
    fileprivate var isGhosttySymbol: Bool {
        switch value {
        case 0x2190...0x21FF,  // Arrows
            0x2460...0x24FF,  // Enclosed Alphanumerics
            0x2600...0x27BF,  // Miscellaneous Symbols, Dingbats
            0xE000...0xF8FF, 0xF0000...0xFFFFD,  // private use
            0x1F100...0x1F1FF,  // Enclosed Alphanumeric Supplement
            0x1F300...0x1F64F,  // Miscellaneous Symbols and Pictographs, Emoticons
            0x1F680...0x1F6FF:  // Transport and Map Symbols
            true
        default: false
        }
    }
}
