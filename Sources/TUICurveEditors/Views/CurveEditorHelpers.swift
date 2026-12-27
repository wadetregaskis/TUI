//  🖥️ TUI — A Terminal UI framework for Swift
//  CurveEditorHelpers.swift
//
//  Shared marker-row and axis-cell layout helpers used by both
//  `ToneCurveEditorPanel` and `ChannelCurveEditorPanel`.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

/// Shared helpers for curve-editor marker rows and axis markers.
enum _CurveEditorHelpers {
    /// Builds the per-column marker colours across `width` cells for stops/points
    /// placed at `columns`, highlighting `selected` in the accent colour.
    /// Later indices win a shared cell.
    static func markerCells(width: Int, columns: [Int], selected: Int) -> [Color?] {
        guard width > 0 else { return [] }
        var owner: [Int: Int] = [:]
        for (index, column) in columns.enumerated() {
            owner[column] = index
        }
        return (0..<width).map { column in
            guard let index = owner[column] else { return nil }
            return index == selected ? .palette.accent : .palette.foregroundTertiary
        }
    }

    /// Renders a horizontal strip of curve markers for `cells` (with optional
    /// leading gutter cells).
    @MainActor @ViewBuilder
    static func markerStrip(cells: [Color?], gutter: Int = 0) -> some View {
        HStack(spacing: 0) {
            if gutter > 0 {
                Text(verbatim: "").frame(width: gutter, alignment: .leading)
            }
            ForEach(Array(cells.enumerated()), id: \.offset) { _, color in
                if let color {
                    Text(verbatim: TerminalSymbols.toneCurveStop).foregroundStyle(color)
                } else {
                    Text(verbatim: " ")
                }
            }
        }
    }
}
