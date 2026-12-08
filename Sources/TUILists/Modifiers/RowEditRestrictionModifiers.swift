//  🖥️ TUI — A Terminal UI framework for Swift
//  RowEditRestrictionModifiers.swift
//
//  Rows that refuse to be deleted, moved, or selected.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUIView

// MARK: - Modifiers

extension View {
    /// Prevents this row from being deleted.
    ///
    /// Write it inside a `ForEach` whose content the `List` can delete — one
    /// with an `onDelete` action, or `editActions` naming `.delete`. The row
    /// still draws, still selects and still takes the focus; Delete and
    /// Backspace simply do nothing on it, and fall through to whatever else
    /// wants them, exactly as they do in a list that is not deletable at all.
    ///
    /// ```swift
    /// ForEach(files) { file in
    ///     Text(file.name)
    ///         .deleteDisabled(file.isReadOnly)
    /// }
    /// .onDelete { files.remove(atOffsets: $0) }
    /// ```
    ///
    /// - Parameter isDisabled: Whether to refuse deletion.
    /// - Returns: A row that refuses to be deleted.
    nonisolated public func deleteDisabled(_ isDisabled: Bool = true) -> some View {
        _RowEditRestrictionView(content: self, restriction: .delete, isDisabled: isDisabled)
    }

    /// Prevents this row from being moved.
    ///
    /// Write it inside a reorderable `ForEach`. A drag on the row does not pick
    /// it up — no gesture starts, so there is no floating preview and nothing
    /// to release — and a keyboard row-move leaves it where it is. Other rows
    /// still move freely, INCLUDING past this one: `moveDisabled` says this row
    /// does not travel, not that its position is fixed, which is SwiftUI's
    /// meaning too.
    ///
    /// - Parameter isDisabled: Whether to refuse moving.
    /// - Returns: A row that refuses to be moved.
    nonisolated public func moveDisabled(_ isDisabled: Bool = true) -> some View {
        _RowEditRestrictionView(content: self, restriction: .move, isDisabled: isDisabled)
    }
}

/// Reports one refusal to the enclosing `List` as the row renders.
///
/// - Important: Framework infrastructure. Created by ``View/deleteDisabled(_:)``
///   and ``View/moveDisabled(_:)``.
nonisolated struct _RowEditRestrictionView<Content: View>: View {
    /// Which edit is being refused.
    enum Restriction {
        case delete
        case move
    }

    let content: Content
    let restriction: Restriction
    let isDisabled: Bool

    @MainActor var body: Never {
        fatalError("_RowEditRestrictionView renders via Renderable")
    }
}

@MainActor extension _RowEditRestrictionView: Renderable {
    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        report(context)
        return TUIView.renderToBuffer(content, context: context)
    }

    /// Tells the list this row refuses the edit — and declares a render side
    /// effect while doing it.
    ///
    /// Both only when actually disabled, and that asymmetry is the whole
    /// performance story. A row's buffer can be served from the value memo
    /// without re-rendering, and a memoized row never reaches this code, so a
    /// refusal that did not opt out of caching would be reported on the frame
    /// it appeared and forgotten on every frame after — the row would quietly
    /// become deletable again. Declaring the side effect keeps a refusing row
    /// out of the memo, so it re-renders and re-reports every frame.
    ///
    /// A row that refuses NOTHING says nothing and pays nothing: it reports no
    /// restriction, declares no side effect, and memoizes exactly as it did
    /// before this modifier existed. Since `deleteDisabled(false)` is what most
    /// rows in a list carrying the modifier evaluate to, that is the case worth
    /// keeping free.
    private func report(_ context: RenderContext) {
        guard isDisabled, let restrictions = context.environment.listRowEditRestrictions,
            restrictions.takesRefusals(measuring: context.isMeasuring),
            let row = restrictions.currentRowIndex
        else { return }
        context.environment.volatileReadTracker?.recordRenderSideEffect()
        switch restriction {
        case .delete: restrictions.disableDelete(row: row)
        case .move: restrictions.disableMove(row: row)
        }
    }
}

@MainActor extension _RowEditRestrictionView: Layoutable {
    /// Measures as its content: the report is the whole of this view's effect,
    /// and it contributes no geometry.
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: context)
    }
}

// MARK: - Seeing Through the Wrapper (the READ direction)

// Probe: Tools/SwiftUIProbes/Modified groups (GROUP-WRAPPERS)/.
/// Names its content so a container asking for a z-index or an alignment guide
/// can look through this wrapper instead of stopping at it. It also hands on
/// the members of a group it is written on, each inside a copy of it, as
/// SwiftUI puts a modifier written on a group round each member.
@MainActor extension _RowEditRestrictionView: ContentRewrapping {
    /// A copy of it round `view`, a member of the group it is written on.
    func rewrapping<V: View>(_ view: V) -> any View {
        // The restriction is a type nested in the generic view, so each
        // content type has its own: spelled again for `V`'s.
        let restriction: _RowEditRestrictionView<V>.Restriction =
            switch restriction {
            case .delete: .delete
            case .move: .move
            }
        return _RowEditRestrictionView<V>(content: view, restriction: restriction, isDisabled: isDisabled)
    }

    var wrappedContent: Content { content }

    /// Its content is laid out in its own context (``SingleContentWrapper/wrappedContentContext(_:)``).
    func wrappedContentContext(_ context: RenderContext) -> RenderContext? { context }
}

// MARK: - Removal Transitions

/// Draws its content unchanged, at its own identity, so a removal transition
/// written inside it plays — see `DrawsContentUnchanged`.
@MainActor extension _RowEditRestrictionView: DrawsContentUnchanged {}

/// Hands the members of a group it is written on to the container round it,
/// each inside a copy of it (``ContentRewrapping``).
@MainActor extension _RowEditRestrictionView: ChildViewProvider where Content: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``ContentRewrapping`` wrapper.
@MainActor extension _RowEditRestrictionView: GridRowProviding where Content: GridRowProviding {}
