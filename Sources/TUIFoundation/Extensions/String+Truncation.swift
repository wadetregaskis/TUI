//  🖥️ TUI — A Terminal UI framework for Swift
//  String+Truncation.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUICore

// MARK: - Truncation Mode

/// How text is shortened when it cannot fit the space available to it.
///
/// Mirrors SwiftUI's `Text.TruncationMode`. The truncation point is always
/// marked with a single-cell ellipsis (`…`) so a shortened string is
/// visibly distinct from one that simply ends where it does.
public enum TruncationMode: Sendable, Hashable {
    /// Keep the start of the string; drop the end: `"Documentat…"`.
    case tail

    /// Keep the end of the string; drop the start: `"…mentation"`.
    case head

    /// Keep both ends; drop the middle: `"Docu…tion"`.
    case middle
}

// MARK: - Ellipsis Truncation

extension String {
    /// The single-cell character used to mark a truncation point.
    static let truncationEllipsis = "…"

    /// Returns this string shortened to at most `width` terminal cells,
    /// marking the truncation point with an ellipsis.
    ///
    /// Terminal-cell aware: wide characters (CJK, emoji) count as 2 cells
    /// and are never split across the boundary. ANSI escape codes within
    /// the kept region are preserved.
    ///
    /// - Parameters:
    ///   - width: The maximum width in terminal cells. Values below 1
    ///     yield an empty string.
    ///   - mode: Which part of the string to keep (default: `.tail`).
    ///   - atWordBoundary: When `true`, the cut is pulled back to the
    ///     nearest word boundary so a partial word is never left dangling.
    ///     A single word longer than the available width still has to be
    ///     cut mid-word — there is no boundary to honour. Has no effect on
    ///     `.middle`. Defaults to `false` (cut at any position).
    ///   - forceEllipsis: When `true`, append an ellipsis even if the
    ///     string already fits — used to signal that content continues
    ///     past a hard boundary (e.g. a row clipped by its container).
    /// - Returns: A string no wider than `max(0, width)` cells.
    package func truncatedToWidth(
        _ width: Int,
        mode: TruncationMode = .tail,
        atWordBoundary: Bool = false,
        forceEllipsis: Bool = false
    ) -> String {
        // A BOUNDED measure: all this has to settle is whether the value is
        // wider than the space for it, and for the commonest answer — `.tail`,
        // the default — nothing below wants the true width afterwards. Asking
        // for it cost the whole value: 90 cells of scan to learn that 18 of
        // them would be kept, once per cell of every row of every frame. `nil`
        // is "wider than `width`", and the two modes that DO need the number
        // ask for it where they need it.
        //
        // A line with no more BYTES than the width has cannot be wider than it
        // — every visible cell costs at least one byte, and escapes cost bytes
        // and no cells — so a short line is measured the plain way, and only a
        // line long enough for the question to be open pays for the bound.
        let measured =
            utf8.count <= width ? strippedLength : strippedLength(atMost: width)
        if let visible = measured, visible <= width, !forceEllipsis { return self }
        guard width >= 1 else { return "" }

        let ellipsis = Self.truncationEllipsis

        // Already fits, but a continuation marker is required: append the
        // ellipsis if there is a spare cell, otherwise fall through and
        // give up one cell of content to make room for it.
        if let visible = measured, visible < width, forceEllipsis { return self + ellipsis }
        if width == 1 { return ellipsis }

        let keep = width - 1
        switch mode {
        case .tail:
            // No width carried: the clip's own byte-wise path settles an ASCII
            // line in O(cells kept) without one, and for a line it declines the
            // clip measures — once — and hands the answer to the same
            // known-width entry point this used to call directly. Carrying a
            // width from here would mean computing one this mode has no other
            // use for.
            // Left open at the cut: the ellipsis is drawn in the style of the
            // text it ends, and the reset below closes both.
            let prefix = ansiAwarePrefixWithWidth(visibleCount: keep, closingStyling: false).prefix
            let body =
                atWordBoundary
                ? (Self.keepingLeadingWords(of: prefix) ?? Self.droppingTrailingSpaces(prefix))
                // Drop a trailing space so the ellipsis never dangles after a gap.
                : Self.droppingTrailingSpaces(prefix)
            // The cut discards every later segment — including the styled run's
            // own closing reset. Callers then append PLAIN padding after this
            // string (a List row's fill spaces and badge; the clamp and the
            // diff writer padding a clipped line to the terminal width), so an
            // attribute still open at the cut painted across all of it: an
            // underlined row bled its underline over the gutter and the badge.
            // Close what the cut left open — conditionally, so plain text and a
            // cut past an already-closed run gain nothing.
            return body + ellipsis + (body.leavesSGROpen ? ANSIRenderer.reset : "")
        case .head:
            // `.head` and `.middle` measure from the END, so they need the true
            // width and ask for it here — `measured` is `nil` exactly when the
            // bounded scan stopped early, which is when it has nothing to give.
            let visible = measured ?? strippedLength
            let suffix = ansiAwareSuffix(droppingVisible: max(0, visible - keep))
            let body =
                atWordBoundary
                ? (Self.keepingTrailingWords(of: suffix) ?? Self.droppingLeadingSpaces(suffix))
                : Self.droppingLeadingSpaces(suffix)
            let bodyStart = max(0, visible - body.strippedLength)
            let style = ansiStateBefore(visibleColumn: bodyStart)
            let result = style + ellipsis + body
            return result + (result.leavesSGROpen ? ANSIRenderer.reset : "")
        case .middle:
            // A word-boundary cut in the middle is ill-defined; `.middle`
            // always cuts by character.
            let visible = measured ?? strippedLength
            let left = ansiAwarePrefixWithWidth(
                visibleCount: keep / 2, knownVisibleWidth: visible, closingStyling: false
            ).prefix
            // What the start could not use goes to the end: a wide character
            // is never split, so the start can come up a cell short of its
            // half, and that cell was left blank (`"日…ト"` in seven cells,
            // where `"日…スト"` fits).
            let rightKeep = keep - left.strippedLength
            let rightDrop = max(0, visible - rightKeep)
            let rightStyle = ansiStateBefore(visibleColumn: rightDrop)
            let rightSuffix = ansiAwareSuffix(droppingVisible: rightDrop)
            let leftReset = left.leavesSGROpen ? ANSIRenderer.reset : ""
            let result = left + ellipsis + leftReset + rightStyle + rightSuffix
            return result + (result.leavesSGROpen ? ANSIRenderer.reset : "")
        }
    }

    /// Drops a trailing partial word from a tail-truncation prefix.
    ///
    /// Returns the prefix cut back to (and excluding) the final space, with
    /// trailing spaces removed — or `nil` when there is no space to cut at
    /// (a single over-long word), so the caller falls back to a mid-word cut.
    private static func keepingLeadingWords(of prefix: String) -> String? {
        if !prefix.unicodeScalars.contains(where: { $0.value == 0x1B }) {
            guard let lastSpace = prefix.lastIndex(of: " ") else { return nil }
            var end = lastSpace
            while end > prefix.startIndex {
                let previous = prefix.index(before: end)
                guard prefix[previous] == " " else { break }
                end = previous
            }
            let result = String(prefix[prefix.startIndex..<end])
            return result.isEmpty ? nil : result
        }
        let segments = prefix.ansiSegments()
        guard let lastSpace = segments.lastIndex(where: { isVisibleSpace($0) }) else { return nil }
        return trimTailSegments(segments, before: lastSpace)
    }

    /// Drops a leading partial word from a head-truncation suffix.
    ///
    /// Returns the suffix advanced past the first space — or `nil` when
    /// there is no space to cut at, so the caller falls back to a mid-word
    /// cut.
    private static func keepingTrailingWords(of suffix: String) -> String? {
        if !suffix.unicodeScalars.contains(where: { $0.value == 0x1B }) {
            guard let firstSpace = suffix.firstIndex(of: " ") else { return nil }
            var start = suffix.index(after: firstSpace)
            while start < suffix.endIndex, suffix[start] == " " {
                start = suffix.index(after: start)
            }
            let result = String(suffix[start..<suffix.endIndex])
            return result.isEmpty ? nil : result
        }
        let segments = suffix.ansiSegments()
        guard let firstSpace = segments.firstIndex(where: { isVisibleSpace($0) }) else { return nil }
        return trimHeadSegments(segments, after: firstSpace + 1)
    }

    /// Returns `s` with its trailing spaces removed, looking past the escapes
    /// after them up to a reset.
    ///
    /// A blank a reset (`\e[0m`) closes is kept: the reset shields it, as
    /// `_ListCore.ellipsis(following:)` requires. Any other escape after a
    /// space, such as a hyperlink's close or the colour the next word opens
    /// with, stays, and the space before it goes.
    private static func droppingTrailingSpaces(_ s: String) -> String {
        if !s.unicodeScalars.contains(where: { $0.value == 0x1B }) {
            var end = s.endIndex
            while end > s.startIndex {
                let previous = s.index(before: end)
                guard s[previous] == " " else { break }
                end = previous
            }
            return String(s[s.startIndex..<end])
        }
        let segments = s.ansiSegments()
        let trailing = trailingSpacesStart(in: segments, before: segments.count)
        guard segments[trailing...].contains(where: isVisibleSpace) else { return s }
        var out = ""
        for (index, segment) in segments.enumerated() where index < trailing || !isVisibleSpace(segment) {
            switch segment {
            case .visible(let ch): out.append(ch)
            // Not a colour: `ANSISegment.ansi`.
            case .ansi(let seq, _): out += seq  // swiftlint:disable:this framework_colour_literal
            }
        }
        return out
    }

    /// Returns `s` with any leading spaces removed.
    private static func droppingLeadingSpaces(_ s: String) -> String {
        if !s.unicodeScalars.contains(where: { $0.value == 0x1B }) {
            var start = s.startIndex
            while start < s.endIndex, s[start] == " " {
                start = s.index(after: start)
            }
            return String(s[start..<s.endIndex])
        }
        let segments = s.ansiSegments()
        return trimHeadSegments(segments, after: 0) ?? ""
    }

    private static func isVisibleSpace(_ segment: ANSISegment) -> Bool {
        if case .visible(" ") = segment { return true }
        return false
    }

    private static func isVisibleNonSpace(_ segment: ANSISegment) -> Bool {
        if case .visible(let ch) = segment, ch != " " { return true }
        return false
    }

    /// The index where trailing spaces (and non-reset escapes interleaved
    /// with or following them) begin in `segments[..<limit]`.
    private static func trailingSpacesStart(in segments: [ANSISegment], before limit: Int) -> Int {
        var trailing = limit
        walk: while trailing > 0 {
            switch segments[trailing - 1] {
            case .visible(" "): break
            // Not a colour: an escape sequence of the line (`ANSISegment.ansi`).
            case .ansi(let seq, let isSGR) where !(isSGR && Self.isSGRReset(seq)):  // swiftlint:disable:this framework_colour_literal
                break
            default: break walk
            }
            trailing -= 1
        }
        return trailing
    }

    /// Keeps `segments[..<limit]` with trailing spaces removed (looking past
    /// non-reset escapes up to a reset, matching ``droppingTrailingSpaces(_:)``)
    /// while preserving preceding and trailing non-reset escapes and balancing
    /// any open OSC 8 hyperlink; returns `nil` when no visible non-space
    /// character remains.
    private static func trimTailSegments(_ segments: [ANSISegment], before limit: Int) -> String? {
        let trailing = trailingSpacesStart(in: segments, before: limit)
        guard segments[..<trailing].contains(where: { isVisibleNonSpace($0) }) else {
            return nil
        }
        var out = ""
        var link = HyperlinkScan()
        for (index, segment) in segments[..<limit].enumerated()
        where index < trailing || !isVisibleSpace(segment) {
            switch segment {
            case .visible(let ch):
                out.append(ch)
            // Not a colour: an escape sequence of the line (`ANSISegment.ansi`).
            case .ansi(let seq, let isSGR):  // swiftlint:disable:this framework_colour_literal
                if !isSGR { link.note(seq) }
                out += seq
            }
        }
        out += link.closingIfOpen
        return out
    }

    /// Keeps `segments[start...]` from the first non-space visible segment
    /// (including any escape sequences immediately preceding it) and reopens
    /// any OSC 8 hyperlink open across the trimmed prefix; returns `nil` when
    /// no visible non-space character remains.
    private static func trimHeadSegments(_ segments: [ANSISegment], after start: Int) -> String? {
        guard start < segments.count,
            let firstKept = segments[start...].firstIndex(where: { isVisibleNonSpace($0) })
        else { return nil }
        var keptStart = firstKept
        while keptStart > start {
            if case .ansi = segments[keptStart - 1] {
                keptStart -= 1
            } else {
                break
            }
        }
        var link = HyperlinkScan()
        for segment in segments[..<keptStart] {
            // Not a colour: `ANSISegment.ansi`.
            if case .ansi(let seq, let isSGR) = segment, !isSGR { link.note(seq) }  // swiftlint:disable:this framework_colour_literal
        }
        var out = link.reopening
        for segment in segments[keptStart...] {
            switch segment {
            case .visible(let ch): out.append(ch)
            // Not a colour: `ANSISegment.ansi`.
            case .ansi(let seq, _): out += seq  // swiftlint:disable:this framework_colour_literal
            }
        }
        return out
    }
}
