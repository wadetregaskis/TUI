//  🖥️ TUI — A Terminal UI framework for Swift
//  AppearanceEnvironment.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUIStyling

// MARK: - Appearance Environment Key

extension EnvironmentValues {
    // Made `@usableFromInline` in module split step A3.
    /// Environment key for the current appearance.
    ///
    /// `@usableFromInline`, so internal rather than `private`, with its default: the
    /// `@inlinable` accessor reads it.
    @usableFromInline
    struct AppearanceKey: EnvironmentKey {
        @usableFromInline static let defaultValue: Appearance = .default
    }

    /// The current appearance.
    ///
    /// Set an appearance at the app level and it propagates to all child views:
    ///
    /// ```swift
    /// WindowGroup {
    ///     ContentView()
    /// }
    /// .appearance(.rounded)
    /// ```
    ///
    /// Access the appearance in `renderToBuffer(context:)`:
    ///
    /// ```swift
    /// let appearance = context.environment.appearance
    /// let borderStyle = appearance.borderStyle
    /// ```
    @inlinable
    public var appearance: Appearance {
        get { self[AppearanceKey.self] }
        set { self[AppearanceKey.self] = newValue }
    }
}

// MARK: - AppearanceManager Environment Key

extension EnvironmentValues {
    /// Environment key for the appearance manager.
    private struct AppearanceManagerKey: EnvironmentKey {
        static var defaultValue: ThemeManager<Appearance>? { nil }
    }

    /// The running app's appearance manager: what the `a` key and an app's
    /// ``chooseAppearance`` choose through.
    ///
    /// `nil` outside a running application. These are the app's own objects,
    /// created by `AppRunner` and published by `RenderLoop.buildEnvironment()`
    /// — so a bare `EnvironmentValues()` (a headless render, a test) has none,
    /// which is the truth: a runtime service is Optional, and absent means
    /// absent, for the reason `notificationService` gives.
    package var appearanceManager: ThemeManager<Appearance>? {
        get { self[AppearanceManagerKey.self] }
        set { self[AppearanceManagerKey.self] = newValue }
    }
}
