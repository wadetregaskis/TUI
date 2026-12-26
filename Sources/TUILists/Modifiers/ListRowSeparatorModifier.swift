//  🖥️ TUI — A Terminal UI framework for Swift
//  ListRowSeparatorModifier.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUIFoundation

// Decisions A47 (separators reported through renderReportingSeparator).
/// Carries ``View/listRowSeparator(_:edges:)``'s arguments to the list the row
/// is in, and renders its content unchanged.
///
/// Reported as the row renders, against the list row rendering now — or, written
/// outside any row, the default of the lists below — through
/// `renderReportingSeparator(_:change:sections:context:)`, which the tint and the
/// section modifiers share (`ListSeparators.swift`). The arguments
/// are stored so the modifier compares equal only to itself — an `EquatableView`
/// above it must not treat two differently-configured rows as the same view.
nonisolated package struct ListRowSeparatorModifier<Content: View>: View {
    /// The content view.
    let content: Content

    /// The visibility of the separator.
    let visibility: Visibility

    /// The edges to apply the separator to.
    let edges: VerticalEdge.Set

    @MainActor package var body: Never {
        fatalError("ListRowSeparatorModifier renders via Renderable")
    }
}

// MARK: - Equatable

// Synthesized, so it compares every stored property. Not a hand-written `static func ==`: a package one
// joins the overloads that every `==` in the package's tests is checked against (TC3-API-COST).
extension ListRowSeparatorModifier: Equatable where Content: Equatable {}

// MARK: - Renderable

@MainActor extension ListRowSeparatorModifier: Renderable {
    package func renderToBuffer(context: RenderContext) -> FrameBuffer {
        renderReportingSeparator(content, change: .visibility(visibility, edges), sections: false, context: context)
    }
}

// MARK: - Layoutable

@MainActor extension ListRowSeparatorModifier: Layoutable {
    /// Measured as it is drawn (``measureReportingSeparator(_:change:sections:proposal:context:)``).
    package func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureReportingSeparator(
            content, change: .visibility(visibility, edges), sections: false, proposal: proposal, context: context)
    }
}

// MARK: - Seeing Through the Wrapper (the READ direction)

// Probe: Tools/SwiftUIProbes/Modified groups (GROUP-WRAPPERS)/.
/// Names its content so a container asking for a z-index can look through this
/// wrapper instead of stopping at it. It also hands on the members of a group
/// it is written on, each inside a copy of it, as SwiftUI puts a modifier
/// written on a group round each member.
@MainActor extension ListRowSeparatorModifier: ContentRewrapping {
    /// A copy of it round `view`, a member of the group it is written on.
    package func rewrapping<V: View>(_ view: V) -> any View {
        ListRowSeparatorModifier<V>(content: view, visibility: visibility, edges: edges)
    }

    package var wrappedContent: Content { content }

    /// Its content is laid out in its own context (``SingleContentWrapper/wrappedContentContext(_:)``).
    package func wrappedContentContext(_ context: RenderContext) -> RenderContext? { context }
}

// MARK: - Seeing Through the Wrapper (alignment guides)

/// Answers for the guides its content sets, which it draws unchanged at its own
/// identity — the separator guides above all: Apple's documented row writes
/// `.listRowSeparatorLeading` on a view INSIDE the one this modifier is
/// written on, and a wrapper that does not say it can hold a guide hides every
/// guide below it.
@MainActor extension ListRowSeparatorModifier {
    /// Its content's answer: it draws its content unchanged, so a guide inside
    /// is its own.
    package static var _providesAlignmentGuide: Bool { Content._providesAlignmentGuide }
}

@MainActor extension ListRowSeparatorModifier: GuideReaching {
    /// Its content's reach, as it reports its content's guides.
    package static func mayReportGuide(_ kind: GuideKind) -> Bool { TUIFoundation.mayReportGuide(kind, Content.self) }
}

@MainActor extension ListRowSeparatorModifier: AlignmentGuideQuerying {
    package func explicitGuide(_ query: AlignmentGuideQuery, in dimensions: ViewDimensions, context: RenderContext) -> Double? {
        TUIFoundation.explicitGuide(of: content, query, in: dimensions, context: context)
    }
}

// MARK: - Removal Transitions

/// Draws its content unchanged, at its own identity, so a removal transition
/// written inside it plays — see `DrawsContentUnchanged`.
@MainActor extension ListRowSeparatorModifier: DrawsContentUnchanged {}

/// Hands the members of a group it is written on to the container round it,
/// each inside a copy of it (``ContentRewrapping``).
@MainActor extension ListRowSeparatorModifier: ChildViewProvider where Content: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``ContentRewrapping`` wrapper.
@MainActor extension ListRowSeparatorModifier: GridRowProviding where Content: GridRowProviding {}
