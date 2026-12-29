//  🖥️ TUI — A Terminal UI framework for Swift
//  EditActions.swift
//
//  Which edits a `ForEach` performs on its own collection.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUICore
import TUIFoundation
import TUIView

/// The edits a ``ForEach`` will make to the collection it is bound to.
///
/// The alternative to writing `.onMove` and `.onDelete` closures that do the
/// obvious thing. `ForEach($items, editActions: .all)` moves and removes
/// elements through the binding itself, which is the same code every such
/// closure would have contained.
///
/// Generic over the collection, as SwiftUI's is, because the cases are not
/// always available: a `MutableCollection` can reorder but an `Array` is needed
/// to remove, so ``move`` and ``delete`` are constrained separately and
/// ``all`` requires both. That is what stops `.delete` being offered for a
/// collection that cannot shrink.
public struct EditActions<Data>: OptionSet, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }
}

extension EditActions where Data: MutableCollection {
    /// Rows can be reordered.
    public static var move: EditActions<Data> { EditActions(rawValue: 1 << 0) }
}

extension EditActions where Data: RangeReplaceableCollection {
    /// Rows can be removed.
    public static var delete: EditActions<Data> { EditActions(rawValue: 1 << 1) }
}

extension EditActions where Data: MutableCollection, Data: RangeReplaceableCollection {
    /// Rows can be reordered and removed.
    public static var all: EditActions<Data> { [.move, .delete] }
}

// MARK: - ForEach

@MainActor extension ForEach where Content: View {
    /// Creates a `ForEach` over a binding to a collection, performing the named
    /// edits on that collection itself.
    ///
    /// ```swift
    /// List {
    ///     ForEach($items, editActions: .all) { $item in
    ///         TextField("", text: $item.name)
    ///     }
    /// }
    /// ```
    ///
    /// Exactly ``onMove(perform:)`` and ``onDelete(perform:)`` with the closures
    /// filled in — the collection is right there in the binding, so the two
    /// obvious implementations (`move(fromOffsets:toOffset:)` and
    /// `remove(atOffsets:)`) are what they would have been. Stating an action
    /// this way and writing the closure yourself are the same thing; state the
    /// closure when the model needs to hear about the edit.
    ///
    /// An action NOT in the set is not merely inert: the `List` is never told
    /// the rows can move or be deleted, so no drag-reorder gesture arms and no
    /// delete key is claimed.
    ///
    /// The loop's data is an ``IndexedIdentifierCollection`` — the collection's
    /// positions, each with its element's identity — as SwiftUI's is; each row
    /// is handed a binding to the element at its position and keyed by the
    /// element's identity, so a row's `@State` follows its element through a
    /// move.
    ///
    /// **One deviation:** the collection must be `Int`-indexed (an `Array`,
    /// `ContiguousArray` or `ArraySlice` — what backs a `List` in practice).
    /// That is not a choice about editing; it is the constraint TUI's
    /// `move(fromOffsets:toOffset:)` and `remove(atOffsets:)` already carry, so
    /// that they out-specialise SwiftUI's overlay versions of the same names on
    /// Apple platforms and link. See `Collection+Offsets.swift` — without it
    /// this compiles and then fails to LINK, which is how the constraint was
    /// found.
    ///
    /// - Parameters:
    ///   - data: The collection to iterate and edit.
    ///   - editActions: Which edits to perform.
    ///   - content: Builds a row from a binding to its element.
    nonisolated public init<C>(
        _ data: Binding<C>,
        editActions: EditActions<C>,
        @ViewBuilder content: @escaping (Binding<C.Element>) -> Content
    )
    where
        C: MutableCollection, C: RandomAccessCollection, C: RangeReplaceableCollection,
        C.Index == Int, C.Element: Identifiable, Data == IndexedIdentifierCollection<C, ID>,
        ID == C.Element.ID
    {
        self.init(data, id: \C.Element.id, editActions: editActions, content: content)
    }

    /// Creates a `ForEach` over a binding to a collection whose elements are
    /// identified by a key path, performing the named edits on that collection.
    ///
    /// The key path names a property of the ELEMENT, as it does in SwiftUI.
    ///
    /// - Parameters:
    ///   - data: The collection to iterate and edit.
    ///   - id: The property identifying each element.
    ///   - editActions: Which edits to perform.
    ///   - content: Builds a row from a binding to its element.
    nonisolated public init<C>(
        _ data: Binding<C>,
        id: KeyPath<C.Element, ID>,
        editActions: EditActions<C>,
        @ViewBuilder content: @escaping (Binding<C.Element>) -> Content
    )
    where
        C: MutableCollection, C: RandomAccessCollection, C: RangeReplaceableCollection,
        C.Index == Int, Data == IndexedIdentifierCollection<C, ID>
    {
        // Each row's binding is the bound collection's own element binding at
        // the row's position (`Binding+Collection.swift`), which carries the
        // guard against a position the collection no longer has.
        self.init(
            storing: IndexedIdentifierCollection(data.wrappedValue, id: id),
            id: \.id,
            content: { element in content(data[element.index]) })
        applyEditActions(editActions, to: data)
    }

    /// Fills in the move / delete closures for whichever actions were named.
    ///
    /// Written against the raw values rather than `contains(.move)` so it needs
    /// neither of the constraints those statics carry — the two initialisers
    /// above already require both, and duplicating the requirement here to ask
    /// a question about a bit pattern would be the constraint spreading for no
    /// reason.
    nonisolated private mutating func applyEditActions<C>(_ actions: EditActions<C>, to data: Binding<C>)
    where C: MutableCollection, C: RangeReplaceableCollection, C.Index == Int {
        if actions.rawValue & 1 != 0 {
            onMoveAction = { source, destination in
                RowEditUndo.move(data, fromOffsets: source, toOffset: destination)
            }
        }
        if actions.rawValue & 2 != 0 {
            onDeleteAction = { offsets in
                RowEditUndo.remove(data, atOffsets: offsets)
            }
        }
    }
}

// MARK: - Built-in row edit undo

private enum RowEditCancelFlag {
    @TaskLocal static var active = false
}

/// Records undo and redo steps on the environment's `UndoManager` for the
/// collection mutations TUI performs itself (`ForEach(_:editActions:)`,
/// `List(_:editActions:)` and `Table.onMove(_:)` with a binding).
///
/// Closure-based `.onMove(perform:)` and `.onDelete(perform:)` do not come
/// through here, so an app's custom closures keep full control over their own
/// undo registration.
package enum RowEditUndo {
    @TaskLocal private static var manager: UndoManager?
    @TaskLocal private static var liveDragMark: TextUndoMark?

    package static func withScope<R>(
        manager: UndoManager?,
        liveDragMark: TextUndoMark? = nil,
        operation: () throws -> R
    ) rethrows -> R {
        try $manager.withValue(manager) {
            try $liveDragMark.withValue(liveDragMark, operation: operation)
        }
    }

    package static func withCancellingLiveDrag<R>(_ operation: () throws -> R) rethrows -> R {
        try RowEditCancelFlag.$active.withValue(true, operation: operation)
    }

    package static func move<C>(
        _ data: Binding<C>,
        fromOffsets source: IndexSet,
        toOffset destination: Int
    ) where C: MutableCollection, C: RangeReplaceableCollection, C.Index == Int {
        guard !source.isEmpty else { return }
        let before = data.wrappedValue
        var positions = Array(0..<before.count)
        positions.move(fromOffsets: source, toOffset: destination)
        guard positions != Array(0..<before.count) else { return }
        data.wrappedValue.move(fromOffsets: source, toOffset: destination)
        if RowEditCancelFlag.active {
            // The mark is `Sendable`, so the main actor's call needs no cast
            // (`record(restoring:to:)` says why its own does).
            if let mark = liveDragMark { MainActor.assumeIsolated { forgetMark(mark) } }
            return
        }
        record(restoring: data, to: before)
    }

    package static func remove<C>(
        _ data: Binding<C>,
        atOffsets offsets: IndexSet
    ) where C: MutableCollection, C: RangeReplaceableCollection, C.Index == Int {
        let before = data.wrappedValue
        let valid = IndexSet(offsets.filter { $0 >= 0 && $0 < before.count })
        guard !valid.isEmpty else { return }
        data.wrappedValue.remove(atOffsets: valid)
        record(restoring: data, to: before)
    }

    private static func record<Value>(restoring binding: Binding<Value>, to old: Value) {
        guard manager != nil else { return }
        // The main actor's call, made from this nonisolated code without a
        // closure. The empty `MainActor.assumeIsolated {}` is only the check:
        // it traps off the main actor, where a row edit's action never runs.
        // The cast then drops `@MainActor` from `registerIfNeeded`'s type,
        // which is no part of a synchronous function's representation, so it
        // is called here directly.
        //
        // Not `MainActor.assumeIsolated { registerIfNeeded(binding, old, …) }`:
        // the binding and the value are not `Sendable`, and region isolation
        // rejects sending them into the main actor's closure ("sending
        // 'binding' risks causing data races", Swift 6.2 to 6.4). Nor
        // `MainActorClosure.assumedHandler` (MainActorClosureValues.swift), which casts
        // the other way, adding the attribute to a closure value an API keeps.
        MainActor.assumeIsolated {}
        let register = unsafe unsafeBitCast(
            registerIfNeeded as @MainActor (Binding<Value>, Value, TextUndoMark?) -> Void,
            to: ((Binding<Value>, Value, TextUndoMark?) -> Void).self)
        register(binding, old, liveDragMark)
    }

    @MainActor
    private static func forgetMark(_ mark: TextUndoMark) {
        if let current = Self.manager { TextUndoBridge.forget([mark], on: current) }
    }

    @MainActor
    private static func registerIfNeeded<Value>(
        restoring binding: Binding<Value>, to old: Value, mark: TextUndoMark?
    ) {
        guard let current = Self.manager else { return }
        if let mark, TextUndoBridge.mayJoin(mark, on: current) { return }
        registerStep(restoring: binding, to: old, mark: mark, on: current)
    }

    @MainActor
    private static func registerStep<Value>(
        restoring binding: Binding<Value>, to old: Value, mark: TextUndoMark?, on manager: UndoManager
    ) {
        if let mark {
            let needsGroup = !manager.groupsByEvent && manager.groupingLevel == 0
            if needsGroup { manager.beginUndoGrouping() }
            let step = LiveRowEditUndoStep(binding: binding, value: old, manager: manager)
            // The mark is captured as well as passed: the manager doesn't keep
            // its target alive, and Foundation's undoes one that has gone by
            // reading freed memory.
            manager.registerUndo(withTarget: mark) { [step, mark] (_: TextUndoMark) in
                withExtendedLifetime(mark) { step.run() }
            }
            TextUndoBridge.label(manager, with: mark)
            if needsGroup { manager.endUndoGrouping() }
            return
        }
        manager.registerRestoring(binding, to: old)
    }
}

@MainActor
private final class LiveRowEditUndoStep<Value> {
    let binding: Binding<Value>
    let value: Value
    weak var manager: UndoManager?

    init(binding: Binding<Value>, value: Value, manager: UndoManager) {
        self.binding = binding
        self.value = value
        self.manager = manager
    }

    func run() {
        let replaced = binding.wrappedValue
        binding.wrappedValue = value
        manager?.registerRestoring(binding, to: replaced)
    }
}
