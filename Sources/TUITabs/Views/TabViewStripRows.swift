//  🖥️ TUI — A Terminal UI framework for Swift
//  TabViewStripRows.swift
//
//  How a TabView's strip packs its tabs into rows: each tab's width, the width
//  of a row, the balanced wrap when one row would overflow, and the rotation
//  that floats the active row down to the content. Every style that draws a
//  strip measures with these.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

extension _TabViewCore {

    /// Reorders a wrapped strip so the active tab's row sits at the bottom (it
    /// abuts and connects to the content), *rotating* the others so they keep
    /// their cyclic order above it.
    ///
    /// Rotating — rather than just lifting the active row out and appending it —
    /// is what makes Up navigation reach every row. Up always selects the row
    /// directly above the active (bottom) one, which then rotates to the bottom;
    /// rotation feeds a *different* row into the second-from-bottom slot each
    /// time, so repeated Up walks the whole strip. Lifting-and-appending instead
    /// froze the upper rows, leaving Up oscillating between the bottom two.
    func floatActiveRowToBottom(_ rows: [[Int]], selectedIndex: Int) -> [[Int]] {
        guard rows.count > 1,
            let activeRow = rows.firstIndex(where: { $0.contains(selectedIndex) })
        else { return rows }
        let pivot = (activeRow + 1) % rows.count  // rotate so the active row lands last
        return Array(rows[pivot...] + rows[..<pivot])
    }

    /// A bordered (folder-tab) row's width: each tab body is `" title "`, and the
    /// tabs share `count + 1` vertical walls.
    func folderRowWidth(_ row: [Int]) -> Int {
        row.reduce(0) { $0 + tabWidth($1, style: .bordered) } + (row.count + 1)
    }

    /// A compact row's width: the chips (each `▐ title ▌`, or another family's
    /// caps, always a cell each) abut with no separator.
    func compactRowWidth(_ row: [Int]) -> Int {
        row.reduce(0) { $0 + tabWidth($1, style: .compact) }
    }

    /// Per-tab visible width (cells), excluding inter-tab separators. Compact
    /// tabs carry two extra cells for their caps (``ControlEnds``), whatever
    /// the family draws in them.
    ///
    /// The title is measured in CELLS, not Characters: a CJK or emoji title
    /// draws two cells per Character, and every width in the strip — row widths,
    /// the panel it sizes, the folder-tab walls, the click regions — is derived
    /// from this one number. Counting Characters here drew a strip wider than it
    /// measured, so the box came out ragged and the click regions slid left of
    /// the tabs they belong to. A label of the app's own is as wide as it
    /// measured (``_RawTab/labelCells``).
    func tabWidth(_ index: Int, style: _TabStripLook) -> Int {
        let label = tabs[index].labelCells?.width ?? tabs[index].title.strippedLength
        let body = label + tabs[index].badgeSuffix.strippedLength + 2  // " title "
        return style == .compact ? body + 2 : body
    }

    /// Cells between adjacent tabs on a row (bordered uses a │; compact's caps
    /// abut, so none).
    func tabSeparatorWidth(style: _TabStripLook) -> Int {
        style == .bordered ? 1 : 0
    }

    /// The visible width the strip occupies on a single row.
    func stripVisibleWidth(style: _TabStripLook) -> Int {
        let body = tabs.indices.reduce(0) { $0 + tabWidth($1, style: style) }
        let separators = max(0, tabs.count - 1) * tabSeparatorWidth(style: style)
        return body + separators + (style == .bordered ? 1 : 0)  // bordered: leading │
    }

    /// Groups tab indices into rows that each fit within `available`. Wraps only
    /// when the single-row strip would overflow, then balances the tabs across
    /// the fewest rows so no row hogs the full width — with few tabs (the common
    /// case) this stays one row. A single tab is never split.
    func stripRowGroups(style: _TabStripLook, available: Int) -> [[Int]] {
        let widths = tabs.indices.map { tabWidth($0, style: style) }
        let sep = tabSeparatorWidth(style: style)
        let total = stripVisibleWidth(style: style)
        let avail = max(1, available)
        let rowCount = max(1, (total + avail - 1) / avail)   // ceil(total / avail)

        // Greedily pack tabs into rows no wider than `cap` (a single tab is never
        // split).
        func pack(cap: Int) -> [[Int]] {
            var rows: [[Int]] = []
            var current: [Int] = []
            var width = 0
            for i in tabs.indices {
                let addend = (current.isEmpty ? 0 : sep) + widths[i]
                if !current.isEmpty && width + addend > cap {
                    rows.append(current)
                    current = []
                    width = 0
                }
                width += (current.isEmpty ? 0 : sep) + widths[i]
                current.append(i)
            }
            if !current.isEmpty { rows.append(current) }
            return rows
        }

        // Start from the balanced target row width, then widen the cap just enough
        // that greedy packing actually fits in `rowCount` rows. Greedy alone can
        // spill an extra (often single-tab) row — e.g. orphaning the last tab on
        // its own line — when the balanced target is a hair too tight.
        var cap = max((total + rowCount - 1) / rowCount, (widths.max() ?? 0) + sep)
        var rows = pack(cap: cap)
        while rows.count > rowCount && cap < avail {
            cap += 1
            rows = pack(cap: cap)
        }
        return rows
    }
}
