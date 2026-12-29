//  🖥️ TUI — A Terminal UI framework for Swift
//  SearchSelection.swift
//
//  `searchSelection(_:)`: binding the selection of the search field a
//  `.searchable` draws, from outside it (decisions A25), as `searchFocused`
//  binds its focus.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUIView

// MARK: - searchSelection

extension View {
    /// Binds the selection of the search field of the nearest searchable
    /// modifier — SwiftUI's `searchSelection(_:)`.
    ///
    /// Write it after the `searchable`, as `searchFocused` is:
    ///
    /// ```swift
    /// List(results) { Text($0.name) }
    ///     .searchable(text: $query)
    ///     .searchSelection($querySelection)
    /// ```
    ///
    /// The field writes its caret and selection to the binding as they move,
    /// and a selection the app writes moves them, as a ``TextField``'s
    /// `selection:` does.
    ///
    /// - Parameter selection: The selection to bind.
    /// - Returns: The modified view.
    nonisolated public func searchSelection(_ selection: Binding<TextSelection?>) -> some View {
        _SearchSelectionModifier(content: self, selection: selection)
    }
}

/// The `searchSelection` binding on its way in to the search field: one box
/// for the modifier's life, compared by identity, so the environment value is
/// the same from frame to frame and the memos below are untouched. The binding
/// in it, a `Binding<TextSelection?>` held as `Any` because ``TextSelection``
/// is macOS 15's, is refreshed each time the modifier's body runs.
final class SearchSelectionBox: Equatable {
    var binding: Any?

    nonisolated static func == (lhs: SearchSelectionBox, rhs: SearchSelectionBox) -> Bool { lhs === rhs }
}

/// What ``View/searchSelection(_:)`` makes: the binding, boxed, in the
/// environment of the searchable it is written around.
struct _SearchSelectionModifier<Content: View> {
    let content: Content
    let selection: Binding<TextSelection?>

    @State private var box = SearchSelectionBox()

    @MainActor var body: some View {
        box.binding = selection
        return content.environment(\.searchSelection, box)
    }
}
extension _SearchSelectionModifier: View {}

extension EnvironmentValues {
    private struct SearchSelectionKey: EnvironmentKey {
        static var defaultValue: SearchSelectionBox? { nil }
    }

    /// The `searchSelection` binding for the nearest searchable's field.
    var searchSelection: SearchSelectionBox? {
        get { self[SearchSelectionKey.self] }
        set { self[SearchSelectionKey.self] = newValue }
    }
}

// MARK: - Each Member of a Group

// Measured: `Tools/SwiftUIProbes/Modified groups (GROUP-WRAPPERS)/`.
/// SwiftUI puts a modifier written on a group round each of its members, so
/// the container round the group still lays out, lists or lays out as form
/// rows each member, this modifier on each.
@MainActor extension _SearchSelectionModifier: ContentRewrapping {
    var wrappedContent: Content { content }

    /// A copy of it round `view`, a member of the group it is written on.
    func rewrapping<V: View>(_ view: V) -> any View {
        _SearchSelectionModifier<V>(content: view, selection: selection)
    }
}

/// Hands the members of a group it is written on to the container round it,
/// each inside a copy of it (``ContentRewrapping``).
@MainActor extension _SearchSelectionModifier: ChildViewProvider where Content: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``ContentRewrapping`` wrapper.
@MainActor extension _SearchSelectionModifier: GridRowProviding where Content: GridRowProviding {}
