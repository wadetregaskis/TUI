//  🖥️ TUI — A Terminal UI framework for Swift
//  TableRowDragAndDrop.swift
//
//  Drag and drop on a table's rows: the modifiers that make a row carry a
//  payload out or take a drop onto itself, a loop of rows that takes payloads
//  in between its rows, and the regions a table registers for them. The drop a
//  row takes, `_TableRowDrop`, is in _TableRowDrop.swift.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUILists
import TUIView

#if canImport(UniformTypeIdentifiers)
    import Foundation
    import UniformTypeIdentifiers
#endif

/// A loop of rows that takes payloads in between its rows, from
/// `.dropDestination(for:action:)` or `.onInsert(of:perform:)` on a `ForEach`
/// of rows.
struct _TableRowInsertion {
    /// The rows the loop drew, in the table's own numbering.
    var rows: Range<Int>
    /// Whether a drag carrying this payload can be inserted.
    let accepts: (Any) -> Bool
    /// Inserts payloads at an offset into the loop's own collection.
    let perform: (Int, [Any]) -> Void
    /// How many of the loop's rows its elements had made by the end of each,
    /// where some element makes other than one row
    /// (``_TableLoopElementCount``); `nil` where a row's place among the
    /// loop's rows is its element's offset.
    var elementEnds: [Int]?

    /// The offset into the loop's collection a drop before the loop's row
    /// `row` is made at: the element that row is one of, or the number of
    /// elements for a drop after the last row. An element that makes no row
    /// has none to drop before, so a drop lands after it.
    ///
    /// The row itself was handed on: two elements of two rows each gave 4 for
    /// a drop after the last row, where an `insert(contentsOf:at:)` traps.
    func elementOffset(beforeRow row: Int) -> Int {
        guard let elementEnds else { return row }
        return elementEnds.firstIndex { $0 > row } ?? elementEnds.count
    }

    /// The first of the loop's rows of the element its row `row` is one of,
    /// or `row` where it is no element's: where a drop aimed inside an
    /// element settles, since it lands before the element.
    func elementStart(ofRow row: Int) -> Int {
        guard let elementEnds, let element = elementEnds.firstIndex(where: { $0 > row }) else { return row }
        return element == 0 ? 0 : elementEnds[element - 1]
    }
}

/// What a table does with payloads dropped between its rows: its loops'
/// insertion, a flat table's or a hierarchical one's
/// (``_TableOutlineInsertions``), or `Table.dropDestination(for:action:)`'s.
struct _TableDropInsertion {
    /// Whether a drag carrying this payload can be inserted at all: what
    /// makes the table a destination for the drag.
    let accepts: (Any) -> Bool

    /// Whether a drop of this payload at this slot is taken, where not every
    /// slot takes what ``accepts`` does — a slot no loop that takes it reaches
    /// — or `nil` where every slot does. A slot it refuses opens no gap, and a
    /// drop there is refused (`ItemListHandler.externalDropTakes`).
    let takes: ((Int, Any) -> Bool)?

    /// Inserts payloads at a slot.
    let perform: (Int, [Any]) -> Void

    /// The slot a drop of this payload aimed at a slot settles at, where a
    /// loop's elements make several rows each: before the element the slot
    /// falls among, never inside it. `nil` where every row is an element
    /// (`ItemListHandler.externalDropSettles`).
    var settles: ((Int, Any) -> Int)?
}

extension _TableRowList {
    /// One table-wide insertion made of every loop's: a drop between two rows
    /// goes to the loop whose rows it falls among — its first offset to the
    /// slot above the loop's first row, its last to the slot after its last —
    /// at that loop's own offset, as SwiftUI's `onInsert` offsets are. A slot
    /// no loop that takes the payload reaches takes nothing.
    var insertionAction: _TableDropInsertion? {
        let insertions = self.insertions
        guard !insertions.isEmpty else { return nil }
        /// The first loop whose rows reach `slot` and that takes one of
        /// `payloads`.
        func owner(at slot: Int, of payloads: [Any]) -> _TableRowInsertion? {
            insertions.first { insertion in
                insertion.rows.lowerBound <= slot && slot <= insertion.rows.upperBound
                    && payloads.contains(where: insertion.accepts)
            }
        }
        var insertion = _TableDropInsertion(
            accepts: { payload in insertions.contains { $0.accepts(payload) } },
            takes: { slot, payload in owner(at: slot, of: [payload]) != nil },
            perform: { slot, payloads in
                guard let owner = owner(at: slot, of: payloads) else { return }
                owner.perform(
                    owner.elementOffset(beforeRow: slot - owner.rows.lowerBound), payloads.filter(owner.accepts))
            })
        if insertions.contains(where: { $0.elementEnds != nil }) {
            insertion.settles = { slot, payload in
                guard let owner = owner(at: slot, of: [payload]) else { return slot }
                return owner.rows.lowerBound + owner.elementStart(ofRow: slot - owner.rows.lowerBound)
            }
        }
        return insertion
    }
}

// MARK: - Row modifiers

/// What `.draggable(_:)` and `.itemProvider(_:)` record on a row.
struct _DraggableTableRowModifier: _TableRowTraitModifier {
    let payload: () -> Any?

    func apply(to traits: inout _TableRowTraits) {
        // The modifier nearest the row has already spoken.
        if traits.dragPayload == nil { traits.dragPayload = payload }
    }
}

/// What `.dropDestination(for:action:)` records on a row.
struct _DropDestinationTableRowModifier: _TableRowTraitModifier {
    let drop: _TableRowDrop

    func apply(to traits: inout _TableRowTraits) {
        traits.dropActions.append(drop)
    }
}

/// A modifier that a loop of table rows uses to take payloads in between its
/// rows — what ``DynamicTableRowContent/dropDestination(for:action:)`` and
/// `onInsert(of:perform:)` return.
public struct OnInsertTableRowModifier: _TableRowContentModifier, _TableRowListModifier {
    /// Whether a drag carrying this payload can be inserted.
    let accepts: (Any) -> Bool
    /// Inserts payloads at an offset into the loop's collection.
    let perform: (Int, [Any]) -> Void

    /// The modifier, as SwiftUI's row modifiers describe themselves.
    public var body: some _TableRowContentModifier { self }

    func apply<Value>(to rows: inout _TableRowList<Value>) {
        rows.addInsertion(accepts: accepts, perform: perform)
    }
}

extension TableRowContent {
    /// Lets the pointer pick this row up and drop `payload` somewhere else.
    ///
    /// Press a row and move to begin the drag: the row's own line follows the
    /// pointer, and releasing over a destination that takes the payload
    /// delivers it — a view's `.dropDestination(for:action:isTargeted:)`,
    /// another row's ``TableRowContent/dropDestination(for:action:)``, or a table or list
    /// that inserts it. A press released without moving is a click, which
    /// selects the row as ever. The payload is evaluated when the drag begins.
    ///
    /// As for every TUI drag, the payload needs no `Transferable`
    /// conformance — the drag never leaves the app. A draggable row is not
    /// picked up for a table's own `onMove(_:)` reorder: the press carries its
    /// payload instead.
    ///
    /// - Parameter payload: The value the drag carries, evaluated when the
    ///   drag begins.
    public func draggable<T>(_ payload: @autoclosure @escaping () -> T) -> some TableRowContent<TableRowValue> {
        // `Any?`, so a payload that is an optional holding nothing — what an
        // `itemProvider` vending `nil` is too — starts no drag.
        ModifiedContent(content: self, modifier: _DraggableTableRowModifier(payload: { payload() as Any? }))
    }

    /// Defines the entire row as a destination of a drag and drop operation
    /// that handles the dropped content with the closure that you specify.
    ///
    /// While a drag carrying a payload of `payloadType` is over the row, the
    /// row is drawn as a selected row is, so the place it would land shows;
    /// releasing there hands the action the dropped values.
    ///
    /// - Parameters:
    ///   - payloadType: The type of objects you want the row to receive.
    ///   - action: A closure that takes the dropped content.
    public func dropDestination<T>(
        for payloadType: T.Type = T.self, action: @escaping ([T]) -> Void
    ) -> some TableRowContent<TableRowValue> {
        let drop = _TableRowDrop(
            accepts: { DragAndDropSession.items(of: $0).allSatisfy { $0 is T } }, perform: { action($0.compactMap { $0 as? T }) })
        return ModifiedContent(content: self, modifier: _DropDestinationTableRowModifier(drop: drop))
    }
}

extension DynamicTableRowContent {
    /// Sets the insert action for the dynamic table rows: a drop of `payloadType`
    /// values between two of the loop's rows inserts them there.
    ///
    /// While such a drag is over the table, the rows open a gap where it would
    /// land, as a table's own ``Table/dropDestination(for:action:)`` does; on
    /// release `action` is told the offset into this loop's collection —
    /// counted from the loop's first row, whatever rows the table draws before
    /// it — and the dropped values. In a hierarchical table a loop among the
    /// roots or an open branch's rows takes the drops between its rows, a slot
    /// at the end of a branch's rows going to the deepest loop there that
    /// takes the payload; a loop under a closed branch takes none.
    ///
    /// - Parameters:
    ///   - payloadType: The type of the dropped values.
    ///   - action: Inserts the values at the offset.
    public func dropDestination<T>(
        for payloadType: T.Type = T.self, action: @escaping ([T], Int) -> Void
    ) -> ModifiedContent<Self, OnInsertTableRowModifier> {
        ModifiedContent(
            content: self,
            modifier: OnInsertTableRowModifier(
                accepts: { DragAndDropSession.items(of: $0).allSatisfy { $0 is T } },
                perform: { offset, values in action(values.compactMap { $0 as? T }, offset) }))
    }
}

#if canImport(UniformTypeIdentifiers)
    /// A modifier that vends an item provider for a table row — what
    /// ``TableRowContent/itemProvider(_:)`` returns.
    public struct ItemProviderTableRowModifier: _TableRowContentModifier, _TableRowTraitModifier {
        /// Vends the provider when a drag begins.
        let action: (() -> NSItemProvider?)?

        /// The modifier, as SwiftUI's row modifiers describe themselves.
        public var body: some _TableRowContentModifier { self }

        func apply(to traits: inout _TableRowTraits) {
            guard traits.dragPayload == nil, let action else { return }
            traits.dragPayload = { action() }
        }
    }

    extension TableRowContent {
        /// Provides a closure that vends the drag representation for a
        /// particular data element: what dragging the row carries.
        ///
        /// A `nil` action, or one that vends `nil`, starts no drag. The drag is
        /// within the app, as every TUI drag is; an `onDrop(of:)` whose types
        /// the provider conforms to, or a loop's `onInsert(of:perform:)`, takes
        /// it.
        ///
        /// - Parameter action: Vends the provider when a drag begins.
        public func itemProvider(
            _ action: (() -> NSItemProvider?)?
        ) -> ModifiedContent<Self, ItemProviderTableRowModifier> {
            ModifiedContent(content: self, modifier: ItemProviderTableRowModifier(action: action))
        }
    }

    extension DynamicTableRowContent {
        /// Sets the insert action for the dynamic table rows: a drag carrying
        /// items of `supportedContentTypes` dropped between two of the loop's
        /// rows inserts them there.
        ///
        /// See ``DynamicTableRowContent/dropDestination(for:action:)`` for the gap and the offset. A
        /// drag from `onDrag(_:)` or ``TableRowContent/itemProvider(_:)``
        /// carries its provider; one from `draggable(_:)` with a string or a URL
        /// carries it as a provider of text or a URL.
        ///
        /// - Parameters:
        ///   - supportedContentTypes: The types the rows take.
        ///   - action: Inserts the providers' items at the offset.
        public func onInsert(
            of supportedContentTypes: [UTType], perform action: @escaping (Int, [NSItemProvider]) -> Void
        ) -> ModifiedContent<Self, OnInsertTableRowModifier> {
            ModifiedContent(
                content: self,
                modifier: OnInsertTableRowModifier(
                    accepts: { !ItemProviders.of($0, conformingTo: supportedContentTypes).isEmpty },
                    perform: { offset, payloads in
                        action(offset, payloads.flatMap { ItemProviders.of($0, conformingTo: supportedContentTypes) })
                    }))
        }
    }
#endif

// MARK: - The regions a table registers

/// The drag handles and drop zones of a table's drawn rows.
enum _TableRowDragRegions {
    /// A drawn row: which row of the table, and where its lines are in the
    /// table's buffer.
    struct DrawnRow {
        let index: Int
        let y: Int
        let height: Int
    }

    // A53-KEYBOARD-DRAG: the drawn rows' drags are offered to the keyboard.
    // Decisions DRAG-SELECTION (2026-10-27): a drag carries the selection, the
    // Mac's way.
    /// Registers, over each drawn row its traits ask for: a drag handle that
    /// carries the row's payload out, with the row's own line as the picture,
    /// and a drop zone that hands the row the drops it takes, the row drawn
    /// as selected while one is over it (``ItemListHandler/rowDropTarget``).
    ///
    /// The handles go in last, ahead of the table's own region, so a press on
    /// such a row is the drag's; a press released without moving passes
    /// through to the table as a click. The zones go in first, behind it, so
    /// they never take a press — a drag finds a zone at any depth.
    ///
    /// The drawn rows' drags are offered to the keyboard as well
    /// (``ItemListHandler/offerRowDrags(_:selectedPayloads:context:)``): Copy
    /// takes the cursor row's payload, and the pick-up chord carries it as this
    /// handle's drag would, in both the selection with it.
    /// Makes the drag just begun from row `grabbed` carry the table's selection,
    /// in the table's order, where that row is one of several selected; Shift
    /// held as it began extends the selection to the row first, as a
    /// Shift-click does, the Mac's way.
    /// Every row's payload is in its traits, so nothing has to be drawn.
    ///
    /// The drag's picture stacks the carried rows' lines (`preview`), as many
    /// as `limit` lets it (`View.dragPreviewRowLimit(_:)`).
    @MainActor
    static func carrySelection<ID: Hashable>(
        grabbed: Int, handler: ItemListHandler<ID>, traits: [_TableRowTraits], session: DragAndDropSession,
        limit: Int?, preview: @MainActor (Int) -> [String]?
    ) {
        guard let drag = session.active, !drag.carriesSelection, let binding = handler.multiSelection,
            let grabbedID = handler.id(at: grabbed)
        else { return }
        if drag.startedWithShift { handler.extendSelection(to: grabbed) }
        let selection = binding.wrappedValue
        guard selection.count > 1, selection.contains(grabbedID) else {
            session.carriesNoSelection()
            return
        }
        let (items, rows) = selectedPayloads(selection, handler: handler, traits: traits)
        guard items.count > 1 else {
            session.carriesNoSelection()
            return
        }
        // Only the rows the picture shows are drawn: a table of 50,000 rows
        // with all of them selected draws `limit`.
        let picture = DragAndDropSession.selectionPicture(
            count: items.count, grabbed: rows.firstIndex(of: grabbed) ?? 0, limit: limit,
            grabbedFrames: drag.pictureFrames,
            frames: { item in preview(rows[item])?.map { FrameBuffer(lines: [$0]) } })
        session.carrySelection(items, sources: [], picture: picture)
    }

    /// The payload of every row in `selection` that has one, in the table's
    /// order, with the row each came from. Every row's is in its traits, so
    /// nothing has to be drawn.
    @MainActor
    private static func selectedPayloads<ID: Hashable>(
        _ selection: Set<ID>, handler: ItemListHandler<ID>, traits: [_TableRowTraits]
    ) -> (items: [Any], rows: [Int]) {
        var items: [Any] = []
        var rows: [Int] = []
        for index in traits.indices where handler.id(at: index).map(selection.contains) == true {
            if let value = traits[index].dragPayload?() {
                items.append(value)
                rows.append(index)
            }
        }
        return (items, rows)
    }

    @MainActor
    static func register<ID: Hashable>(
        to buffer: inout FrameBuffer,
        rows: [DrawnRow],
        traits: [_TableRowTraits],
        handler: ItemListHandler<ID>,
        columns: Range<Int>,
        context: RenderContext,
        preview: @escaping @MainActor (Int) -> [String]?
    ) {
        var drags: [Int: RowDrag] = [:]
        defer {
            handler.offerRowDrags(
                drags,
                selectedPayloads: { [weak handler] in
                    guard let handler, let selection = handler.multiSelection?.wrappedValue else { return [] }
                    return selectedPayloads(selection, handler: handler, traits: traits).items
                },
                context: context)
        }
        guard context.environment.isEnabled, !context.isMeasuring,
            let dispatcher = context.environment.mouseEventDispatcher,
            let session = context.environment.dragAndDropSession
        else { return }
        let drawing = HandlerDrawing(context)
        let anchor = context.environment.dragPreviewAnchor
        let limit = context.environment.dragPreviewRowLimit
        for row in rows where traits.indices.contains(row.index) {
            let rowTraits = traits[row.index]
            if let payload = rowTraits.dragPayload {
                let allowed = context.environment.allowedDragOperations
                var surface = FrameBuffer(emptyWithWidth: columns.count, height: max(1, row.height))
                let index = row.index
                let handle = _DragHandle.install(
                    on: &surface, context: context, dispatcher: dispatcher,
                    onDragBegin: { _, grab in
                        guard let value = payload() else { return }
                        let frames = preview(index) ?? []
                        session.begin(
                            payload: value, preview: FrameBuffer(lines: [frames.last ?? ""]),
                            morph: frames.map { FrameBuffer(lines: [$0]) },
                            grabX: grab.x, grabY: grab.y, anchor: anchor, allowedOperations: allowed)
                        carrySelection(
                            grabbed: index, handler: handler, traits: traits, session: session, limit: limit,
                            preview: preview)
                    },
                    onDragMove: { _ in session.dragMoved() },
                    onDragEnd: { _ in _ = session.performDrop() })
                buffer.hitTestRegions += surface.hitTestRegions.map { $0.shifted(byX: columns.lowerBound, y: row.y) }
                drags[index] = RowDrag(payload: payload) { origin, focusManager in
                    guard let value = payload() else { return false }
                    let picture = FrameBuffer(lines: [preview(index)?.last ?? ""])
                    guard
                        session.beginCarry(
                            payload: value, preview: picture, source: nil, allowedOperations: allowed,
                            origin: origin, handle: handle, focusManager: focusManager)
                    else { return false }
                    carrySelection(
                        grabbed: index, handler: handler, traits: traits, session: session, limit: limit,
                        preview: preview)
                    return true
                }
            }
            let drops = rowTraits.dropActions
            guard !drops.isEmpty else { continue }
            var zone = FrameBuffer(emptyWithWidth: columns.count, height: max(1, row.height))
            let index = row.index
            let target = { handler.rowDropTarget }
            DropZone.install(
                on: &zone, context: context,
                accepts: { payload in drops.contains { $0.accepts(payload) } },
                perform: { payload, _ in
                    for drop in drops where drop.accepts(payload) { drop.perform(DragAndDropSession.items(of: payload)) }
                    return true
                },
                // Cleared whatever row it names on leaving: the session tells
                // the row it leaves before the one it enters, so nothing this
                // drag set is lost, and a row whose index no longer matched
                // (the rows scrolled under the drag) left a highlight on for
                // good.
                setTargeted: { targeted in
                    drawing.reportingChanges(to: target) {
                        handler.rowDropTarget = targeted ? index : nil
                    }
                },
                // Every row's zone is filed at the table's identity, so its id
                // is its place among the rows drawn: the index says which row
                // it is (hunt DND-1).
                token: index)
            buffer.hitTestRegions.insert(
                contentsOf: zone.hitTestRegions.map { $0.shifted(byX: columns.lowerBound, y: row.y) }, at: 0)
        }
    }
}
