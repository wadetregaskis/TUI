//  🖥️ TUI — A Terminal UI framework for Swift
//  _LazyGridSections.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUIView

/// A grid's content: flowed across the tracks as written, or — when a
/// `Section` is among its views — section by section, each a section of its
/// own around a grid of its views, stacked as a pinned ``LazyVStack`` stacks
/// its sections, or laid along a row as a pinned ``LazyHStack`` lays out its
/// own.
///
/// The flat form is the grid as it always was, at this view's identity. The
/// sectioned one is taken apart with the section APIs (``SectionCollection``),
/// so the views outside any section form implicit sections of their own, and
/// is drawn under a step of its own, so a grid that gains or loses its sections
/// does not hand one form's state to the other.
struct _LazyGridSections<Content: View>: View, Renderable, Layoutable, ImageAspectEnding {
    let layout: _LazyGridLayout
    let pinnedViews: PinnedScrollableViews
    let content: Content

    var body: Never {
        fatalError("_LazyGridSections renders via Renderable")
    }

    /// The grid as written: every view flowed across the tracks.
    private var flat: _LayoutCore<_LazyGridLayout, Content> {
        _LayoutCore(layout: layout, content: content)
    }

    /// Where a section's header and footer sit across the grid: where the
    /// grid's alignment puts a view in a cell, from the start of the section.
    private var chromeAlignment: Alignment {
        layout.axis == .vertical
            ? Alignment(horizontal: layout.alignment.horizontal, vertical: .top)
            : Alignment(horizontal: .leading, vertical: layout.alignment.vertical)
    }

    /// The grid section by section.
    @ViewBuilder private var sectioned: some View {
        if layout.axis == .vertical { sectionedColumn } else { sectionedRow }
    }

    /// A vertical grid section by section: each section's header across the
    /// columns, its views flowed under it, its footer across them below.
    private var sectionedColumn: some View {
        Group(sections: content) { [layout, pinnedViews, chromeAlignment] sections in
            _VStackCore(
                alignment: chromeAlignment.horizontal, spacing: layout.spacing, overflow: .window,
                pinnedViews: pinnedViews,
                content: ForEach(sections) { section in
                    Section {
                        _LayoutCore(layout: layout, content: section.content)
                            .frame(maxWidth: .infinity, alignment: chromeAlignment)
                    } header: {
                        section.header.frame(maxWidth: .infinity, alignment: chromeAlignment)
                    } footer: {
                        section.footer.frame(maxWidth: .infinity, alignment: chromeAlignment)
                    }
                })
        }
    }

    /// A horizontal grid section by section: each section's header down the
    /// rows, its views flowed after it, its footer down them after that —
    /// SwiftUI's vertical rule turned on its side.
    private var sectionedRow: some View {
        Group(sections: content) { [layout, pinnedViews, chromeAlignment] sections in
            _HStackCore(
                alignment: chromeAlignment.vertical, spacing: layout.spacing, overflow: .window,
                pinnedViews: pinnedViews,
                content: ForEach(sections) { section in
                    Section {
                        _LayoutCore(layout: layout, content: section.content)
                            .frame(maxHeight: .infinity, alignment: chromeAlignment)
                    } header: {
                        section.header.frame(maxHeight: .infinity, alignment: chromeAlignment)
                    } footer: {
                        section.footer.frame(maxHeight: .infinity, alignment: chromeAlignment)
                    }
                })
        }
    }

    /// Whether a `Section` is among the grid's views — asked of a walk that
    /// keeps sections whole, to be found (`RenderContext.keepsSectionsWhole`).
    ///
    /// The content's type is asked first (``ChildKind/mayBeHandedOver(byView:)``), so a
    /// grid of a `ForEach` of cells — nearly every grid — resolves no child to
    /// learn it has no sections: that walk is a full resolve of every cell,
    /// under a context the layout's own resolve does not share, on every
    /// measure and render.
    private func hasSections(_ context: RenderContext) -> Bool {
        guard ChildKind.section.mayBeHandedOver(byView: content) else { return false }
        return resolveChildViews(from: content, context: context.keepingSectionsWhole()).contains {
            SectionParts.parts(of: $0) != nil
        }
    }

    /// The context the sectioned form is drawn and measured in.
    private func sectionedContext(_ context: RenderContext) -> RenderContext {
        context.withChildIdentity(type: Self.self)
    }

    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        // In a navigation stack's covered root, no cells (A-NAVHIDDEN-1 (b)).
        if context.drawsNoLazyRows() { return .zero }
        guard hasSections(context) else { return measureChild(flat, proposal: proposal, context: context) }
        return measureChild(sectioned, proposal: proposal, context: sectionedContext(context))
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        // In a navigation stack's covered root, no cells, their state kept for
        // the pop (A-NAVHIDDEN-1 (b)).
        if context.drawsNoLazyRows() { return FrameBuffer() }
        guard hasSections(context) else { return TUIView.renderToBuffer(flat, context: context) }
        return TUIView.renderToBuffer(sectioned, context: sectionedContext(context))
    }
}
