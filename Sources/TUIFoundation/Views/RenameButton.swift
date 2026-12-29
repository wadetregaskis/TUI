//  🖥️ TUI — A Terminal UI framework for Swift
//  RenameButton.swift
//
//  SwiftUI's standard rename interaction: `RenameButton` performs whatever
//  `renameAction(_:)` put in the environment, and is disabled where nothing
//  did.
//
//  Created by Wade Tregaskis
//  License: MIT

// MARK: - The action

/// What renaming means in this part of the app, read from the environment.
///
/// Provide it with ``View/renameAction(_:)-(()->Void)``; a ``RenameButton``
/// calls it.
///
/// Not `Sendable`, as SwiftUI's is explicitly not, and it holds the caller's
/// closure as SwiftUI's signature takes it. Not `Equatable` — a closure has no
/// equality — so, as with any
/// environment value that is not, the render memos below the modifier compare
/// it as changed every frame rather than serve a buffer holding the old one.
public struct RenameAction {
    /// What a rename does.
    let action: () -> Void

    /// Starts a rename, by running the closure the environment was given.
    @MainActor
    public func callAsFunction() {
        action()
    }
}

extension EnvironmentValues {
    private struct RenameActionKey: EnvironmentKey {
        static var defaultValue: RenameAction? { nil }
    }

    /// What renaming means here, or `nil` where no
    /// ``View/renameAction(_:)-(()->Void)`` has said.
    public var rename: RenameAction? {
        self[RenameActionKey.self]
    }

    /// The writable side of ``rename``: SwiftUI's is get-only, and set through
    /// the modifier.
    var renameAction: RenameAction? {
        get { self[RenameActionKey.self] }
        set { self[RenameActionKey.self] = newValue }
    }
}

extension View {
    /// Says what renaming does for the views inside this one.
    ///
    /// ```swift
    /// TextField("Name", text: $item.name)
    ///     .focused($isFocused)
    ///     .contextMenu { RenameButton() }
    ///     .renameAction { isFocused = true }
    /// ```
    ///
    /// - Parameter action: What to run when a rename button inside is
    ///   pressed or clicked.
    /// - Returns: A view whose rename buttons perform `action`.
    nonisolated public func renameAction(_ action: @escaping () -> Void) -> some View {
        environment(\.renameAction, RenameAction(action: action))
    }

    /// Makes renaming, for the views inside this one, move the focus to the
    /// field `isFocused` is bound to.
    ///
    /// - Parameter isFocused: The focus state the rename sets to `true`.
    /// - Returns: A view whose rename buttons focus that field.
    nonisolated public func renameAction(_ isFocused: FocusState<Bool>.Binding) -> some View {
        renameAction { isFocused.wrappedValue = true }
    }
}

// MARK: - The button

/// A Rename button, which starts whatever rename the environment describes.
///
/// It finds its action in the environment — set it with
/// ``View/renameAction(_:)-(()->Void)`` — and is disabled where none was set.
///
/// ```swift
/// Text(item.name)
///     .contextMenu {
///         RenameButton()
///     }
///     .renameAction { isRenaming = true }
/// ```
public struct RenameButton<Label: View> {
    let label: Label

    @Environment(\.rename) private var rename

    /// The views that make up this one.
    @MainActor @ViewBuilder public var body: some View {
        Button {
            rename?()
        } label: {
            label
        }
        .disabled(rename == nil)
    }
}
extension RenameButton: View {}

extension RenameButton where Label == TUIFoundation.Label<Text, Image> {
    /// Creates a rename button, titled "Rename" in the current language.
    public init() {
        self.label = TUIFoundation.Label {
            Text(localized: LocalizationKey.Button.rename)
        } icon: {
            Image(systemName: "pencil")
        }
    }
}

// MARK: - Environment without reflection

@MainActor extension RenameButton: ResolvesOwnEnvironment {
    package func resolveOwnEnvironment(_ environment: EnvironmentValues) {
        _rename.resolveEnvironment(environment)
    }
}
