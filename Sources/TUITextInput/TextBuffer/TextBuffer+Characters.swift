//  🖥️ TUI — A Terminal UI framework for Swift
//  TextBuffer+Characters.swift
//
//  Whole characters read about a place in a `TextBuffer`, which knows its
//  scalars and lines but no characters (B-CHUNK-5): found from the scalars
//  beside the place, whatever the length of the line it is in.
//
//  Created by Wade Tregaskis
//  License: MIT

extension TextBuffer {
    /// Whole characters of the text, those before and after the scalar the
    /// byte at `offset` is in among them, and where they start: `offset` lies
    /// before the text's end.
    ///
    /// They start and end where any text has a character's edge, whatever is
    /// either side of it (``isEdge(between:and:)``), so they are the
    /// characters the whole text has there. The text is read as far each way
    /// as finds such an edge: a few scalars, but for a long run of flags or of
    /// combining marks.
    func characters(around offset: Int) -> (text: String, start: Int) {
        var reach = 32
        while true {
            if let found = characters(around: offset, within: reach) { return found }
            reach *= 4
        }
    }

    /// ``characters(around:)``, or `nil` where an edge is further than about
    /// `reach` bytes from `offset`: no more of the text than that is read.
    func characters(around offset: Int, within reach: Int) -> (text: String, start: Int)? {
        let place = scalarStart(atOrBefore: offset)
        let lower = scalarStart(atOrBefore: max(0, place - reach))
        let upper = scalarStart(atOrBefore: min(utf8Count, place + 4 + reach))
        let text = self[Index(lower)..<Index(upper)]
        let scalars = text.unicodeScalars
        let middle = text.utf8.index(text.startIndex, offsetBy: place - lower)
        let start = Self.edge(atOrBefore: middle, in: scalars) ?? (lower == 0 ? text.startIndex : nil)
        let end = Self.edge(atOrAfter: scalars.index(after: middle), in: scalars) ?? (upper == utf8Count ? text.endIndex : nil)
        guard let start, let end else { return nil }
        return (String(text[start..<end]), lower + text.utf8.distance(from: text.startIndex, to: start))
    }

    /// The last edge (``isEdge(between:and:)``) in `scalars` at or before
    /// `index`.
    private static func edge(atOrBefore index: String.Index, in scalars: String.UnicodeScalarView) -> String.Index? {
        var index = index
        while index > scalars.startIndex {
            let before = scalars.index(before: index)
            if index < scalars.endIndex, isEdge(between: scalars[before], and: scalars[index]) { return index }
            index = before
        }
        return nil
    }

    /// The first edge (``isEdge(between:and:)``) in `scalars` at or after
    /// `index`, which is not their start.
    private static func edge(atOrAfter index: String.Index, in scalars: String.UnicodeScalarView) -> String.Index? {
        var index = index
        while index < scalars.endIndex {
            if isEdge(between: scalars[scalars.index(before: index)], and: scalars[index]) { return index }
            index = scalars.index(after: index)
        }
        return nil
    }

    // UAX #29. The rules that look further back than the two scalars join a
    // pair whose first is a joiner, an Extend (a skin tone among them) or a
    // linker (GB9c, GB11), or two regional indicators (GB12, GB13), which are
    // one character on their own; any other pair that is two characters on its
    // own is two in any text.
    /// Whether a character ends between `before` and `after` whatever text
    /// comes before them: they are two characters on their own, and `before`
    /// is neither a joiner nor a mark, after which what came before it counts.
    private static func isEdge(between before: Unicode.Scalar, and after: Unicode.Scalar) -> Bool {
        if before.isASCII, after.isASCII { return !(before == "\r" && after == "\n") }
        let properties = before.properties
        guard before != "\u{200D}", !properties.isGraphemeExtend, !properties.isEmojiModifier else { return false }
        var pair = String(before)
        pair.unicodeScalars.append(after)
        return pair.count == 2
    }
}
