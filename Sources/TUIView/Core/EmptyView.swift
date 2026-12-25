//  🖥️ TUI — A Terminal UI framework for Swift
//  EmptyView.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUICore

// MARK: - EmptyView

/// A view that displays no content.
///
/// `EmptyView` is useful for placeholders or when a view
/// should display nothing under certain conditions.
///
/// ```swift
/// if showContent {
///     Text("Content")
/// } else {
///     EmptyView()
/// }
/// ```
nonisolated public struct EmptyView: View, Equatable, Sendable {
    /// Creates an empty view.
    ///
    /// `nonisolated`, as SwiftUI's is: it makes nothing, and a shape's
    /// `stroke(_:lineWidth:antialiased:)` — nonisolated in SwiftUI and here —
    /// hands one over as the stroke's background.
    nonisolated public init() {}

    @MainActor public var body: Never {
        fatalError("EmptyView has no body")
    }
}

// MARK: - EmptyView as Content With No Members

// Measured 2026-09-24 and 2026-10-18 on macOS 15.8: Tools/SwiftUIProbes/Alignment
// guides/layout1.out, case D.
/// No views, to a container that resolves its content as views: a stack, a
/// layout, a grid, a list. SwiftUI treats `EmptyView` as it treats a `nil`, so
/// a modifier on one has nothing to apply to — `EmptyView().frame(height: 50)`
/// and `EmptyView().padding(20)` add nothing to a `VStack`. As a provider of
/// none, it is reached through every wrapper that hands its content's members
/// on (``ContentRewrapping``, a ``ModifiedView``), as a `nil` already was.
/// Drawn on its own — a sheet's whole content, say — it is still a view that
/// draws nothing.
@MainActor extension EmptyView: ChildViewProvider {
    package func childViews(context: RenderContext) -> [ChildView] { [] }

    /// It hands its container its members — none — so a view of the app's own
    /// whose body is an `EmptyView` is none too, as SwiftUI counts it.
    public static var _handsOverChildren: Bool { true }

    /// It states no spacing, having nothing to space: stated, not the default
    /// (``View/_handsOverChildren``), which would put every row holding an
    /// `if`/`else` with an `EmptyView` arm on the per-pair path.
    public static var _statesSpacingPreference: Bool { false }
}

// MARK: - EmptyView Rendering & Layout

@MainActor extension EmptyView: Renderable {
    public func renderToBuffer(context: RenderContext) -> FrameBuffer {
        FrameBuffer()
    }
}

@MainActor extension EmptyView: Layoutable {
    /// An empty view occupies no cells.
    public func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        ViewSize.fixed(0, 0)
    }
}
