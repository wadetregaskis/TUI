//  🖥️ TUI — A Terminal UI framework for Swift
//  TapGesture+View.swift
//
//  `onTapGesture`: a tap on a view, without the gesture spelled out.
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUIFoundation

extension View {
    /// Runs `action` when the view is clicked `count` times in quick
    /// succession: `count: 2` for a double-click.
    ///
    /// The ``TapGesture`` it attaches with ``gesture(_:including:)``, and so
    /// ranked as that is: a gesture inside the view, or the view's own press if
    /// it is a control, comes first — a `Button`'s click runs the button, not
    /// this (measured on macOS 15.8). A tap is recognized on the release, which
    /// has to land on the view; see ``TapGesture`` for how far the pointer may
    /// stray, how long a press may last, and how quickly a multi-tap's clicks
    /// must follow one another.
    ///
    /// ```swift
    /// Text(folder.name)
    ///     .onTapGesture(count: 2) { open(folder) }
    ///     .onTapGesture { select(folder) }
    /// ```
    ///
    /// Written as above, a double-click opens and does not select: the single
    /// tap waits until the double tap has failed, as on macOS.
    ///
    /// - Parameters:
    ///   - count: How many clicks in a row it takes to run `action`.
    ///     Defaults to `1`.
    ///   - action: The action to perform.
    /// - Returns: The view, with the tap gesture attached.
    @inlinable
    nonisolated public func onTapGesture(count: Int = 1, perform action: @escaping () -> Void) -> some View {
        gesture(TapGesture(count: count).onEnded { action() })
    }

    // Internal by the owner's ruling of 2026-10-12: no deprecated SwiftUI API.
    /// The tap with its space given as a ``CoordinateSpace`` value — the form
    /// SwiftUI deprecated for the protocol one, internal here: what the
    /// public form attaches by.
    nonisolated func onTapGesture(
        count: Int = 1, coordinateSpace: CoordinateSpace = .local,
        perform action: @escaping (CGPoint) -> Void
    ) -> some View {
        gesture(SpatialTapGesture(count: count, coordinateSpace: coordinateSpace).onEnded { action($0.location) })
    }

    // Cells as the location's unit: §2.2 of
    // `Documentation/SwiftUI parity/SwiftUI compatibility guide.md`.
    /// Runs `action` when the view is clicked `count` times in quick
    /// succession, and tells it where the click landed.
    ///
    /// ```swift
    /// Grid { … }
    ///     .onTapGesture { location in
    ///         let cell = CellPoint(location)
    ///         select(column: cell.x, row: cell.y)
    ///     }
    /// ```
    ///
    /// The ``SpatialTapGesture`` it attaches with ``gesture(_:including:)``: the
    /// location is the click's release, a `CGPoint` as SwiftUI's is, measured in
    /// cells. On a ``Canvas`` the local one is in the canvas's units, so the
    /// canvas can draw at it as it is.
    ///
    /// - Parameters:
    ///   - count: How many clicks in a row it takes to run `action`.
    ///     Defaults to `1`.
    ///   - coordinateSpace: Where the location is measured from: the view's
    ///     own top-left cell (`.local`, the default) or the terminal's
    ///     (`.global`).
    ///   - action: The action to perform, given the location.
    /// - Returns: The view, with the tap gesture attached.
    nonisolated public func onTapGesture(
        count: Int = 1, coordinateSpace: some CoordinateSpaceProtocol = .local,
        perform action: @escaping (CGPoint) -> Void
    ) -> some View {
        onTapGesture(count: count, coordinateSpace: coordinateSpace.coordinateSpace, perform: action)
    }
}
