//  🖥️ TUI — A Terminal UI framework for Swift
//  AlertActions.swift
//
//  How a dialog finds its buttons in the actions builder the app wrote.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

// MARK: - An action

// Probe: Tools/SwiftUIProbes/Menu items and alert buttons/alert.out.
/// One of a dialog's actions: its button, and what the modifiers written on
/// the button say that the dialog keeps.
///
/// A dialog draws each action's button itself, so the modifiers written on one
/// are looked through to find it — and a macOS alert, read back on 15.8, keeps
/// two of them: `.disabled`, which disables its button, and
/// `.keyboardShortcut`, which gives its button that key equivalent — Return for
/// `.defaultAction`, Escape for `.cancelAction`. `.help`, `.tint` and
/// `.foregroundStyle` show nothing there, and are left out here too. TUI's own
/// `.keyboardShortcutFallback` is kept with the shortcut it stands in for.
@MainActor
struct AlertAction {
    /// The button, disabled where a modifier written on it said so.
    let button: Button

    /// The keyboard shortcut written on the button — the innermost, as the
    /// control would claim it — put back on it where the dialog draws it.
    let shortcut: KeyboardShortcut?

    /// The fallback written on the button
    /// (``View/keyboardShortcutFallback(_:)-(KeyboardShortcut?)``), the
    /// innermost, put back on it with its shortcut.
    let fallback: KeyboardShortcut?

    init(_ button: Button, shortcut: KeyboardShortcut? = nil, fallback: KeyboardShortcut? = nil) {
        self.button = button
        self.shortcut = shortcut
        self.fallback = fallback
    }

    /// The button's role.
    var role: ButtonRole? { button.role }

    /// Whether the action can be chosen.
    var isDisabled: Bool { button.isDisabled }

    /// The view the dialog draws: the button, carrying its shortcut and its
    /// fallback.
    var view: some View { button.keyboardShortcut(shortcut).keyboardShortcutFallback(fallback) }

    /// ``view``, preferring the focus in `namespace` where `prefersFocus`: the
    /// button the dialog opens with the focus on (``Swift/Array/initialFocusIndex``).
    func view(prefersFocus: Bool, in namespace: Namespace.ID) -> some View {
        view.prefersDefaultFocus(prefersFocus, in: namespace)
    }

    /// This action, running `action` instead of its own.
    func running(_ action: @escaping () -> Void) -> Self {
        Self(Button(button, action: action), shortcut: shortcut, fallback: fallback)
    }

    /// This action as the modifiers outside it say: disabled where one
    /// disabled it, which nothing further in can undo, and carrying their
    /// shortcut and fallback where it states none of its own.
    func modified(disabled: Bool, shortcut outer: KeyboardShortcut?, fallback outerFallback: KeyboardShortcut?) -> Self {
        let button = disabled && !button.isDisabled ? button.disabled(true) : button
        return Self(button, shortcut: shortcut ?? outer, fallback: fallback ?? outerFallback)
    }
}

@MainActor
extension [AlertAction] {
    /// The action Escape answers the dialog with: the `.cancel`-role one, or
    /// failing that one carrying `.keyboardShortcut(.cancelAction)`, as a macOS
    /// alert gives that button Escape (read back on 15.8) — and neither when it
    /// is disabled, since it cannot be chosen.
    var escapeAction: AlertAction? { escapeActionIndex.map { self[$0] } }

    /// Where ``escapeAction`` is.
    private var escapeActionIndex: Int? {
        firstIndex { $0.role == .cancel && !$0.isDisabled }
            ?? firstIndex { $0.shortcut == .cancelAction && !$0.isDisabled }
    }

    // Probe: Tools/SwiftUIProbes/Menu items and alert buttons/alert.out and
    // dialog.out (macOS 15.8): sets b and e make the first button the default,
    // set d (a destructive button first) makes none, and set f keeps a disabled
    // marked default as the default.
    /// Where the dialog's default button is, as a macOS alert or confirmation
    /// dialog chooses it: the first marked `.keyboardShortcut(.defaultAction)`,
    /// enabled or not; where none is marked, the first button that answers
    /// neither as Cancel (the `.cancel` role) nor to Escape
    /// (`.keyboardShortcut(.cancelAction)`), unless that one is destructive,
    /// when the dialog has none. `nil` for none.
    var defaultActionIndex: Int? {
        if let marked = firstIndex(where: { $0.shortcut == .defaultAction }) { return marked }
        guard let first = firstIndex(where: { $0.role != .cancel && $0.shortcut != .cancelAction }) else {
            return nil
        }
        return self[first].role == .destructive ? nil : first
    }

    // The owner's ruling (2026-12-20) on B-MENUS-1: a dialog opens on its
    // default button, as a Mac's does, not on Cancel.
    /// Where the button the dialog opens with the focus on is: its default
    /// button (``defaultActionIndex``) where that can be chosen; otherwise the
    /// one Escape answers with (``escapeAction``) — a dialog with no default
    /// button, one whose default is disabled, or one with only a Cancel. `nil`
    /// where neither can take it, and the focus goes to the first button that
    /// can.
    var initialFocusIndex: Int? {
        if let index = defaultActionIndex, !self[index].isDisabled { return index }
        return escapeActionIndex
    }
}

// MARK: - Button Provider Protocol

/// A view that is a dialog's actions, as given: a `Button`, or the actions
/// the dialog presenters wrap round the app's to add their own.
@MainActor
protocol ButtonProvider {
    /// The actions this view is, resolved in `context`.
    func extractActions(in context: RenderContext) -> [AlertAction]
}

/// Identity tag for resolving a dialog's actions, a step in from the dialog,
/// so a view of the app's own among them keeps its `@State` apart.
private enum AlertActionsID {}

// Dropped members reported: owner ruling RC5.
/// The actions an alert's `actions` builder produced, in declaration order.
///
/// Resolved as ``Group/init(subviews:transform:)`` resolves members
/// (`subviewGroups(of:in:)`), so a button is found wherever it is written —
/// in an `if`/`else`, a `Group`, a `ForEach`, a view of the app's own — and
/// behind the modifiers written on it, as SwiftUI keeps "a Button … wherever in
/// the builder it was written". Of those modifiers the dialog keeps what a
/// macOS alert keeps, `.disabled` and `.keyboardShortcut` (``AlertAction``):
/// it draws the button itself, so the others are looked through and left. A
/// member that is no button is left out, as SwiftUI leaves out what an alert
/// cannot show — reported where SwiftUI's shows it, a text field or a toggle
/// (``DroppedMember``).
///
/// Shared by ``_AlertPanelCore``, which lays them out, and
/// ``AlertPresentationModifier``, which needs the one that answers Escape.
@MainActor
func alertActions(from view: some View, in context: RenderContext) -> [AlertAction] {
    if let provider = view as? ButtonProvider {
        let extracted = provider.extractActions(in: context)
        return context.environment.isEnabled
            ? extracted
            : extracted.map { $0.modified(disabled: true, shortcut: nil, fallback: nil) }
    }
    let scope = context.withChildIdentity(type: AlertActionsID.self)
    var actions: [AlertAction] = []
    for group in subviewGroups(of: view, in: scope) {
        for member in group.members {
            // The context each modifier passed on the way in hands its
            // content, for what it publishes (`\.isEnabled`). A throwaway walk,
            // with no render cache: an environment modifier notes the value it
            // sets for the caches below, compared once a pass, so a note made
            // here would answer for the drawn walk's; and nothing it passes is
            // memoised.
            var walk = scope
            walk.renderCache = nil
            walk.environment.renderCache = nil
            var current = member.memberView
            // What the modifiers passed on the way in said, outermost first.
            var disabled = !walk.environment.isEnabled
            var shortcut: KeyboardShortcut?
            var fallback: KeyboardShortcut?
            while true {
                if let provider = current as? ButtonProvider {
                    actions += provider.extractActions(in: walk).map {
                        $0.modified(disabled: disabled, shortcut: shortcut, fallback: fallback)
                    }
                    break
                }
                if let disabling = current as? any ContentDisabling, disabling.disablesContent {
                    disabled = true
                }
                // Walking in, so a later one is nearer the button — the one it
                // would claim. A `nil` leaves the one further out in force.
                if let binding = current as? any KeyboardShortcutBinding {
                    if let bound = binding.boundShortcut { shortcut = bound }
                    if let bound = binding.boundFallback { fallback = bound }
                }
                if let wrapper = current as? any SingleContentWrapper {
                    walk = wrapper.wrappedContentContext(walk) ?? walk
                    if !walk.environment.isEnabled { disabled = true }
                    current = wrapper.wrappedContent
                } else if let row = current as? any _ValueMemoWrapping {
                    // A `ForEach` row of an equatable element, memoized.
                    current = row.memoizedContent
                } else {
                    // No button. Left out quietly where SwiftUI leaves it out
                    // too; a control SwiftUI's alert shows is a gap, and said
                    // so (owner ruling RC5).
                    if current is any AlertActionControl {
                        DroppedMember.report(
                            current, leftOutBy: "alert(_:isPresented:actions:)",
                            because:
                                "a TUI alert or confirmation dialog shows only buttons. Ask for the value in a sheet instead.")
                    }
                    break
                }
            }
        }
    }
    return actions
}

// MARK: - ButtonProvider Conformances

@MainActor extension Button: ButtonProvider {
    func extractActions(in context: RenderContext) -> [AlertAction] {
        [AlertAction(self)]
    }
}
