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
        if magnitude < 10 {
            append(0x30 + UInt8(magnitude))
            return
        }
        let start = count
        while magnitude > 0 {
            append(0x30 + UInt8(magnitude % 10))
            magnitude /= 10
        }
        self[start...].reverse()
    }
}
