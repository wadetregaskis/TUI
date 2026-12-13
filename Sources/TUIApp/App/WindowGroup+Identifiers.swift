//  🖥️ TUI — A Terminal UI framework for Swift
//  WindowGroup+Identifiers.swift
//
//  The window group's titled and identified forms: an identifier that
//  `openWindow` opens its windows by, and a title.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

extension WindowGroup {
    /// Makes an untitled window group with the identifier that opens its
    /// windows — mirrors SwiftUI's `init(id:makeContent:)`.
    ///
    /// ``EnvironmentValues/openWindow`` opens a new window of the group by
    /// `id`, over the window in front.
    ///
    /// - Parameters:
    ///   - id: The name ``EnvironmentValues/openWindow`` opens the group's
    ///     windows by. Give each scene its own.
    ///   - makeContent: Builds the views of each window the group opens.
    public init(id: String, @ViewBuilder makeContent: @escaping () -> Content) {
        self.init(title: nil, id: id, makeContent: makeContent)
    }

    /// Makes a window group from a ``Text`` title and the identifier that opens
    /// its windows — mirrors SwiftUI's `init(_:id:makeContent:)`.
    ///
    /// - Parameters:
    ///   - title: The ``Text`` title of the group's windows.
    ///   - id: The name ``EnvironmentValues/openWindow`` opens the group's
    ///     windows by. Give each scene its own.
    ///   - makeContent: Builds the views of each window the group opens.
    public init(_ title: Text, id: String, @ViewBuilder makeContent: @escaping () -> Content) {
        self.init(title: title, id: id, makeContent: makeContent)
    }

    /// Makes a window group from a localised title and the identifier that
    /// opens its windows — mirrors SwiftUI's `init(_:id:makeContent:)`.
    ///
    /// - Parameters:
    ///   - titleKey: The key for the localized title of the group's windows.
    ///   - id: The name ``EnvironmentValues/openWindow`` opens the group's
    ///     windows by. Give each scene its own.
    ///   - makeContent: Builds the views of each window the group opens.
    public init(_ titleKey: LocalizedStringKey, id: String, @ViewBuilder makeContent: @escaping () -> Content) {
        self.init(title: Text(titleKey), id: id, makeContent: makeContent)
    }

    /// Makes a window group from a title string and the identifier that opens
    /// its windows — mirrors SwiftUI's `init(_:id:makeContent:)`.
    ///
    /// Generic over `StringProtocol`, as SwiftUI's is, and disfavoured, so a
    /// string literal binds to the localized form above.
    ///
    /// - Parameters:
    ///   - title: The title of the group's windows, shown as written.
    ///   - id: The name ``EnvironmentValues/openWindow`` opens the group's
    ///     windows by. Give each scene its own.
    ///   - makeContent: Builds the views of each window the group opens.
    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, id: String, @ViewBuilder makeContent: @escaping () -> Content) {
        self.init(title: Text(title), id: id, makeContent: makeContent)
    }

    /// Makes a window group from a ``Text`` title — mirrors SwiftUI's
    /// `init(_:makeContent:)`.
    ///
    /// - Parameters:
    ///   - title: The ``Text`` title of the group's windows.
    ///   - makeContent: Builds the views of each window the group opens.
    public init(_ title: Text, @ViewBuilder makeContent: @escaping () -> Content) {
        self.init(title: title, id: nil, makeContent: makeContent)
    }

    /// Makes a window group from a localised title — mirrors SwiftUI's
    /// `init(_:makeContent:)`.
    ///
    /// - Parameters:
    ///   - titleKey: The key for the localized title of the group's windows.
    ///   - makeContent: Builds the views of each window the group opens.
    public init(_ titleKey: LocalizedStringKey, @ViewBuilder makeContent: @escaping () -> Content) {
        self.init(title: Text(titleKey), id: nil, makeContent: makeContent)
    }

    /// Makes a window group from a title string — mirrors SwiftUI's
    /// `init(_:makeContent:)`, disfavoured so a literal is a localized key.
    ///
    /// - Parameters:
    ///   - title: The title of the group's windows, shown as written.
    ///   - makeContent: Builds the views of each window the group opens.
    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, @ViewBuilder makeContent: @escaping () -> Content) {
        self.init(title: Text(title), id: nil, makeContent: makeContent)
    }
}

// MARK: - A Window Scene

extension WindowGroup: WindowScene {
    var windowTitle: Text? { title }

    var opensOneWindow: Bool { false }

    var presentedValueType: Any.Type? {
        (Content.self as? any PresentingWindowContent.Type)?.presentedValueType
    }
}
