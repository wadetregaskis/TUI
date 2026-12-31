//  🖥️ TUI — A Terminal UI framework for Swift
//  CurveEditorHelpers.swift
//
//  Shared marker-row and axis-cell layout helpers used by both
//  `ToneCurveEditorPanel` and `ChannelCurveEditorPanel`.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

/// Shared helpers for curve-editor marker rows, axis geometry, pointer grabs,
/// and control-point placement.
enum _CurveEditorHelpers {
    /// What a pointer drag over a curve plot or marker strip is holding.
    ///
    /// Stored in `@GestureState` so it resets to `.idle` automatically when
    /// the drag ends.
    enum Grab<Element> {
        /// No drag, or one that has not been delivered its press yet.
        case idle

        /// The element the press grabbed, as it was last moved to — `nil` for
        /// a press that grabbed none, so the rest of that drag moves nothing.
        case holding(Element?)
    }

    /// The unit position in `0...1` a column stands for across `width` cells:
    /// `0` at the left edge, `1` at the right.
    static func unit(atColumn column: Int, width: Int) -> Double {
        width > 1 ? Double(column) / Double(width - 1) : 0
    }

    /// The inverse of ``unit(atColumn:width:)``, clamped into `0..<width`.
    ///
    /// Uses `Int(clamping:)` before clamping so non-finite or huge binding
    /// values sit at an end rather than trapping.
    static func column(forUnit unit: Double, width: Int) -> Int {
        min(width - 1, max(0, Int(clamping: (unit * Double(width - 1)).rounded())))
    }

    /// The element in `elements` nearest `column`, if any is within `radius`
    /// cells of it across a strip of `width` cells.
    static func nearest<Element>(
        in elements: [Element], near column: Int, width: Int, radius: Int,
        position: (Element) -> Double
    ) -> Element? {
        elements
            .map { (element: $0, distance: abs(Self.column(forUnit: position($0), width: width) - column)) }
            .filter { $0.distance <= radius }
            .min { $0.distance < $1.distance }?
            .element
    }

    /// The unit position in `0...1` where a newly inserted element lands
    /// beside `elements[index]`: halfway to the next element where there is
    /// room, otherwise halfway back to the previous one, or halfway to zero
    /// when a lone element sits at the top.
    static func midpointLanding<Element>(
        in elements: [Element], after index: Int, position: (Element) -> Double
    ) -> Double {
        func clampedUnit(_ value: Double) -> Double {
            value.isNaN ? 0 : min(1, max(0, value))
        }
        let at = min(max(0, index), elements.count - 1)
        let here = clampedUnit(position(elements[at]))
        let next = at + 1 < elements.count ? clampedUnit(position(elements[at + 1])) : 1
        let previous = at > 0 ? clampedUnit(position(elements[at - 1])) : 0
        if here < next {
            return here + (next - here) / 2
        } else if previous < here {
            return previous + (here - previous) / 2
        } else {
            return here / 2
        }
    }

    /// Where `target` is in `elements` after moves that may have re-sorted
    /// the array: among elements matching `sameInvariant`, the one nearest
    /// `target`'s position.
    static func indexAfterMoves<Element>(
        of target: Element, in elements: [Element],
        sameInvariant: (Element, Element) -> Bool, position: (Element) -> Double
    ) -> Int? {
        let targetPosition = position(target)
        return elements.indices
            .filter { sameInvariant(elements[$0], target) }
            .min { abs(position(elements[$0]) - targetPosition) < abs(position(elements[$1]) - targetPosition) }
    }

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

/// Shared add / remove / step-selection action bar for curve editors.
struct _CurveActionRow: View {
    let count: Int
    let selection: Int
    let onAdd: @MainActor () -> Void
    let onRemove: @MainActor () -> Void
    let onSelect: @MainActor (Int) -> Void

    @MainActor var body: some View {
        HStack(spacing: 1) {
            Button("+", action: onAdd)
            Button("−", action: onRemove)
                .disabled(count <= 2)
            Button("◀") { onSelect(selection - 1) }
                .disabled(selection == 0)
            Button("▶") { onSelect(selection + 1) }
                .disabled(selection >= count - 1)
        }
    }
}
