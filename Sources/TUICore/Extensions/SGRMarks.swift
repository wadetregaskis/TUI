//  🖥️ TUI — A Terminal UI framework for Swift
//  SGRMarks.swift
//
//  Created by Wade Tregaskis
//  License: MIT

// MARK: - A private SGR parameter some cells carry

/// The reading and writing every cell mark shares: a private SGR parameter a
/// run of cells carries as styling, through every stage that rewrites cells,
/// which the diff writer reads back off the finished frame and takes out
/// before anything reaches the terminal (``HairlineMarker`` says why the cells
/// carry it, and why a private parameter).
///
/// A mark is `ESC [ <parameter> : <field> : … m`, its fields colon
/// sub-parameters. ``SGRState`` keeps a parameter it does not know verbatim
/// among its passthrough codes, which every splitter and collapser restates
/// with the rest of a cell's styling, and which ends only at a reset.
package enum SGRMarks {

    /// Whether `line` may carry a mark of `parameter`: a byte search, so a
    /// line without one pays one pass over its bytes and no decoding.
    ///
    /// - Parameter parameterBytes: The parameter's digits and its colon,
    ///   `7744:`.
    package static func mayCarry(_ line: String, parameterBytes needle: [UInt8]) -> Bool {
        var line = line
        return line.withUTF8 { bytes in
            guard bytes.count >= needle.count + 3 else { return false }
            var index = 0
            let last = bytes.count - needle.count
            while index <= last {
                // Only after the `[` or `;` that starts a parameter: the digits in
                // a cell's text are text, and a sanitised row's text holds no ESC
                // to make them anything else.
                if unsafe bytes[index] == needle[0], index > 0, unsafe bytes[index - 1] == 0x5B || bytes[index - 1] == 0x3B {
                    var matched = 1
                    while matched < needle.count, unsafe bytes[index + matched] == needle[matched] { matched += 1 }
                    if matched == needle.count { return true }
                }
                index += 1
            }
            return false
        }
    }

    /// `line` without the marks `payload` reads, handing each cell under one
    /// to `cell` in column order — its column, its width in cells, and what
    /// its mark said.
    ///
    /// Every mark parameter is taken out of the escape it sits in; an escape
    /// left with no parameter at all goes with it — an emptied `ESC[m` would
    /// be a reset. A reset ends a mark, as it ends any passthrough code.
    ///
    /// - Parameters:
    ///   - payload: What a parameter says, or `nil` for one that is not this
    ///     kind's mark.
    ///   - cell: Called for each cell with a width that a mark is in force on.
    package static func extracting<Payload>(
        _ line: String, payload: (Substring) -> Payload?, cell: (_ column: Int, _ width: Int, Payload) -> Void
    ) -> String {
        var result = ""
        result.reserveCapacity(line.utf8.count)
        var mark: Payload?
        var column = 0
        let scalars = line.unicodeScalars
        var index = scalars.startIndex
        var runStart: String.Index?

        func flushVisible(before end: String.Index) {
            guard let start = runStart else { return }
            runStart = nil
            let slice = scalars[start..<end]
            if let mark {
                var allPrintableASCII = true
                for scalar in slice where scalar.value < 0x20 || scalar.value > 0x7E {
                    allPrintableASCII = false
                    break
                }
                if allPrintableASCII {
                    let count = line.utf8.distance(from: start, to: end)
                    for offset in 0..<count { cell(column + offset, 1, mark) }
                    column += count
                    result.append(contentsOf: line[start..<end])
                } else {
                    let visible = String(slice)
                    for character in visible {
                        let width = character.terminalWidth
                        if width > 0 { cell(column, width, mark) }
                        column += width
                    }
                    result += visible
                }
            } else {
                column += slice.terminalRunWidth
                result.unicodeScalars.append(contentsOf: slice)
            }
        }

        while index < scalars.endIndex {
            guard scalars[index].value == 0x1B else {
                if runStart == nil { runStart = index }
                index = scalars.index(after: index)
                continue
            }
            flushVisible(before: index)
            let (end, isSGR) = String.escapeSequenceEnd(startingAt: index, in: scalars)
            if !isSGR {
                result.unicodeScalars.append(contentsOf: scalars[index..<end])
                index = end
                continue
            }
            let bodyStart = scalars.index(index, offsetBy: 2)
            let bodyEnd = scalars.index(before: end)
            let body = scalars[bodyStart..<bodyEnd]
            if !body.contains(where: { $0.value == 0x3A }) {
                if sgrBodyResets(body) { mark = nil }
                result.unicodeScalars.append(contentsOf: scalars[index..<end])
                index = end
                continue
            }
            let parameters = line[bodyStart..<bodyEnd].split(separator: ";", omittingEmptySubsequences: false)
            var kept: [Substring] = []
            var removed = false
            var paramIndex = 0
            while paramIndex < parameters.count {
                let paramSpan = span(parameters, at: paramIndex)
                if let said = payload(parameters[paramIndex]) {
                    mark = said
                    removed = true
                } else {
                    if isReset(parameters, at: paramIndex) { mark = nil }
                    kept += parameters[paramIndex..<(paramIndex + paramSpan)]
                }
                paramIndex += paramSpan
            }
            if !removed {
                result.unicodeScalars.append(contentsOf: scalars[index..<end])
            } else if !kept.isEmpty {
                result += "\u{1B}[" + kept.joined(separator: ";") + "m"
            }
            index = end
        }
        flushVisible(before: index)
        return result
    }

    /// A mark's fields, if `parameter` is a mark of `number` with `count` of
    /// them, each a number: `7744:1:2:3` read with `count` 3 is `[1, 2, 3]`.
    package static func fields(of parameter: Substring, number: Int, count: Int) -> [Int]? {
        let bytes = parameter.utf8
        guard let colon = bytes.firstIndex(of: 0x3A) else { return nil }
        var parsed = 0
        var hasDigits = false
        for byte in bytes[..<colon] {
            guard byte >= 0x30, byte <= 0x39 else { return nil }
            hasDigits = true
            let digit = Int(byte - 0x30)
            let (mul, overflow1) = parsed.multipliedReportingOverflow(by: 10)
            let (sum, overflow2) = mul.addingReportingOverflow(digit)
            guard !overflow1, !overflow2 else { return nil }
            parsed = sum
        }
        guard hasDigits, parsed == number else { return nil }
        var values: [Int] = []
        values.reserveCapacity(count)
        var cursor = bytes.index(after: colon)
        while true {
            let nextColon = bytes[cursor...].firstIndex(of: 0x3A)
            let fieldEnd = nextColon ?? bytes.endIndex
            guard let value = Int(parameter[cursor..<fieldEnd]) else { return nil }
            values.append(value)
            if let nextColon {
                cursor = bytes.index(after: nextColon)
            } else {
                break
            }
        }
        return values.count == count ? values : nil
    }

    /// Whether SGR `sequence` ends a passthrough code: a reset among its
    /// parameters (``isReset(_:at:)``).
    package static func resets(_ sequence: String) -> Bool {
        let scalars = sequence.unicodeScalars
        guard scalars.count >= 3 else { return false }
        let bodyStart = scalars.index(scalars.startIndex, offsetBy: 2)
        let bodyEnd = scalars.index(before: scalars.endIndex)
        return sgrBodyResets(scalars[bodyStart..<bodyEnd])
    }

    /// Allocation-free check for whether an SGR parameter body (between `ESC[`
    /// and `m`) contains a reset parameter (`""` or all `'0'`), skipping
    /// semicolon colour arguments after `38`, `48`, or `58`.
    private static func sgrBodyResets(_ body: Substring.UnicodeScalarView) -> Bool {
        var cursor = body.startIndex
        while true {
            var end = cursor
            while end < body.endIndex, body[end].value != 0x3B {
                end = body.index(after: end)
            }
            let param = body[cursor..<end]
            var allZero = true
            for scalar in param where scalar.value != 0x30 {
                allZero = false
                break
            }
            if allZero { return true }

            var skip = 0
            if param.count == 2 {
                let first = param[param.startIndex].value
                let second = param[param.index(after: param.startIndex)].value
                if second == 0x38, first == 0x33 || first == 0x34 || first == 0x35, end < body.endIndex {
                    let nextStart = body.index(after: end)
                    var nextEnd = nextStart
                    while nextEnd < body.endIndex, body[nextEnd].value != 0x3B {
                        nextEnd = body.index(after: nextEnd)
                    }
                    if body.distance(from: nextStart, to: nextEnd) == 1 {
                        let mode = body[nextStart].value
                        if mode == 0x35 { skip = 2 } else if mode == 0x32 { skip = 4 }
                    }
                }
            }

            if end == body.endIndex { return false }
            cursor = body.index(after: end)
            for _ in 0..<skip {
                while cursor < body.endIndex, body[cursor].value != 0x3B {
                    cursor = body.index(after: cursor)
                }
                if cursor == body.endIndex { return false }
                cursor = body.index(after: cursor)
            }
        }
    }

    /// Whether the parameter at `index` is SGR 0: empty (`ESC[m`, `ESC[;1m`)
    /// or all zeroes. Asked only at a parameter's own start, so the 0 of
    /// `38;5;0` — a colour's index — is never read as one.
    private static func isReset(_ parameters: [Substring], at index: Int) -> Bool {
        let parameter = parameters[index]
        return parameter.isEmpty || parameter.allSatisfy { $0 == "0" }
    }

    /// How many parameters the one at `index` takes up: a `38`, `48` or `58`
    /// in its semicolon form takes its colour's arguments with it (`5;n`,
    /// `2;r;g;b`), as ``SGRState`` reads it; everything else is one.
    private static func span(_ parameters: [Substring], at index: Int) -> Int {
        let parameter = parameters[index]
        guard parameter == "38" || parameter == "48" || parameter == "58", index + 1 < parameters.count else {
            return 1
        }
        switch parameters[index + 1] {
        case "5": return min(3, parameters.count - index)
        case "2": return min(5, parameters.count - index)
        default: return 1
        }
    }
}
