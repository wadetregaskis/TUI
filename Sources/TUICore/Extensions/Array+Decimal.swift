//  🖥️ TUI — A Terminal UI framework for Swift
//  Array+Decimal.swift
//
//  Numbers written straight into a byte buffer, for the escape sequences built
//  a row at a time.
//
//  Created by Wade Tregaskis
//  License: MIT

extension [UInt8] {
    /// Appends `value` in decimal, as UTF-8, exactly as `String(value)` spells it.
    ///
    /// For an escape sequence built as bytes: a String made of each number, and
    /// appended, was most of spelling a row whose colour changes at every cell.
    package mutating func appendDecimal(_ value: some BinaryInteger) {
        if value < 0 { append(0x2D) }  // '-'
        var magnitude = UInt64(value.magnitude)
        // Digits from the most significant down, so each is appended in place:
        // reversing them afterwards through `self[start...]` made the slice
        // share the buffer, and the reversal copied the whole row each time.
        var divisor: UInt64 = 1
        while divisor <= magnitude / 10 { divisor *= 10 }
        while divisor > 0 {
            append(0x30 + UInt8(magnitude / divisor))
            magnitude %= divisor
            divisor /= 10
        }
    }
}
