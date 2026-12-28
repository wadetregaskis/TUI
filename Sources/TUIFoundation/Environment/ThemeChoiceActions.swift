//  🖥️ TUI — A Terminal UI framework for Swift
//  ThemeChoiceActions.swift
//
//  How an app chooses its palette, its border appearance and its control
//  style as it runs: the choices the `t` and `a` keys and the View menu make.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIStyling

// The owner's API-SERVICES (2026-12-28): three small actions in place of the
// managers, which the environment handed out whole. Not saved, as a choice made
// through a manager or by the `t` and `a` keys never was: the View menu's and
// the settings panel's are (`ViewPreferenceOverrides`).
//
// Equal while they reach the same app: a view that reads one is still skipped
// where nothing else of its changed.

// MARK: - Palette

/// An action that chooses the app's palette: the choice the `t` key makes.
///
/// Read it from the environment and call it with a palette, or go through
/// TUI's own with ``next()`` and ``previous()``:
///
/// ```swift
/// struct PaletteButtons: View {
///     @Environment(\.palette) private var palette
///     @Environment(\.choosePalette) private var choosePalette
///
///     var body: some View {
///         HStack {
///             Text(palette.name)
///             Button("Next") { choosePalette.next() }
///             Button("Amber") { choosePalette(SystemPalette(.amber)) }
///         }
///     }
/// }
/// ```
///
/// The palette in force is ``EnvironmentValues/palette``, as ever. The choice is
/// drawn everywhere from the next frame, and holds until the next choice or the
/// end of the run: it isn't saved, as one from the View menu or the settings
/// panel is. Where a scene states a palette of its own, with `.palette(_:)` or
/// `.theme(_:)`, that one is drawn whatever is chosen here.
///
/// Outside a running app, such as in a preview or a test of one view, it does
/// nothing.
public struct ChoosePaletteAction: Sendable, Equatable {
    /// The app's choice, or `nil` outside a running app.
    private let manager: ThemeManager<any Palette>?

    /// The action that chooses through `manager`.
    package init(manager: ThemeManager<any Palette>?) {
        self.manager = manager
    }

    /// Chooses `palette` for the app.
    ///
    /// - Parameter palette: The palette: one of TUI's, or one of your own.
    @MainActor
    public func callAsFunction(_ palette: any Palette) {
        manager?.setCurrent(palette)
    }

    /// Chooses the next of TUI's own palettes, as the `t` key does: the first
    /// after the last.
    ///
    /// From a palette of your own, it goes on from the last of TUI's that was
    /// chosen.
    @MainActor
    public func next() {
        manager?.cycleNext()
    }

    /// Chooses the previous of TUI's own palettes: the last before the first.
    @MainActor
    public func previous() {
        manager?.cyclePrevious()
    }

    // Not `==`: an explicit `==` is one more overload in every `a == b` an importer type-checks (Q-API-1, 2026-12-13).
    /// Whether the two reach the same app, or are both outside one.
    @_implements(Equatable, ==(_:_:))
    public static func _isEqual(_ lhs: Self, _ rhs: Self) -> Bool {
        lhs.manager === rhs.manager
    }
}

// MARK: - Appearance

/// An action that chooses the app's border appearance: the choice the `a` key
/// makes.
///
/// Read it from the environment and call it with an ``Appearance``, or go
/// through TUI's own with ``next()`` and ``previous()``:
///
/// ```swift
/// struct BorderButtons: View {
///     @Environment(\.chooseAppearance) private var chooseAppearance
///
///     var body: some View {
///         HStack {
///             Button("Next Border") { chooseAppearance.next() }
///             Button("Heavy") { chooseAppearance(.heavy) }
///         }
///     }
/// }
/// ```
///
/// The appearance in force is ``EnvironmentValues/appearance``. The choice holds
/// as a ``ChoosePaletteAction``'s does: everywhere, from the next frame until the
/// next choice or the end of the run, and not saved. Where a scene states an
/// appearance of its own, with `.appearance(_:)`, that one is drawn.
///
/// Outside a running app it does nothing.
public struct ChooseAppearanceAction: Sendable, Equatable {
    /// The app's choice, or `nil` outside a running app.
    private let manager: ThemeManager<Appearance>?

    /// The action that chooses through `manager`.
    package init(manager: ThemeManager<Appearance>?) {
        self.manager = manager
    }

    /// Chooses `appearance` for the app.
    ///
    /// - Parameter appearance: The appearance: one of TUI's, or one of your own.
    @MainActor
    public func callAsFunction(_ appearance: Appearance) {
        manager?.setCurrent(appearance)
    }

    /// Chooses the next of TUI's own appearances, as the `a` key does: the first
    /// after the last.
    ///
    /// From an appearance of your own, it goes on from the last of TUI's that
    /// was chosen.
    @MainActor
    public func next() {
        manager?.cycleNext()
    }

    /// Chooses the previous of TUI's own appearances: the last before the first.
    @MainActor
    public func previous() {
        manager?.cyclePrevious()
    }

    // Not `==`: an explicit `==` is one more overload in every `a == b` an importer type-checks (Q-API-1, 2026-12-13).
    /// Whether the two reach the same app, or are both outside one.
    @_implements(Equatable, ==(_:_:))
    public static func _isEqual(_ lhs: Self, _ rhs: Self) -> Bool {
        lhs.manager === rhs.manager
    }
}

// MARK: - ControlStyle

/// An action that chooses how the app's controls draw their faces: the choice
/// View ▸ Control Style ▸ makes.
///
/// Read it from the environment and call it with a ``ControlStyle``, or go
/// through those the menu offers with ``next()`` and ``previous()``:
///
/// ```swift
/// @Environment(\.chooseControlStyle) private var chooseControlStyle
///
/// Button("Line Controls") { chooseControlStyle(.lines) }
/// ```
///
/// The style in force is ``EnvironmentValues/controlStyle``. The choice holds as
/// a ``ChoosePaletteAction``'s does: everywhere, from the next frame until the
/// next choice or the end of the run, and not saved. Where a scene or a view
/// states a style of its own, with `.environment(\.controlStyle, …)` or
/// `.controlStyle(_:)`, that one is drawn.
///
/// Outside a running app it does nothing.
public struct ChooseControlStyleAction: Sendable, Equatable {
    /// The app's choice, or `nil` outside a running app.
    private let manager: ThemeManager<ControlStyle>?

    /// The action that chooses through `manager`.
    package init(manager: ThemeManager<ControlStyle>?) {
        self.manager = manager
    }

    /// Chooses `style` for the app.
    ///
    /// - Parameter style: The control style.
    @MainActor
    public func callAsFunction(_ style: ControlStyle) {
        manager?.setCurrent(style)
    }

    /// Chooses the next of TUI's own control styles: the first
    /// after the last.
    ///
    /// From a style the menu does not offer, it goes on from the last that it
    /// does.
    @MainActor
    public func next() {
        manager?.cycleNext()
    }

    /// Chooses the previous of TUI's own control styles: the last before the first.
    @MainActor
    public func previous() {
        manager?.cyclePrevious()
    }

    // Not `==`: an explicit `==` is one more overload in every `a == b` an importer type-checks (Q-API-1, 2026-12-13).
    /// Whether the two reach the same app, or are both outside one.
    @_implements(Equatable, ==(_:_:))
    public static func _isEqual(_ lhs: Self, _ rhs: Self) -> Bool {
        lhs.manager === rhs.manager
    }
}

// MARK: - Environment

extension EnvironmentValues {
    /// An action that chooses the app's palette: see ``ChoosePaletteAction``.
    public var choosePalette: ChoosePaletteAction {
        ChoosePaletteAction(manager: paletteManager)
    }

    /// An action that chooses the app's border appearance: see
    /// ``ChooseAppearanceAction``.
    public var chooseAppearance: ChooseAppearanceAction {
        ChooseAppearanceAction(manager: appearanceManager)
    }

    /// An action that chooses the app's control style: see
    /// ``ChooseControlStyleAction``.
    public var chooseControlStyle: ChooseControlStyleAction {
        ChooseControlStyleAction(manager: controlStyleManager)
    }
}
