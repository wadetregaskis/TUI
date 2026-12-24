//  🖥️ TUI — A Terminal UI framework for Swift
//  NotificationStacking.swift
//
//  Where each placement's stack of toasts goes, so that no two cover each
//  other.
//
//  Created by Wade Tregaskis
//  License: MIT

// TOAST-OVERLAP b (owner, 2026-12-24): where two would overlap, the older
// keeps its place.
/// The stacks of toasts on one screen, one for each placement in use, kept
/// clear of each other.
///
/// Two placements on one edge cross in all but a wide window: a toast in the
/// middle and one in the corner need 122 columns at the default width. The
/// stack that came first keeps the edge, and the other starts beyond it. Two
/// on opposite edges share the rows between them.
///
/// Toasts are let in one at a time, oldest first, and one that would push a
/// toast already in out of the area, or into another stack, is left to wait.
struct NotificationStacking {
    /// The size of the area the toasts are drawn over.
    let areaWidth: Int
    let areaHeight: Int

    /// The placements in use, the one keeping its edge first
    /// (``NotificationService/stackOrder(of:)``).
    let order: [NotificationPlacement]

    /// The size of each stack so far.
    private var sizes: [NotificationPlacement: Size] = [:]

    /// The size of a toast, or of a stack of them.
    struct Size: Equatable {
        var width: Int
        var height: Int
    }

    init(areaWidth: Int, areaHeight: Int, order: [NotificationPlacement]) {
        self.areaWidth = areaWidth
        self.areaHeight = areaHeight
        self.order = order
    }

    /// Adds a toast of `size` to the stack at `placement` if there is room
    /// for it, and says whether there was.
    ///
    /// With nothing else in its way a toast is always let in, however short
    /// the area: cut off, it still says more than it would unseen.
    mutating func admit(_ size: Size, at placement: NotificationPlacement) -> Bool {
        var next = self
        let stack = sizes[placement]
        next.sizes[placement] = Size(
            width: max(stack?.width ?? 0, size.width), height: (stack?.height ?? 0) + size.height)
        let isAlone = stack == nil && !sizes.keys.contains { next.cross($0, placement) }
        guard isAlone || next.isClear else { return false }
        self = next
        return true
    }

    /// The top-left corner of the stack at `placement`.
    func origin(of placement: NotificationPlacement) -> (x: Int, y: Int) {
        let size = sizes[placement] ?? Size(width: 0, height: 0)
        let own = placement.origin(
            width: size.width, height: size.height, areaWidth: areaWidth, areaHeight: areaHeight)
        let start = start(of: placement)
        return (own.x, placement.isTop ? own.y + start : max(0, areaHeight - 1 - start - size.height))
    }

    /// How many rows in from its edge's first row the stack at `placement`
    /// starts: past every stack before it on that edge that it crosses.
    private func start(of placement: NotificationPlacement) -> Int {
        order.prefix { $0 != placement }
            .filter { $0.isTop == placement.isTop && cross($0, placement) }
            .map { start(of: $0) + (sizes[$0]?.height ?? 0) }
            .max() ?? 0
    }

    /// Whether every stack is inside the area, and none meets one on the
    /// opposite edge.
    private var isClear: Bool {
        let rows = areaHeight - 2
        let ends = sizes.map { (placement: $0.key, end: start(of: $0.key) + $0.value.height) }
        return ends.allSatisfy { stack in
            stack.end <= rows
                && ends.allSatisfy { other in
                    other.placement.isTop == stack.placement.isTop || !cross(stack.placement, other.placement)
                        || stack.end + other.end <= rows
                }
        }
    }

    /// Whether the stacks at two placements share a column.
    private func cross(_ first: NotificationPlacement, _ second: NotificationPlacement) -> Bool {
        guard let first = columns(of: first), let second = columns(of: second) else { return false }
        return first.overlaps(second)
    }

    /// The columns the stack at `placement` is drawn in, or `nil` where it has
    /// no toasts.
    private func columns(of placement: NotificationPlacement) -> Range<Int>? {
        guard let size = sizes[placement] else { return nil }
        let x = placement.origin(
            width: size.width, height: size.height, areaWidth: areaWidth, areaHeight: areaHeight
        ).x
        return x..<(x + size.width)
    }
}
