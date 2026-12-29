//  🖥️ TUI — A Terminal UI framework for Swift
//  ConditionalView.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUICore

// MARK: - ConditionalView

/// A view that represents either the true or false branch of a conditional.
///
/// This type is used internally by `ViewBuilder` for if-else statements.
///
/// - Important: This is framework infrastructure. Created automatically by
///   `@ViewBuilder` for `if`/`else` branches. Do not instantiate directly.
nonisolated public enum ConditionalView<TrueContent: View, FalseContent: View>: View {
    /// The true branch was executed.
    case trueContent(TrueContent)

    /// The false branch was executed.
    case falseContent(FalseContent)

    @MainActor public var body: Never {
        fatalError("ConditionalView renders its children directly")
    }

    /// Either branch's answer: the type cannot tell which one a value holds.
    @MainActor public static var _providesAlignmentGuide: Bool {
        TrueContent._providesAlignmentGuide || FalseContent._providesAlignmentGuide
    }

    /// Either branch's answer, as for a guide.
    @MainActor public static var _statesSpacingPreference: Bool {
        TrueContent._statesSpacingPreference || FalseContent._statesSpacingPreference
    }
}

// MARK: - ConditionalView's Value

@MainActor extension ConditionalView: _ValueHashing {
    /// The branch, then its content by its own plan — read by a `switch`,
    /// never from the case's byte, and never the other branch's payload,
    /// which holds whatever the memory held before. `nonisolated`, as every
    /// step is (see `ValueHashPlans`).
    package nonisolated static func _mixValueHash(
        at pointer: UnsafeRawPointer, into hash: inout UInt64, plans: ValueHashPlans
    ) -> Bool {
        switch unsafe pointer.assumingMemoryBound(to: Self.self).pointee {
        case .trueContent(let content):
            hash = HashFold.mix(hash, ValueHashMark.firstBranch)
            return plans.mixValue(content, into: &hash)
        case .falseContent(let content):
            hash = HashFold.mix(hash, ValueHashMark.secondBranch)
            return plans.mixValue(content, into: &hash)
        }
    }
}

// MARK: - ConditionalView Child Flattening

/// A conditional's active branch flattens into the enclosing stack — SwiftUI
/// semantics: `if`/`else` around a `ForEach` (or several views) contributes
/// the branch's CHILDREN to the parent, it does not bundle them into one
/// opaque block. Without this, a `ForEach` under an `if` reached the
/// bare-`ForEach` render path, which is deliberately empty (`ForEach` has no
/// standalone rendering), and the rows silently vanished.
@MainActor extension ConditionalView: ChildViewProvider {
    package func childViews(context: RenderContext) -> [ChildView] {
        switch self {
        case .trueContent(let content):
            resolveChildViews(from: content, context: context)
        case .falseContent(let content):
            resolveChildViews(from: content, context: context)
        }
    }

    /// The branch step `renderToBuffer` applies, made available to the
    /// FLATTENING path — which is the one a stack takes, and which had no way
    /// to tell the branches apart. The labels match that method's exactly, or
    /// an identity built by one would not equal an identity built by the other.
    package var identityBranchLabel: String? {
        switch self {
        case .trueContent: "true"
        case .falseContent: "false"
        }
    }
}

// MARK: - ConditionalView Rendering & Layout

@MainActor extension ConditionalView: Renderable {
    public func renderToBuffer(context: RenderContext) -> FrameBuffer {
        let isTrueBranch: Bool
        switch self {
        case .trueContent: isTrueBranch = true
        case .falseContent: isTrueBranch = false
        }
        let branchContext = context.withBranchIdentity(Self.branchLabel(isTrueBranch))
        // A branch left earlier in this walk loses its state before it draws
        // again: a correction drawing a subtree again with another answer may
        // take it back (``StateStorage/dropLeftBranch(_:)``).
        context.stateStorage?.settleLeftBranch(beforeDrawing: branchContext.identity)
        let buffer: FrameBuffer
        switch self {
        case .trueContent(let content): buffer = TUIView.renderToBuffer(content, context: branchContext)
        case .falseContent(let content): buffer = TUIView.renderToBuffer(content, context: branchContext)
        }

        // A measure records nothing and invalidates NOTHING. Measuring must
        // not mutate persistent state, and a measure that reaches this path
        // does — `_ButtonCore` (and every other `MeasureWalk.measureFixedByRendering`
        // view) measures by rendering, so a plain `Button` inside an `if` ran
        // a full sweep of the state store on every measure of every frame. It
        // was also pure waste: the branch that is about to flip is
        // invalidated by the RENDER, so dropping the inactive branch's state
        // early cannot change what any frame contains.
        guard !context.isMeasuring, let stateStorage = context.stateStorage else { return buffer }

        // Drawn whole, this conditional is what it draws, and an `if` holding it
        // finds what its branch left here (`if a { if c { X.transition(t) } else { Y } }`).
        context.noteDepartureDrawnWhole(
            of: isTrueBranch ? TrueContent.self : FalseContent.self, at: branchContext.identity, by: Self.self)

        // The branch taken is recorded, in one access, and under an animated
        // change it fades in while the branch left goes — at once, or by a
        // transition of its own (`BranchTransition`).
        let (flipped, drawn) = present(buffer, isTrueBranch: isTrueBranch, context: context, storage: stateStorage)

        // Only when the case actually FLIPPED since the last rendered frame is
        // the now-inactive branch invalidated. On a non-flip frame the
        // inactive branch was never rendered (or was already pruned by
        // `endRenderPass` when it last left the tree), so it holds no persisted
        // state and dropping it would find nothing — eliding it, and the
        // branch identity-node alloc it needs, is byte-identical. Only a flip
        // queues the branch, swept with every other branch the walk left
        // (``StateStorage/dropLeftBranch(_:)``): one sweep of the state
        // storage for a frame in which five hundred rows' `if`s change arm,
        // not five hundred.
        //
        // After the branch taken has drawn, not before: it draws under its own
        // branch's identity, and the other's state is no part of it. Inside
        // `keepsStateWhileHidden()` the branch left keeps its state: the flip
        // is still recorded, and the state is left for the retained subtree
        // to keep.
        //
        // The branch's identity itself too: the view the branch held draws
        // at it, and a composite's `@State` is kept at its own identity. The
        // prune at the pass's end took that state wherever nothing retains
        // it, but under a container that keeps its subtree's — a lazy stack,
        // a `List`, a `Table` — the view came back with it, where SwiftUI's
        // starts afresh (lane MODALS's probe).
        if flipped {
            let left = context.identity.branch(Self.branchLabel(!isTrueBranch))
            if context.environment.keepsHiddenState {
                stateStorage.noteHiddenBranch(left)
            } else {
                stateStorage.dropLeftBranch(left)
            }
        }
        return drawn
    }
}

@MainActor extension ConditionalView: Layoutable {
    /// Measures whichever branch is present, using the same branch identity
    /// the render pass uses so `@State` resolves identically. The inactive-
    /// branch state invalidation in `renderToBuffer` is a render-time
    /// side-effect and is intentionally not repeated during measurement.
    public func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        switch self {
        case .trueContent(let content):
            return measureChild(content, proposal: proposal, context: context.withBranchIdentity("true"))
        case .falseContent(let content):
            return measureChild(content, proposal: proposal, context: context.withBranchIdentity("false"))
        }
    }
}
