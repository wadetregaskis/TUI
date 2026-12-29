//  🖥️ TUI — A Terminal UI framework for Swift
//  GuideReach.swift
//
//  Which kinds of guide can leave a view, asked of its type: what lets a
//  container skip a child whose guides are all kept inside a stack of several
//  views (decisions A-GUIDE-2), or are all of a kind it is not asking about.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

// MARK: - The kinds

/// The kinds of guide a view's type answers for, by how far each can travel
/// out of it.
package enum GuideKind {
    /// An edge or the centre of its axis (`.leading`, `.center`, `.top`, …),
    /// which a stack of several views places them by and keeps.
    case edgeOrCentre
    /// `.firstTextBaseline` or `.lastTextBaseline`, which leave any stack.
    case textBaseline
    /// Any other guide — an app's own, or a list row's separator guides —
    /// which leaves any stack, as a text baseline does.
    case custom
}

extension AlignmentGuideQuery {
    /// The kind of guide asked about.
    var kind: GuideKind {
        switch self {
        case .horizontal(let guide):
            return guide.isEdgeOrCentre ? .edgeOrCentre : .custom
        case .vertical(let guide):
            if guide.isEdgeOrCentre { return .edgeOrCentre }
            return guide == .firstTextBaseline || guide == .lastTextBaseline ? .textBaseline : .custom
        }
    }
}

// MARK: - The question

extension GuideKind {
    // Decisions B19 (an app's own view answers with its body) and A-GUIDE-2 (a
    // stack of several views reports no edge or centre guide).
    /// Whether a view of `type` may report a guide of this kind out of itself, from
    /// its type alone — whether ``AlignmentGuideQuery/explicitValue(of:in:context:)`` can answer
    /// one.
    ///
    /// ``View/_providesAlignmentGuide`` says whether a view may report any guide,
    /// and a view of the app's own answers with its body. But the witness cannot
    /// tell the kinds apart:
    ///
    /// - A stack of several views reports no edge or centre guide, so a guide set
    ///   on a view inside one can only leave as a baseline or a custom guide. The
    ///   witness said "may" for every row type holding a guide anywhere, and a
    ///   lazy stack, aligning its rows on an edge or the centre, gave up its
    ///   window and built and measured every row on every walk (`struct Row:
    ///   View { var body: some View { HStack(alignment: .top) {
    ///   mark.alignmentGuide(.top) { _ in 0 }; Text(…) } } }`: 18,011 body
    ///   evaluations for 3,000 rows, where 71 draw ten), and an eager stack
    ///   evaluated such a view's body to ask it for a guide it could not have
    ///   (found in review).
    /// - A button reports its text baselines and nothing else, so a row holding
    ///   one, asked for a custom guide — every `List` asks each row for its
    ///   separator guides — need not be built to find none.
    ///
    /// A text baseline is answered by the witness alone: every view that may
    /// report a guide may report one. `true` wherever the type does not say
    /// otherwise — `false` skips a question whose answer was `nil` anyway, so a
    /// `true` too many costs only that question. Kept per type and kind
    /// (``BodyWitnessMemo``), as the witness is.
    @MainActor
    package func mayBeReported<V: View>(by type: V.Type) -> Bool {
        guard V._providesAlignmentGuide else { return false }
        switch self {
        case .textBaseline:
            return true
        case .edgeOrCentre:
            return unsafe BodyWitnessMemo.answer(in: BodyWitnessMemo.edgeOrCentreGuide, for: type) {
                Self.edgeOrCentre.reach(of: type)
            }
        case .custom:
            return unsafe BodyWitnessMemo.answer(in: BodyWitnessMemo.customGuide, for: type) {
                Self.custom.reach(of: type)
            }
        }
    }

    /// ``GuideKind/mayBeReported(by:)`` worked out, past the witness — as
    /// ``AlignmentGuideQuery/explicitValue(of:in:context:)`` asks: a type that says so itself, any
    /// other that answers the query itself as "may", a wrapper that keeps its
    /// content's geometry by its content, a view of the app's own by its body.
    @MainActor
    fileprivate func reach<V: View>(of type: V.Type) -> Bool {
        if let reach = type as? any GuideReaching.Type { return reach.mayReportGuide(self) }
        if type is any AlignmentGuideQuerying.Type || type is any AlignmentGuideProviding.Type { return true }
        if let wrapper = type as? any SingleContentWrapper.Type, wrapper.keepsWrappedGeometry {
            return reach(ofContentOf: wrapper)
        }
        guard V.Body.self != Never.self, !(type is any Renderable.Type) else { return true }
        return mayBeReported(by: V.Body.self)
    }
}

extension SingleContentWrapper {
    /// `keepsContentGeometry(_:)` of a wrapper type held as an existential.
    fileprivate static var keepsWrappedGeometry: Bool {
        keepsContentGeometry(self)
    }
}

extension GuideKind {
    /// ``GuideKind/mayBeReported(by:)`` of a wrapper's content, the existential opened.
    @MainActor
    fileprivate func reach<W: SingleContentWrapper>(ofContentOf _: W.Type) -> Bool {
        mayBeReported(by: W.WrappedContent.self)
    }

    /// Whether a view of `Content`'s type, as a stack's whole content, lets the
    /// stack report a guide of this kind: any of its views' text baselines and
    /// custom guides, and an edge or centre guide only out of content that is
    /// statically one view (``AlignmentGuideQuery/staysInside(contentOf:)``).
    @MainActor
    func mayBeReported<Content: View>(byStackContent _: Content.Type) -> Bool {
        if self == .edgeOrCentre, staticViewListCount(Content.self) != 1 { return false }
        return mayBeReported(by: Content.self)
    }
}

extension ChildView {
    /// Whether this child may have an explicit value for `query`'s guide:
    /// its witness, and past a text baseline its type's reach
    /// (``GuideKind/mayBeReported(by:)``).
    func mayHaveExplicitGuide(_ query: AlignmentGuideQuery) -> Bool {
        guard providesAlignmentGuide else { return false }
        let kind = query.kind
        guard kind != .textBaseline else { return true }
        func reach<V: View>(_: V) -> Bool { kind.mayBeReported(by: V.self) }
        return reach(wrappedView)
    }
}

// MARK: - The types that say

/// A view type that answers ``GuideKind/mayBeReported(by:)`` itself: one that answers
/// the guide query itself (``AlignmentGuideQuerying``), so the generic reading
/// of a wrapper or a body does not describe it, or one that is several views
/// to the stack laying it out.
@MainActor
package protocol GuideReaching {
    /// Whether a view of this type may report a guide of `kind`.
    static func mayReportGuide(_ kind: GuideKind) -> Bool
}

@MainActor extension _VStackCore: GuideReaching {
    package static func mayReportGuide(_ kind: GuideKind) -> Bool {
        kind.mayBeReported(byStackContent: Content.self)
    }
}

@MainActor extension _HStackCore: GuideReaching {
    package static func mayReportGuide(_ kind: GuideKind) -> Bool {
        kind.mayBeReported(byStackContent: Content.self)
    }
}

@MainActor extension _LayoutCore: GuideReaching {
    /// A layout of its own guides may report any; a stack layout of the
    /// framework's reports its one view's; any other layout's default merges
    /// only its subviews' baselines and custom guides.
    package static func mayReportGuide(_ kind: GuideKind) -> Bool {
        if L._definesExplicitAlignment || L.self is any ExplicitAlignmentForwarding.Type { return true }
        if kind == .edgeOrCentre, !(L.self is any PassesEveryGuideOfOneView.Type) { return false }
        return kind.mayBeReported(byStackContent: Content.self)
    }
}

@MainActor extension ModifiedView: GuideReaching {
    package static func mayReportGuide(_ kind: GuideKind) -> Bool { kind.mayBeReported(by: Content.self) }
}

@MainActor extension ConditionalView: GuideReaching {
    package static func mayReportGuide(_ kind: GuideKind) -> Bool {
        kind.mayBeReported(by: TrueContent.self) || kind.mayBeReported(by: FalseContent.self)
    }
}

extension Optional: GuideReaching where Wrapped: View {
    package static func mayReportGuide(_ kind: GuideKind) -> Bool { kind.mayBeReported(by: Wrapped.self) }
}

/// A tuple is several views to the stack laying it out, which asks each: any
/// of them may report what the tuple may.
@MainActor extension TupleView: GuideReaching {
    package static func mayReportGuide(_ kind: GuideKind) -> Bool {
        var found = false
        func ask<T: View>(_: T.Type) {
            if !found, kind.mayBeReported(by: T.self) { found = true }
        }
        repeat ask((each V).self)
        return found
    }
}

/// A loop is its rows to the stack laying it out, which asks each.
@MainActor extension ForEach: GuideReaching where Content: View {
    package static func mayReportGuide(_ kind: GuideKind) -> Bool { kind.mayBeReported(by: Content.self) }
}

@MainActor extension FlexibleFrameView: GuideReaching {
    package static func mayReportGuide(_ kind: GuideKind) -> Bool { kind.mayBeReported(by: Content.self) }
}

@MainActor extension OffsetView: GuideReaching {
    package static func mayReportGuide(_ kind: GuideKind) -> Bool { kind.mayBeReported(by: Content.self) }
}

@MainActor extension PositionView: GuideReaching {
    package static func mayReportGuide(_ kind: GuideKind) -> Bool { kind.mayBeReported(by: Content.self) }
}

@MainActor extension _BorderRings: GuideReaching {
    package static func mayReportGuide(_ kind: GuideKind) -> Bool { kind.mayBeReported(by: Bordered.self) }
}

@MainActor extension _MemoizedRow: GuideReaching {
    package static func mayReportGuide(_ kind: GuideKind) -> Bool { kind.mayBeReported(by: Content.self) }
}

@MainActor extension _ContentShapeView: GuideReaching {
    package static func mayReportGuide(_ kind: GuideKind) -> Bool { kind.mayBeReported(by: Content.self) }
}

@MainActor extension OverlayModifier: GuideReaching {
    package static func mayReportGuide(_ kind: GuideKind) -> Bool { kind.mayBeReported(by: Base.self) }
}

@MainActor extension BackgroundLayerModifier: GuideReaching {
    package static func mayReportGuide(_ kind: GuideKind) -> Bool { kind.mayBeReported(by: Base.self) }
}
