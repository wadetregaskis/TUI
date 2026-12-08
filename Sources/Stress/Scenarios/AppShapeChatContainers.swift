//  🖥️ TUI — A Terminal UI framework for Swift
//  AppShapeChatContainers.swift
//
//  What the chat's bubbles sit in, in its bottom-anchored scroll view.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUI

// The column's fix: WINDOW-KEY; the row, layers and `Layout`: WINDOW-KEY-2.
/// The container ``ChatApp`` lays its bubbles out in.
///
/// `lazy` and `column` are the pair that prices laziness (`chat`,
/// `chat-eager`). The rest are the other eager containers an app could hold a
/// conversation in, each drawing every child it holds under a bottom anchor
/// whose offset moves every frame: the shape that kept an eager column's rows
/// from being re-checked until the column withheld the scroll window from
/// them, asked of a row, layers and a `Layout`.
enum ChatContainer {
    /// A `LazyVStack`: `chat`.
    case lazy
    /// A `VStack`: `chat-eager`.
    case column
    /// An `HStack`, the bubbles side by side: `chat-hstack`.
    case row
    /// A `ZStack`, the bubbles over one another: `chat-zstack`.
    case layers
    /// A column written as a `Layout` (``ChatColumnLayout``): `chat-layout`.
    case layout

    /// The variant this container is, for the page's heading.
    var variantID: String {
        switch self {
        case .lazy: "chat"
        case .column: "chat-eager"
        case .row: "chat-hstack"
        case .layers: "chat-zstack"
        case .layout: "chat-layout"
        }
    }
}

/// A column as an app writes one with `Layout`: each subview as tall as it
/// asks to be at the width proposed, one under the other.
struct ChatColumnLayout: Layout {
    var spacing = 0

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> ViewSize {
        let width = proposal.width ?? 80
        // In steps, types stated: as one expression it exceeded the type-check
        // guard's 2,000 solver scopes.
        let heights: [Int] = subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
        let rows: Int = heights.reduce(0, +)
        let gaps: Int = spacing * max(0, subviews.count - 1)
        return ViewSize(width: width, height: rows + gaps)
    }

    func placeSubviews(
        in bounds: CellRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        var y = bounds.y
        for subview in subviews {
            let height = subview.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil)).height
            subview.place(
                at: CellPoint(x: bounds.x, y: y), proposal: ProposedViewSize(width: bounds.width, height: height))
            y += height + spacing
        }
    }
}
