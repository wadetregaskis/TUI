//  🖥️ TUI — A Terminal UI framework for Swift
//  OutlineGroup+ListRows.swift
//
//  An outline's rows in a `List`: windowed, as a `ForEach`'s are. The list
//  asks how many rows there are and what each is called, and builds a row's
//  box only for the rows it walks, about a screenful. The rows that show are
//  kept at the outline's identity from pass to pass while its roots and its
//  open branches are the same, so a scroll or a cursor move walks no tree.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUIView

// MARK: - Kept from pass to pass

/// Where an outline keeps its state, under its identity
/// (``OutlineGroup/expansion(context:)``).
enum OutlineStateIndex {
    /// The open branches' ids.
    static let expansion = 0
    /// The rows that show (``OutlineVisibleNodes``).
    static let visibleNodes = 1
}

// Kept as `Table(_:children:)`'s outline is: decisions B-FP2-5. The one-root
// case: finding LISTS-6.
/// An outline's visible nodes, kept at its identity while its roots and its
/// open branches are the same: a pass that changes neither, a scroll, a
/// cursor move or a selection, flattens nothing, and the list then builds the
/// rows it draws and no others. As `Table(_:children:)`'s outline is kept
/// (`_TableOutlineCache`), and by the same test of
/// "the same roots": one array buffer, held here so that no other array can
/// take its address, of values whose children are stored in them. Any other
/// tree (a class's nodes, children a computed property gives, the bindings of
/// `OutlineGroup($tree, children:)`) can change under one buffer, and is
/// flattened again every pass, still drawing only the rows on screen.
///
/// One root is the exception to "one buffer": `OutlineGroup(root, children:)`
/// puts its root in an array of its own each time it is made, so the buffer
/// was new every time the body around it was evaluated, and the whole open
/// tree was walked again on every cursor move. For one root
/// the test is the root's id and its children's buffer, which the kept root
/// holds: a change anywhere beneath the root copies that buffer, so it is the
/// same buffer only while every row beneath is the same. The root's other
/// fields, its name, can still change, so its row is drawn from this pass's
/// root, not the kept one (``OutlineGroup/row(for:expansion:rowOwnsFocus:branchesUnder:)``).
///
/// Not actor-isolated, as ``OutlineActivation`` is not: the disclosure
/// closures read it from key dispatch, and the render loop is the only writer.
final class OutlineVisibleNodes<Element, ID: Hashable> {
    /// The rows that show, in reading order.
    private(set) var nodes: [OutlineNode<Element, ID>] = []

    /// Monotonic version bumped whenever `nodes` changes (or a reused lone
    /// root's own fields change), used as a cheap row-source signature.
    private(set) var version: UInt64 = 0

    /// The roots the nodes were flattened from, or `nil` when they cannot be
    /// told apart from another tree's (see above), and are not kept.
    private var roots: [Element]?
    private var keyPaths: [AnyKeyPath] = []
    private var dataVersion: AnyEquatableBox?
    private var expansionSeen: OutlineExpansion<ID>.Reading?
    #if DEBUG
        private var reportedUnversionedReflatten = false
    #endif

    /// Each row's index by the id the list knows it by, made by the first
    /// keystroke that asks after the nodes change, and the id type it is for.
    private var rowIndex: (type: ObjectIdentifier, indices: [AnyHashable: Int])?

    /// The nodes of `roots` with the branches `expansion` read open: those of
    /// the last call where nothing has changed since, else `flatten()`'s. The
    /// outline's own set and the app's are compared alike, so an unchanged set
    /// keeps the rows. Where a few branches opened or closed over the same
    /// roots, each one's rows are put in, from `beneath` (the nodes of that
    /// branch as a tree of its own, itself first), or taken out, and the rest
    /// kept (``splice(_:turning:to:beneath:)``); any other change flattens the
    /// tree again, once. `isSameRoot` tells one lone root from another (see
    /// above).
    func nodes(
        roots: [Element], keyPaths: [AnyKeyPath], comparesByStorage: Bool, dataVersion: AnyEquatableBox? = nil,
        expansion: OutlineExpansion<ID>.Reading,
        isSameRoot: (_ kept: Element, _ root: Element) -> Bool, beneath: (Element) -> [OutlineNode<Element, ID>],
        flatten: () -> [OutlineNode<Element, ID>]
    ) -> [OutlineNode<Element, ID>] {
        if let dataVersion, let keptVersion = self.dataVersion, keptVersion == dataVersion,
            self.keyPaths == keyPaths, turn(to: expansion, beneath: beneath)
        {
            return nodes
        }
        if dataVersion == nil, self.dataVersion == nil,
            let kept = self.roots, comparesByStorage, self.keyPaths == keyPaths, kept.count == roots.count
        {
            let sameBuffer = kept.withUnsafeBufferPointer { mine in
                roots.withUnsafeBufferPointer { theirs in unsafe mine.baseAddress == theirs.baseAddress }
            }
            if sameBuffer, turn(to: expansion, beneath: beneath) {
                return nodes
            }
            if !sameBuffer, roots.count == 1, isSameRoot(kept[0], roots[0]), turn(to: expansion, beneath: beneath) {
                if !Self.elementsEqual(kept[0], roots[0]) {
                    version &+= 1
                }
                self.roots = roots
                if !nodes.isEmpty {
                    let first = nodes[0]
                    nodes[0] = OutlineNode(
                        id: first.id, element: roots[0], depth: first.depth,
                        isBranch: first.isBranch, isExpanded: first.isExpanded, parent: first.parent)
                }
                return nodes
            }
        }
        #if DEBUG
            if !comparesByStorage, dataVersion == nil, !reportedUnversionedReflatten, expansionSeen == expansion {
                reportedUnversionedReflatten = true
                DiagnosticChannel.emit(
                    "OutlineGroup re-flattened with unchanged expansion because its children cannot be compared "
                        + "by storage; add .outlineDataVersion(_:) to cache it.\n"
                )
            }
        #endif
        nodes = flatten()
        version &+= 1
        self.roots = comparesByStorage ? roots : nil
        self.keyPaths = keyPaths
        self.dataVersion = dataVersion
        expansionSeen = expansion
        rowIndex = nil
        return nodes
    }

    /// Brings the kept nodes to the branches `expansion` read open, over the
    /// roots they were flattened from: `false` where they have to be flattened
    /// again.
    private func turn(
        to expansion: OutlineExpansion<ID>.Reading, beneath: (Element) -> [OutlineNode<Element, ID>]
    ) -> Bool {
        guard let seen = expansionSeen else { return false }
        if seen == expansion { return true }
        guard let changed = expansion.changedIDs(since: seen),
            Self.splice(&nodes, turning: changed, to: expansion, beneath: beneath)
        else { return false }
        version &+= 1
        expansionSeen = expansion
        rowIndex = nil
        return true
    }

    private static func elementsEqual(_ lhs: Element, _ rhs: Element) -> Bool {
        guard let left = lhs as? any Equatable, let right = rhs as? any Equatable else { return false }
        return AnyEquatableBox(left) == AnyEquatableBox(right)
    }

    /// The index of the row the list knows by `rowID`, where each row is named
    /// by `names`: the first of two that share a name.
    ///
    /// A list keyed by the nodes' own ids is looked through as it is, up to
    /// the row. Any other is found from a map made by the first keystroke that
    /// asks after the nodes change. Either way a frame asks nothing. A map of
    /// a big tree's ids costs what flattening it does, and a key that opens or
    /// closes a branch asks once and changes the nodes, so one was made for
    /// every such key.
    func index(of rowID: AnyHashable, names: any OutlineRowNaming) -> Int? {
        if names.idType == ObjectIdentifier(ID.self), let id = rowID.base as? ID {
            return nodes.withUnsafeBufferPointer { nodes in
                nodes.indices.first { unsafe nodes[$0].id == id }
            }
        }
        if let rowIndex, rowIndex.type == names.idType { return rowIndex.indices[rowID] }
        var indices: [AnyHashable: Int] = [:]
        indices.reserveCapacity(nodes.count)
        for index in nodes.indices {
            guard let id = names.rowID(of: nodes, at: index) else { continue }
            indices[id] = indices[id] ?? index
        }
        rowIndex = (names.idType, indices)
        return indices[rowID]
    }
}

/// What a list calls an outline's rows, for one type of list id: the node's id
/// where it is one, else the row's index — a list with no selection binding is
/// keyed by `Int`, so its rows are POSITIONS. A value rather than a closure
/// over the id type, so the disclosure closures, which key dispatch calls, hold
/// no generic metatype (SE-0470).
protocol OutlineRowNaming {
    /// The id type, telling one list's names from another's.
    var idType: ObjectIdentifier { get }

    /// The name of `nodes[index]`, or `nil` where it has none of this type.
    func rowID<Element, ID>(of nodes: [OutlineNode<Element, ID>], at index: Int) -> AnyHashable?
}

/// ``OutlineRowNaming`` for ids of type `RowID`.
struct OutlineRowNames<RowID: Hashable>: OutlineRowNaming {
    let rowIndexBase: Int

    init(rowIndexBase: Int = 0) {
        self.rowIndexBase = rowIndexBase
    }

    var idType: ObjectIdentifier { ObjectIdentifier(RowID.self) }

    func rowID<Element, ID>(of nodes: [OutlineNode<Element, ID>], at index: Int) -> AnyHashable? {
        guard let id = typed(nodes, index) else { return nil }
        return AnyHashable(id)
    }

    /// The name, as the list's own type.
    func typed<Element, ID>(_ nodes: [OutlineNode<Element, ID>], _ index: Int) -> RowID? {
        (nodes[index].id as? RowID) ?? ((rowIndexBase + index) as? RowID)
    }
}

// MARK: - The rows

@MainActor extension OutlineGroup: WindowedOutlineListRows where Leaf: View {
    package func windowedListRows<RowID: Hashable>(context: RenderContext) -> WindowedListRows<RowID>? {
        // Rows the list's ids cannot name are windowed too, and drawn
        // unselectable, as a `ForEach`'s are. This returned `nil` for them, to
        // an eager path that then left every row out, so a `List(_:children:
        // selection:)` whose selection type was not the nodes' id type drew
        // nothing at all.
        guard windowsListRows else { return nil }
        return listRows(context: context)
    }

    /// `ID`, when a list whose selection holds `RowID` names the first node by
    /// neither its id nor its index (``OutlineRowNames/typed(_:_:)``'s two
    /// ways): every node's id is an `ID`, so the first speaks for all.
    package func listRowIDTypeNamingNone<RowID: Hashable>(_: RowID.Type) -> Any.Type? {
        guard let first = roots.first, (first[keyPath: idKeyPath] as? RowID) == nil, (0 as? RowID) == nil
        else { return nil }
        return ID.self
    }

    /// The rows that show, as the list reads them, with the disclosure
    /// installed for this pass's rows.
    func listRows<RowID: Hashable>(context: RenderContext) -> WindowedListRows<RowID> {
        let expansion = expansion(context: context)
        let kept = visibleNodes(context: context, expansion: expansion)
        // The list row the first node draws at: read now, as a `ForEach`'s
        // rows read it when their boxes are built, because a section sets it
        // only while it extracts its rows, and these boxes are made later.
        let base = context.environment.listRowEditRestrictions?.rowIndexBase ?? 0
        // The disclosure has to be reachable from whichever id the list hands
        // back, so the rows and the keys name the rows alike.
        let names = OutlineRowNames<RowID>(rowIndexBase: base)
        installActivation(kept, names: names, expansion: expansion)
        // This pass's nodes, not the kept object, which a later pass may
        // flatten again under a list still holding these rows.
        let rows = kept.nodes
        let ownNames = OutlineRowNames<ID>(rowIndexBase: 0)
        return WindowedListRows(
            count: rows.count, rowID: { index in names.typed(rows, index) },
            make: { index in
                listRowContent(for: rows[index], listRow: base + index, expansion: expansion, context: context)
            },
            signature: AnyEquatableBox(kept.version),
            ownIDAt: { index in AnyHashable(rows[index].id) },
            ownKeyAt: { index in identityKey(rows[index].id) },
            ownIDType: ID.self,
            firstRowWithOwnID: { id in kept.index(of: id, names: ownNames) })
    }

    /// The kept visible nodes, brought up to date for this pass: what a list's
    /// rows and a stack's children are made from.
    func visibleNodes(
        context: RenderContext, expansion: OutlineExpansion<ID>
    ) -> OutlineVisibleNodes<Data.Element, ID> {
        let identity = context.withChildIdentity(erasedType: Self.self, key: "outline").identity
        let kept =
            context.stateStorage?.storage(
                for: StateStorage.StateKey(identity: identity, propertyIndex: OutlineStateIndex.visibleNodes),
                default: OutlineVisibleNodes<Data.Element, ID>()
            ).value ?? OutlineVisibleNodes()
        // A tree of values whose children are stored in them: then one buffer
        // is one tree (see `OutlineVisibleNodes`).
        let comparesByStorage =
            MemoryLayout<Data.Element>.offset(of: childrenKeyPath) != nil
            && !(Data.Element.self is AnyObject.Type) && !(Data.self is AnyObject.Type)
        // Read once for the pass: what the kept rows are compared with, and
        // what a flattening opens.
        let reading = expansion.read()
        let (idOf, childrenOf) = (idKeyPath, childrenKeyPath)
        _ = kept.nodes(
            roots: roots, keyPaths: [idKeyPath, childrenKeyPath], comparesByStorage: comparesByStorage,
            dataVersion: context.environment.outlineDataVersion,
            expansion: reading,
            isSameRoot: { kept, root in
                kept[keyPath: idOf] == root[keyPath: idOf]
                    && Self.sharesStorage(kept[keyPath: childrenOf], root[keyPath: childrenOf])
            },
            beneath: { visibleNodes(of: [$0], expanded: reading.open) },
            flatten: { visibleNodes(expanded: reading.open) })
        return kept
    }

    /// Whether two children collections are one: both `nil`, or one
    /// contiguous buffer of one length, as an `Array` of an app's tree of
    /// values stores them. Asked only of a buffer something holds (the kept
    /// root's), whose address no other collection can then be given. A
    /// collection without contiguous storage is never the same.
    private static func sharesStorage(_ mine: Data?, _ theirs: Data?) -> Bool {
        guard let mine, let theirs else { return mine == nil && theirs == nil }
        guard mine.count == theirs.count else { return false }
        let same = mine.withContiguousStorageIfAvailable { mine in
            theirs.withContiguousStorageIfAvailable { theirs in unsafe mine.baseAddress == theirs.baseAddress }
        }
        return same.flatMap { $0 } ?? false
    }

    // A leaf's link followed from the row: PL-LINKFACE (a), and owner's ruling
    // OUTLINE-LINKFACE (a) (2026-12-01).
    /// One row's box: its size and its drawing, both made only when the list
    /// asks for them.
    ///
    /// Drawn as list row `listRow`, stamped as every other row of a list is
    /// (``RowEditRestrictions/currentRowIndex``), so what it holds reports to
    /// the list: a leaf's `NavigationLink` is drawn as its label and followed
    /// from the row, by Return, Space or a click, as any other row's is, and a row
    /// of two links or more keeps them as buttons
    /// (`RowEditRestrictions.drawingRowLinksAsButtons(_:row:identity:in:)`). A branch's links are
    /// its own controls, buttons that report nothing, as the row draws them
    /// (`_OutlineBranchLinks`): its Return opens and closes it. Measured as it
    /// is drawn, each face as the drawing's.
    ///
    /// Until then no outline row was stamped: its link was a button, and its
    /// row's other reports (a context menu, a drag, a refusal) reached no list.
    private func listRowContent(
        for node: Node, listRow: Int, expansion: OutlineExpansion<ID>, context: RenderContext
    ) -> LazyListRowContent {
        context.renderCache?.rowWork.listed &+= 1  // see `RowWork.listed`
        let view = row(for: node, expansion: expansion, rowOwnsFocus: true)
        let rowContext = context.withChildIdentity(
            erasedType: _OutlineRow<Data.Element, ID, Leaf>.self, key: identityKey(node.id))
        let restrictions = context.environment.listRowEditRestrictions
        let box = LazyListRowContent(
            identity: rowContext.identity,
            ownID: AnyHashable(node.id),
            carriesBadge: false,
            measure: {
                let proposal = ProposedViewSize(width: rowContext.availableWidth, height: nil)
                return (measureChild(view, proposal: proposal, context: rowContext), rowContext.availableWidth)
            },
            render: { placement, prominence, heightAlone in
                var rowContext = rowContext
                rowContext.gradientFrame = placement ?? rowContext.gradientFrame
                // As a `ForEach` row's render applies it — see there.
                if prominence != .standard {
                    rowContext.environment.backgroundProminence = prominence
                }
                // Stamped as every row is, and cleared after.
                restrictions?.currentRowIndex = listRow
                defer { restrictions?.currentRowIndex = nil }
                // And a row taller than the list at its own height.
                let identity = rowContext.identity
                let buffer = RowEditRestrictions.drawingRowLinksAsButtons(
                    { ListRowOwnHeight.drawing(view, identity: identity, in: $0, heightAlone: heightAlone) },
                    row: listRow, identity: identity, in: rowContext)
                return (buffer, nil)
            })
        // A copy reads the row's label alone, drawn as a measure, without the
        // triangle and indent; what it refuses is learnt by drawing it, as
        // for a box with no probe.
        box.measureProbe = { [weak box] purpose in
            switch purpose {
            case .copy:
                let label = view.outlineLabel
                var probe = rowContext.withChildIdentity(erasedType: type(of: label), index: 0)
                probe.isMeasuring = true
                return TUIView.renderToBuffer(label, context: probe)
            case .refusals:
                return box?.buffer
            }
        }
        return box
    }

    /// Points the list's disclosure keys at this pass's rows.
    ///
    /// A row is found from the id the list hands back through a map the
    /// first keystroke makes (``OutlineVisibleNodes/index(of:names:)``), not
    /// one made each pass: a pass that takes no key pays nothing for it. The
    /// kept nodes are read as they are when the key arrives: the ones the last
    /// pass drew, which the list's ids name.
    private func installActivation(
        _ kept: OutlineVisibleNodes<Data.Element, ID>, names: any OutlineRowNaming, expansion: OutlineExpansion<ID>
    ) {
        let branchesUnder = subtreeBranchWalk()
        activation.parentOf = { erased in
            guard let index = kept.index(of: erased, names: names) else { return nil }
            let parent = kept.nodes[index].parent
            return parent < 0 ? nil : names.rowID(of: kept.nodes, at: parent)
        }
        activation.apply = { erased, target, includingDescendants in
            // A leaf, and an id this pass's rows do not know, let the key fall
            // through.
            guard let index = kept.index(of: erased, names: names), kept.nodes[index].isBranch else { return false }
            let node = kept.nodes[index]
            // The ELEMENT, not just its id: a recursive open or close walks a
            // subtree that is mostly not on screen, whose closed branches were
            // never flattened, and the element is what still knows where they
            // are.
            let all = includingDescendants ? branchesUnder(node.element) : [node.id]
            // A recursive gesture takes its DIRECTION from the node it was
            // aimed at, then imposes that one state on the whole subtree —
            // rather than toggling each branch to its own opposite, which
            // would open half a tree and close the other half. Read now, not
            // at the pass: a key handled before the next frame sees what the
            // one before it wrote, and the app's writes.
            let wanted = target ?? !expansion.read().open.contains(node.id)
            return expansion.set(all, open: wanted) != nil
        }
    }
}

// MARK: - Outlines inside sections

/// The outlines inside a list's sections, as one: each opens the rows it knows
/// and walks out of them, and a row none knows lets the key fall through.
///
/// A list asks the view its rows came from to open a row, which for a section
/// is the `Section`, and a section opens nothing: so Left, Right and their
/// Option forms did nothing to an outline inside one. The section hands its
/// outline up instead (`SectionContentRows.rowsContent`), and the list keeps
/// every section's (``RowSource/sectionOutlines``).
@MainActor
struct SectionOutlines: OutlineRowActivating {
    let outlines: [any OutlineRowActivating]

    /// The outlines as one, or `nil` where there are none; the outline itself
    /// where there is one.
    static func make(_ outlines: [any OutlineRowActivating]) -> (any OutlineRowActivating)? {
        outlines.count > 1 ? Self(outlines: outlines) : outlines.first
    }

    /// The first outline that moved, asked in order: one that does not know
    /// the row moves nothing.
    @discardableResult
    func setRowExpanded(_ id: AnyHashable, to target: Bool?, includingDescendants: Bool) -> Bool {
        outlines.contains { $0.setRowExpanded(id, to: target, includingDescendants: includingDescendants) }
    }

    /// The parent the first outline that knows one names. A root row has none
    /// in its own outline, and no other outline knows it.
    func parentRowID(of id: AnyHashable) -> AnyHashable? {
        for outline in outlines {
            if let parent = outline.parentRowID(of: id) { return parent }
        }
        return nil
    }
}

@MainActor extension OutlineGroup: ListRowExtractor where Leaf: View {
    /// One list row per visible node, every one at once: what a `Section`
    /// among other rows asks, and one with its windowing off. A `List` of an
    /// outline alone, or of one `Section` holding it, asks
    /// ``windowedListRows(context:)``, and builds only the rows it draws.
    ///
    /// A row whose id the list cannot name is kept, and drawn unselectable,
    /// as a `ForEach`'s is (``WindowedListRows/all``).
    package func extractListRows<RowID: Hashable>(context: RenderContext) -> [ListRow<RowID>] {
        let rows: WindowedListRows<RowID> = listRows(context: context)
        return rows.all
    }
}
