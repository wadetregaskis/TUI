//  🖥️ TUI — A Terminal UI framework for Swift
//  SpacerProtocol.swift
//
//  Created by LAYERED.work
//  License: MIT

/// A protocol for views that act as flexible spacers in layout containers.
///
/// This protocol decouples the layout system from the concrete `Spacer` type,
/// allowing `ChildView` and `ChildInfo` to detect spacer behaviour without
/// depending on a specific view type.
///
/// The concrete `Spacer` view conforms to this protocol.
@MainActor
package protocol SpacerProtocol {
    /// The minimum length of the spacer, in cells: SwiftUI's
    /// `Spacer.minLength`, which `Spacer` satisfies this with.
    ///
    /// If nil, the default distance between two views along the stack's axis.
    var minLength: Int? { get }
}
