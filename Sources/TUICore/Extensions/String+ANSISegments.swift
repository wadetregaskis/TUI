//  🖥️ TUI — A Terminal UI framework for Swift
//  String+ANSISegments.swift
//
//  Where an escape sequence ends, and what a styled line is made of.
//
//  Split out of String+TerminalWidth.swift, which measures cells: these answer
//  the question every measurer and every splitter has to answer first — which
//  bytes the terminal paints and which it consumes. One walker rather than the
//  six that had grown, because a class of sequence understood by some of them
//  and not others is how a line comes to measure a width nothing paints.
//
//  Created by LAYERED.work
//  License: MIT

// MARK: - ANSI Segment

/// One segment of a string produced by `String.ansiSegments()`: either a
/// complete ANSI (CSI) escape sequence or a single visible grapheme cluster.
package enum ANSISegment {
    /// A complete escape sequence; `isSGR` is `true` for colour/style
    /// (`…m`) sequences and `false` for cursor-movement, erase, etc.
    case ansi(String, isSGR: Bool)

    /// A single visible grapheme cluster.
    case visible(Character)
}

extension String {

    /// Whether `value` is a CSI parameter or intermediate byte — everything
    /// allowed between the `[` and the final byte (ECMA-48: parameters
    /// `0x30...0x3F`, which covers digits, `;`, the colon of an SGR
    /// sub-parameter and the `?`/`<`/`=`/`>` private markers; intermediates
    /// `0x20...0x2F`, e.g. the space of DECSCUSR `ESC[2 q`).
    ///
    /// Accepting only digits and `;` — as this did — made every other form
    /// leak: the `[` was consumed and the `?` of `ESC[?25l` then started a
    /// VISIBLE run, so `stripped` left "?25l" on screen, `sanitizedForTerminal`
    /// (documented as sanitising user input against escape injection) let it
    /// through, and the wrapper measured 4 cells for a sequence the terminal
    /// paints in 0 — border and column misalignment.
    @usableFromInline
    package static func isCSIBodyByte(_ value: UInt32) -> Bool {
        (0x20...0x3F).contains(value)
    }

    /// Whether `value` terminates a CSI sequence (ECMA-48 final bytes
    /// `0x40...0x7E` — the letters plus `@[\]^_\`{|}~`).
    @usableFromInline
    package static func isCSIFinalByte(_ value: UInt32) -> Bool {
        (0x40...0x7E).contains(value)
    }

    /// Whether `value` introduces a **string-terminated** escape family — OSC
    /// (`ESC ]`), DCS (`ESC P`), APC (`ESC _`), PM (`ESC ^`), SOS (`ESC X`).
    ///
    /// These do not end at a final byte the way a CSI does. They carry an
    /// arbitrary payload and run to a `BEL` or an `ST` (`ESC \`), which is why
    /// a scanner that knows only CSI does not merely fail to skip one: it takes
    /// the payload for TEXT. `ESC]8;;https://example.com` measures 22 cells and
    /// paints none, so a line carrying a hyperlink is budgeted 22 columns it
    /// does not occupy, and everything sharing its row is laid out around the
    /// gap.
    ///
    /// TUI emits exactly one member of the family — OSC 8, the hyperlink
    /// (``TerminalHyperlink``) — and every scanner recognises all five, because
    /// the skipping rule is the same for all five and a rule written for one
    /// sequence is the kind that gets found again by the next.
    @usableFromInline
    package static func isStringFamilyIntroducer(_ value: UInt32) -> Bool {
        switch value {
        case 0x5D, 0x50, 0x5F, 0x5E, 0x58: true  // ] P _ ^ X
        default: false
        }
    }

    /// The index just past the complete escape sequence beginning at `index`
    /// — which must address an `ESC` in `scalars` — and whether it was SGR.
    ///
    /// The one scalar-level escape walker. Four copies of this loop had grown
    /// (here, both splitters in `String+ANSISplitting.swift`, and the row
    /// decomposer), which is how a class of sequence comes to be understood in
    /// some of them and not others — the same way the CSI parameter rule was
    /// wrong in five of six walkers before ``escapeSequenceEnd(from:)`` collected
    /// them. Its counterpart on `String.Index` is that function; this one works
    /// in scalars because its callers do.
    ///
    /// Three shapes, and the third is the one worth stating:
    ///
    /// - `ESC [ … final` — a CSI, ending at its final byte. `isSGR` is true
    ///   when that byte is `m`.
    /// - `ESC ] … ST` — a string-terminated family (see
    ///   ``isStringFamilyIntroducer(_:)``), ending at a `BEL` or an `ST`, both
    ///   consumed. **Unterminated, it runs to the end of the string**: the
    ///   payload is inside the sequence as far as the terminal is concerned, so
    ///   treating the tail as visible would be a width for cells nothing paints.
    /// - `ESC` followed by anything else — the ESC ALONE is the sequence, and
    ///   the byte after it stays visible. That is what every caller did before
    ///   this walker existed and it is left alone deliberately: `ESC 7` and its
    ///   two-byte siblings are not emitted here, and widening the rule to
    ///   swallow the following byte would change what existing callers measure
    ///   for a stray ESC without any sequence needing it.
    ///
    /// Exactly one scalar is consumed for a CSI's final byte, so a following
    /// `Extend` scalar — a lone skin-tone modifier, VS-16, a combining mark —
    /// stays visible instead of fusing onto the terminator; see
    /// ``ansiSegments()``.
    static func escapeSequenceEnd(
        startingAt index: UnicodeScalarView.Index, in scalars: UnicodeScalarView
    ) -> (end: UnicodeScalarView.Index, isSGR: Bool) {
        var cursor = scalars.index(after: index)
        guard cursor < scalars.endIndex else { return (cursor, false) }
        let introducer = scalars[cursor].value

        if introducer == 0x5B {  // '[' — CSI
            cursor = scalars.index(after: cursor)
            while cursor < scalars.endIndex, isCSIBodyByte(scalars[cursor].value) {
                cursor = scalars.index(after: cursor)
            }
            guard cursor < scalars.endIndex, isCSIFinalByte(scalars[cursor].value) else {
                return (cursor, false)
            }
            let isSGR = scalars[cursor].value == 0x6D  // 'm'
            return (scalars.index(after: cursor), isSGR)
        }

        // `ESC ( B` and its family: intermediates, then one final — the same
        // shape `escapeIntroducerScan`/`escapeBodyScan` consume as zero
        // cells. This walker never had the arm, so the measurers said 0 and
        // the segment walkers said 2 for the same bytes.
        if (0x20...0x2F).contains(introducer) {
            cursor = scalars.index(after: cursor)
            while cursor < scalars.endIndex, (0x20...0x2F).contains(scalars[cursor].value) {
                cursor = scalars.index(after: cursor)
            }
            if cursor < scalars.endIndex { cursor = scalars.index(after: cursor) }
            return (cursor, false)
        }

        guard isStringFamilyIntroducer(introducer) else { return (cursor, false) }
        cursor = scalars.index(after: cursor)
        while cursor < scalars.endIndex {
            let value = scalars[cursor].value
            cursor = scalars.index(after: cursor)
            if value == 0x07 || value == 0x9C { return (cursor, false) }  // BEL, or 8-bit ST
            if value == 0x1B, cursor < scalars.endIndex, scalars[cursor].value == 0x5C {
                return (scalars.index(after: cursor), false)  // ESC \ — ST
            }
        }
        return (cursor, false)  // unterminated: the payload runs to the end
    }

    /// ``escapeSequenceEnd(startingAt:in:)-(_,UnicodeScalarView)`` on a
    /// line's UTF-8 bytes: the offset just past the escape sequence beginning
    /// at `index`, which must address an `ESC`, and whether it was SGR.
    ///
    /// The same three shapes, by the same rules, for a caller that wants only
    /// the escapes at the head of a line and should not decode the text after
    /// them to find out where they end. Every byte the rules name is ASCII, and
    /// no byte of a multi-byte UTF-8 sequence is, with one exception spelled
    /// out below: the 8-bit `ST`, the scalar U+009C, is the two bytes `C2 9C`.
    package static func escapeSequenceEnd(
        startingAt index: Int, in bytes: UnsafeBufferPointer<UInt8>
    ) -> (end: Int, isSGR: Bool) {
        var cursor = index + 1
        guard cursor < bytes.count else { return (cursor, false) }
        let introducer = unsafe UInt32(bytes[cursor])

        if introducer == 0x5B {  // '[' — CSI
            cursor += 1
            while cursor < bytes.count, unsafe isCSIBodyByte(UInt32(bytes[cursor])) { cursor += 1 }
            guard cursor < bytes.count, unsafe isCSIFinalByte(UInt32(bytes[cursor])) else { return (cursor, false) }
            return unsafe (cursor + 1, bytes[cursor] == 0x6D)  // 'm'
        }

        if (0x20...0x2F).contains(introducer) {  // `ESC ( B` and its family
            cursor += 1
            while cursor < bytes.count, unsafe (0x20...0x2F).contains(bytes[cursor]) { cursor += 1 }
            cursor += 1
            // What ends a malformed one may be a character of several bytes, taken whole.
            while cursor < bytes.count, unsafe bytes[cursor] & 0xC0 == 0x80 { cursor += 1 }
            return (Swift.min(cursor, bytes.count), false)
        }

        guard isStringFamilyIntroducer(introducer) else { return (cursor, false) }
        cursor += 1
        while cursor < bytes.count {
            let byte = unsafe bytes[cursor]
            cursor += 1
            if byte == 0x07 { return (cursor, false) }  // BEL
            if byte == 0xC2, cursor < bytes.count, unsafe bytes[cursor] == 0x9C { return (cursor + 1, false) }  // 8-bit ST
            if byte == 0x1B, cursor < bytes.count, unsafe bytes[cursor] == 0x5C { return (cursor + 1, false) }  // ESC \ — ST
        }
        return (cursor, false)  // unterminated: the payload runs to the end
    }

    /// The index just past the CSI escape sequence beginning at `index`, which
    /// must address the ESC.
    ///
    /// One walker, because there were six and five of them used a rule this
    /// file documents as wrong: "digits and `;`, then a letter" stops at the
    /// `?` of `ESC[?25l`, leaves the rest to be counted as VISIBLE text, and so
    /// mis-measures a row the terminal paints in zero cells. The classifiers
    /// above are the ECMA-48 ones, and everything that skips an escape should
    /// go through them.
    ///
    /// A string-terminated introducer (`ESC ]` and its siblings — see
    /// ``isStringFamilyIntroducer(_:)``) is followed to its `BEL` or `ST`, and
    /// to the end of the string if it has neither. That matters most to the
    /// cursor-compensation walks, which are this function's callers: they copy
    /// escapes through and PRICE everything else as a grapheme cluster, so an
    /// OSC 8 URI walked as text would be measured, erased and `CUF`-repaired
    /// character by character.
    ///
    /// A lone ESC, or an ESC followed by something that is neither, yields the
    /// index just past the ESC — the callers all treat the remainder as
    /// ordinary content, which is the safe reading for a byte we cannot
    /// account for.
    func escapeSequenceEnd(from index: Index) -> Index {
        Self.escapeSequenceEnd(startingAt: index, in: unicodeScalars).end
    }

    /// Splits the string into ordered segments — each either a complete
    /// ANSI escape sequence or a single visible grapheme cluster.
    ///
    /// "Complete" includes a string-terminated sequence such as an OSC 8
    /// hyperlink, which ends at its `ST` rather than at a final byte: see
    /// ``escapeSequenceEnd(startingAt:in:)``. Every splitter in
    /// `String+ANSISplitting.swift` is built on these segments and copies an
    /// `.ansi` one through untouched, so recognising the family here is what
    /// carries a hyperlink across a cut rather than shredding it.
    ///
    /// The scan runs at the Unicode-scalar level so an escape's terminator
    /// byte (e.g. the `m` of an SGR colour code) never fuses with a
    /// following `Extend` scalar (a lone Fitzpatrick modifier, VS-16, …)
    /// into one `Character`. `Character`-level scanning *does* fuse them,
    /// which makes the "skip the final byte" step swallow the modifier as
    /// part of the escape — corrupting every visible-width computation
    /// that follows. Visible runs between escapes are grapheme-clustered
    /// on their own (escapes always break clusters anyway), so widths come
    /// out the same as for un-styled text.
    ///
    /// Prefer ``forEachANSISegment(_:)`` on a render path: this builds — and a
    /// moment later throws away — one array element per CHARACTER of the line,
    /// and it cannot stop early for a caller that only wants the first few
    /// cells. The array form stays for the tests that use it as an oracle and
    /// for callers that genuinely want a collection.
    package func ansiSegments() -> [ANSISegment] {
        var segments: [ANSISegment] = []
        segments.reserveCapacity(utf8.count)
        forEachANSISegment { segment in
            segments.append(segment)
            return true
        }
        return segments
    }

    /// ``ansiSegments()`` without the array: yields the same segments, in the
    /// same order, and stops the moment `body` returns `false`.
    ///
    /// Both halves of that matter, and the second one more. A clip to N cells
    /// wants the first N cells and nothing else, and the array form gave it the
    /// whole line — so clipping a 2,048-cell line to 12 cells cost 71 µs, of
    /// which 69 µs was materialising 2,036 segments the caller returned before
    /// reading. Every walk in `String+ANSISplitting.swift` had that shape.
    ///
    /// Visible runs are yielded character by character without copying the run
    /// out into a `String` first, whenever the characters are plain ASCII. Two
    /// consecutive ASCII scalars always have a grapheme break between them —
    /// the only ASCII pair that does not is CR LF, and nothing that extends a
    /// cluster (`Extend`, ZWJ, `SpacingMark`, a regional indicator) is ASCII —
    /// so such a scalar is a whole `Character` on its own and can be handed
    /// over as one. The moment that stops holding, the rest of the run is
    /// copied out and grapheme-clustered as before, which is what the doc
    /// comment above is about: a run is clustered on its own, never across an
    /// escape.
    ///
    /// - Parameter body: Receives each segment; returns `false` to stop.
    /// - Returns: `true` if the walk reached the end of the string, `false` if
    ///   `body` stopped it.
    @discardableResult
    package func forEachANSISegment(_ body: (ANSISegment) -> Bool) -> Bool {
        let scalars = unicodeScalars
        var index = scalars.startIndex
        // Where the visible run in progress began, or nil between runs: one
        // optional, not an index and a flag, for a compiler bug
        // (`sanitizedForTerminal` says which).
        var runStart: String.Index?

        /// Yields the visible run `[runStart, end)`; `false` if `body` stopped.
        @inline(__always)
        func isStandalone(_ value: UInt32) -> Bool {
            value < 0x80 || Character.isStandaloneClusterScalar(value)
        }

        func flushVisible(before end: UnicodeScalarView.Index) -> Bool {
            guard var cursor = runStart else { return true }
            runStart = nil
            var scalar = scalars[cursor]
            var value = scalar.value
            var curStandalone = isStandalone(value)
            while cursor < end {
                let next = scalars.index(after: cursor)
                if next == end {
                    if curStandalone {
                        return body(.visible(Character(scalar)))
                    }
                    for character in String(scalars[cursor..<end])
                    where !body(.visible(character)) {
                        return false
                    }
                    return true
                }
                let nextScalar = scalars[next]
                let nextValue = nextScalar.value
                let nextStandalone = isStandalone(nextValue)
                if curStandalone, nextStandalone, !(value == 0x0D && nextValue == 0x0A) {
                    if !body(.visible(Character(scalar))) { return false }
                    cursor = next
                    scalar = nextScalar
                    value = nextValue
                    curStandalone = nextStandalone
                    continue
                }
                // Not provably a standalone cluster: cluster only up to the
                // next boundary between two standalone scalars (never splitting
                // CR+LF or a preceding non-standalone scalar like ZWJ/Prepend
                // from its follower).
                var spanEnd = next
                var prevValue = value
                var prevStandalone = curStandalone
                var svScalar = nextScalar
                var sv = nextValue
                var svStandalone = nextStandalone
                while true {
                    let after = scalars.index(after: spanEnd)
                    if prevStandalone, svStandalone, !(prevValue == 0x0D && sv == 0x0A) {
                        if after == end { break }
                        let afterValue = scalars[after].value
                        if isStandalone(afterValue), !(sv == 0x0D && afterValue == 0x0A) {
                            break
                        }
                    }
                    prevValue = sv
                    prevStandalone = svStandalone
                    spanEnd = after
                    if spanEnd == end { break }
                    svScalar = scalars[spanEnd]
                    sv = svScalar.value
                    svStandalone = isStandalone(sv)
                }
                for character in String(scalars[cursor..<spanEnd])
                where !body(.visible(character)) {
                    return false
                }
                cursor = spanEnd
                if cursor < end {
                    scalar = svScalar
                    value = sv
                    curStandalone = svStandalone
                }
            }
            return true
        }

        while index < scalars.endIndex {
            guard scalars[index].value == 0x1B else {  // not ESC → visible
                if runStart == nil {
                    runStart = index
                }
                index = scalars.index(after: index)
                continue
            }
            guard flushVisible(before: index) else { return false }
            let (end, isSGR) = Self.escapeSequenceEnd(startingAt: index, in: scalars)
            guard body(.ansi(String(scalars[index..<end]), isSGR: isSGR)) else { return false }
            index = end
        }
        return flushVisible(before: index)
    }
}

/// ``ANSISegment`` with an escape as its bytes where they stand in the line.
@unsafe package enum ANSISegmentInPlace {
    /// A complete escape sequence, and whether it is an SGR one.
    case ansi(UnsafeBufferPointer<UInt8>, isSGR: Bool)
    /// A single visible grapheme cluster.
    case visible(Character)
}

extension String {
    /// ``forEachANSISegment(_:)`` with each escape as its bytes in place, so a
    /// line whose colour changes at every cell is read without a `String` for
    /// each: the same escapes and the same characters, in the same order.
    ///
    /// - Parameter body: Receives each segment, an escape's bytes good only
    ///   during the call; returns `false` to stop.
    package func forEachANSISegmentInPlace(_ body: (ANSISegmentInPlace) -> Bool) {
        // A native string's bytes, read where they are; only a bridged one's are
        // copied, and `self` is not mutated either way.
        var line = self
        line.withUTF8 { bytes in
            var index = 0
            while index < bytes.count {
                if unsafe bytes[index] == 0x1B {
                    let (end, isSGR) = unsafe Self.escapeSequenceEnd(startingAt: index, in: bytes)
                    let sequence = unsafe UnsafeBufferPointer(rebasing: bytes[index..<end])
                    guard unsafe body(.ansi(sequence, isSGR: isSGR)) else { return }
                    index = end
                    continue
                }
                var end = index + 1
                while end < bytes.count, unsafe bytes[end] != 0x1B { end += 1 }
                let run = unsafe UnsafeBufferPointer(rebasing: bytes[index..<end])
                guard unsafe Self.forEachCharacter(ofRun: run, { unsafe body(.visible($0)) }) else { return }
                index = end
            }
        }
    }

    /// Calls `body` with each character of a run holding no escape; `false` if
    /// `body` stopped it.
    ///
    /// A character of its own by its bytes alone, as ``forEachANSISegment(_:)``
    /// has it: ASCII before ASCII or the run's end, but for CR LF, or before a
    /// box-drawing, block or braille scalar; and one of those before the same.
    /// Nothing among them joins the one before it. At the first that isn't, the
    /// rest of the run is clustered.
    private static func forEachCharacter(ofRun run: UnsafeBufferPointer<UInt8>, _ body: (Character) -> Bool) -> Bool {
        /// How many bytes the scalar at `index` takes, and the scalar, where it is one of the above.
        func alone(_ index: Int) -> (scalar: Unicode.Scalar, length: Int)? {
            let byte = unsafe run[index]
            if byte < 0x80 { return (Unicode.Scalar(byte), 1) }
            guard byte == 0xE2, index + 2 < run.count,
                let scalar = unsafe threeByteCellScalar(run[index + 1], run[index + 2])
            else { return nil }
            return (scalar, 3)
        }
        var index = 0
        var next = run.isEmpty ? nil : alone(0)
        while index < run.count {
            guard let current = next else { break }
            let after = index + current.length
            next = after < run.count ? alone(after) : nil
            if after < run.count {
                guard let following = next, !(current.scalar == "\r" && following.scalar == "\n") else { break }
            }
            guard body(Character(current.scalar)) else { return false }
            index = after
        }
        guard index < run.count else { return true }
        let rest = unsafe Self.utf8Decoded(UnsafeBufferPointer(rebasing: run[index...]))
        // `body` is called in the `where`: once a character, stopping the walk
        // where it asks to.
        for character in rest where !body(character) { return false }
        return true
    }

    /// Calls `body` with each visible run of the string in turn: what
    /// ``stripped`` keeps, a borrowed scalar slice at a time.
    func forEachVisibleANSIRun(_ body: (Substring.UnicodeScalarView) -> Void) {
        _ = whileVisitingVisibleANSIRuns { run in
            body(run)
            return true
        }
    }

    /// Calls `body` with each visible run of the string in turn, stopping as
    /// soon as `body` returns `false`.
    @discardableResult
    func whileVisitingVisibleANSIRuns(_ body: (Substring.UnicodeScalarView) -> Bool) -> Bool {
        let scalars = unicodeScalars
        var index = scalars.startIndex
        var runStart: String.Index?
        var state = EscapeScanState.normal

        while index < scalars.endIndex {
            let value = scalars[index].value
            switch state {
            case .normal:
                if value == 0x1B {  // ESC ends the current run
                    if let start = runStart {
                        guard body(scalars[start..<index]) else { return false }
                        runStart = nil
                    }
                    state = .sawESC
                } else if runStart == nil {  // first visible scalar of a new run
                    runStart = index
                }

            case .sawESC:
                let seen = Self.escapeIntroducerScan(on: value)
                state = seen.state
                if seen.visible {  // the ESC is dropped; this scalar starts a run
                    runStart = index
                }

            case .escIntermediate, .string, .stringSawESC:
                state = Self.escapeBodyScan(state, on: value)

            case .csi:
                if Self.isCSIBodyByte(value) {
                    break  // parameter or intermediate byte — stay in CSI
                }
                if Self.isCSIFinalByte(value) {
                    state = .normal  // final byte — introducer complete, consumed
                } else if value == 0x1B {  // ESC interrupts a malformed CSI
                    state = .sawESC
                } else {  // not a CSI byte at all where a terminator was
                    runStart = index  // expected: it starts a visible run
                    state = .normal
                }
            }
            index = scalars.index(after: index)
        }
        if let start = runStart { return body(scalars[start..<index]) }
        return true
    }

    // The 5.2% was measured in SEARCH-MENU-PERF.
    /// Whether ``stripped`` is empty — the string is nothing but escape
    /// sequences, or nothing at all — found without building it: the same
    /// walk (`forEachVisibleANSIRun(_:)`), which allocates nothing.
    ///
    /// What a headless terminal asks of every write (`InMemoryTerminal`), to
    /// know whether it drew text: building the stripped copy of each was 5.2%
    /// of a frame of a page-filling canvas, every cell of which is written.
    package var strippedIsEmpty: Bool {
        if !utf8.contains(0x1B) { return isEmpty }
        return whileVisitingVisibleANSIRuns { _ in false }
    }

    /// Whether ``stripped`` is empty or all whitespace (`stripped.allSatisfy(\.isWhitespace)`),
    /// checked without allocating the stripped string for ASCII content.
    package var strippedIsBlank: Bool {
        if !utf8.contains(0x1B) {
            for byte in utf8 {
                if byte >= 0x80 { return allSatisfy(\.isWhitespace) }
                if byte != 0x20 && (byte < 0x09 || byte > 0x0D) { return false }
            }
            return true
        }
        var sawNonASCII = false
        let allASCIIBlank = whileVisitingVisibleANSIRuns { run in
            for scalar in run {
                let value = scalar.value
                if value >= 0x80 {
                    sawNonASCII = true
                    return false
                }
                if value != 0x20 && (value < 0x09 || value > 0x0D) {
                    return false
                }
            }
            return true
        }
        if sawNonASCII { return stripped.allSatisfy(\.isWhitespace) }
        return allASCIIBlank
    }
}

extension Sequence where Element == Unicode.Scalar {
    /// Terminal width of an escape-free run of scalars.
    ///
    /// Sums per-scalar widths while every scalar stands alone as its own
    /// grapheme cluster (``Character/isStandaloneClusterScalar(_:)``). When a
    /// scalar that may combine appears, backtracks one scalar, collects up to
    /// the next boundary between two standalone scalars, measures only that
    /// span by `Character`, and resumes the scalar walk.
    var terminalRunWidth: Int {
        var width = 0
        var prevScalar: Unicode.Scalar?
        var prevWidth = 0
        var iterator = makeIterator()
        while let scalar = iterator.next() {
            let sv = scalar.value
            if sv >= 0x20, sv <= 0x7E {
                width += 1
                prevScalar = scalar
                prevWidth = 1
                continue
            }
            if Character.isStandaloneClusterScalar(sv) {
                let scalarWidth = scalar.loneTerminalWidth
                width += scalarWidth
                prevScalar = scalar
                prevWidth = scalarWidth
                continue
            }
            width -= prevWidth
            var span = ""
            if let prev = prevScalar {
                span.unicodeScalars.append(prev)
            }
            span.unicodeScalars.append(scalar)
            var lastWasStandalone = false
            var resumed: Unicode.Scalar?
            while let next = iterator.next() {
                let nsv = next.value
                let isStandalone = (nsv >= 0x20 && nsv <= 0x7E) || Character.isStandaloneClusterScalar(nsv)
                if lastWasStandalone, isStandalone {
                    resumed = next
                    break
                }
                span.unicodeScalars.append(next)
                lastWasStandalone = isStandalone
            }
            width += span.reduce(0) { $0 + $1.terminalWidth }
            if let next = resumed {
                let nsv = next.value
                let scalarWidth = (nsv >= 0x20 && nsv <= 0x7E) ? 1 : next.loneTerminalWidth
                width += scalarWidth
                prevScalar = next
                prevWidth = scalarWidth
            } else {
                prevScalar = nil
                prevWidth = 0
            }
        }
        return width
    }
}
