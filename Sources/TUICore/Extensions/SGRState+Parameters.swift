//  🖥️ TUI — A Terminal UI framework for Swift
//  SGRState+Parameters.swift
//
//  One allocation-free cursor over an SGR sequence's parameters (`ESC [ … m`),
//  shared by `SGRState.apply`, reset scanning, colour rewriting, blank-inking
//  checks, and passthrough mark stripping.
//
//  Created by Wade Tregaskis
//  License: MIT

/// One step of an SGR's parameters (`ESC [ … m`), as ``SGRState/apply(_:)``
/// reads them.
package enum SGRParameter: Equatable, Sendable {
    /// A numeric parameter (empty is `0`).
    case code(Int)
    /// An extended colour introduced by `slot` (`38`, `48`, or `58`), in either
    /// semicolon form (`38;5;n`, `38;2;r;g;b`) or colon form (`38:5:n`,
    /// `38:2::r:g:b`, `38:2:r:g:b`), spanning `range` in the parameter buffer.
    /// `colour` is `nil` when the colour is truncated or malformed.
    case colour(slot: Int, SGRState.Colour?, range: Range<Int>)
    /// A parameter that is neither a decimal code nor a `38`/`48`/`58` colour
    /// (for example `4:3`, a 10+ digit number, a signed token, or passthrough text).
    case text(Range<Int>)
}

extension SGRState {
    /// Walks each parameter of `parameters` (the bytes between `ESC[` and `m`),
    /// calling `body` with the parsed ``SGRParameter`` and its byte range in
    /// `parameters`. Stops early when `body` returns `false`.
    ///
    /// Allocation-free: operates directly on `parameters` with a non-escaping
    /// closure.
    package static func forEachParameter(
        in parameters: UnsafeBufferPointer<UInt8>,
        _ body: (SGRParameter, _ range: Range<Int>) -> Bool
    ) {
        let count = parameters.count
        var cursor = 0
        while true {
            let start = cursor
            let (value, numeric, fieldEnd) =
                unsafe decimalField(parameters, from: start, to: count, endedBy: 0x3B)  // ';'
            let isEmpty = fieldEnd == start
            if isEmpty || numeric {
                if !isEmpty, value == 38 || value == 48 || value == 58 {
                    let (colour, consumedEnd) = unsafe readSemicolonColour(
                        parameters, introducerEnd: fieldEnd, to: count)
                    let range = start..<consumedEnd
                    guard body(.colour(slot: value, colour, range: range), range) else { return }
                    guard consumedEnd < count else { return }
                    cursor = consumedEnd + 1
                    if cursor == count {
                        _ = body(.code(0), count..<count)
                        return
                    }
                    continue
                }
                let range = start..<fieldEnd
                guard body(.code(value), range) else { return }
            } else {
                let range = start..<fieldEnd
                if let (slot, colour) = unsafe readColonColour(parameters, range) {
                    guard body(.colour(slot: slot, colour, range: range), range) else { return }
                } else {
                    guard body(.text(range), range) else { return }
                }
            }
            guard fieldEnd < count else { return }
            cursor = fieldEnd + 1
            if cursor == count {  // a trailing ';'
                _ = body(.code(0), count..<count)
                return
            }
        }
    }

    /// Reads the `;`-separated selector and arguments following a `38`, `48`,
    /// or `58` introducer ending at `introducerEnd`.
    private static func readSemicolonColour(
        _ bytes: UnsafeBufferPointer<UInt8>, introducerEnd: Int, to count: Int
    ) -> (colour: Colour?, end: Int) {
        guard introducerEnd < count else { return (nil, introducerEnd) }
        let selectorStart = introducerEnd + 1
        let (selector, selectorNumeric, selectorEnd) =
            unsafe decimalField(bytes, from: selectorStart, to: count, endedBy: 0x3B)
        guard selectorNumeric, selectorEnd > selectorStart, selector == 5 || selector == 2 else {
            return (nil, introducerEnd)
        }
        let needed = selector == 5 ? 1 : 3
        var cursor = selectorEnd
        var valid = true
        var first = 0
        var second = 0
        var third = 0
        // `while`, not `for index in 0..<needed`: in a debug build, Swift's
        // unspecialised `Range.Iterator` allocates a coroutine frame per step,
        // breaking `SGRAllocationTests`.
        var index = 0
        while index < needed {
            guard cursor < count else { return (nil, count) }
            let argStart = cursor + 1
            let (argValue, argNumeric, argEnd) =
                unsafe decimalField(bytes, from: argStart, to: count, endedBy: 0x3B)
            if argEnd == argStart || argNumeric {
                switch index {
                case 0: first = argValue
                case 1: second = argValue
                default: third = argValue
                }
            } else {
                valid = false
            }
            cursor = argEnd
            index += 1
        }
        guard valid else { return (nil, cursor) }
        if selector == 5 {
            return (UInt8(exactly: first).map { .indexed($0) }, cursor)
        }
        guard let red = UInt8(exactly: first), let green = UInt8(exactly: second), let blue = UInt8(exactly: third)
        else { return (nil, cursor) }
        return (.rgb(red, green, blue), cursor)
    }

    /// Reads a colon-form colour (`38:…`, `48:…`, `58:…`) from `range`, or
    /// returns `nil` when `range` does not open with a two-digit colour slot
    /// followed by `:`.
    private static func readColonColour(
        _ bytes: UnsafeBufferPointer<UInt8>, _ range: Range<Int>
    ) -> (slot: Int, colour: Colour?)? {
        let (lead, leadEnd) = unsafe colonField(bytes, from: range.lowerBound, to: range.upperBound)
        guard let lead, leadEnd < range.upperBound, leadEnd - range.lowerBound == 2,
            lead == 38 || lead == 48 || lead == 58
        else { return nil }
        let colour = unsafe ColonArguments(bytes, from: leadEnd, to: range.upperBound)?.colour
        return (lead, colour)
    }
}
