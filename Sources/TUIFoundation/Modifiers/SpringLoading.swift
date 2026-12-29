//  🖥️ TUI — A Terminal UI framework for Swift
//  SpringLoading.swift
//
//  SwiftUI's spring loading: a control that a drag pauses over is activated,
//  so the drag can reveal its own destination — a folder list, another tab —
//  without being let go of.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

// MARK: - SpringLoadingBehavior

/// Whether a control a drag pauses over springs open — activates — while the
/// drag goes on.
///
/// Pass one to ``View/springLoadingBehavior(_:)``, or to
/// ``TabContent/springLoadingBehavior(_:)`` on a tab.
public struct SpringLoadingBehavior: Hashable, Sendable {
    private enum Kind: Hashable, Sendable { case automatic, enabled, disabled }
    private let kind: Kind

    // Default spring-loading participation verified against SwiftUI on macOS 15.8.
    /// Each kind of view does what it does by default.
    ///
    /// A tab spring-loads, while a button, link, navigation link and
    /// disclosure group do not unless given ``enabled``.
    public static let automatic = Self(kind: .automatic)

    /// Every view that can spring-load does.
    public static let enabled = Self(kind: .enabled)

    /// No view spring-loads, not even a tab.
    public static let disabled = Self(kind: .disabled)

    /// Whether a view that spring-loads by default when `byDefault` says so
    /// spring-loads under this behaviour.
    package func allows(byDefault: Bool) -> Bool {
        switch kind {
        case .automatic: byDefault
        case .enabled: true
        case .disabled: false
        }
    }
}

extension EnvironmentValues {
    private struct SpringLoadingBehaviorKey: EnvironmentKey {
        static let defaultValue = SpringLoadingBehavior.automatic
    }

    /// Whether the views here spring-load — set with
    /// ``View/springLoadingBehavior(_:)``.
    ///
    /// Under `enabled`, every view that can spring-load does; under
    /// `disabled`, none does. Under `automatic`, each does what it does by
    /// default: a ``TabView``'s tabs spring-load, and a ``Button`` does not.
    public internal(set) var springLoadingBehavior: SpringLoadingBehavior {
        get { self[SpringLoadingBehaviorKey.self] }
        set { self[SpringLoadingBehaviorKey.self] = newValue }
    }
}

// MARK: - The modifier

extension View {
    /// Turns spring loading on or off for the controls in this view.
    ///
    /// A control that spring-loads acts on a pause in a drag: hold the pointer
    /// still over it for the spring-loading delay and it activates, as a click
    /// would, while the drag carries on. It suits a control that opens or
    /// shows something — a folder list, another tab — so the drag can reach a
    /// destination that was hidden when it began:
    ///
    /// ```swift
    /// Button {
    ///     showFolders = true
    /// } label: {
    ///     Label("Show Folders", systemImage: "folder")
    /// }
    /// .springLoadingBehavior(.enabled)
    /// ```
    ///
    /// The views that spring-load match macOS's defaults: a ``Button`` in any
    /// style, a ``NavigationLink``, a ``Link``, a `.button` ``Toggle``, a
    /// ``DisclosureGroup``'s header (which opens or closes it) and a segmented
    /// ``Picker``'s segments, all only under `.enabled`; and, as SwiftUI
    /// documents, a ``TabView``'s tabs, which spring-load unless told
    /// `.disabled`. A ``Menu``, a menu or radio-group
    /// ``Picker`` and a checkbox ``Toggle`` never do. While the pause runs
    /// the control draws as hovered, and as it fires as pressed, as macOS
    /// highlights it. The pause is the user's spring-loading delay where
    /// TUI can read it and half a second otherwise
    /// (``View/springLoadingDelay(_:)``); moving to another
    /// cell starts it again, and a view activates once each time the pointer
    /// arrives on it — a disclosure group opened by a pause does not shut on
    /// the next one.
    ///
    /// The keyboard needs no pause: while a drag is in flight, Tab still moves
    /// the focus and Return or Space still activates the focused control, so a
    /// keyboard reaches whatever a pause would.
    ///
    /// The innermost setting wins. `disabled(_:)` adds up, so one `true`
    /// further out disables everything inside; this one does not, so the
    /// button here spring-loads despite the `.disabled` around it:
    ///
    /// ```swift
    /// HStack {
    ///     Button {
    ///         showFolders = true
    ///     } label: {
    ///         Label("Show Folders", systemImage: "folder")
    ///     }
    ///     .springLoadingBehavior(.enabled)
    ///
    ///     ...
    /// }
    /// .springLoadingBehavior(.disabled)
    /// ```
    ///
    /// - Parameter behavior: On, off, or each view's default. Where no view
    ///   sets one, it is `.automatic`.
    /// - Returns: A view whose spring-loading views follow `behavior`.
    nonisolated public func springLoadingBehavior(_ behavior: SpringLoadingBehavior) -> some View {
        environment(\.springLoadingBehavior, behavior)
    }
}
