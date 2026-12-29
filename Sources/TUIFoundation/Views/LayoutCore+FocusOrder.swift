//  🖥️ TUI — A Terminal UI framework for Swift
//  LayoutCore+FocusOrder.swift
//
//  The order the focus goes through a `Layout`'s subviews: by where they are
//  placed, in rows from the top and left to right in each.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

/// A layout of the framework's whose subviews' order in its content is the
/// order they are read in, as its container's is (`VStackLayout` for a
/// `VStack`, `GridLayout` for a `Grid`): the focus goes through them in that
/// order, wherever its alignments put them.
@MainActor
package protocol ContentOrderedLayout {
    /// Whether the focus goes through the subviews in the content's order.
    var visitsInContentOrder: Bool { get }
}

@MainActor extension VStackLayout: ContentOrderedLayout {
    package var visitsInContentOrder: Bool { true }
}

@MainActor extension HStackLayout: ContentOrderedLayout {
    package var visitsInContentOrder: Bool { true }
}

@MainActor extension ZStackLayout: ContentOrderedLayout {
    package var visitsInContentOrder: Bool { true }
}

@MainActor extension FlowLayout: ContentOrderedLayout {
    package var visitsInContentOrder: Bool { true }
}

extension LayoutPlacedSubview {
    // Measured: `Tools/SwiftUIProbes/Custom layout placement (LAYOUT-UNPLACED, LAYOUT-ORDER)/layoutfocus.out` and
    // `layoutfocus2d.out`. SwiftUI's Tab goes by rows, two controls whose rows overlap by any amount being in one, and
    // left to right in a row. What it does where three overlap in a chain (a with b, b with c, a not with c) was not
    // measured. The owner's ruling, 2026-12-28: "go row by row".
    /// The positions in `placed` in the order the focus goes through them: by
    /// rows from the top, and in a row from left to right.
    ///
    /// A row is the subview that ends first of those left, with every other
    /// that starts above its end. So a subview as tall as several rows beside
    /// it is read in the first of them, and doesn't make them one.
    ///
    /// Two at one column go from the top, and two at one place in the order of
    /// the layout's content, which `turns` holds each one's position in.
    ///
    /// `heights` is how tall each is, which its ``height`` need not say: that is
    /// what it is offered, and a button offered a pane's height is one line.
    static func readingOrder(of placed: [Self], heights: [Int], turns: [Int]) -> [Int] {
        // One of no height takes the focus where it stands, in the row there.
        func end(_ index: Int) -> Int { placed[index].y + max(1, heights[index]) }
        var order = placed.indices.sorted { (placed[$0].y, turns[$0]) < (placed[$1].y, turns[$1]) }
        var start = 0
        while start < order.count {
            var rowEnd = end(order[start])
            var next = start + 1
            while next < order.count, placed[order[next]].y < rowEnd {
                rowEnd = min(rowEnd, end(order[next]))
                next += 1
            }
            order[start..<next].sort {
                (placed[$0].x, placed[$0].y, turns[$0]) < (placed[$1].x, placed[$1].y, turns[$1])
            }
            start = next
        }
        return order
    }
}

/// The preferences a layout's subviews state, reduced in the order of its
/// content though they are drawn in the focus's.
///
/// A preference is stated as its view is drawn, and reduced in that order: a
/// key that keeps its first value, or collects them, would otherwise answer by
/// where the layout put its subviews.
@MainActor
struct LayoutPreferences {
    /// `nil` where the subviews are drawn in the content's order, and nothing
    /// needs holding back.
    private let storage: PreferenceStorage?
    /// What each subview stated, by its position in the content.
    private var stated: [Int: PreferenceValues] = [:]

    /// `turns` is each subview's position in the content, in the order they
    /// are drawn.
    init(turns: [Int], context: RenderContext) {
        let isInOrder = zip(turns, turns.dropFirst()).allSatisfy { $0 < $1 }
        storage = isInOrder ? nil : context.environment.preferenceStorage
    }

    /// Draws the subview at `turn` in the content by `draw`, keeping what it
    /// states. One drawn again states it afresh.
    mutating func drawing(_ turn: Int, _ draw: () -> FrameBuffer) -> FrameBuffer {
        guard let storage else { return draw() }
        storage.push()
        let buffer = draw()
        storage.pop { values in
            stated[turn] = values
            values = PreferenceValues()
        }
        return buffer
    }

    /// Hands on what was kept, in the content's order.
    func reduce() {
        guard let storage else { return }
        for (_, values) in stated.sorted(by: { $0.key < $1.key }) { storage.current.merge(values) }
    }
}
