//  🖥️ TUI — A Terminal UI framework for Swift
//  CommandMenuItems.swift
//
//  One menu of the menu bar, as the rows its declarations' views make.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

/// The items of one menu of the menu bar: each group's declarations' views,
/// as rows of their own, with a separator between two groups.
///
/// A child-view provider, so a menu's column — the pop-up drawn when the menu
/// is open — lays out each `Button`, `Toggle`, `Divider` and `Section` as a row
/// of its own, as a ``Menu``'s items are, and a `Section` is drawn as a menu
/// draws one. Each declaration's views are keyed under its place in the commands
/// (``CommandItems/key``), so what they keep follows the declaration.
struct _CommandMenuItems: View, Renderable, Layoutable, ChildViewProvider {
    /// The groups, in order, each a run of declarations.
    let groups: [[CommandItems]]

    var body: Never { fatalError("_CommandMenuItems renders via Renderable") }

    /// Renders `items`, those of a closed menu whose items render in `menu`,
    /// for the shortcuts their rows register alone (`_MenuBarCore.registerShortcuts`).
    ///
    /// What they draw is thrown away, so no row is measured first. Each renders on
    /// the whole registration canvas, where no row a measure would have fitted
    /// can be cut short, so each still registers what it would at its own height.
    static func register(_ items: CommandItems, in menu: RenderContext) {
        for child in children(of: items, in: menu) {
            _ = child.render(width: menu.availableWidth, height: menu.availableHeight, context: menu)
        }
    }

    /// The rows of `items` in the menu whose items render in `menu`.
    private static func children(of items: CommandItems, in menu: RenderContext) -> [ChildView] {
        let scope = menu.withChildIdentity(erasedType: CommandItems.self, key: items.key)
        return items.children(scope).map { $0.pinningIdentity(to: scope.identity) }
    }

    func childViews(context: RenderContext) -> [ChildView] {
        var children: [ChildView] = []
        for (index, group) in groups.enumerated() {
            if index > 0 {
                children.append(ChildView(Divider(), childIndex: index).pinningIdentity(to: context.identity))
            }
            for items in group { children += Self.children(of: items, in: context) }
        }
        return children
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        let width = context.availableWidth
        return FrameBuffer(
            verticallyStacking: childViews(context: context).map { child in
                let size = child.measure(proposal: ProposedViewSize(width: width, height: nil), context: context)
                return child.render(width: width, height: size.height, context: context)
            })
    }

    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        var width = 0
        var height = 0
        for child in childViews(context: context) {
            let size = child.measure(proposal: proposal, context: context)
            width = max(width, size.width)
            height += size.height
        }
        return ViewSize(width: width, height: height, isWidthFlexible: false, isHeightFlexible: false)
    }
}
