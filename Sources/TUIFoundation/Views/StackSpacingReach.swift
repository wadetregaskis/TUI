//  🖥️ TUI — A Terminal UI framework for Swift
//  StackSpacingReach.swift
//
//  Which edges a view's spacing preference can reach, asked of its type: what
//  lets a row skip a child whose preference can only be on edges the row
//  never reads.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

extension View {
    // Found in review of decisions B-BITEMS1-3.
    /// Whether a view of this type may state a spacing preference on its edges along
    /// `axis` — its leading and trailing edges for `.horizontal`, its top and
    /// bottom ones for `.vertical` — from its type alone.
    ///
    /// ``View/_statesSpacingPreference`` says whether a view may state one on any
    /// edge, and a row reads only its children's leading and trailing ones. A
    /// column's leading and trailing edges are every one of its views' but a
    /// spacer's, whose "none" is about the column's own axis
    /// (`edgesFormed(by:along:context:)`), so a column whose only views that state
    /// one are spacers states nothing a row can read. Asked through the witness
    /// alone, a row beside `struct SideBar: View { var body: some View { VStack {
    /// Text("side"); Spacer() } } }` evaluated `SideBar`'s body again and
    /// resolved its column on every walk, to find nothing.
    ///
    /// `true` wherever the type does not say otherwise — `false` skips a walk
    /// that would have found nothing, so a `true` too many costs only that walk.
    /// Kept per type and axis (``BodyWitnessMemo``), as the witness is: a row asks
    /// it of every child whose witness says "may".
    static func mayStateSpacingPreference(along axis: Axis) -> Bool {
        guard Self._statesSpacingPreference else { return false }
        let memo = unsafe axis == .horizontal ? BodyWitnessMemo.spacingAlongHorizontal : BodyWitnessMemo.spacingAlongVertical
        return unsafe BodyWitnessMemo.answer(in: memo, for: self) { spacingReach(along: axis) }
    }
}

extension ChildView {
    /// ``View/mayStateSpacingPreference(along:)`` of a child, its view opened.
    func mayStateSpacing(along axis: Axis) -> Bool {
        func reach<V: View>(_: V) -> Bool { V.mayStateSpacingPreference(along: axis) }
        return reach(wrappedView)
    }
}

extension View {
    /// ``View/mayStateSpacingPreference(along:)`` worked out, past the witness — in the order
    /// `ViewSpacing.stated(ofView:context:)` asks: a type that says itself (a stack by
    /// the edges its views form), a view that is several by any of them, any
    /// other view that states one itself as "may", a wrapper by its content, a
    /// view of the app's own by its body.
    private static func spacingReach(along axis: Axis) -> Bool {
        if let reaching = self as? any SpacingReaching.Type { return reaching.mayStateSpacing(along: axis) }
        if let several = self as? any SpacingMembers.Type {
            return several.anyMemberMayStateSpacing(along: axis, countingSpacers: true)
        }
        if self is any SpacingPreferenceProviding.Type { return true }
        if let wrapper = self as? any SingleContentWrapper.Type { return wrapper.wrappedContentMayStateSpacing(along: axis) }
        guard Body.self != Never.self, !(self is any Renderable.Type) else { return true }
        return Body.mayStateSpacingPreference(along: axis)
    }
}

extension SingleContentWrapper {
    /// ``View/mayStateSpacingPreference(along:)`` of a wrapper's content, the existential
    /// opened.
    fileprivate static func wrappedContentMayStateSpacing(along axis: Axis) -> Bool {
        WrappedContent.mayStateSpacingPreference(along: axis)
    }
}

extension View {
    /// Whether a view of this type, as a member of a stack, may state a spacing
    /// preference on the stack's edges along `axis`: a spacer only where
    /// `countingSpacers` — along the stack's own axis, not across it — and a view
    /// that is several by any of its members.
    static func memberMayStateSpacing(along axis: Axis, countingSpacers: Bool) -> Bool {
        guard Self._statesSpacingPreference else { return false }
        if self == Spacer.self { return countingSpacers }
        if let several = self as? any SpacingMembers.Type {
            return several.anyMemberMayStateSpacing(along: axis, countingSpacers: countingSpacers)
        }
        return mayStateSpacingPreference(along: axis)
    }
}

// MARK: - The types that say

/// A view type that answers ``View/mayStateSpacingPreference(along:)`` itself, where the
/// generic reading — "may" for any view that states a preference itself —
/// says more than it can.
@MainActor
protocol SpacingReaching {
    /// Whether a view of this type may state a preference on its edges along
    /// `axis`.
    static func mayStateSpacing(along axis: Axis) -> Bool
}

@MainActor extension _MemoizedRow: SpacingReaching {
    /// A memoised `ForEach` row's reach is its row's.
    static func mayStateSpacing(along axis: Axis) -> Bool { Content.mayStateSpacingPreference(along: axis) }
}

// MARK: - The stacks

// An eager stack states the edges its views form
// (`edgesFormed(by:along:context:)`): along its own axis its first view's and
// its last one's, a spacer's among them; across, every view's but a spacer's.

@MainActor extension _VStackCore: SpacingReaching {
    static func mayStateSpacing(along axis: Axis) -> Bool {
        Content.memberMayStateSpacing(along: axis, countingSpacers: axis == .vertical)
    }
}

@MainActor extension _HStackCore: SpacingReaching {
    static func mayStateSpacing(along axis: Axis) -> Bool {
        Content.memberMayStateSpacing(along: axis, countingSpacers: axis == .horizontal)
    }
}

// MARK: - The wrappers that move edges

// A frame and a padding state their content's preference with the default
// put back on the edges they move (`StackSpacingPreference.swift`), so either
// can take a preference away and never add one: it may state one along an
// axis only where its content may. Answered "may" for every frame, as a view
// that states one itself, a row asked each framed child on every pass — the
// body of a view of the app's own inside the frame evaluated, its stacks
// resolved — to find the default: `framedcolumns`'s row of two framed
// columns, each a text, a list and a spacer, spent 4.5% of its frame there.

@MainActor extension FlexibleFrameView: SpacingReaching {
    static func mayStateSpacing(along axis: Axis) -> Bool {
        Content.mayStateSpacingPreference(along: axis)
    }
}

@MainActor extension ModifiedView: SpacingReaching where Modifier == PaddingModifier {
    static func mayStateSpacing(along axis: Axis) -> Bool {
        Content.mayStateSpacingPreference(along: axis)
    }
}

/// `.position` states the default all round, whatever its content.
@MainActor extension PositionView: SpacingReaching {
    static func mayStateSpacing(along axis: Axis) -> Bool { false }
}

// MARK: - The views that are several

/// A view that is several to the stack laying it out — a tuple, an `if`, a
/// group, a loop — whose members state their own preferences.
@MainActor
protocol SpacingMembers {
    /// Whether any member may state a preference on the stack's edges along
    /// `axis` (``View/memberMayStateSpacing(along:countingSpacers:)``).
    static func anyMemberMayStateSpacing(along axis: Axis, countingSpacers: Bool) -> Bool
}

@MainActor extension TupleView: SpacingMembers {
    static func anyMemberMayStateSpacing(along axis: Axis, countingSpacers: Bool) -> Bool {
        var found = false
        func ask<T: View>(_: T.Type) {
            if !found, T.memberMayStateSpacing(along: axis, countingSpacers: countingSpacers) { found = true }
        }
        repeat ask((each V).self)
        return found
    }
}

@MainActor extension ConditionalView: SpacingMembers {
    static func anyMemberMayStateSpacing(along axis: Axis, countingSpacers: Bool) -> Bool {
        TrueContent.memberMayStateSpacing(along: axis, countingSpacers: countingSpacers)
            || FalseContent.memberMayStateSpacing(along: axis, countingSpacers: countingSpacers)
    }
}

extension Optional: SpacingMembers where Wrapped: View {
    static func anyMemberMayStateSpacing(along axis: Axis, countingSpacers: Bool) -> Bool {
        Wrapped.memberMayStateSpacing(along: axis, countingSpacers: countingSpacers)
    }
}

extension Group: SpacingMembers where Content: View {
    static func anyMemberMayStateSpacing(along axis: Axis, countingSpacers: Bool) -> Bool {
        Content.memberMayStateSpacing(along: axis, countingSpacers: countingSpacers)
    }
}

@MainActor extension ForEach: SpacingMembers where Content: View {
    static func anyMemberMayStateSpacing(along axis: Axis, countingSpacers: Bool) -> Bool {
        Content.memberMayStateSpacing(along: axis, countingSpacers: countingSpacers)
    }
}
