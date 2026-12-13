//  🖥️ TUI — A Terminal UI framework for Swift
//  WindowGroup+PresentedData.swift
//
//  The window group's `for:` initializers: a group whose windows each present
//  a value, opened by `openWindow(value:)`.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

// A group that presents data, in SwiftUI's sixteen spellings: with or without
// an identifier, a title of three kinds or none, and an optional binding or a
// default value. Each is one line onto `init(title:id:content:)`.

extension WindowGroup {
    /// Makes a window group whose windows each present a value — mirrors
    /// SwiftUI's `init(for:content:)`.
    ///
    /// Each window presents a value of `type`: the one
    /// ``EnvironmentValues/openWindow`` opened it with
    /// (`openWindow(value:)`), or `nil` for a window opened at launch or by
    /// identifier. Opening a value a window presents already brings that window
    /// to the front.
    ///
    /// - Parameters:
    ///   - type: The type of value each of the group's windows presents.
    ///   - content: Builds the views of each window the group opens, from a
    ///     binding to the value that window presents.
    public init<D, C>(for type: D.Type, @ViewBuilder content: @escaping (Binding<D?>) -> C)
    where Content == PresentedWindowContent<D, C>, D: Decodable & Encodable & Hashable, C: View {
        self.init(title: nil, id: nil, content: PresentedWindowContent(present: content, defaultValue: nil))
    }

    /// Makes a window group whose windows each present a value, falling back
    /// to a default — mirrors SwiftUI's `init(for:content:defaultValue:)`.
    ///
    /// A window opened with no value presents `defaultValue()`.
    ///
    /// - Parameters:
    ///   - type: The type of value each of the group's windows presents.
    ///   - content: Builds the views of each window the group opens, from a
    ///     binding to the value that window presents.
    ///   - defaultValue: A closure that returns the value a window opened with
    ///     none presents.
    public init<D, C>(
        for type: D.Type = D.self, @ViewBuilder content: @escaping (Binding<D>) -> C,
        defaultValue: @escaping () -> D
    ) where Content == PresentedWindowContent<D, C>, D: Decodable & Encodable & Hashable, C: View {
        self.init(title: nil, id: nil, content: .defaulting(content, to: defaultValue))
    }

    /// Makes an untitled window group, with the identifier that opens its
    /// windows, whose windows each present a value — mirrors SwiftUI's
    /// `init(id:for:content:)`.
    ///
    /// - Parameters:
    ///   - id: The name ``EnvironmentValues/openWindow`` opens the group's
    ///     windows by. Give each scene its own.
    ///   - type: The type of value each of the group's windows presents.
    ///   - content: Builds the views of each window the group opens, from a
    ///     binding to the value that window presents.
    public init<D, C>(id: String, for type: D.Type, @ViewBuilder content: @escaping (Binding<D?>) -> C)
    where Content == PresentedWindowContent<D, C>, D: Decodable & Encodable & Hashable, C: View {
        self.init(title: nil, id: id, content: PresentedWindowContent(present: content, defaultValue: nil))
    }

    /// Makes an untitled window group, with the identifier that opens its
    /// windows, whose windows each present a value or a default — mirrors
    /// SwiftUI's `init(id:for:content:defaultValue:)`.
    ///
    /// - Parameters:
    ///   - id: The name ``EnvironmentValues/openWindow`` opens the group's
    ///     windows by. Give each scene its own.
    ///   - type: The type of value each of the group's windows presents.
    ///   - content: Builds the views of each window the group opens, from a
    ///     binding to the value that window presents.
    ///   - defaultValue: A closure that returns the value a window opened with
    ///     none presents.
    public init<D, C>(
        id: String, for type: D.Type = D.self, @ViewBuilder content: @escaping (Binding<D>) -> C,
        defaultValue: @escaping () -> D
    ) where Content == PresentedWindowContent<D, C>, D: Decodable & Encodable & Hashable, C: View {
        self.init(title: nil, id: id, content: .defaulting(content, to: defaultValue))
    }
}

// MARK: - Titled

extension WindowGroup {
    /// Makes a window group from a ``Text`` title, whose windows each present a
    /// value — mirrors SwiftUI's `init(_:for:content:)`.
    ///
    /// - Parameters:
    ///   - title: The ``Text`` title of the group's windows.
    ///   - type: The type of value each of the group's windows presents.
    ///   - content: Builds the views of each window the group opens, from a
    ///     binding to the value that window presents.
    public init<D, C>(_ title: Text, for type: D.Type, @ViewBuilder content: @escaping (Binding<D?>) -> C)
    where Content == PresentedWindowContent<D, C>, D: Decodable & Encodable & Hashable, C: View {
        self.init(title: title, id: nil, content: PresentedWindowContent(present: content, defaultValue: nil))
    }

    /// Makes a window group from a localised title, whose windows each present
    /// a value — mirrors SwiftUI's `init(_:for:content:)`.
    ///
    /// - Parameters:
    ///   - titleKey: The key for the localized title of the group's windows.
    ///   - type: The type of value each of the group's windows presents.
    ///   - content: Builds the views of each window the group opens, from a
    ///     binding to the value that window presents.
    public init<D, C>(
        _ titleKey: LocalizedStringKey, for type: D.Type, @ViewBuilder content: @escaping (Binding<D?>) -> C
    ) where Content == PresentedWindowContent<D, C>, D: Decodable & Encodable & Hashable, C: View {
        self.init(title: Text(titleKey), id: nil, content: PresentedWindowContent(present: content, defaultValue: nil))
    }

    /// Makes a window group from a title string, whose windows each present a
    /// value — mirrors SwiftUI's `init(_:for:content:)`, disfavoured so a
    /// literal is a key.
    ///
    /// - Parameters:
    ///   - title: The title of the group's windows, shown as written.
    ///   - type: The type of value each of the group's windows presents.
    ///   - content: Builds the views of each window the group opens, from a
    ///     binding to the value that window presents.
    @_disfavoredOverload
    public init<S, D, C>(_ title: S, for type: D.Type, @ViewBuilder content: @escaping (Binding<D?>) -> C)
    where Content == PresentedWindowContent<D, C>, S: StringProtocol, D: Decodable & Encodable & Hashable, C: View {
        self.init(title: Text(title), id: nil, content: PresentedWindowContent(present: content, defaultValue: nil))
    }

    /// Makes a window group from a ``Text`` title, whose windows each present a
    /// value or a default — mirrors SwiftUI's
    /// `init(_:for:content:defaultValue:)`.
    ///
    /// - Parameters:
    ///   - title: The ``Text`` title of the group's windows.
    ///   - type: The type of value each of the group's windows presents.
    ///   - content: Builds the views of each window the group opens, from a
    ///     binding to the value that window presents.
    ///   - defaultValue: A closure that returns the value a window opened with
    ///     none presents.
    public init<D, C>(
        _ title: Text, for type: D.Type = D.self, @ViewBuilder content: @escaping (Binding<D>) -> C,
        defaultValue: @escaping () -> D
    ) where Content == PresentedWindowContent<D, C>, D: Decodable & Encodable & Hashable, C: View {
        self.init(title: title, id: nil, content: .defaulting(content, to: defaultValue))
    }

    /// Makes a window group from a localised title, whose windows each present
    /// a value or a default — mirrors SwiftUI's
    /// `init(_:for:content:defaultValue:)`.
    ///
    /// - Parameters:
    ///   - titleKey: The key for the localized title of the group's windows.
    ///   - type: The type of value each of the group's windows presents.
    ///   - content: Builds the views of each window the group opens, from a
    ///     binding to the value that window presents.
    ///   - defaultValue: A closure that returns the value a window opened with
    ///     none presents.
    public init<D, C>(
        _ titleKey: LocalizedStringKey, for type: D.Type = D.self,
        @ViewBuilder content: @escaping (Binding<D>) -> C, defaultValue: @escaping () -> D
    ) where Content == PresentedWindowContent<D, C>, D: Decodable & Encodable & Hashable, C: View {
        self.init(title: Text(titleKey), id: nil, content: .defaulting(content, to: defaultValue))
    }

    /// Makes a window group from a title string, whose windows each present a
    /// value or a default — mirrors SwiftUI's
    /// `init(_:for:content:defaultValue:)`, disfavoured so a literal is a key.
    ///
    /// - Parameters:
    ///   - title: The title of the group's windows, shown as written.
    ///   - type: The type of value each of the group's windows presents.
    ///   - content: Builds the views of each window the group opens, from a
    ///     binding to the value that window presents.
    ///   - defaultValue: A closure that returns the value a window opened with
    ///     none presents.
    @_disfavoredOverload
    public init<S, D, C>(
        _ title: S, for type: D.Type = D.self, @ViewBuilder content: @escaping (Binding<D>) -> C,
        defaultValue: @escaping () -> D
    ) where Content == PresentedWindowContent<D, C>, S: StringProtocol, D: Decodable & Encodable & Hashable, C: View {
        self.init(title: Text(title), id: nil, content: .defaulting(content, to: defaultValue))
    }
}

// MARK: - Titled, With an Identifier

extension WindowGroup {
    /// Makes a window group from a ``Text`` title and the identifier that opens
    /// its windows, which each present a value — mirrors SwiftUI's
    /// `init(_:id:for:content:)`.
    ///
    /// - Parameters:
    ///   - title: The ``Text`` title of the group's windows.
    ///   - id: The name ``EnvironmentValues/openWindow`` opens the group's
    ///     windows by. Give each scene its own.
    ///   - type: The type of value each of the group's windows presents.
    ///   - content: Builds the views of each window the group opens, from a
    ///     binding to the value that window presents.
    public init<D, C>(
        _ title: Text, id: String, for type: D.Type, @ViewBuilder content: @escaping (Binding<D?>) -> C
    ) where Content == PresentedWindowContent<D, C>, D: Decodable & Encodable & Hashable, C: View {
        self.init(title: title, id: id, content: PresentedWindowContent(present: content, defaultValue: nil))
    }

    /// Makes a window group from a localised title and the identifier that
    /// opens its windows, which each present a value — mirrors SwiftUI's
    /// `init(_:id:for:content:)`.
    ///
    /// - Parameters:
    ///   - titleKey: The key for the localized title of the group's windows.
    ///   - id: The name ``EnvironmentValues/openWindow`` opens the group's
    ///     windows by. Give each scene its own.
    ///   - type: The type of value each of the group's windows presents.
    ///   - content: Builds the views of each window the group opens, from a
    ///     binding to the value that window presents.
    public init<D, C>(
        _ titleKey: LocalizedStringKey, id: String, for type: D.Type,
        @ViewBuilder content: @escaping (Binding<D?>) -> C
    ) where Content == PresentedWindowContent<D, C>, D: Decodable & Encodable & Hashable, C: View {
        self.init(title: Text(titleKey), id: id, content: PresentedWindowContent(present: content, defaultValue: nil))
    }

    /// Makes a window group from a title string and the identifier that opens
    /// its windows, which each present a value — mirrors SwiftUI's
    /// `init(_:id:for:content:)`, disfavoured so a literal is a key.
    ///
    /// - Parameters:
    ///   - title: The title of the group's windows, shown as written.
    ///   - id: The name ``EnvironmentValues/openWindow`` opens the group's
    ///     windows by. Give each scene its own.
    ///   - type: The type of value each of the group's windows presents.
    ///   - content: Builds the views of each window the group opens, from a
    ///     binding to the value that window presents.
    @_disfavoredOverload
    public init<S, D, C>(
        _ title: S, id: String, for type: D.Type, @ViewBuilder content: @escaping (Binding<D?>) -> C
    ) where Content == PresentedWindowContent<D, C>, S: StringProtocol, D: Decodable & Encodable & Hashable, C: View {
        self.init(title: Text(title), id: id, content: PresentedWindowContent(present: content, defaultValue: nil))
    }

    /// Makes a window group from a ``Text`` title and the identifier that opens
    /// its windows, which each present a value or a default — mirrors SwiftUI's
    /// `init(_:id:for:content:defaultValue:)`.
    ///
    /// - Parameters:
    ///   - title: The ``Text`` title of the group's windows.
    ///   - id: The name ``EnvironmentValues/openWindow`` opens the group's
    ///     windows by. Give each scene its own.
    ///   - type: The type of value each of the group's windows presents.
    ///   - content: Builds the views of each window the group opens, from a
    ///     binding to the value that window presents.
    ///   - defaultValue: A closure that returns the value a window opened with
    ///     none presents.
    public init<D, C>(
        _ title: Text, id: String, for type: D.Type = D.self, @ViewBuilder content: @escaping (Binding<D>) -> C,
        defaultValue: @escaping () -> D
    ) where Content == PresentedWindowContent<D, C>, D: Decodable & Encodable & Hashable, C: View {
        self.init(title: title, id: id, content: .defaulting(content, to: defaultValue))
    }

    /// Makes a window group from a localised title and the identifier that
    /// opens its windows, which each present a value or a default — mirrors
    /// SwiftUI's `init(_:id:for:content:defaultValue:)`.
    ///
    /// - Parameters:
    ///   - titleKey: The key for the localized title of the group's windows.
    ///   - id: The name ``EnvironmentValues/openWindow`` opens the group's
    ///     windows by. Give each scene its own.
    ///   - type: The type of value each of the group's windows presents.
    ///   - content: Builds the views of each window the group opens, from a
    ///     binding to the value that window presents.
    ///   - defaultValue: A closure that returns the value a window opened with
    ///     none presents.
    public init<D, C>(
        _ titleKey: LocalizedStringKey, id: String, for type: D.Type = D.self,
        @ViewBuilder content: @escaping (Binding<D>) -> C, defaultValue: @escaping () -> D
    ) where Content == PresentedWindowContent<D, C>, D: Decodable & Encodable & Hashable, C: View {
        self.init(title: Text(titleKey), id: id, content: .defaulting(content, to: defaultValue))
    }

    /// Makes a window group from a title string and the identifier that opens
    /// its windows, which each present a value or a default — mirrors SwiftUI's
    /// `init(_:id:for:content:defaultValue:)`, disfavoured so a literal is a
    /// key.
    ///
    /// - Parameters:
    ///   - title: The title of the group's windows, shown as written.
    ///   - id: The name ``EnvironmentValues/openWindow`` opens the group's
    ///     windows by. Give each scene its own.
    ///   - type: The type of value each of the group's windows presents.
    ///   - content: Builds the views of each window the group opens, from a
    ///     binding to the value that window presents.
    ///   - defaultValue: A closure that returns the value a window opened with
    ///     none presents.
    @_disfavoredOverload
    public init<S, D, C>(
        _ title: S, id: String, for type: D.Type = D.self, @ViewBuilder content: @escaping (Binding<D>) -> C,
        defaultValue: @escaping () -> D
    ) where Content == PresentedWindowContent<D, C>, S: StringProtocol, D: Decodable & Encodable & Hashable, C: View {
        self.init(title: Text(title), id: id, content: .defaulting(content, to: defaultValue))
    }
}

// MARK: - The Default Value

@MainActor extension PresentedWindowContent {
    /// Content built from a binding to a value that is never `nil`: the
    /// window's value, or `defaultValue()` while it presents none.
    static func defaulting(
        _ content: @escaping (Binding<Data>) -> Content, to defaultValue: @escaping () -> Data
    ) -> Self {
        Self(
            present: { optional in
                content(Binding(get: { optional.wrappedValue ?? defaultValue() }, set: { optional.wrappedValue = $0 }))
            },
            defaultValue: defaultValue)
    }
}
