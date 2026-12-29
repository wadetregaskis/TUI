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
/// function. It clears the query, ends the search, so
/// ``EnvironmentValues/isSearching`` becomes `false`, and hands the keyboard
/// back to the content if the search field had it.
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
/// with the query binding, the focus manager and whether search is presented
/// each time its body runs — so an action read on an earlier frame
/// and called now does what ending the search means NOW, where a captured
/// closure would have done what it meant then.
@MainActor
final class SearchDismissal: Equatable {
    nonisolated init() {}

    var text: Binding<String>?
    var clearTokens: (() -> Bool)?

    /// Whether the field holds a token now, read from the app's binding: a
    /// token can be chosen and the field left before another frame is drawn.
    /// `nil` for a searchable without tokens.
    var hasTokens: (() -> Bool)?
    weak var focusManager: FocusManager?

    /// Whether search is presented, as the modifier's last body saw it, and
    /// as ``setPresented(_:)`` has written it since.
    var isSearching = false

    /// The modifier's own presentation state, `\.isSearching`'s source.
    var presentation: Binding<Bool>?

    /// The app's binding to the presentation, for the `isPresented:` forms.
    var isPresented: Binding<Bool>?

    /// Whether the search was ended on purpose, by Escape, the ✗,
    /// `dismissSearch` or the app's `isPresented`, and not started since.
    ///
    /// Where the content has nothing to focus, the field is all the keyboard
    /// can go to, so the focus manager hands it straight back after such an
    /// ending. That is not the person asking to search again
    /// (``fieldTookFocus()``).
    private var wasDismissed = false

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

    /// Starts or ends the search: the modifier's state, which
    /// `\.isSearching` reads, and the app's `isPresented`, kept equal.
    func setPresented(_ presented: Bool) {
        isSearching = presented
        if presented { wasDismissed = false }
        if let presentation, presentation.wrappedValue != presented {
            presentation.wrappedValue = presented
        }
        if let isPresented, isPresented.wrappedValue != presented {
            isPresented.wrappedValue = presented
        }
    }

    /// The field took the focus, which starts the search: by Find, Tab, a
    /// click, the app's `searchFocused`, or because the page opened with
    /// nothing else to focus.
    ///
    /// Not where the search was ended on purpose and the focus manager,
    /// finding nothing else to focus, gave the field the keyboard back by
    /// itself: the search stays ended, as on macOS, until the field is typed
    /// into (``fieldText``) or the app presents it.
    func fieldTookFocus() {
        if wasDismissed, focusManager?.focusIsOwnChoice == true { return }
        setPresented(true)
    }

    /// The field lost the focus with nothing typed and no token, which ends
    /// the search.
    ///
    /// Not where something presented over the page, a menu or a sheet, only
    /// borrowed the keyboard and hands it back as it closes: the search is
    /// still under way behind it, as on macOS, where opening a menu does not
    /// take the focus out of the search field. It ends then if the focus went
    /// somewhere else instead, an item of the menu having moved it.
    func fieldLeftEmpty() {
        guard let focusManager, focusManager.isYieldingToPresentation else {
            setPresented(false)
            return
        }
        focusManager.whenPresentationsClose { [weak self] in
            guard let self, isSearching, hasEmptyQuery, !focusIsInField, !focusIsInAccessories else { return }
            setPresented(false)
        }
    }

    /// The query as the field edits it: every write is an edit the person
    /// made, since the app writes its own binding and ``dismiss()`` writes
    /// ``text``.
    ///
    /// An edit starts the search where none is under way and the field holds
    /// the keyboard: a field that kept the keys after its search was ended,
    /// because the content has nothing to focus, gets no focus transition to
    /// start one by.
    ///
    /// Both closures hold this object alone, so the binding is the same to a
    /// memo from one evaluation of the modifier to the next.
    var fieldText: Binding<String> {
        Binding(get: { [self] in text?.wrappedValue ?? "" }, set: { [self] in fieldWrote($0) })
    }

    /// Writes the field's edit to the query, and starts the search if the
    /// edit changed it while none was under way.
    private func fieldWrote(_ newText: String) {
        guard let text else { return }
        let before = text.wrappedValue
        text.wrappedValue = newText
        if !isSearching, text.wrappedValue != before, focusIsInField { setPresented(true) }
    }

    /// Moves the focus to the search field: what setting a searchable's
    /// `isPresented` to `true` does. Between frames, where the ring is the
    /// last frame's and complete.
    func focusField() {
        guard let manager = focusManager, let identity = fieldIdentity else { return }
        // Already there, so no focus transition will start the search.
        if focusIsInField {
            setPresented(true)
            return
        }
        guard let id = manager.firstFocusableID(inside: identity) else { return }
        manager.focus(id: id)
    }

    /// What the app writing `isPresented = false` does: the search ends and
    /// the field gives up the keyboard, and the query stays, as on macOS.
    func endPresentation() {
        let fieldHadFocus = focusIsInField
        setPresented(false)
        wasDismissed = true
        if fieldHadFocus { giveKeyboardBack() }
    }

    /// Ending the search: empty the query, end the presentation, and give the
    /// keyboard back.
    ///
    /// The focus move is conditional because the action is callable from
    /// anywhere in the content — a Clear button in a results list is the
    /// canonical shape — and moving focus off a control the user is actually
    /// using would be a bug, not a dismissal.
    func dismiss() {
        let hadText = !(text?.wrappedValue.isEmpty ?? true)
        text?.wrappedValue = ""
        let hadTokens = clearTokens?() ?? false
        let hadQuery = hadText || hadTokens
        let fieldHadFocus = focusIsInField
        setPresented(false)
        wasDismissed = true
        guard fieldHadFocus, let focusManager else { return }
        giveKeyboardBack()
        // When clearing a query is what restores filtered-out content, focus
        // wraps straight back onto the search field before the next pass.
        // Relinquishing lets `endRenderPass()` focus the first restored result
        // (or fall back to the search field when no content controls appear,
        // which does not start the search again: `fieldTookFocus()`).
        if hadQuery, focusIsInField {
            focusManager.relinquishFocus()
        }
    }

    /// Moves the focus out of the field to the *next* focusable, which is the
    /// content: the field is drawn above it, so this is the same step Tab
    /// would take out of the field — and on past the rows under the field, the
    /// scopes, which ending the search hides.
    private func giveKeyboardBack() {
        guard let focusManager else { return }
        focusManager.focusNext()
        // Each step moves the focus on, and the ring holds the field, which is
        // not in the rows, so this ends: at the content, or back at the field
        // where the content has nothing to focus.
        let start = focusManager.currentFocusedID
        while focusIsInAccessories, let before = focusManager.currentFocusedID {
            focusManager.focusNext()
            let now = focusManager.currentFocusedID
            if now == before || now == start { break }
        }
    }

    nonisolated static func == (lhs: SearchDismissal, rhs: SearchDismissal) -> Bool { lhs === rhs }
}

/// What a view inside the search's content may ask of it without depending on
/// this module: a tab view selecting its search tab activates it.
extension SearchDismissal: SearchActivating {
    func activateSearch() { focusField() }

    /// A token is part of the query, as the text is: a field that holds only
    /// tokens is showing their results.
    var hasEmptyQuery: Bool { (text?.wrappedValue.isEmpty ?? true) && hasTokens?() != true }
}

// MARK: - Environment Keys

// ``EnvironmentValues/dismissSearch`` keeps the search it ends, comparable by
// identity, rather than the action itself — in the substrate's
// `.searchDismissal` slot (``FeatureObjectSlot``), not a key of its own.

extension EnvironmentValues {
    /// Environment key for ``EnvironmentValues/isSearching``.
    private struct IsSearchingKey: EnvironmentKey {
        static let defaultValue = false
    }

    /// Whether the user is currently searching — SwiftUI's `\.isSearching`.
    ///
    /// True while the search of an enclosing
    /// ``View/searchable(text:placement:prompt:)-(_,_,LocalizedStringKey)`` is
    /// under way: from the moment its field takes the focus, and on while the
    /// focus moves to the results or the scopes, as long as the query is not
    /// empty; a token counts as much as text does. Escape in the field, its ✗,
    /// ``dismissSearch``, or leaving the field with nothing in it ends it.
    /// Where the content has nothing to focus, the field keeps the keyboard
    /// after Escape, and the search starts again with the next thing typed.
    /// As in SwiftUI it is readable only from that modifier's *content*, which
    /// is what lets results distinguish an empty query from a search nobody
    /// has started.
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
