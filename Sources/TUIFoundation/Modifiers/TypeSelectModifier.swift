//  🖥️ TUI — A Terminal UI framework for Swift
//  TypeSelectModifier.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

// MARK: - Modifier

extension View {
    /// Selects an item in `data` as the user types its name while focus is on
    /// this view or inside it.
    ///
    /// Typed printable characters (except Space, and without Control, Option,
    /// or Command held) accumulate into a prefix for one second on the event
    /// clock. Each character selects the first item whose `text` matches the
    /// prefix, ignoring case and diacritics — starting at the current
    /// selection while extending a multi-character prefix, or after it and
    /// wrapping around on a new one-character prefix. Items whose `text`
    /// returns `nil` or an empty string are skipped.
    ///
    /// While focus is inside this view (and not on a text input), typed
    /// characters are consumed ahead of bare-key shortcuts and status-bar
    /// actions — even when no item matches — so typing a name does not trigger
    /// commands mid-burst. ``View/typeSelectDisabled(_:)`` turns this off for
    /// a subtree.
    ///
    /// ```swift
    /// MyGallery(items: items, selection: $selection)
    ///     .focusable()
    ///     .typeSelect(items, selection: $selection) { $0.title }
    /// ```
    ///
    /// TUI-specific: SwiftUI builds type select into its own collection
    /// controls rather than exposing it as a general view modifier.
    ///
    /// - Parameters:
    ///   - data: The items to search, in display order.
    ///   - selection: The selected item's identifier, or `nil` when none is
    ///     selected.
    ///   - text: The searchable text for an item, or `nil` to skip it.
    /// - Returns: A view that updates `selection` from typed prefixes while
    ///   it contains the focus.
    nonisolated public func typeSelect<Data: RandomAccessCollection>(
        _ data: Data,
        selection: Binding<Data.Element.ID?>,
        text: @escaping (Data.Element) -> String?
    ) -> some View where Data.Element: Identifiable {
        TypeSelectModifier(content: self, data: data, selection: selection, text: text)
    }

    /// Selects an item in `data` as the user types its name while focus is on
    /// this view or inside it.
    ///
    /// Identical to ``typeSelect(_:selection:text:)-(Data,Binding<Data.Element.ID?>,_)``
    /// for a non-optional selection binding; unmatched prefixes leave the
    /// current selection unchanged.
    ///
    /// - Parameters:
    ///   - data: The items to search, in display order.
    ///   - selection: The selected item's identifier.
    ///   - text: The searchable text for an item, or `nil` to skip it.
    /// - Returns: A view that updates `selection` from typed prefixes while
    ///   it contains the focus.
    nonisolated public func typeSelect<Data: RandomAccessCollection>(
        _ data: Data,
        selection: Binding<Data.Element.ID>,
        text: @escaping (Data.Element) -> String?
    ) -> some View where Data.Element: Identifiable {
        let optional = Binding<Data.Element.ID?>(
            get: { selection.wrappedValue },
            set: { if let id = $0 { selection.wrappedValue = id } })
        return TypeSelectModifier(content: self, data: data, selection: optional, text: text)
    }
}

// MARK: - Implementation

/// Backing view for ``View/typeSelect(_:selection:text:)``.
nonisolated private struct TypeSelectModifier<Data: RandomAccessCollection, Content: View>: View
where Data.Element: Identifiable {
    let content: Content
    let data: Data
    let selection: Binding<Data.Element.ID?>
    let text: (Data.Element) -> String?

    @MainActor var body: Never {
        fatalError("TypeSelectModifier renders via Renderable")
    }
}

/// `StateStorage` property indices for `TypeSelectModifier`. A free enum
/// because the modifier is generic.
private enum TypeSelectStateIndex {
    static let controller = 0
}

/// Per-identity prefix buffer and latest match closure for `TypeSelectModifier`.
private final class TypeSelectController {
    var buffer = TypeSelectBuffer()
    var resolve: ((String) -> Void)?

    func handle(_ event: KeyEvent) -> Bool {
        guard buffer.take(event) else { return false }
        resolve?(buffer.prefix)
        return true
    }
}

@MainActor extension TypeSelectModifier: Renderable {
    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        guard !context.isMeasuring, context.environment.isEnabled else {
            return TUIView.renderToBuffer(content, context: context)
        }
        // Keep fresh data and binding closures on every render so a memoizing
        // ancestor never serves stale match targets.
        context.environment.volatileReadTracker?.recordCoverableSideEffect()

        let storage = context.requiredStateStorage
        let key = StateStorage.StateKey(identity: context.identity, propertyIndex: TypeSelectStateIndex.controller)
        let box: StateBox<TypeSelectController> = storage.storage(for: key, default: TypeSelectController())
        storage.markActive(context.identity)

        let controller = box.value
        controller.buffer.sync(with: context.environment)
        let items = data
        let selectionBinding = selection
        let textProvider = text
        controller.resolve = { prefix in
            let currentID = selectionBinding.wrappedValue
            let currentIndex = currentID.flatMap { id in items.firstIndex { $0.id == id } }
            let currentOffset = currentIndex.map { items.distance(from: items.startIndex, to: $0) }
            guard
                let match = TypeSelectBuffer.match(prefix, count: items.count, current: currentOffset, text: { offset in
                    textProvider(items[items.index(items.startIndex, offsetBy: offset)])
                })
            else { return }
            selectionBinding.wrappedValue = items[items.index(items.startIndex, offsetBy: match)].id
        }

        let focusManager = context.environment.focusManager
        let handler: (KeyEvent) -> Bool = { event in
            // Leave typing to focused text inputs inside the wrapped subtree.
            guard focusManager?.hasTextInputFocus != true else { return false }
            return controller.handle(event)
        }

        FocusPathRegistrar.register(
            scope: context.identity, stage: .keyPress, declares: nil, handler: handler,
            sectionID: context.environment.activeFocusSectionID, context: context)

        return TUIView.renderToBuffer(content, context: context)
    }
}

// MARK: - Layout & Wrappers

@MainActor extension TypeSelectModifier: Layoutable {
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: context)
    }
}

@MainActor extension TypeSelectModifier: ContentRewrapping {
    func rewrapping<V: View>(_ view: V) -> any View { rewrappingFormRow(view) }
    var wrappedContent: Content { content }
    func wrappedContentContext(_ context: RenderContext) -> RenderContext? { context }
}

@MainActor extension TypeSelectModifier: DrawsContentUnchanged {}

@MainActor extension TypeSelectModifier: FormRowRewrapping {
    func rewrappingFormRow<V: View>(_ row: V) -> any View {
        TypeSelectModifier<Data, V>(content: row, data: data, selection: selection, text: text)
    }
}

@MainActor extension TypeSelectModifier: ChildViewProvider where Content: ChildViewProvider {}
@MainActor extension TypeSelectModifier: GridRowProviding where Content: GridRowProviding {}
