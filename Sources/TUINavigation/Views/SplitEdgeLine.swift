//  🖥️ TUI — A Terminal UI framework for Swift
//  SplitEdgeLine.swift
//
//  The line a split view's divider draws where it is a box's edge: the box's
//  own glyphs where they reach it, joined where two boxes meet or a box's
//  corner meets the divider's rule, and the rule where no box reaches.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation

/// The divider's line over the edges of the boxes beside it, cell by cell.
///
/// Each cell of the line is worked out from what the panes drew there. A
/// box's line glyph (a side, a corner) is kept. Two boxes' glyphs in one
/// cell, where their edges overlap, become the glyph with both their arms: a
/// `╮` and a `╭` are a `┬`. A cell no box drew a line in — past the end of a
/// box shorter than its pane, or beside one narrower than it — is the
/// divider's own rule, and a box's corner beside the rule reaches out to it:
/// `╰` above a rule is `├`. What a box writes into its edge between its
/// lines, as a panel's title, is left as the box drew it.
struct SplitEdgeLine {
    /// The ways a box-drawing glyph's lines leave its cell.
    struct Arms: OptionSet, Hashable {
        let rawValue: UInt8
        static let up = Self(rawValue: 1)
        static let down = Self(rawValue: 2)
        static let left = Self(rawValue: 4)
        static let right = Self(rawValue: 8)
    }

    /// The weight a glyph's lines are drawn in. Rounded is light, with round
    /// corners.
    enum Family {
        case light, rounded, double, heavy
    }

    /// One cell of the line.
    struct Cell: Equatable {
        /// The glyph drawn there.
        let glyph: Character
        /// Whether the divider draws it: a cell of its own rule, or a box's
        /// glyph it changed. A box's glyph already showing is left as the box
        /// drew it, in the box's own colour.
        let isDrawn: Bool
        /// Whether no box drew a line there: the divider's own rule.
        let isRule: Bool
    }

    /// The cells of the line, first to last along it.
    let cells: [Cell]

    /// The line for a divider laid along `axis`'s cross — a column between
    /// side-by-side panes, a row between stacked ones — over `before`, the
    /// trailing edge of the box before it, and `after`, the leading edge of
    /// the box after it: a character per cell, `nil` where a pane drew
    /// nothing there or is not drawn into. `boxed` says which cells of the
    /// edge shown, the after pane's where both are drawn into, a box's mark
    /// covers (``SplitPaneEdges/boxCells(of:leading:along:extent:length:)``):
    /// what a box writes into its edge there, between its lines — a panel's
    /// title and the space either side of it — is kept as the box drew it.
    init(across axis: Axis, before: [Character?], after: [Character?], boxed: [Bool] = []) {
        let length = max(before.count, after.count)
        // Along the line, and across it, in screen terms.
        let (previous, next): (Arms, Arms) = axis == .horizontal ? (.up, .down) : (.left, .right)
        var arms = [Arms](repeating: [], count: length)
        var originals = [Character?](repeating: nil, count: length)
        var family: Family?
        for index in 0..<length {
            let drawn = [before, after].map { edge in edge.indices.contains(index) ? edge[index] : nil }
            for glyph in drawn {
                guard let glyph, let known = Self.glyphs[glyph] else { continue }
                arms[index].formUnion(known.arms)
                family = family ?? known.family
                // The glyph the cell shows now: the after pane's, drawn last.
                originals[index] = glyph
            }
        }
        let isBox = arms.map { !$0.isEmpty }
        // What the pane drawn last shows in each cell, the after pane where
        // both are drawn into.
        let shown = after.isEmpty ? before : after
        let isKept = Self.keptCells(shown: shown, boxed: boxed)
        for index in 0..<length where !isBox[index] && !isKept[index] { arms[index] = [previous, next] }
        // A box's glyph reaches along the line to a neighbour that reaches
        // back: a corner beside the rule becomes a tee.
        var joined = arms
        for index in 0..<length where isBox[index] {
            if index + 1 < length, arms[index + 1].contains(previous) { joined[index].insert(next) }
            if index > 0, arms[index - 1].contains(next) { joined[index].insert(previous) }
        }
        let weight = family ?? .light
        let rule: Character = axis == .horizontal ? "│" : "─"
        cells = (0..<length).map { index in
            if isKept[index] {
                let drawn = shown.indices.contains(index) ? shown[index] ?? " " : " "
                return Cell(glyph: drawn, isDrawn: false, isRule: false)
            }
            guard isBox[index], let original = originals[index] else {
                return Cell(glyph: rule, isDrawn: true, isRule: true)
            }
            let glyph =
                Self.glyphs[original]?.arms == joined[index]
                ? original : Self.glyph(joined[index], family: weight) ?? original
            let isShown = shown.indices.contains(index) && shown[index] == glyph
            return Cell(glyph: glyph, isDrawn: !isShown, isRule: false)
        }
    }

    /// For each cell of `shown`, the edge of the pane drawn last, whether it
    /// is one a box wrote into its edge between its lines (a panel's title,
    /// the space either side of it, a wide character's second cell), which the
    /// divider leaves as drawn: no line of a box's, covered by a box's mark
    /// (`boxed`, that pane's), and between two cells of that covered run that
    /// show something, in a run holding a line of a box's. A blank past the
    /// last of them, where a box's edge is shorter than the line, is the
    /// divider's rule, as is the whole edge of a box that draws no line (a
    /// border of style `.none`).
    private static func keptCells(shown: [Character?], boxed: [Bool]) -> [Bool] {
        let length = min(shown.count, boxed.count)
        var kept = [Bool](repeating: false, count: shown.count)
        let isLine = shown.map { $0.map { glyphs[$0] != nil } ?? false }
        let isInked = shown.indices.map { isLine[$0] || shown[$0].map { $0 != " " } ?? false }
        var start = 0
        while start < length {
            guard boxed[start] else {
                start += 1
                continue
            }
            var end = start
            while end < length, boxed[end] { end += 1 }
            let run = start..<end
            if run.contains(where: { isLine[$0] }), let first = run.first(where: { isInked[$0] }),
                let last = run.last(where: { isInked[$0] })
            {
                for index in first...last where !isLine[index] { kept[index] = true }
            }
            start = end
        }
        return kept
    }

    /// Every box-drawing glyph a line can hold, with its weight and its arms.
    static let glyphs: [Character: (family: Family, arms: Arms)] = {
        var table: [Character: (family: Family, arms: Arms)] = [:]
        for (family, set) in [(Family.light, lightSet), (.double, doubleSet), (.heavy, heavySet)] {
            for (arms, glyph) in set { table[glyph] = (family, arms) }
        }
        for (arms, glyph) in roundedCorners { table[glyph] = (.rounded, arms) }
        return table
    }()

    /// The glyph with `arms` in `family`, or `nil` for a set of arms no
    /// glyph has (one arm, or none).
    static func glyph(_ arms: Arms, family: Family) -> Character? {
        switch family {
        case .light: lightSet[arms]
        case .rounded: roundedCorners[arms] ?? lightSet[arms]
        case .double: doubleSet[arms]
        case .heavy: heavySet[arms]
        }
    }

    private static let lightSet: [Arms: Character] = [
        [.up, .down]: "│", [.left, .right]: "─",
        [.down, .right]: "┌", [.down, .left]: "┐", [.up, .right]: "└", [.up, .left]: "┘",
        [.up, .down, .right]: "├", [.up, .down, .left]: "┤",
        [.down, .left, .right]: "┬", [.up, .left, .right]: "┴", [.up, .down, .left, .right]: "┼",
    ]

    private static let roundedCorners: [Arms: Character] = [
        [.down, .right]: "╭", [.down, .left]: "╮", [.up, .right]: "╰", [.up, .left]: "╯",
    ]

    private static let doubleSet: [Arms: Character] = [
        [.up, .down]: "║", [.left, .right]: "═",
        [.down, .right]: "╔", [.down, .left]: "╗", [.up, .right]: "╚", [.up, .left]: "╝",
        [.up, .down, .right]: "╠", [.up, .down, .left]: "╣",
        [.down, .left, .right]: "╦", [.up, .left, .right]: "╩", [.up, .down, .left, .right]: "╬",
    ]

    private static let heavySet: [Arms: Character] = [
        [.up, .down]: "┃", [.left, .right]: "━",
        [.down, .right]: "┏", [.down, .left]: "┓", [.up, .right]: "┗", [.up, .left]: "┛",
        [.up, .down, .right]: "┣", [.up, .down, .left]: "┫",
        [.down, .left, .right]: "┳", [.up, .left, .right]: "┻", [.up, .down, .left, .right]: "╋",
    ]

    // MARK: - Reading a pane's edge

    /// The characters of `buffer`'s edge that faces the divider, one a cell
    /// along it, `length` cells: its first column (`leading`) or its last,
    /// `extent` cells in, for side-by-side panes (`axis` horizontal); its
    /// first row or its last for stacked ones. `nil` for a cell with no
    /// character of its own: past a short line, or the second half of a wide
    /// character.
    static func edge(of buffer: FrameBuffer, leading: Bool, across axis: Axis, extent: Int, length: Int)
        -> [Character?]
    {
        let lines = buffer.lines
        if axis == .horizontal {
            return (0..<length).map { edgeCell(of: buffer, row: $0, leading: leading, extent: extent) }
        }
        let row = leading ? 0 : extent - 1
        guard row >= 0, row < lines.count else { return Array(repeating: nil, count: length) }
        let cells = Self.cells(of: lines[row].stripped)
        return (0..<length).map { $0 < cells.count ? cells[$0] : nil }
    }

    // Profiled (Stress split-resize, release, 2026-12-23): taking each row apart into an
    // array of its cells, to keep one, was 35% of a frame.
    /// The one cell of ``edge(of:leading:across:extent:length:)`` that `row` holds, for
    /// side-by-side panes: read off the row up to it, with nothing kept of the rest.
    static func edgeCell(of buffer: FrameBuffer, row: Int, leading: Bool, extent: Int) -> Character? {
        guard buffer.lines.indices.contains(row), extent > 0 else { return nil }
        let column = leading ? 0 : extent - 1
        var found: Character?
        var next = 0
        buffer.lines[row].forEachANSISegment { segment in
            guard case .visible(let character) = segment else { return true }
            // Past it: the second half of a wide character, which has none of its own.
            guard next <= column else { return false }
            let width = character.terminalWidth
            // A mark an escape parts from its letter takes no cell.
            guard width > 0 else { return true }
            if next == column { found = character }
            next += width
            return found == nil
        }
        return found
    }

    /// `text`'s characters a cell each: a wide character, then `nil` for the
    /// cells it covers past its first.
    private static func cells(of text: String) -> [Character?] {
        var cells: [Character?] = []
        for character in text {
            let width = character.terminalWidth
            cells.append(character)
            if width > 1 { cells.append(contentsOf: repeatElement(nil, count: width - 1)) }
        }
        return cells
    }
}
