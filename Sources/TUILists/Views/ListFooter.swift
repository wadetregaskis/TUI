//  🖥️ TUI — A Terminal UI framework for Swift
//  ListFooter.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

/// A `List`'s footer, erased, so that a list's type is SwiftUI's
/// `List<SelectionValue, Content>` whether it has a footer or not.
///
/// Not a bare `AnyView`: a field the plain memo cannot compare (an existential,
/// as `AnyView`'s content is) leaves the view holding it with no comparison at
/// all, and a list beside a live `TimelineView` would draw itself again at every
/// entry (``_PlainMemoizedBesideTimelines``). This compares as the view it erases
/// (``AnyView/valuesEqual(_:_:strict:plans:)``), as a `Button`'s label does.
struct ListFooter: _ValueComparing {
    /// The footer view.
    let view: AnyView

    init(_ view: some View) {
        self.view = AnyView(view)
    }

    static var comparedPayloads: [Any.Type] { [] }

    nonisolated static func valuesEqual(
        _ lhs: UnsafeRawPointer, _ rhs: UnsafeRawPointer, strict: Bool, plans: ValueHashPlans
    ) -> Bool {
        let left = unsafe lhs.assumingMemoryBound(to: Self.self).pointee
        let right = unsafe rhs.assumingMemoryBound(to: Self.self).pointee
        return AnyView.valuesEqual(left.view, right.view, strict: strict, plans: plans)
    }
}
