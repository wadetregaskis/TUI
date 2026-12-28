//  🖥️ TUI — A Terminal UI framework for Swift
//  HSplitView.swift
//
//  SwiftUI's HSplitView: children in a row with a divider between each pair,
//  which the user drags — or moves with the arrow keys — to resize the two
//  panes either side of it.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation

/// Lays its children out side by side, with a divider between each pair that
/// the reader can move to resize them.
///
/// ```swift
/// HSplitView {
///     FileList()
///     Editor()
/// }
/// ```
///
/// A child that sizes to its content starts at its natural width and children
/// that fill share the rest. Each divider is a focus stop: Left and Right move
/// it a cell, five with Shift, and Home and End take it as far to the start or
/// the end as the panes' bounds allow, as a `NavigationSplitView`'s divider's do;
/// a mouse drags it. A pane is never narrower than one cell, unless you let it
/// collapse with ``View/splitViewPaneCollapsed(_:)``.
///
/// The sizes the user chose are kept while the app runs, and in the window's
/// scene storage, as an `@SceneStorage` value is, so the next launch puts
/// them back, scaled to the terminal's size then. A split that the user has
/// not resized starts afresh each launch, and
/// ``View/splitViewRestoresSizes(_:)`` with `false` makes every launch start
/// afresh.
///
/// > Note: **Differs from SwiftUI**: SwiftUI keeps a split view's sizes only
/// > while the app runs; TUI keeps them from one launch to the next (see
/// > <doc:DifferencesFromSwiftUI>).
///
/// A divider is a rule a cell wide. Beside a pane that draws a box — a
/// `Panel`, a `.border()`, a `GroupBox` with no label — the box's edge is
/// the divider instead, and the pane has the cell: the edge is dragged and
/// moved from the keyboard as the rule is, and carries the grip. Two boxes
/// either side share one line, as a table's columns share a rule. Where a box
/// does not reach the divider, the divider draws its rule there.
///
/// A pane's frame bounds it, as in SwiftUI: a pane written
/// `.frame(minWidth: 20, idealWidth: 30, maxWidth: .fixed(50))` starts 30 cells wide,
/// and the divider stops where it would take that pane — or the one on its
/// other side — below its minimum or past its maximum. The frame must be the
/// pane's own, outside anything that moves or resizes it (`.padding`, another
/// `.frame`); environment, event and lifecycle modifiers outside it are seen
/// through. A `.frame(width:)` pins the pane. When the split has too little
/// room for every pane's minimum, or more than every pane's maximum, the
/// panes give way from the last.
nonisolated public struct HSplitView<Content: View>: View {
    let content: Content

    /// Creates a horizontal split view of the given children.
    ///
    /// - Parameter content: The panes, left to right.
    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    @MainActor public var body: some View {
        _SplitViewCore(axis: .horizontal) { content }
    }
}
