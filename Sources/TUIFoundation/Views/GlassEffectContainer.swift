//  🖥️ TUI — A Terminal UI framework for Swift
//  GlassEffectContainer.swift
//
//  A view whose glass is drawn together: glass shapes that come near one
//  another, or share a union, are drawn as one.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

// Decisions B-GLASS-5: a glass the container cannot clip, hide or fade with
// it is drawn by itself.
/// A view that combines multiple glass shapes into a single shape — mirrors
/// SwiftUI's `GlassEffectContainer`.
///
/// You use a glass effect container with the ``View/glassEffect(_:in:)``
/// modifier. Each view inside with a glass effect contributes a shape; where
/// shapes come near one another they are drawn as one — a single surface and a
/// single rim round all of them, the shape of the first:
///
/// ```swift
/// GlassEffectContainer(spacing: 2) {
///     HStack(spacing: 1) {
///         Text("Bold").padding(.horizontal).glassEffect()
///         Text("Italic").padding(.horizontal).glassEffect()
///     }
/// }
/// ```
///
/// draws `(Bold   Italic)` — one rim round both — where without the container
/// it draws `(Bold) (Italic)`.
///
/// SwiftUI's shapes start to blend as they approach, more and sooner the
/// larger the spacing. A cell is joined or not, so here two glasses are drawn
/// as one when they touch or overlap, or come fewer than `spacing` cells
/// apart; at the spacing itself — the gap an `HStack` of the same spacing
/// leaves — they stay apart, as SwiftUI's at rest do. Glasses that share a
/// ``View/glassEffectUnion(id:namespace:)`` are drawn as one wherever they
/// are. Only glass of one kind joins: one shape has one surface. Glass
/// arriving under an animation fades in by itself and joins once it has
/// arrived (``GlassEffectTransition``).
///
/// The joined shape is the smallest rectangle round its members, in the first
/// member's shape and glass. Each member draws its own part of it, where its
/// own glass would be, so what is applied to a member — a background, a
/// colour effect — acts on its part as on its glass alone; what lies between
/// the members is drawn in the first member's environment, over a background
/// inside the container and under anything drawn there. A glass inside a
/// ``ScrollView``, a clip, a hidden view or an opacity below 1 in the
/// container is drawn by itself, joining nothing: what the container draws
/// would not be clipped, hidden or faded with it.
nonisolated public struct GlassEffectContainer<Content: View>: View {
    /// How close glass shapes come before they are drawn as one, in cells.
    let spacing: Int?

    /// The views whose glass is drawn together.
    let content: Content

    /// Makes a container that gathers the glass shapes in `content` and draws
    /// those within `spacing` cells of each other as one.
    ///
    /// - Parameters:
    ///   - spacing: How close, in cells, two glass shapes come before they are
    ///     drawn as one. `nil`: only shapes that touch or overlap.
    ///   - content: The views whose glass is drawn together.
    public init(spacing: Int? = nil, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    @MainActor public var body: some View {
        _GlassEffectContainerCore(spacing: spacing ?? 0, content: content)
    }
}

// Decisions A40's finding: the record keeps a child identity of its own.
/// `StateStorage` property indices for ``_GlassEffectContainerCore``'s record,
/// kept at a child identity of its own (``GlassContainerRecord``), so marking
/// it live keeps no other view's `@State`.
private enum GlassContainerStateIndex {
    /// Who the container found joined, and how (``GlassJoins``).
    static let joins = 0
}

/// The identity a glass container keeps its record at: a child of its own.
private enum GlassContainerRecord {}

/// The part of a joined shape each glass a container found joined draws:
/// kept from one pass to the next, and from one drawing of its content to the
/// next within a pass.
private final class GlassJoins {
    var pieces: [ViewIdentity: GlassPiece] = [:]
}

/// ``GlassEffectContainer``'s drawing: its content, told it is in a container,
/// and what lies between the glass it joins.
///
/// The content draws as it would anywhere, each glass in it drawing itself —
/// but telling the container it is there (``GlassEffectGathering``). The
/// container then finds where each glass ended up and joins them
/// (``GlassGroup/grouping(_:spacing:)``). A glass it found joined draws its
/// part of the joined shape (``GlassPiece``) where its own glass would be, so
/// whatever lies between it and the container acts on that part as on any
/// glass; the container draws only the cells of the shape that no glass
/// covers — what lies between them — as in front of what is behind them:
/// over a background inside it, under anything drawn there.
///
/// A glass draws the part the container found last pass. Where the content
/// draws its glass otherwise than the container finds it — the pass a group
/// forms, a glass joins one, leaves, moves or changes size — the container
/// puts the walk back and draws the content again, now knowing each part
/// (``RenderWalkCheckpoint``, as a coordinate space draws its readers again).
/// Glass changes no layout, so the second drawing finds what the first did,
/// and every pass shows the glass joined as it stands.
struct _GlassEffectContainerCore<Content: View>: View {
    let spacing: Int
    let content: Content

    var body: Never { fatalError("_GlassEffectContainerCore renders via Renderable") }
}

extension _GlassEffectContainerCore: Renderable {
    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        guard !context.isMeasuring, let record = record(context) else {
            return TUIView.renderToBuffer(content, context: context)
        }
        // Noted before the content draws, so a walk that drew the glass joined
        // otherwise than it stands can be put back and drawn again.
        let checkpoint = RenderWalkCheckpoint(context: context)
        defer { checkpoint.keep() }
        var walk = drawContent(drawing: record.pieces, context: context)
        if !walk.drewAsFound {
            record.pieces = walk.found
            checkpoint.rollBack(context: context)
            walk = drawContent(drawing: walk.found, context: context)
            // Kept whatever the second drawing found: glass changes no layout,
            // so it finds what the first did, and if not, the next pass draws
            // from this.
            record.pieces = walk.found
        }
        let base = walk.base
        let joined = walk.groups.filter { $0.members.count > 1 && $0.drewItsPieces(walk.found) }
        guard !joined.isEmpty, base.width > 0, base.height > 0 else { return base }
        let layers = Self.between(joined, placed: walk.placed, columns: base.width, rows: base.height, context: context)
        // What lies between the members is glass, in front of what is behind
        // them as each member's part is: over a background inside the
        // container, and under anything drawn there. And it frosts what is
        // behind it as each member's part does, with its leader's frost, so
        // no text behind the container shows through the joined shape.
        let parts = layers.map { (parted: Self.parted($0.cells, by: base), frost: $0.frost) }
        var composite = base
        // A later group's cells are in front of an earlier one's, as `between`
        // lays them: the parts under the base go in last to first, each under
        // the ones before it, and the parts over it first to last.
        for part in parts.reversed() {
            guard let under = part.parted.under else { continue }
            composite = LayerComposite.compositeDrawn(
                under.buffer().markingFrost(part.frost), at: (0, 0), under: composite, context: context,
                modifierType: Self.self)
        }
        for part in parts {
            if let over = part.parted.overAField {
                composite = LayerComposite.compositeDrawn(
                    over.buffer(), at: (0, 0), over: composite, context: context, modifierType: Self.self)
            }
            if let over = part.parted.overNothing {
                composite = LayerComposite.compositeDrawn(
                    over.buffer().markingFrost(part.frost), at: (0, 0), over: composite, context: context,
                    modifierType: Self.self)
            }
        }
        return composite
    }

    /// `layer` parted by what `base` draws where it lies; `nil` for a part
    /// with no cells.
    ///
    /// - `under`: the cells under a glyph, drawn under it, and frosting what
    ///   is behind them.
    /// - `overNothing`: the cells over one that shows nothing, drawn over it,
    ///   and frosting what is behind the container there: the frost resolves
    ///   where the container is drawn over something.
    /// - `overAField`: the cells over a field and no glyph — a background
    ///   inside the container — drawn over it, NOT frosted. There is no glyph
    ///   behind them to drop, and a frost's average there would be taken over
    ///   the container's own drawing, the members beside the cell with it,
    ///   not over what is behind the glass: the gap would come out another
    ///   colour than the members' parts over the same background.
    private static func parted(
        _ layer: ShapeCells, by base: FrameBuffer
    ) -> (overAField: ShapeCells?, overNothing: ShapeCells?, under: ShapeCells?) {
        var overAField = ShapeCells(width: layer.width, height: layer.height)
        var (overNothing, under) = (overAField, overAField)
        var (anyField, anyNothing, anyUnder) = (false, false, false)
        for (row, line) in base.lines.prefix(layer.height).enumerated() {
            let blank = line.columnsDrawingNoGlyph(width: layer.width)
            let empty = line.columnsShowingNothing(width: layer.width)
            for column in 0..<layer.width where !layer[column, row].isEmpty {
                if empty[column] {
                    overNothing[column, row] = layer[column, row]
                    anyNothing = true
                } else if blank[column] {
                    overAField[column, row] = layer[column, row]
                    anyField = true
                } else {
                    under[column, row] = layer[column, row]
                    anyUnder = true
                }
            }
        }
        return (anyField ? overAField : nil, anyNothing ? overNothing : nil, anyUnder ? under : nil)
    }

    /// One drawing of the content: what it drew, where its glass ended up and
    /// how it joins, and the part of a joined shape each glass is to draw.
    private struct ContentWalk {
        var base: FrameBuffer
        var placed: [PlacedGlass]
        var groups: [GlassGroup]
        var found: [ViewIdentity: GlassPiece]

        /// Whether every glass drew what the container found it to draw: its
        /// part of the shape it joins, or its own glass where it joins none.
        var drewAsFound: Bool { placed.allSatisfy { $0.glass.piece == found[$0.glass.identity] } }
    }

    /// The content drawn with each glass in `pieces` drawing its part of a
    /// joined shape, and where its glass ended up.
    private func drawContent(drawing pieces: [ViewIdentity: GlassPiece], context: RenderContext) -> ContentWalk {
        let gathering = GlassEffectGathering(spacing: spacing, pieces: pieces, container: context.identity)
        var contentContext = context
        contentContext.environment.glassEffectGathering = gathering
        var base = TUIView.renderToBuffer(content, context: contentContext)
        // Where each glass ended up; the markers go, being the container's own.
        var placed: [PlacedGlass] = []
        base.forEachGeometryMarker { id, x, y in
            if let glass = gathering.placed(marked: id, x: x, y: y) { placed.append(glass) }
        }
        base.hitTestRegions.removeAll { gathering.owns($0.handlerID) }
        gathering.close()
        let groups = GlassGroup.grouping(placed, spacing: spacing)
        var found: [ViewIdentity: GlassPiece] = [:]
        for group in groups {
            for (identity, piece) in group.pieces { found[identity] = piece }
        }
        return ContentWalk(base: base, placed: placed, groups: groups, found: found)
    }

    /// The part of a joined shape each glass the container found joined draws,
    /// kept at its own child identity and marked live — `nil` with no state
    /// storage, where the content draws as it would outside a container.
    ///
    /// A ``GlassJoins`` the box holds rather than the value itself: who is
    /// joined is the container's own bookkeeping, settled within the pass it
    /// changes, so writing it asks for no other pass, as a box's value would.
    private func record(_ context: RenderContext) -> GlassJoins? {
        guard let storage = context.stateStorage else { return nil }
        let identity = context.withChildIdentity(erasedType: GlassContainerRecord.self, index: 0).identity
        storage.markActive(identity)
        return storage.storage(
            for: StateStorage.StateKey(identity: identity, propertyIndex: GlassContainerStateIndex.joins),
            default: GlassJoins()
        ).value
    }

    /// What lies between the members of `groups`, drawn into layers
    /// `columns` × `rows`: each group's joined shape — its first member's
    /// glass in its first member's shape and environment, filling the frame
    /// round its members, its rim lifted where the pointer is over any of
    /// them — less every cell a glass in `placed` covers, which that glass
    /// draws itself. All of it there: only glass that has arrived joins.
    ///
    /// Each layer holds a run of groups whose leaders frost alike, with that
    /// frost (``Glass/frost(in:)``, in the leader's environment) to mark it
    /// with: one layer, as a rule, and another only where a later group's
    /// leader frosts otherwise. In `groups`' order, a later layer in front.
    @MainActor
    private static func between(
        _ groups: [GlassGroup], placed: [PlacedGlass], columns: Int, rows: Int, context: RenderContext
    ) -> [(cells: ShapeCells, frost: OpacityRegion.Frost)] {
        var layers: [(cells: ShapeCells, frost: OpacityRegion.Frost)] = []
        for group in groups {
            guard let leader = group.leader?.glass else { continue }
            let frame = group.frame
            guard frame.width > 0, frame.height > 0 else { continue }
            let frost = leader.glass.frost(in: leader.environment)
            if layers.last?.frost != frost {
                layers.append((ShapeCells(width: columns, height: rows), frost))
            }
            var drawing = context
            drawing.environment = leader.environment
            var cells = GlassCells.drawing(
                leader.glass, in: leader.shape, columns: frame.width, rows: frame.height,
                hovered: group.members.contains { $0.glass.isHovered }, context: drawing, owner: nil)
            for glass in placed {
                cells.clearing(
                    CellRect(
                        x: glass.frame.x - frame.x, y: glass.frame.y - frame.y, width: glass.frame.width,
                        height: glass.frame.height))
            }
            layers[layers.count - 1].cells.laying(cells, at: (frame.x, frame.y))
        }
        return layers
    }
}

extension _GlassEffectContainerCore: Layoutable {
    /// The content's size: a container changes nothing about layout.
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: context)
    }
}
