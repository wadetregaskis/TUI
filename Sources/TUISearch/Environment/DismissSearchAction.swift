//  🖥️ TUI — A Terminal UI framework for Swift
//  DismissSearchAction.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation

// MARK: - Dismiss Search Action

/// An action that ends the current search, mirroring SwiftUI's
/// `DismissSearchAction`.
///
/// Read it with `@Environment(\.dismissSearch)` from anywhere inside a
/// ``View/searchable(text:placement:prompt:)-(_,_,LocalizedStringKey)`` subtree, and call it like a
/// function. It clears the query and hands the keyboard back to the content —
/// the two halves of "stop searching".
///
/// ```swift
/// struct Results: View {
///     @Environment(\.isSearching) private var isSearching
///     @Environment(\.dismissSearch) private var dismissSearch
///
///     var body: some View {
///         if isSearching {
///             Button("Clear") { dismissSearch() }
///         }
///     }
/// }
/// ```
///
/// - Note: SwiftUI's version also takes the search field *away*, because there
///   the field is presented into a navigation bar. A terminal has no bar to
///   present into, so the field is simply part of the layout and stays where it
///   is; what dismissing can still mean here — and does — is that the query is
///   emptied and the field no longer holds focus.
///
/// Outside a searchable subtree the value read from the environment does
/// nothing, as in SwiftUI: a view that offers a Clear button need not know
/// whether anything is searching.
public struct DismissSearchAction: Sendable {
    /// The search this ends, or `nil` where nothing is searching.
    fileprivate let dismissal: SearchDismissal?

    /// Creates the action that ends `dismissal`'s search — the inert one for
    /// `nil`, which is what a view reads outside any searchable subtree.
    init(_ dismissal: SearchDismissal? = nil) {
        self.dismissal = dismissal
    }

    /// Triggers the action. Equivalent to writing `dismissSearch()`.
    @MainActor
    public func callAsFunction() {
        dismissal?.dismiss()
    }
}

// MARK: - The search a modifier holds

// `ScrollViewReader`'s registry became an object for this reason in 2964e3e5.
/// What ending one searchable's search does, kept by that modifier and handed
/// to its content through the environment.
///
/// An object the modifier holds in `@State` rather than a closure it builds,
/// for the reason `ScrollViewReader`'s registry is one: the
/// environment value must be comparable, or it turns every memo off beneath
/// it, and a closure cannot be compared. As a closure it was, and the whole of
/// every searchable's content was drawn from scratch on every frame. One object
/// for the modifier's life compares by identity, and the modifier refreshes it
/// with the query binding, the focus manager and whether the field is being
/// typed in each time its body runs — so an action read on an earlier frame
/// and called now does what ending the search means NOW, where a captured
/// closure would have done what it meant then.
@MainActor
final class SearchDismissal: Equatable {
    nonisolated init() {}

    var text: Binding<String>?
    weak var focusManager: FocusManager?
    var isSearching = false

    /// Where the search field last rendered — recorded by `_SearchFieldFocus`,
    /// so the field can be found to give it the focus.
    var fieldIdentity: ViewIdentity?

    /// Where the rows under the field — scopes, suggested tokens — last
    /// rendered, if any drew: recorded by `_SearchAccessoryFrame`.
    var accessoryIdentity: ViewIdentity?

    /// Whether focus currently sits inside the search field itself.
    var focusIsInField: Bool {
        guard let field = fieldIdentity, let focused = focusManager?.focusedIdentity else {
            return false
        }
        return field == focused || field.isAncestor(of: focused)
    }

    /// Whether the focus is in the rows under the field.
    var focusIsInAccessories: Bool {
        guard let accessories = accessoryIdentity, let focused = focusManager?.focusedIdentity else {
            return false
        }
        return accessories == focused || accessories.isAncestor(of: focused)
    }

    /// Moves the focus to the search field: what setting a searchable's
    /// `isPresented` to `true` does. Between frames, where the ring is the
    /// last frame's and complete.
    func focusField() {
        guard let manager = focusManager, let identity = fieldIdentity,
            let id = manager.firstFocusableID(inside: identity)
        else { return }
        manager.focus(id: id)
    }

    /// Ending the search: empty the query, and give the keyboard back.
    ///
    /// The focus move is conditional because the action is callable from
    /// anywhere in the content — a Clear button in a results list is the
    /// canonical shape — and moving focus off a control the user is actually
    /// using would be a bug, not a dismissal. Focus goes to the *next*
    /// focusable, which is the content: the field is drawn above it, so this is
    /// the same step Tab would take out of the field — and on past the rows
    /// under the field, the scopes, which ending the search hides.
    func dismiss() {
        let hadQuery = !(text?.wrappedValue.isEmpty ?? true)
        text?.wrappedValue = ""
        guard isSearching, let focusManager else { return }
        focusManager.focusNext()
        // Each step moves the focus on, and the ring holds the field, which is
        // not in the rows, so this ends: at the content, or back at the field
        // where the content has nothing to focus.
        while focusIsInAccessories, let before = focusManager.currentFocusedID {
            focusManager.focusNext()
            if focusManager.currentFocusedID == before { break }
        }
        // When clearing a query is what restores filtered-out content, focus
        // wraps straight back onto the search field before the next pass.
        // Relinquishing lets `endRenderPass()` focus the first restored result
        // (or fall back to the search field when no content controls appear).
        if hadQuery, focusIsInField {
            focusManager.relinquishFocus()
        }
    }

    nonisolated static func == (lhs: SearchDismissal, rhs: SearchDismissal) -> Bool { lhs === rhs }
}

/// What a view inside the search's content may ask of it without depending on
/// this module: a tab view selecting its search tab activates it.
extension SearchDismissal: SearchActivating {
    func activateSearch() { focusField() }

    var hasEmptyQuery: Bool { text?.wrappedValue.isEmpty ?? true }
}

// MARK: - Environment Keys

/// Environment key for ``EnvironmentValues/isSearching``.
private struct IsSearchingKey: EnvironmentKey {
    static let defaultValue = false
}

// ``EnvironmentValues/dismissSearch`` keeps the search it ends, comparable by
// identity, rather than the action itself — in the substrate's
// `.searchDismissal` slot (``FeatureObjectSlot``), not a key of its own.

extension EnvironmentValues {
    /// Whether the user is currently searching — SwiftUI's `\.isSearching`.
    ///
    /// True while the search field of an enclosing
    /// ``View/searchable(text:placement:prompt:)-(_,_,LocalizedStringKey)`` holds keyboard focus. As in
    /// SwiftUI it is readable only from that modifier's *content*: it answers
    /// "is the person typing at me right now", which is what lets results
    /// distinguish an empty query from a search nobody has started.
    ///
    /// ```swift
    /// @Environment(\.isSearching) private var isSearching
    ///
    /// if isSearching, results.isEmpty {
    ///     ContentUnavailableView.search(text: query)
    /// }
    /// ```
    ///
    /// Note what it is *not*: an empty-query test. The query is the app's own
    /// binding, and reading that is how you ask whether anything was typed.
    public internal(set) var isSearching: Bool {
        get { self[IsSearchingKey.self] }
        set { self[IsSearchingKey.self] = newValue }
    }

    /// An action that ends the current search — SwiftUI's `\.dismissSearch`.
    ///
    /// See ``DismissSearchAction``. Read it with
    /// `@Environment(\.dismissSearch)` and call it like a function; outside a
    /// searchable subtree it does nothing.
    public internal(set) var dismissSearch: DismissSearchAction {
        get { DismissSearchAction(searchDismissal) }
        set { searchDismissal = newValue.dismissal }
    }

    /// The search ``dismissSearch`` ends, by the key path the searchable
    /// modifier writes it through: an environment write is judged comparable
    /// by the type of the value WRITTEN, so writing the action, which is not
    /// `Equatable` (nor is SwiftUI's), would still turn every memo off.
    ///
    /// Kept in the substrate's `.searchDismissal` slot (``FeatureObjectSlot``),
    /// which detaching an environment clears.
    var searchDismissal: SearchDismissal? {
        get { self[featureObject: .searchDismissal] as? SearchDismissal }
        set { self[featureObject: .searchDismissal] = newValue }
    }
}
