//  🖥️ TUI — A Terminal UI framework for Swift
//  PresentationSizing.swift
//
//  How big a sheet is: the size its content is proposed, and how the sheet
//  follows its content — SwiftUI's `PresentationSizing`, in cells.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUIView

// MARK: - The protocol

/// How big a sheet is: the size its content is offered, and how the sheet
/// follows its content as that changes size.
///
/// A sheet's content is proposed the size its sizing returns, and the sheet
/// adopts it: its outermost box — a ``Dialog``, ``Panel``, ``Card`` or
/// `.border()` — takes the proposed width and height, enclosing what its
/// content leaves as empty interior, as it takes a detent's height
/// (``View/presentationDetents(_:)``). An axis proposed `nil` is fitted: the
/// sheet is as big as its content there. Boxes stacked in a ``VStack`` or
/// side by side in an ``HStack`` share the proposal, as flexible views share a
/// stack, and boxes in a ``ScrollView`` are their content's size along the
/// axes it scrolls, as it offers its content as much as it wants there, and
/// take the sheet's size across them (a vertical scroll view's boxes span the
/// sheet's width). Anywhere else — a
/// ``ZStack``, a ``Grid``, a lazy stack or lazy grid outside a scroll view —
/// each box takes the whole proposal. Content with no box is offered the
/// proposal; a detented sheet of it is laid on blank cells of its detent's
/// height, so it is as tall as the detent.
///
/// You will rarely need a sizing of your own. The built-in sizings
/// ``PresentationSizing/form``, ``PresentationSizing/page`` and
/// ``PresentationSizing/fitted`` adapt to the terminal's size, and
/// ``PresentationSizing/sticky(horizontal:vertical:)`` and
/// ``PresentationSizing/fitted(horizontal:vertical:)`` adjust any of them, so
/// try those first. A sizing of your own proposes a size in cells:
///
/// ```swift
/// struct SquareSizing: PresentationSizing {
///     func proposedSize(
///         for root: PresentationSizingRoot, context: PresentationSizingContext
///     ) -> ProposedViewSize {
///         .init(width: 40, height: 20)
///     }
/// }
/// ```
public protocol PresentationSizing {
    /// The size to propose to the presentation's content.
    ///
    /// - Parameters:
    ///   - root: The presentation's content, to measure.
    ///   - context: What the presentation is shown in.
    /// - Returns: The proposal, in cells; `nil` on an axis fits the content.
    func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize
}

/// Stands in for a presentation's content, so that a sizing can measure it.
public struct PresentationSizingRoot {
    /// Measures the presentation's content.
    let measure: (ProposedViewSize) -> ViewSize

    /// Measures the content at a proposed size.
    ///
    /// - Parameter proposal: The size proposed, in cells.
    /// - Returns: The size of the presentation's content view given
    ///   `proposal` — a ``ViewSize``, as ``LayoutSubview`` answers, in cells
    ///   and saying whether the content fills an axis.
    public func sizeThatFits(_ proposal: ProposedViewSize) -> ViewSize {
        measure(proposal)
    }
}

/// What a sizing is told about the presentation it sizes.
///
/// It has no public members, as SwiftUI's has none; the built-in sizings read
/// from it the space the presentation is shown in.
public struct PresentationSizingContext {
    /// The area the presentation is shown in: the terminal's width by the
    /// content area's height.
    let area: CellSize
}

// MARK: - The system sizings

// Measured on macOS 15.8: `.automatic` resolves to `.form.fitted(horizontal: false, vertical: true)`
// (a filling sheet 470 points wide by its content's height).
/// The sizing a sheet has unless it asks for another: as big as its content.
///
/// > Note: **Differs from SwiftUI** — SwiftUI on macOS resolves `.automatic`
/// > to a fixed-width form sheet fitted vertically; a TUI sheet fits its
/// > content on both axes by default so terminal sheets do not claim empty
/// > width unless asked (see <doc:DifferencesFromSwiftUI>). Pass `.form` or
/// > `.page` via ``View/presentationSizing(_:)`` for fixed proportions.
public struct AutomaticPresentationSizing: PresentationSizing {
    /// Proposes ``ProposedViewSize/unspecified`` so the sheet fits its content on both axes.
    public func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize {
        .unspecified
    }
}

/// A sizing that makes the sheet its content's ideal size.
public struct FittedPresentationSizing: PresentationSizing {
    /// Proposes ``ProposedViewSize/unspecified`` so the sheet takes its content's ideal size.
    public func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize {
        .unspecified
    }
}

// Approximates the 470-by-400-point sheet measured on macOS 15.8 for `.form`.
/// A sizing that suits forms, a little narrower than `.page`: 64 columns by
/// 25 rows, or the terminal's own width or the content area's height where
/// they are less.
public struct FormPresentationSizing: PresentationSizing {
    /// The columns a form sheet is proposed.
    static let width = 64

    /// The rows a form sheet is proposed.
    static let height = 25

    /// Proposes up to 64 columns by 25 rows, clamped to `context.area`.
    public func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize {
        ProposedViewSize(width: min(Self.width, context.area.width), height: min(Self.height, context.area.height))
    }
}

/// A sizing for reading or writing, about as wide as a page of paper: 96
/// columns, or the terminal's width where it is less, by the content area's
/// height.
public struct PagePresentationSizing: PresentationSizing {
    /// The columns a page sheet is proposed.
    static let width = 96

    /// Proposes up to 96 columns (clamped to `context.area.width`) by the full height of `context.area`.
    public func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize {
        ProposedViewSize(width: min(Self.width, context.area.width), height: context.area.height)
    }
}

extension PresentationSizing where Self == AutomaticPresentationSizing {
    /// The sizing a sheet has unless it asks for another: it fits its content.
    public static var automatic: AutomaticPresentationSizing { AutomaticPresentationSizing() }
}

extension PresentationSizing where Self == FittedPresentationSizing {
    /// The sheet is its content's ideal size.
    public static var fitted: FittedPresentationSizing { FittedPresentationSizing() }
}

extension PresentationSizing where Self == FormPresentationSizing {
    /// A size that suits forms, a little narrower than `.page`.
    public static var form: FormPresentationSizing { FormPresentationSizing() }
}

extension PresentationSizing where Self == PagePresentationSizing {
    /// A size for reading or writing, about as wide as a page of paper.
    public static var page: PagePresentationSizing { PagePresentationSizing() }
}

/// The default sizing of TUI's file panels (`fileImporter`, `fileExporter`,
/// `fileMover`): up to 128 columns by the content area's height, so Columns
/// mode fits three folder columns alongside the preview pane on wide terminals
/// while shrinking cleanly to the available sheet area on narrower ones.
package struct FilePanelPresentationSizing: PresentationSizing {
    static let width = 128

    package init() {}

    package func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize {
        ProposedViewSize(width: min(Self.width, context.area.width), height: context.area.height)
    }
}

extension PresentationSizing where Self == FilePanelPresentationSizing {
    package static var filePanel: FilePanelPresentationSizing { FilePanelPresentationSizing() }
}

// MARK: - Fitted and sticky

/// What a sizing says about which axes keep their largest size.
protocol _StickyPresentationSizing {
    var stickyAxes: (horizontal: Bool, vertical: Bool) { get }
}

/// The sizing `fitted(horizontal:vertical:)` returns.
struct _FittingPresentationSizing<Base: PresentationSizing>: PresentationSizing, _StickyPresentationSizing {
    let base: Base
    let horizontal: Bool
    let vertical: Bool

    func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize {
        let proposal = base.proposedSize(for: root, context: context)
        return ProposedViewSize(width: horizontal ? nil : proposal.width, height: vertical ? nil : proposal.height)
    }

    var stickyAxes: (horizontal: Bool, vertical: Bool) {
        (base as? any _StickyPresentationSizing)?.stickyAxes ?? (horizontal: false, vertical: false)
    }
}

/// The sizing `sticky(horizontal:vertical:)` returns.
struct _KeepingPresentationSizing<Base: PresentationSizing>: PresentationSizing, _StickyPresentationSizing {
    let base: Base
    let horizontal: Bool
    let vertical: Bool

    func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize {
        base.proposedSize(for: root, context: context)
    }

    var stickyAxes: (horizontal: Bool, vertical: Bool) {
        let inner = (base as? any _StickyPresentationSizing)?.stickyAxes ?? (horizontal: false, vertical: false)
        return (inner.horizontal || horizontal, inner.vertical || vertical)
    }
}

extension PresentationSizing {
    /// Makes the presentation fit its content along the axes you choose: there
    /// it is as big as its content, whatever this sizing proposes.
    ///
    /// - Parameters:
    ///   - horizontal: Whether to fit the content's width.
    ///   - vertical: Whether to fit the content's height.
    /// - Returns: This sizing, fitting its content along those axes.
    public func fitted(horizontal: Bool, vertical: Bool) -> some PresentationSizing {
        _FittingPresentationSizing(base: self, horizontal: horizontal, vertical: vertical)
    }

    /// Makes the presentation grow but never shrink along the axes you choose.
    ///
    /// The presentation keeps the largest size it has had along a sticky
    /// axis for as long as it is presented; presented again, it starts
    /// over.
    ///
    /// ```swift
    /// ContentView()
    ///     .sheet(isPresented: $presentSheet) {
    ///         MyDynamicSheetContent()
    ///             .presentationSizing(.form.sticky(horizontal: false, vertical: true))
    ///     }
    /// ```
    ///
    /// - Parameters:
    ///   - horizontal: Whether to keep the widest the presentation has been.
    ///   - vertical: Whether to keep the tallest the presentation has been.
    /// - Returns: This sizing, holding on to its largest size along those
    ///   axes.
    public func sticky(horizontal: Bool = false, vertical: Bool = false) -> some PresentationSizing {
        _KeepingPresentationSizing(base: self, horizontal: horizontal, vertical: vertical)
    }
}

// MARK: - Saying it

/// Content that names how big its presentation is.
@MainActor
protocol PresentationSizingProviding {
    var sizing: any PresentationSizing { get }
}

/// The wrapper ``View/presentationSizing(_:)`` produces. Renders and measures
/// as its content; carrying the sizing is its whole job, read by the presenter
/// before the content renders — see ``PresentationTraits/outermost(_:of:)``.
nonisolated struct _PresentationSizingView<Content: View>: View, PresentationSizingProviding {
    let content: Content
    let sizing: any PresentationSizing

    @MainActor var body: Never {
        fatalError("_PresentationSizingView renders via Renderable")
    }
}

@MainActor extension _PresentationSizingView: Renderable {
    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        TUIView.renderToBuffer(content, context: context)
    }
}

@MainActor extension _PresentationSizingView: Layoutable {
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: context)
    }
}

@MainActor extension _PresentationSizingView: PresentationTraitWrapper {
    var presentationTraitContent: any View { content }
}

@MainActor extension _PresentationSizingView: ContentRewrapping {
    /// A copy of it round `view`, a member of the group it is written on.
    func rewrapping<V: View>(_ view: V) -> any View {
        _PresentationSizingView<V>(content: view, sizing: sizing)
    }

    var wrappedContent: Content { content }

    /// Its content is laid out in its own context (``SingleContentWrapper/wrappedContentContext(_:)``).
    func wrappedContentContext(_ context: RenderContext) -> RenderContext? { context }
}

@MainActor extension _PresentationSizingView: DrawsContentUnchanged {}

extension View {
    /// Sets how big the presentation this content is in should be.
    ///
    /// Apply it to a sheet's **content**: the content is proposed the size
    /// `sizing` returns, and the sheet adopts it — its outermost box takes the
    /// proposed size, and an axis the sizing fits is as big as the content. The
    /// default is `.automatic`, the sheet fitting its content.
    ///
    /// ```swift
    /// .sheet(isPresented: $presentInfo) {
    ///     FlowerFacts()
    ///         .presentationSizing(.page.fitted(horizontal: false, vertical: true).sticky(vertical: true))
    /// }
    /// ```
    ///
    /// A detent (``View/presentationDetents(_:)``) names the sheet's height
    /// and wins over the sizing's. A full-screen cover is the content area and
    /// takes no sizing.
    ///
    /// - Parameter sizing: How to size the presentation.
    /// - Returns: A view whose presentation takes `sizing`.
    nonisolated public func presentationSizing(_ sizing: some PresentationSizing) -> some View {
        _PresentationSizingView(content: self, sizing: sizing)
    }
}

// MARK: - Resolving it

/// The largest size a sticky sizing has given a sheet while it stays
/// presented, kept in the presenter's state, and emptied when it closes or
/// is presented for another item (`ModalPresentationModifier.startOver(context:)`).
/// A class, changed in place: the sheet draws at the size it records on the
/// frame it records it, so neither growing it nor emptying it on close needs
/// another frame, as a state write would ask for.
@MainActor
final class KeptSheetSize {
    var size: CellSize?
}

/// The size a sheet's sizing gives it, applied to the context it renders in:
/// a proposed width and height become the sheet's available space and the
/// size its box takes (``EnvironmentValues/sheetProposedWidth``,
/// ``EnvironmentValues/sheetDetentHeight``). A sticky axis takes the largest
/// size `kept` has seen and grows it.
///
/// - Parameters:
///   - sizing: The content's sizing.
///   - content: The sheet's content, measured for a fitted, sticky axis.
///   - context: The sheet's context, changed in place.
///   - hasDetent: Whether a detent already named the height, which wins.
///   - kept: The largest size so far, in the presenter's state, for a sticky
///     sizing.
/// - Returns: The height the sheet is capped to, when the sizing proposed one.
@MainActor
func applyPresentationSizing(
    _ sizing: any PresentationSizing, of content: some View, to context: inout RenderContext,
    hasDetent: Bool, kept: KeptSheetSize?
) -> Int? {
    let area = CellSize(width: max(1, context.availableWidth), height: max(1, context.availableHeight))
    let measuring = context
    let root = PresentationSizingRoot { proposal in measureChild(content, proposal: proposal, context: measuring) }
    let proposal = sizing.proposedSize(for: root, context: PresentationSizingContext(area: area))
    var width = proposal.width.map { min(max(1, $0), area.width) }
    var height = proposal.height.map { min(max(1, $0), area.height) }

    let sticky = (sizing as? any _StickyPresentationSizing)?.stickyAxes ?? (horizontal: false, vertical: false)
    if let kept, sticky.horizontal || sticky.vertical {
        // The size the sheet would take now: the proposal where there is one,
        // the content's own where the axis fits it.
        let fitted =
            width == nil || height == nil
            ? root.sizeThatFits(ProposedViewSize(width: width ?? area.width, height: height)) : nil
        let now = CellSize(width: width ?? fitted?.width ?? 0, height: height ?? fitted?.height ?? 0)
        let largest = CellSize(
            width: max(now.width, kept.size?.width ?? 0), height: max(now.height, kept.size?.height ?? 0))
        kept.size = largest
        if sticky.horizontal { width = min(largest.width, area.width) }
        if sticky.vertical { height = min(largest.height, area.height) }
    }

    if let width {
        context.availableWidth = width
        context.environment.sheetProposedWidth = width
    }
    guard let height, !hasDetent else { return nil }
    context.availableHeight = height
    context.environment.sheetDetentHeight = height
    return height
}

/// Hands the members of a group it is written on to the container round it,
/// each inside a copy of it (``ContentRewrapping``).
@MainActor extension _PresentationSizingView: ChildViewProvider where Content: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``ContentRewrapping`` wrapper.
@MainActor extension _PresentationSizingView: GridRowProviding where Content: GridRowProviding {}
