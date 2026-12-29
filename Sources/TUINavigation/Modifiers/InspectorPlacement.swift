//  🖥️ TUI — A Terminal UI framework for Swift
//  InspectorPlacement.swift
//
//  `inspectorPlacement(_:)`: the edge an inspector sits at — the trailing one,
//  as SwiftUI puts it, or another the app or its reader chooses.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation

extension EnvironmentValues {
    // A TUI addition, which changes nothing unless used: SwiftUI's inspector is
    // always a trailing column (or a sheet, in a compact size class), and SwiftUI
    // has no modifier of this name or shape. Asked for by the owner (item C2 of
    // the batch for am, née tuitop, 2026-12-08): placed by the user or the app,
    // never switched by the window's size.
    private struct InspectorPlacementKey: EnvironmentKey {
        static let defaultValue: Edge = .trailing
    }

    /// The edge the inspectors here sit at. Set via
    /// ``View/inspectorPlacement(_:)``.
    package var inspectorPlacement: Edge {
        get { self[InspectorPlacementKey.self] }
        set { self[InspectorPlacementKey.self] = newValue }
    }
}

extension View {
    /// Places the inspectors in this view at the given edge of the views they
    /// belong to.
    ///
    /// An inspector is a trailing column unless this says otherwise. At the
    /// leading edge it is a column too, before the view. At the top or the
    /// bottom it is a band across the view, with a rule between them that the
    /// reader moves as they move a column's divider: Up and Down move it a
    /// row, five with Shift, Home and End take it to its limits, and the
    /// pointer drags it. The rule's arrow hides the inspector, as the
    /// column's ▶ does.
    ///
    /// ```swift
    /// ProcessList()
    ///     .inspector(isPresented: $showingDetails) {
    ///         ProcessDetails()
    ///             .frame(minHeight: 6, idealHeight: 12, maxHeight: 30)
    ///     }
    ///     .inspectorPlacement(placement)
    /// ```
    ///
    /// Apply it to the view with the inspector, or to any view above it: it
    /// reaches every inspector inside. The placement is yours to choose — from
    /// a setting the reader picks, say — and never changes with the window's
    /// size. Moving an inspector keeps the view's state, and each edge
    /// remembers the size the reader left the inspector at there.
    ///
    /// A band starts 10 rows tall. A frame on the inspector's content with a
    /// `minHeight`, `idealHeight` or `maxHeight` bounds it, as the frame of a
    /// ``VSplitView``'s pane does; ``View/inspectorColumnWidth(min:ideal:max:)``
    /// still sizes the inspector when it is a column.
    ///
    /// A TUI addition: SwiftUI always puts an inspector at the trailing edge.
    ///
    /// - Parameter edge: The edge the inspectors sit at. `.trailing` is where
    ///   SwiftUI puts one.
    /// - Returns: A view whose inspectors sit at `edge`.
    nonisolated public func inspectorPlacement(_ edge: Edge) -> some View {
        environment(\.inspectorPlacement, edge)
    }
}
