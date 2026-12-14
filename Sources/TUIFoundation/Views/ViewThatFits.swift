//  🖥️ TUI — A Terminal UI framework for Swift
//  ViewThatFits.swift
//
//  Created by LAYERED.work
//  License: MIT

// MARK: - Axis

/// The horizontal or vertical dimension of a layout.
public enum Axis: Int8, CaseIterable, Hashable, Sendable, CustomStringConvertible {
    /// The horizontal dimension.
    case horizontal

    /// The vertical dimension.
    case vertical

    /// The axis's name, `"horizontal"` or `"vertical"`, as SwiftUI spells it.
    public var description: String {
        switch self {
        case .horizontal: "horizontal"
        case .vertical: "vertical"
        }
    }

    /// A set of axes — horizontal, vertical, or both.
    public struct Set: OptionSet, Hashable, Sendable {
        /// The raw bitmask value for this axis set.
        public let rawValue: Int8

        /// Creates an axis set from a raw bitmask value.
        ///
        /// - Parameter rawValue: The bitmask value.
        public init(rawValue: Int8) {
            self.rawValue = rawValue
        }

        /// The horizontal axis.
        public static let horizontal = Self(rawValue: 1 << 0)

        /// The vertical axis.
        public static let vertical = Self(rawValue: 1 << 1)
    }
}

// MARK: - ViewThatFits

/// A view that picks the first of its child views that fits the available
/// space, falling back to the last child when none of them fit.
///
/// `ViewThatFits` lets a layout adapt to the space it is given — most often
/// to switch a row to a column when the terminal is too narrow. List the
/// candidate layouts widest-/largest-first; `ViewThatFits` measures each in
/// turn and renders the first one whose ideal size fits.
///
/// ```swift
/// ViewThatFits {
///     // Preferred: everything on one row.
///     HStack {
///         Text("Name"); Text("Size"); Text("Modified")
///     }
///     // Fallback: stack vertically when the row is too wide.
///     VStack(alignment: .leading) {
///         Text("Name"); Text("Size"); Text("Modified")
///     }
/// }
/// ```
///
/// By default both axes are considered. Pass `in:` to constrain the test to
/// a single axis — for example `ViewThatFits(in: .horizontal)` only checks
/// whether a candidate fits horizontally and ignores its height. The axis that
/// is not tested keeps the real space, as in SwiftUI: under `in: .vertical`
/// each candidate is asked its height at the width it will be drawn at, so a
/// paragraph that wraps past the height yields to the next candidate — a
/// scroll view of it, say.
///
/// Each candidate is asked for its ideal width as SwiftUI asks it, with an
/// unspecified proposal: a row holding a `Spacer` answers with the width of its
/// rigid views, so it fits where they fit and yields to the next candidate where
/// they do not; a bare `Slider` answers with its track's ideal and yields in a
/// space too small for it. A view with no ideal width of its own — a `List`, a
/// `TextEditor`, a linear `ProgressView` — answers none, and fits. On the
/// vertical axis, a candidate whose reported height *tracks* the space it is
/// offered carries no ideal to compare against, so it is accepted there: a view
/// that fills the height it is given cannot overflow it.
///
/// - Important: A `ViewThatFits`'s size depends on the **available width**, not
///   the proposal alone — it reports (and renders) whichever candidate currently
///   fits. It satisfies the flexibility contract (``ViewSize``) — measured and
///   rendered sizes agree *at a given width* — but unlike an ordinary fixed view
///   its size is not constant across widths. It answers the width the caller
///   **proposes**, falling back to the available width when the proposal names
///   none — so a parent that proposes the width it will render at gets the
///   candidate it will draw. A parent that renders it at a width it never
///   proposed can still land on a different candidate and mis-size it; measure
///   and render it at the **same** width. (A
///   panel sized to its widest child then rendering a narrower child at the panel
///   width must clamp the rendered buffer back to the child's natural width
///   rather than re-render it narrower — see `TabView`'s content centring.)
nonisolated public struct ViewThatFits<Content: View>: View {
    /// The axes along which candidate fit is evaluated.
    let axes: Axis.Set

    /// The candidate views, preferred first.
    let content: Content

    /// Creates a view that picks the first child that fits.
    ///
    /// - Parameters:
    ///   - axes: The axes to evaluate fit on (default: both).
    ///   - content: A ``ViewBuilder`` listing the candidate views,
    ///     most-preferred first.
    public init(
        in axes: Axis.Set = [.horizontal, .vertical],
        @ViewBuilder content: () -> Content
    ) {
        self.axes = axes
        self.content = content()
    }

    @MainActor public var body: some View {
        _ViewThatFitsCore(axes: axes, content: content)
    }
}

// MARK: - Equatable Conformance

// Synthesized, so it compares every stored property. Not a hand-written `static func ==`: a public one
// joins the overloads that every `==` in an app's code is checked against (TC3-API-COST).
extension ViewThatFits: Equatable where Content: Equatable {}

// MARK: - Internal Core

/// StateStorage property indices for `_ViewThatFitsCore`, out of the generic
/// struct, which cannot hold static stored properties. The core has an identity
/// of its own, below the `ViewThatFits` and above its candidates, so its slots
/// are `0...`.
private enum ViewThatFitsStateIndex {
    /// Which candidate the core last drew (``DrawnCandidateBox``).
    static let drawnCandidate = 0
}

/// Which candidate a `ViewThatFits` last drew, on a render pass: what tells a
/// frame that draws another. Class-typed so a `StateBox` holds it mutably
/// without a write that would ask for another frame.
private final class DrawnCandidateBox {
    var index: Int?
}

/// Internal view that measures the candidates and renders the chosen one.
private struct _ViewThatFitsCore<Content: View>: View, Renderable, Layoutable {
    let axes: Axis.Set
    let content: Content

    var body: Never {
        fatalError("_ViewThatFitsCore renders via Renderable")
    }

    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        // Ground the proposal into the context before anything below reads it —
        // the same two lines `_ContainerViewCore.sizeThatFits` opens with, and
        // the same two `measureFixedByRendering` (the fallback a NON-Layoutable
        // view would get here) applies for free. Not a formality: this is the
        // one view whose ANSWER SHAPE changes with the extent, so reading the
        // on-screen width while the caller asked about a narrower one answered a
        // different question from the render that follows.
        // `_HStackCore.resolvedLayout` re-measures a column it squeezed at
        // `ProposedViewSize(width: allocated, height: nil)` and leaves
        // `availableWidth` at the whole row's, while `renderChild` DOES narrow
        // it — so a 30-cell row allocating 9 cells here measured the WIDE
        // candidate (18x1) and made 1 the row height, then the render picked the
        // stacked fallback and had its 3 rows clamped to that 1. Two rows
        // vanished with no sign anything was lost.
        var grounded = context
        grounded.availableWidth = proposal.width ?? context.availableWidth
        grounded.availableHeight = proposal.height ?? context.availableHeight
        let candidates = resolveChildViews(from: content, context: grounded)
        guard !candidates.isEmpty else { return ViewSize.fixed(0, 0) }
        let index = chosenIndex(candidates, context: grounded)
        return candidates[index].measure(proposal: proposal, context: grounded)
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        let candidates = resolveChildViews(from: content, context: context)
        guard !candidates.isEmpty else { return FrameBuffer() }
        let index = chosenIndex(candidates, context: context)
        noteDrawnCandidate(index, of: candidates, context: context)
        return candidates[index].render(
            width: context.availableWidth,
            height: context.availableHeight,
            context: context
        )
    }

    /// Returns the index of the first candidate whose ideal size fits the
    /// available space along the configured axes, or the last index when
    /// none fit.
    ///
    /// The space fitted into is whatever `context` names, so the CALLER hands
    /// over a context already grounded in its proposal: `sizeThatFits` grounds
    /// one, and `renderToBuffer` is handed one by `renderChild`. Deliberately
    /// one source of truth rather than two — reading `proposal` here as well
    /// would give the two passes separate rules to drift apart, which is the
    /// shape of the bug `sizeThatFits` describes.
    /// Keeps which candidate this frame draws, and tells the focus manager
    /// where a resize has this view draw another than the last frame did: the
    /// focused control in the one left goes to the same control in this one
    /// (``FocusManager/arrangedTarget(of:)``). Render passes only.
    private func noteDrawnCandidate(_ index: Int, of candidates: [ChildView], context: RenderContext) {
        guard !context.isMeasuring, let storage = context.stateStorage else { return }
        let drawn = storage.storage(
            for: StateStorage.StateKey(identity: context.identity, propertyIndex: ViewThatFitsStateIndex.drawnCandidate),
            default: DrawnCandidateBox()
        ).value
        // The box is at the core's own identity, which nothing else marks
        // active: a `Renderable` is not hydrated, so the pass's prune took it
        // every frame (as `_VStackCore.uniformWindowState(context:)` found).
        storage.markActive(context.identity)
        let last = drawn.index
        drawn.index = index
        guard let last, last != index, last < candidates.count, let focus = context.environment.focusManager,
            focus.passIsResized
        else { return }
        focus.noteArrangementChange(
            from: candidates[last].identity(in: context).path, to: candidates[index].identity(in: context).path)
    }

    private func chosenIndex(_ candidates: [ChildView], context: RenderContext) -> Int {
        // Measure each candidate against effectively-unbounded space so it
        // reports its true ideal size — containers like HStack otherwise
        // cap their reported width at the available width, which would make
        // every candidate appear to fit.
        // Two probes, one cell apart, both far wider than any terminal. The
        // first is the candidate's ideal, as before. The second answers a
        // question the first cannot ask.
        //
        // On a flexible axis a `ViewSize`'s extent is a MINIMUM (the flexibility
        // contract on ``ViewSize``), and the views that distribute their extent
        // report the budget they were handed as that "minimum": `_HStackCore`
        // gives a `Spacer` the surplus and reports the sum, `_ListCore`,
        // `_ProgressViewCore`, `_TextEditorCore` and `_GeometryReaderCore`
        // answer `proposal ?? availableWidth` outright, and a `Table` with a
        // `.ratio(_:)` column reports `Int(Double(contentWidth) * ratio)` — a
        // FRACTION of it. Comparing any of those against the real extent
        // rejected the candidate at every terminal size, so
        // `ViewThatFits { HStack { Text("Name"); Spacer(); Text("Size") };
        // column }` always drew the column, however wide the terminal.
        //
        // A report that MOVES when the budget moves by one cell is the budget's
        // number, not the candidate's: it says nothing about fit, and a view
        // that fills the extent it is offered cannot overflow it, so it fits. A
        // report that is identical at both probes is a real minimum (a bare
        // `Slider`, `TextField` or `NavigationSplitView` answers an unspecified
        // proposal with its own ideal) and is still held to it.
        //
        // Deliberately NOT a magnitude test against the probe extent: the
        // `.ratio` table above reports 300_000 at a 1_000_000 probe and 30_000
        // at `.ratio(0.03)`, so every threshold silently keeps the bug for some
        // greedy view — and the symptom, "the fallback was chosen", looks like a
        // layout decision rather than a defect.
        //
        // The width probes ask under the ideal-width mark
        // (``RenderContext/askingIdealWidth(_:)``), as SwiftUI asks with an
        // unspecified proposal: a row of a `Spacer` between rigid views then
        // reports the rigid views' width rather than the budget, and is held
        // to it — it overflows a terminal too narrow for them and the next
        // candidate is drawn, where it used to win at every width and clip. A
        // view with no ideal width at all (a `List`, a `TextEditor`) reports
        // none, and fits.
        //
        // Only the TESTED axes are probed unbounded. The other keeps the real
        // extent, proposed as well as available, as SwiftUI proposes nil on the
        // tested axes alone (measured: `Tools/SwiftUIProbes/ViewThatFits widths
        // and spacers across the axis (H-62, H-64)/fits.out`, where a candidate
        // under `in: .vertical` in a 30-by-5 frame is asked at 30 by nil).
        // Probed at a million cells wide as well, a paragraph under `in:
        // .vertical` measured one line, "fit" every height, and was drawn
        // wrapped at the real width and cut: the paragraph-or-scroll-view idiom
        // never reached its fallback (hunt 11-20, LAYOUT-1).
        let probeExtent = 1_000_000
        let testsWidth = axes.contains(.horizontal)
        let testsHeight = axes.contains(.vertical)
        var probeContext = testsWidth ? context.askingIdealWidth() : context
        probeContext.availableWidth = testsWidth ? probeExtent : context.availableWidth
        probeContext.availableHeight = testsHeight ? probeExtent : context.availableHeight
        let probe = ProposedViewSize(
            width: testsWidth ? nil : context.availableWidth,
            height: testsHeight ? nil : context.availableHeight)

        for (index, candidate) in candidates.enumerated() {
            let size = candidate.measure(proposal: probe, context: probeContext)
            // Only a candidate that is flexible on a tested axis AND over-reports
            // it can be the case above, so the second probe is never paid for by
            // the rigid candidates that are the common shape.
            let overReportsWidth =
                testsWidth && size.isWidthFlexible && size.width > context.availableWidth
            let overReportsHeight =
                testsHeight && size.isHeightFlexible && size.height > context.availableHeight
            var narrower = size
            if overReportsWidth || overReportsHeight {
                // One cell less on the tested axes only: the untested one keeps
                // the real extent the first probe had.
                var narrowerProbe = probeContext
                if testsWidth { narrowerProbe.availableWidth = probeExtent - 1 }
                if testsHeight { narrowerProbe.availableHeight = probeExtent - 1 }
                narrower = candidate.measure(proposal: probe, context: narrowerProbe)
            }
            let fitsWidth =
                !testsWidth
                || (size.isWidthFlexible && narrower.width != size.width)
                || size.width <= context.availableWidth
            let fitsHeight =
                !testsHeight
                || (size.isHeightFlexible && narrower.height != size.height)
                || size.height <= context.availableHeight
            if fitsWidth && fitsHeight {
                return index
            }
        }
        return candidates.count - 1
    }
}
