//  🖥️ TUI — A Terminal UI framework for Swift
//  ListSeparators.swift
//
//  A list's separators: a rule line between rows (decisions A47).
//  `listRowSeparatorTint(_:edges:)`, `listSectionSeparator(_:edges:)`,
//  `listSectionSeparatorTint(_:edges:)`. `listRowSeparator(_:edges:)` is in
//  `ListRowSeparatorModifier.swift`, the two separator alignment guides in
//  `ListRowSeparatorGuides.swift`, and the statement a row reports in
//  `ListSeparatorPreference.swift`.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUIView

/// The separator preferences written OUTSIDE any list row — on a `List`, or
/// anything above one — which every list below takes as its rows' and its
/// sections' defaults.
///
/// SwiftUI documents the modifiers as a row's or a section's preference; on
/// the list itself (unmeasured there) they mean every row's or every
/// section's here, the way TUI's other row modifiers flow down.
struct ListSeparatorDefaults: Equatable, Sendable {
    var rows = ListSeparatorPreference()
    var sections = ListSeparatorPreference()
}

extension EnvironmentValues {
    private struct ListSeparatorDefaultsKey: EnvironmentKey {
        static let defaultValue = ListSeparatorDefaults()
    }

    /// The separator preferences written above the lists in this subtree.
    var listSeparatorDefaults: ListSeparatorDefaults {
        get { self[ListSeparatorDefaultsKey.self] }
        set { self[ListSeparatorDefaultsKey.self] = newValue }
    }
}

// MARK: - Row tint

extension View {
    /// Colours the rule lines between this row and its neighbours.
    ///
    /// A row has a separator above it and one below, and `edges` picks which
    /// this colours. The tint colours the rule line under the row where one is
    /// drawn (``listRowSeparator(_:edges:)``); the line above a row is the row
    /// before it's, so `.top` tints nothing TUI's styles draw.
    ///
    /// ```swift
    /// List {
    ///     ForEach(tasks) { task in
    ///         Text(task.title)
    ///             .listRowSeparatorTint(task.priorityColor)
    ///     }
    /// }
    /// ```
    ///
    /// Written on a `List` (or above one) rather than on a row, it tints every
    /// row's separator in the lists below.
    ///
    /// - Parameters:
    ///   - color: The separators' colour, or `nil` for the colour the list's
    ///     style gives them.
    ///   - edges: Which of the row's separators, above and below, to colour.
    ///     The default is ``VerticalEdge/Set/all``.
    nonisolated public func listRowSeparatorTint(_ color: Color?, edges: VerticalEdge.Set = .all) -> some View {
        _ListRowSeparatorPreferenceView(content: self, change: .tint(color, edges))
    }
}

/// Reports a row's separator preference to the list the row is in — or,
/// written outside any row, makes it the default of the lists below
/// (``renderReportingSeparator(_:change:sections:context:)``).
nonisolated struct _ListRowSeparatorPreferenceView<Content: View>: View {
    let content: Content
    let change: ListSeparatorChange

    @MainActor var body: Never {
        fatalError("_ListRowSeparatorPreferenceView renders via Renderable")
    }
}

@MainActor extension _ListRowSeparatorPreferenceView: Renderable, Layoutable {
    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        renderReportingSeparator(content, change: change, sections: false, context: context)
    }

    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureReportingSeparator(content, change: change, sections: false, proposal: proposal, context: context)
    }
}

/// Names its content, so a z-index inside is still found.
@MainActor extension _ListRowSeparatorPreferenceView: ContentRewrapping {
    /// A copy of it round `view`, a member of the group it is written on.
    func rewrapping<V: View>(_ view: V) -> any View {
        _ListRowSeparatorPreferenceView<V>(content: view, change: change)
    }

    var wrappedContent: Content { content }
}

/// Answers for the guides its content sets, which it draws unchanged at its own
/// identity — the separator guides above all: Apple's documented row writes
/// `.listRowSeparatorLeading` on a view INSIDE the one the separator modifiers
/// are written on.
@MainActor extension _ListRowSeparatorPreferenceView {
    /// See ``ListRowSeparatorModifier/_providesAlignmentGuide``.
    static var _providesAlignmentGuide: Bool { Content._providesAlignmentGuide }
}

@MainActor extension _ListRowSeparatorPreferenceView: GuideReaching {
    /// Its content's reach, as it reports its content's guides.
    package static func mayReportGuide(_ kind: GuideKind) -> Bool { TUIFoundation.mayReportGuide(kind, Content.self) }
}

@MainActor extension _ListRowSeparatorPreferenceView: AlignmentGuideQuerying {
    func explicitGuide(_ query: AlignmentGuideQuery, in dimensions: ViewDimensions, context: RenderContext) -> Double? {
        TUIFoundation.explicitGuide(of: content, query, in: dimensions, context: context)
    }
}

/// `content` drawn after reporting `change` against the list row rendering now
/// — or, outside any list row, drawn with `change` applied to the defaults the
/// lists below read (``ListSeparatorDefaults``). A section's preference
/// (`sections`) is only ever a default here: inside a list, a `Section` is read
/// by the list's extraction and never drawn through this.
///
/// The report is `_RowEditRestrictionView`'s mechanism — the list stamps which
/// row is rendering on its per-frame collector — and declares a render side
/// effect where losing it could change what the row draws
/// (``ListSeparatorChange/changesRow(over:automaticShows:)``), so a memoised
/// row cannot skip it and lose its preference. A row carrying no separator
/// modifier pays nothing, and neither does one whose modifiers change nothing
/// — the ported `.listRowSeparator(.hidden)` under a list that draws none by
/// default (a rule look; under a hairline look, which shows them, the same row
/// does change something): a side effect stops the row's memo, and every memo around the list, from keeping
/// anything, as `_RowEditRestrictionView` refuses to for a row that refuses
/// nothing. Such a row still reports while it renders: in a row whose other
/// statements DO change something, it is rendered every frame, and the order
/// of its statements is what decides. The default is written through
/// `transformEnvironment`, which notes the write for the render memo: a
/// memoised list below a default that changed must not serve rows it drew
/// under the old one.
@MainActor
func renderReportingSeparator<Content: View>(
    _ content: Content, change: ListSeparatorChange, sections: Bool, context: RenderContext
) -> FrameBuffer {
    if !sections, let reports = context.environment.listRowEditRestrictions, let row = reports.currentRowIndex {
        if !context.isMeasuring {
            let environment = context.environment
            if change.changesRow(
                over: environment.listSeparatorDefaults.rows, automaticShows: environment.listSeparatorsShowByDefault)
            {
                context.environment.volatileReadTracker?.recordRenderSideEffect()
            }
            reports.reportSeparator(row: row, change)
        }
        return TUIView.renderToBuffer(content, context: context)
    }
    return TUIView.renderToBuffer(defaulting(content, change: change, sections: sections), context: context)
}

// HUNT-DEPTH (2026-12-05): measured bare, a list noted its erased rows at depths the drawing did not.
/// `content`'s size, measured as ``renderReportingSeparator(_:change:sections:context:)``
/// draws it: in a list row bare, and outside one under the defaults it
/// writes. Measured bare outside one too, it was measured an environment
/// application shallower than it was drawn, so a list under a separator
/// default noted its erased rows at depths the drawing did not.
@MainActor
func measureReportingSeparator<Content: View>(
    _ content: Content, change: ListSeparatorChange, sections: Bool, proposal: ProposedViewSize,
    context: RenderContext
) -> ViewSize {
    guard sections || context.environment.listRowEditRestrictions?.currentRowIndex == nil else {
        return measureChild(content, proposal: proposal, context: context)
    }
    return measureChild(defaulting(content, change: change, sections: sections), proposal: proposal, context: context)
}

/// `content` with `change` applied to the separator defaults of the lists
/// below it.
@MainActor
private func defaulting<Content: View>(
    _ content: Content, change: ListSeparatorChange, sections: Bool
) -> some View {
    content.transformEnvironment(\.listSeparatorDefaults) { defaults in
        if sections { change.apply(to: &defaults.sections) } else { change.apply(to: &defaults.rows) }
    }
}

// MARK: - Section separators

extension View {
    /// Shows or hides the rule lines at the top and bottom of a list section.
    ///
    /// A section has a separator at each end: the rule line
    /// under the section's header (`.top`), and the one under its last row
    /// (`.bottom`) — where anything follows it.
    ///
    /// ```swift
    /// List {
    ///     ForEach(shelves) { shelf in
    ///         Section(header: Text(shelf.name)) {
    ///             ForEach(shelf.books) { book in
    ///                 Text(book.title)
    ///             }
    ///         }
    ///         .listSectionSeparator(.hidden, edges: .bottom)
    ///     }
    /// }
    /// ```
    ///
    /// Written on a `List` (or above one) rather than on a `Section`, it is
    /// every section's in the lists below.
    ///
    /// - Parameters:
    ///   - visibility: Whether the separators show.
    ///   - edges: Which of the section's separators, top and bottom, this sets.
    ///     The default is ``VerticalEdge/Set/all``.
    nonisolated public func listSectionSeparator(_ visibility: Visibility, edges: VerticalEdge.Set = .all) -> some View {
        _ListSectionSeparatorView(content: self, change: .visibility(visibility, edges))
    }

    /// Colours the rule lines at the top and bottom of a list section.
    ///
    /// A section has a separator at each end — see
    /// ``listSectionSeparator(_:edges:)`` for which lines those are.
    ///
    /// - Parameters:
    ///   - color: The separators' colour, or `nil` for the colour the list's
    ///     style gives them.
    ///   - edges: Which of the section's separators, top and bottom, to colour.
    ///     The default is ``VerticalEdge/Set/all``.
    nonisolated public func listSectionSeparatorTint(_ color: Color?, edges: VerticalEdge.Set = .all) -> some View {
        _ListSectionSeparatorView(content: self, change: .tint(color, edges))
    }
}

/// A `Section` with a separator preference: read by a list as that section,
/// its preference in ``SectionInfo/separator``; anywhere else, its content
/// with the preference the default for the sections of the lists below.
nonisolated struct _ListSectionSeparatorView<Content: View>: View {
    let content: Content
    let change: ListSeparatorChange

    @MainActor var body: Never {
        fatalError("_ListSectionSeparatorView renders via Renderable")
    }
}

@MainActor extension _ListSectionSeparatorView: Renderable, Layoutable {
    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        renderReportingSeparator(content, change: change, sections: true, context: context)
    }

    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureReportingSeparator(content, change: change, sections: true, proposal: proposal, context: context)
    }
}

/// The section it is written on, under whatever modifiers are written between
/// them (`isSectionType(_:)`), with the preference in its list's
/// ``SectionInfo/separator``. Seen as the section it wraps by a list whose rows
/// a `ForEach` of sections makes (`isSectionRowType`), and by the containers
/// that take a section apart, which draw no separators: the preference does
/// not travel that way.
@MainActor extension _ListSectionSeparatorView: SectionWrapping {
    var wrappedSection: Content { content }

    func wrappingParts(_ parts: SectionParts) -> SectionParts { parts }

    func sectionContentRows<RowID: Hashable>(
        of section: any SectionRowExtractor, context: RenderContext
    ) -> SectionContentRows<RowID> {
        section.extractSectionContentRows(context: context)
    }

    func sectionInfo(of section: any SectionRowExtractor, context: RenderContext) -> SectionInfo {
        var info = section.extractSectionInfo(context: context)
        change.apply(to: &info.separator)
        return info
    }
}

/// Hands the members of a group it is written on to the container round it,
/// each inside a copy of it (``ContentRewrapping``).
@MainActor extension _ListRowSeparatorPreferenceView: ChildViewProvider where Content: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``ContentRewrapping`` wrapper.
@MainActor extension _ListRowSeparatorPreferenceView: GridRowProviding where Content: GridRowProviding {}
