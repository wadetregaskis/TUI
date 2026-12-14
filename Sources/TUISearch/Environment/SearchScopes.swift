//  🖥️ TUI — A Terminal UI framework for Swift
//  SearchScopes.swift
//
//  `searchScopes`: a segmented picker of scopes under a searchable's field,
//  shown while the search is under way.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUIPickers
import TUIView

// MARK: - SearchScopeActivation

/// When a search field's scopes appear and go. Mirrors SwiftUI's
/// `SearchScopeActivation`.
public struct SearchScopeActivation: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case automatic, onTextEntry, onSearchPresentation
    }

    let kind: Kind

    /// Whatever suits the platform: ``onSearchPresentation``, as on macOS.
    public static var automatic: Self { Self(kind: .automatic) }

    /// Show the scopes once something is typed in the field; hide them when
    /// the search ends.
    public static var onTextEntry: Self { Self(kind: .onTextEntry) }

    /// Show the scopes as soon as search is presented — the field takes the
    /// focus — and hide them when the search ends.
    public static var onSearchPresentation: Self { Self(kind: .onSearchPresentation) }
}

// MARK: - Modifiers

extension View {
    /// Adds a row of scopes under this view's search field, for narrowing the
    /// search. Mirrors SwiftUI's `searchScopes(_:scopes:)`.
    ///
    /// Write it after the `searchable`, as SwiftUI's examples do. The scopes
    /// are a segmented picker under the search field, built from `scopes` —
    /// views tagged with values of the binding's type, as a ``Picker``'s
    /// content is:
    ///
    /// ```swift
    /// ProductList()
    ///     .searchable(text: $query)
    ///     .searchScopes($scope) {
    ///         Text("Fruit").tag(ProductScope.fruit)
    ///         Text("Vegetable").tag(ProductScope.vegetable)
    ///     }
    /// ```
    ///
    /// The scopes show as macOS shows them: when search is presented. See
    /// ``View/searchScopes(_:activation:_:)`` for the other activations, and
    /// what "presented" and "cancelled" mean in a terminal.
    ///
    /// - Parameters:
    ///   - scope: The scope chosen, which the scopes' picker writes.
    ///   - scopes: The scopes to pick from, each with a ``View/tag(_:includeOptional:)``.
    nonisolated public func searchScopes<V: Hashable, S: View>(
        _ scope: Binding<V>, @ViewBuilder scopes: () -> S
    ) -> some View {
        searchScopes(scope, activation: .automatic, scopes)
    }

    /// Adds a row of scopes under this view's search field, and says when they
    /// show. Mirrors SwiftUI's `searchScopes(_:activation:_:)`.
    ///
    /// The search field is always on screen here, so the scopes follow the
    /// search, ``EnvironmentValues/isSearching``: it starts as the field takes
    /// the focus, and goes on while the focus is in the results or the scopes,
    /// as long as the query is not empty.
    ///
    /// - ``SearchScopeActivation/onSearchPresentation`` (and
    ///   ``SearchScopeActivation/automatic``): shown while the search is
    ///   under way.
    /// - ``SearchScopeActivation/onTextEntry``: shown while the search is
    ///   under way and the query is not empty.
    ///
    /// Under both they also show while the focus is in them, so Tab from an
    /// empty field reaches them. Ending the search — Escape in the field, its
    /// ✗, `dismissSearch`, `isPresented = false`, or leaving an empty field —
    /// hides them.
    ///
    /// - Parameters:
    ///   - scope: The scope chosen, which the scopes' picker writes.
    ///   - activation: When the scopes show.
    ///   - scopes: The scopes to pick from, each with a ``View/tag(_:includeOptional:)``.
    nonisolated public func searchScopes<V: Hashable, S: View>(
        _ scope: Binding<V>, activation: SearchScopeActivation, @ViewBuilder _ scopes: () -> S
    ) -> some View {
        _SearchScopesModifier(content: self, scope: scope, activation: activation, scopes: scopes())
    }
}

// MARK: - The environment value

/// The scopes a `searchScopes` hands in to the searchable's field.
///
/// An object the modifier holds in `@State` and refreshes each body, compared
/// by identity, for the reason ``SearchDismissal`` is one: the picker it
/// carries holds a binding, which cannot be compared, and a value that cannot
/// be compared turns the memos off below it — the whole searchable content.
@MainActor
final class SearchScopeBar: Equatable {
    nonisolated init() {}

    var picker = AnyView(EmptyView())
    var activation = SearchScopeActivation.automatic

    nonisolated static func == (lhs: SearchScopeBar, rhs: SearchScopeBar) -> Bool { lhs === rhs }
}

extension EnvironmentValues {
    /// The scopes for the nearest searchable's field.
    ///
    /// Kept in the substrate's `.searchScopeBar` slot (``FeatureObjectSlot``),
    /// which detaching an environment clears.
    var searchScopeBar: SearchScopeBar? {
        get { self[featureObject: .searchScopeBar] as? SearchScopeBar }
        set { self[featureObject: .searchScopeBar] = newValue }
    }
}

struct _SearchScopesModifier<Content: View, V: Hashable, S: View> {
    let content: Content
    let scope: Binding<V>
    let activation: SearchScopeActivation
    let scopes: S

    @State private var bar = SearchScopeBar()

    @MainActor var body: some View {
        // Refreshed on every evaluation, so the field draws the scopes and the
        // binding as they stand now.
        bar.picker = AnyView(
            Picker(selection: scope, content: { scopes }, label: { EmptyView() })
                .pickerStyle(.segmented)
                .labelsHidden())
        bar.activation = activation
        return content.environment(\.searchScopeBar, bar)
    }
}
extension _SearchScopesModifier: View {}

// MARK: - Drawing

/// The rows under the search field — the scopes, the suggested tokens: records
/// where they rendered, so the searchable can tell when the focus is in them.
struct _SearchAccessoryFrame<Content: View>: View, Renderable, Layoutable {
    let content: Content
    let search: SearchDismissal

    var body: Never {
        fatalError("_SearchAccessoryFrame renders via Renderable")
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        if !context.isMeasuring { search.accessoryIdentity = context.identity }
        return TUIView.renderToBuffer(content, context: context)
    }

    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: context)
    }
}

extension SearchScopeActivation {
    /// Whether the scopes show, for a search that is or is not under way,
    /// over a query that is or is not empty, with the focus in the scopes or
    /// not.
    func showsScopes(isSearching: Bool, hasQuery: Bool, focusInScopes: Bool) -> Bool {
        if focusInScopes { return true }
        guard isSearching else { return false }
        switch kind {
        case .automatic, .onSearchPresentation: return true
        case .onTextEntry: return hasQuery
        }
    }
}
