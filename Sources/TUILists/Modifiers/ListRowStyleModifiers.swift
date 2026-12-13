//  🖥️ TUI — A Terminal UI framework for Swift
//  ListRowStyleModifiers.swift
//
//  The two list-row modifiers that mean something in a grid of cells:
//  insets around a row's content, and a fill behind it.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUIView

// MARK: - listRowInsets

extension View {
    /// Applies inset padding to this list row's content. Matches SwiftUI's
    /// `listRowInsets(_:)`.
    ///
    /// A row's insets are the space between the row's edges and what it draws,
    /// which in a terminal is simply padding — so this is padding, and the
    /// rest of the list (the separator, the selection highlight, a drag's hit
    /// region) still sees a row of the full width.
    ///
    /// ```swift
    /// List {
    ///     ForEach(items) { item in
    ///         Text(item.name)
    ///             .listRowInsets(EdgeInsets(horizontal: 2, vertical: 0))
    ///     }
    /// }
    /// ```
    ///
    /// Written twice on one row, the inner statement replaces the outer one
    /// on the edges both name, as SwiftUI's does: a row's insets are one
    /// setting, not padding stacked on padding.
    ///
    /// - Parameter insets: The insets to apply, or `nil` for the list's own
    ///   defaults (which is what a row without this modifier gets).
    /// - Returns: A row with `insets` around its content.
    nonisolated public func listRowInsets(_ insets: EdgeInsets?) -> some View {
        // `nil` is SwiftUI's "use the default", and the default is what an
        // unmodified row already does — so it is the identity, not zero. It
        // still names every edge, so it replaces an outer statement's insets.
        _ListRowInsetsView(content: self, edges: .all, insets: insets ?? EdgeInsets())
    }

    /// Sets the insets of this list row's content on the given edges. Matches
    /// SwiftUI's `listRowInsets(_:_:)`.
    ///
    /// ```swift
    /// Text(item.name)
    ///     .listRowInsets(.horizontal, 2)
    /// ```
    ///
    /// The edges not named keep the list's default, as they do in SwiftUI; a
    /// list row's default insets here are none, so they are left as they are.
    /// Written twice on one row, the inner statement replaces the outer one on
    /// the edges both name, as SwiftUI's does; an edge only one names keeps
    /// that one's inset.
    ///
    /// - Parameters:
    ///   - edges: The edges to inset. Defaults to all of them.
    ///   - length: The inset, in cells, or `nil` for the list's default.
    /// - Returns: A row with `length` cells of inset on `edges`.
    nonisolated public func listRowInsets(_ edges: Edge.Set = .all, _ length: Int?) -> some View {
        // A `nil` length is the default — none — on the edges named, and still
        // names them, so it replaces an outer statement's insets there.
        let length = length ?? 0
        return _ListRowInsetsView(
            content: self,
            edges: edges,
            insets: EdgeInsets(
                top: edges.contains(.top) ? length : 0,
                leading: edges.contains(.leading) ? length : 0,
                bottom: edges.contains(.bottom) ? length : 0,
                trailing: edges.contains(.trailing) ? length : 0))
    }
}

// Until 2026-11-08 two statements on one row added up.
/// One `listRowInsets` statement: the edges it names and the inset on each.
///
/// A wrapper rather than a plain `padding` call so that a statement inside it
/// can take an edge back: the row's insets are one setting, and of two
/// statements on one row the inner one wins on the edges both name, as
/// SwiftUI's does. So each pads only the
/// edges no statement inside it names (``innerEdges``), and pads nothing at
/// all — the content drawn as it is — when that leaves no inset, as `nil`
/// always did.
nonisolated struct _ListRowInsetsView<Content: View>: View {
    let content: Content
    /// The edges this statement names.
    let edges: Edge.Set
    /// The inset on each edge it names; zero on the rest.
    let insets: EdgeInsets

    @MainActor var body: Never {
        fatalError("_ListRowInsetsView renders via Renderable")
    }
}

/// A `listRowInsets` statement seen from outside, whatever its content's type.
@MainActor
private protocol ListRowInsetsStatement {
    var edges: Edge.Set { get }
    var statementContent: any View { get }
}

extension _ListRowInsetsView: ListRowInsetsStatement {
    var statementContent: any View { content }
}

@MainActor extension _ListRowInsetsView {
    /// The edges the `listRowInsets` statements inside this one name: those
    /// reached through the row's single-content modifiers (a `.foregroundStyle`
    /// between two statements does not hide the inner one). A walk over the
    /// value, which a statement's insets are a pure function of.
    private var innerEdges: Edge.Set {
        var named: Edge.Set = []
        var view: any View = content
        while true {
            if let statement = view as? any ListRowInsetsStatement {
                named.formUnion(statement.edges)
                view = statement.statementContent
            } else if let wrapper = view as? any SingleContentWrapper {
                view = wrapper.wrappedContent
            } else {
                return named
            }
        }
    }

    /// This statement's insets, less every edge a statement inside it names:
    /// that one's inset stands there instead. `nil` where nothing is left.
    private var effectiveInsets: EdgeInsets? {
        let taken = innerEdges
        let insets = EdgeInsets(
            top: taken.contains(.top) ? 0 : self.insets.top,
            leading: taken.contains(.leading) ? 0 : self.insets.leading,
            bottom: taken.contains(.bottom) ? 0 : self.insets.bottom,
            trailing: taken.contains(.trailing) ? 0 : self.insets.trailing)
        return insets == EdgeInsets() ? nil : insets
    }
}

@MainActor extension _ListRowInsetsView: Renderable {
    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        guard let insets = effectiveInsets else { return TUIView.renderToBuffer(content, context: context) }
        return TUIView.renderToBuffer(content.padding(insets), context: context)
    }
}

@MainActor extension _ListRowInsetsView: Layoutable {
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        guard let insets = effectiveInsets else { return measureChild(content, proposal: proposal, context: context) }
        return measureChild(content.padding(insets), proposal: proposal, context: context)
    }
}

// MARK: - listRowBackground

extension View {
    /// Places a view behind this list row. Matches SwiftUI's
    /// `listRowBackground(_:)`.
    ///
    /// The view is offered the row's full width, not just the width the
    /// content happens to occupy, and the row's height.
    ///
    /// The view is drawn inside the row, so it covers the list's selection and
    /// focus highlights: a selected row shows the view, as in SwiftUI. To tint
    /// a row and still see it selected, give a colour instead, as in
    /// `.listRowBackground(Color.red)`, and the list draws its highlights over
    /// the colour.
    ///
    /// In a `Table`, give a cell's view a colour, as in
    /// `.listRowBackground(Color.red)`: the table fills the whole row with it.
    /// A view still draws behind its cell alone.
    ///
    /// - Parameter view: The view to place behind the row, or `nil` for none.
    /// - Returns: A row backed by `view`.
    nonisolated public func listRowBackground<V: View>(_ view: V?) -> some View {
        _ListRowBackgroundView(content: self, background: view)
    }

    /// Fills this list row with a colour.
    ///
    /// SwiftUI writes this as `listRowBackground(Color.red)` because its
    /// `Color` is a `View`; TUI's `Color` is a value (it has to be — a
    /// palette is a table of them, and cells are painted with them, not
    /// composed of them). This overload keeps that call site compiling and
    /// meaning the same thing, the way `background(_:)` already does.
    ///
    /// The colour fills the whole row, from the column of its selection mark
    /// to its far edge, so it reads as a banded row rather than as a highlight
    /// around the text:
    ///
    /// ```swift
    /// List(items, selection: $selection) { item in
    ///     Text(item.name)
    ///         .listRowBackground(item.isOverdue ? Color.red : nil)
    /// }
    /// ```
    ///
    /// The list draws its selection and focus highlights over the colour, so
    /// a selected overdue row looks selected, and turns red again once the
    /// selection moves on. Where the colours of a row's views are nested, the
    /// innermost one wins.
    ///
    /// > Note: **Differs from SwiftUI**: on the Mac, SwiftUI draws a list
    /// > row's colour over its selection, which hides it; TUI draws the
    /// > selection over the colour (see <doc:DifferencesFromSwiftUI>).
    ///
    /// On a `Table` cell's view, the colour fills the cell's whole row, from
    /// its selection mark across every column and the gaps between them, and
    /// a selected or focused row still shows its highlight. Where several
    /// cells of a row give one, the first column's wins.
    ///
    /// - Parameter color: The colour to fill the row with, or `nil` for none.
    /// - Returns: A row filled with `color`.
    nonisolated public func listRowBackground(_ color: Color?) -> some View {
        // Q18 (a), owner, 2026-12-13: the selection is drawn over the colour, in a
        // `List` as in a `Table` (deviations doc, V15).
        _ListRowColorView(content: self, color: color)
    }
}

/// Fills the row's full width with a colour, under its content.
nonisolated struct _ListRowColorView<Content: View>: View {
    let content: Content
    let color: Color?

    @MainActor var body: Never {
        fatalError("_ListRowColorView renders via Renderable")
    }
}

@MainActor extension _ListRowColorView: Renderable {
    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        let foreground = TUIView.renderToBuffer(content, context: context)
        // Resolved against the palette in force, as `.background(_:)`'s colour
        // is: `.listRowBackground(.palette.info)` named a role, which reached
        // the emitter unresolved and trapped there.
        let resolved = color?.resolve(with: context.environment.palette)
        // In a table's cell or a list's row the colour is the ROW's, which the
        // table or the list paints, under its highlights
        // (``ListRowBackgroundReporter``). After the content, so an inner
        // statement reports first and wins, as its fill did.
        if ListRowBackgroundReporter.reportsToRow(resolved, context: context) { return foreground }
        guard let color = resolved, !foreground.isEmpty else { return foreground }
        // The fill spans the ROW — the full width offered, not the width the
        // text happens to take. A fill that stopped at the last character
        // would read as a highlight around the words, which is the opposite of
        // what a row background is.
        let width = max(foreground.width, context.availableWidth)
        var filled = FrameBuffer(
            lines: (0..<foreground.height).map { _ in
                ANSIRenderer.colorize(
                    String.spaces(width), background: color.opaqueSpelling)
            })
        let fill = OpacityRegion.claim(width: width, height: foreground.height, field: color)
        if let fill {
            // A TRANSLUCENT fill is not a backdrop yet, so the content must not be
            // resolved against it here. Resolving now would blend the row's text
            // toward the fill's OPAQUE spelling — the colour the fill is written in,
            // not the colour it will end up being once it has itself resolved
            // against whatever is behind the row. Both claims travel up instead and
            // resolve together: the blend takes a cell's field first, within its own
            // layer, and then its ink against that field, which is exactly this
            // stack of two.
            //
            // The claim is appended AFTER the composite, not before, because
            // `composited(with:at:)` PUNCHES the destination's regions by the
            // overlay's footprint — right for a claim over cells the overlay
            // replaced, and wrong here: the text sits ON the fill and those cells
            // still show it. Punched, a faded row would render opaque under its own
            // words and faded either side of them.
            //
            // Said of the fill alone, cell by cell (§105): the fill the cell shows where
            // the row's content leaves it the field, beneath the content's own field
            // where it states one. One claim over both, a fade inside the row scaled the
            // fill under it, and the fill's alpha scaled a field the content stated. A
            // stated 49 is one the composite FILLS, as it fills a cell that says nothing:
            // read as the content's own, it was on the fill's opaque spelling in a row of
            // the fill at its alpha.
            filled = filled.composited(with: foreground, at: (x: 0, y: 0))
            filled.opacityRegions += foreground.claimingPainterField(
                [fill], fillingStatedTerminalField: true,
                spelled: ANSIRenderer.backgroundCode(for: color.opaqueSpelling))
        } else {
            // An opaque fill IS a backdrop, so the content's own translucency
            // resolves against it here and nowhere else — that is what makes
            // `Text("x").opacity(0.5)` in a red row fade toward the red rather than
            // toward the page.
            filled = filled.compositedResolvingOpacity(
                with: foreground, at: (x: 0, y: 0), palette: context.environment.palette)
        }
        filled.hitTestRegions = foreground.hitTestRegions
        filled.overlays = foreground.overlays
        return filled
    }
}

@MainActor extension _ListRowColorView: Layoutable {
    /// Measures as its content: a fill is behind the row, not part of it.
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: context)
    }
}

/// Renders `background` across the row and composites `content` over it.
nonisolated struct _ListRowBackgroundView<Content: View, Background: View>: View {
    let content: Content
    let background: Background?

    @MainActor var body: Never {
        fatalError("_ListRowBackgroundView renders via Renderable")
    }
}

@MainActor extension _ListRowBackgroundView: Renderable {
    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        let foreground = TUIView.renderToBuffer(content, context: context)
        guard let background, !foreground.isEmpty else { return foreground }

        // The background is offered the ROW: the full width available, and the
        // height the content turned out to be. Offering it the content's width
        // instead would stop the fill at the end of the text, which is the one
        // thing a row background is for.
        let width = max(foreground.width, context.availableWidth)
        let backdrop = TUIView.renderToBuffer(
            background,
            context: context
                .withChildIdentity(type: Background.self, index: 1)
                .withAvailableSize(width: width, height: foreground.height))
        guard !backdrop.isEmpty else { return foreground }

        // Composite rather than draw-over: the content's cells win, and its
        // hit-test regions and overlays are the ones that survive — a
        // background must not swallow a button in the row.
        var result = filled(backdrop, toWidth: width, height: foreground.height)
        // A run of the background whose field the content shows, and whose frames
        // turn it, is punched under the content as a `ZStack`'s lower layer is, so it
        // asks for a render at each of its steps (`Opacity as composition.md` §109).
        // Under this modifier's type as well as its identity, as an `.overlay` asks:
        // the content renders at this identity, so a second `.listRowBackground` on
        // the row is at the same path, and a wake is kept per token.
        let showingThrough = result.runsShowingThrough(foreground, at: (x: 0, y: 0))
        if !showingThrough.isEmpty {
            context.requestWake(
                token: "row-background-run-\(context.identity.path)-\(UInt(bitPattern: ObjectIdentifier(Self.self)))",
                forNextStepOf: showingThrough.map { ($0.clock, $0.frameTicks) })
        }
        result = result.compositedResolvingOpacity(
            with: foreground, at: (x: 0, y: 0), palette: context.environment.palette)
        return result.replacingLines(result.lines).withRegions(of: foreground)
    }

    // Opacity as composition.md §109: a shorter row keeps only the runs on the lines it keeps.
    /// Repeats the backdrop's own lines to cover the whole row — a one-line
    /// `Color` fills a three-line row, which is what "behind the row" means.
    ///
    /// Its runs repeat with the lines, each copy of a line carrying its own: left on
    /// the first copy, an animating background's copies held the drawn frame between
    /// renders. A row shorter than the backdrop keeps only the runs on the lines it
    /// keeps.
    private func filled(_ buffer: FrameBuffer, toWidth width: Int, height: Int) -> FrameBuffer {
        guard !buffer.lines.isEmpty else { return FrameBuffer(emptyWithHeight: height) }
        let lines = (0..<height).map { row -> String in
            let source = buffer.lines[row % buffer.lines.count]
            let visible = source.strippedLength
            return visible < width
                ? source + String.spaces(width - visible) : source
        }
        var filled = buffer.replacingLines(lines)
        guard !buffer.animatedCells.isEmpty, height != buffer.lines.count else { return filled }
        filled.animatedCells = stride(from: 0, to: height, by: buffer.lines.count).flatMap { top in
            buffer.animatedCells.compactMap { run in
                top + run.offsetY < height ? run.shifted(byX: 0, y: top) : nil
            }
        }
        return filled
    }
}

@MainActor extension _ListRowBackgroundView: Layoutable {
    /// The row measures as its content: a background is behind it, not beside
    /// it, and must not make the row taller or wider than what it holds.
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: context)
    }
}

extension FrameBuffer {
    /// Returns this buffer carrying `other`'s hit-test regions and overlays.
    ///
    /// Compositing merges cells; the interactive metadata has to be carried
    /// deliberately, and it is the CONTENT's that matters — a background is
    /// decoration and has nothing to be clicked.
    fileprivate func withRegions(of other: FrameBuffer) -> FrameBuffer {
        var copy = self
        copy.hitTestRegions = other.hitTestRegions
        copy.overlays = other.overlays
        return copy
    }
}

// MARK: - Seeing Through the Wrapper (the READ direction)

// Probe: Tools/SwiftUIProbes/Modified groups (GROUP-WRAPPERS)/.
/// Names its content so a container asking for a z-index or an alignment guide
/// can look through this wrapper instead of stopping at it. It also hands on
/// the members of a group it is written on, each inside a copy of it, as
/// SwiftUI puts a modifier written on a group round each member.
@MainActor extension _ListRowInsetsView: ContentRewrapping {
    /// A copy of it round `view`, a member of the group it is written on.
    func rewrapping<V: View>(_ view: V) -> any View {
        _ListRowInsetsView<V>(content: view, edges: edges, insets: insets)
    }

    var wrappedContent: Content { content }
}

// Probe: Tools/SwiftUIProbes/Modified groups (GROUP-WRAPPERS)/.
/// Names its content so a container asking for a z-index or an alignment guide
/// can look through this wrapper instead of stopping at it. It also hands on
/// the members of a group it is written on, each inside a copy of it, as
/// SwiftUI puts a modifier written on a group round each member.
@MainActor extension _ListRowColorView: ContentRewrapping {
    /// A copy of it round `view`, a member of the group it is written on.
    func rewrapping<V: View>(_ view: V) -> any View {
        _ListRowColorView<V>(content: view, color: color)
    }

    var wrappedContent: Content { content }
}

// Probe: Tools/SwiftUIProbes/Modified groups (GROUP-WRAPPERS)/.
/// Names its content so a container asking for a z-index or an alignment guide
/// can look through this wrapper instead of stopping at it. It also hands on
/// the members of a group it is written on, each inside a copy of it, as
/// SwiftUI puts a modifier written on a group round each member.
@MainActor extension _ListRowBackgroundView: ContentRewrapping {
    /// A copy of it round `view`, a member of the group it is written on.
    func rewrapping<V: View>(_ view: V) -> any View {
        _ListRowBackgroundView<V, Background>(content: view, background: background)
    }

    var wrappedContent: Content { content }
}

/// Hands the members of a group it is written on to the container round it,
/// each inside a copy of it (``ContentRewrapping``).
@MainActor extension _ListRowInsetsView: ChildViewProvider where Content: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``ContentRewrapping`` wrapper.
@MainActor extension _ListRowInsetsView: GridRowProviding where Content: GridRowProviding {}

/// Hands the members of a group it is written on to the container round it,
/// each inside a copy of it (``ContentRewrapping``).
@MainActor extension _ListRowBackgroundView: ChildViewProvider where Content: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``ContentRewrapping`` wrapper.
@MainActor extension _ListRowBackgroundView: GridRowProviding where Content: GridRowProviding {}

/// Hands the members of a group it is written on to the container round it,
/// each inside a copy of it (``ContentRewrapping``).
@MainActor extension _ListRowColorView: ChildViewProvider where Content: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``ContentRewrapping`` wrapper.
@MainActor extension _ListRowColorView: GridRowProviding where Content: GridRowProviding {}
