//  🖥️ TUI — A Terminal UI framework for Swift
//  Color+SwiftUIUnavailable.swift
//
//  UIKit's colour, and SwiftUI's bridges to it, each with a compile error that
//  says what to write instead. TUIFoundation's View+SwiftUIUnavailable.swift says
//  why these exist and how they are written; its UIKit+SwiftUIUnavailable.swift
//  holds the rest of UIKit's names.
//
//  Created by Wade Tregaskis
//  License: MIT

// No documentation, and long lines. Nothing here reaches a reader except its message,
// and a message has to be one string literal.
// swiftlint:disable missing_docs line_length

// MARK: - How UIKit's names are stubbed

// A UIKit type is an unavailable type of the same name, never an alias of TUI's
// counterpart: `UIColor` and `Color` differ in every member, so an alias would only
// move the error to the member, where it would say nothing useful.
//
// The error has to reach the line, and that's harder for a type than for a modifier.
// The compiler reports an unavailable declaration only once the expression around it
// has type-checked, and it gives up at the first member it can't find: an empty
// `enum UIColor {}` turns `UIColor.red` into "type 'UIColor' has no member 'red'",
// with no message. So each UIKit type looks up any member at all, a static one with
// a static `subscript(dynamicMember:)`, and `_UIKitMember` carries on from there,
// whatever is called, read or passed. Its second subscript, generic in what it
// returns, lets the last link take whatever type its context asks for:
// `UIScreen.main.bounds.width / 2` checks, and so says why it can't be used.
//
// Dynamic lookup doesn't serve an implicit member, as in `Color(uiColor: .red)`, so
// the members code writes that way are declared too.
//
// Measured with Swift 6.2.4 and 6.4.3: each use of a UIKit type's members in
// Tools/APIParity/UnavailableCorpus.swift gets that type's message and no other error.
// What it can't reach: a member compared with a literal (`UIDevice.current.model ==
// "iPad"`) or used as a condition, which fails on the comparison before the type is
// reported. Conforming `_UIKitMember` to the literal protocols would reach the first,
// but would report `_UIKitMember` itself beside the type, so it doesn't.

/// What a member of a UIKit type gives, there only for that type's compile error.
@available(*, unavailable, message: "TUI has no UIKit.")
@dynamicMemberLookup
@dynamicCallable
public struct _UIKitMember {
    public subscript(dynamicMember name: String) -> Self { self }
    public subscript<Value>(dynamicMember name: String) -> Value { fatalError("unavailable") }

    @discardableResult
    public func dynamicallyCall(withKeywordArguments arguments: KeyValuePairs<String, Any?>) -> Self { self }
}

// MARK: - UIColor

/// UIKit's colour, there only for its compile error.
@available(*, unavailable, message: "TUI has no UIKit. Use a Color: .primary, .secondary, .accentColor and the roles in Color.palette follow the app's palette, as UIKit's system colours follow the system's.")
@dynamicMemberLookup
public struct UIColor {
    public static subscript(dynamicMember name: String) -> Self { fatalError("unavailable") }
    public subscript(dynamicMember name: String) -> _UIKitMember { fatalError("unavailable") }

    public init<Component>(red: Component, green: Component, blue: Component, alpha: Component) {}
    public init<Component>(white: Component, alpha: Component) {}
    public init<Component>(hue: Component, saturation: Component, brightness: Component, alpha: Component) {}
    public init?(named name: String) { nil }
    public init(_ color: Color) {}

    // The members written as `.red`, where dynamic lookup doesn't reach.
    public static var black: Self { fatalError("unavailable") }
    public static var blue: Self { fatalError("unavailable") }
    public static var brown: Self { fatalError("unavailable") }
    public static var clear: Self { fatalError("unavailable") }
    public static var cyan: Self { fatalError("unavailable") }
    public static var darkGray: Self { fatalError("unavailable") }
    public static var gray: Self { fatalError("unavailable") }
    public static var green: Self { fatalError("unavailable") }
    public static var lightGray: Self { fatalError("unavailable") }
    public static var magenta: Self { fatalError("unavailable") }
    public static var orange: Self { fatalError("unavailable") }
    public static var purple: Self { fatalError("unavailable") }
    public static var red: Self { fatalError("unavailable") }
    public static var white: Self { fatalError("unavailable") }
    public static var yellow: Self { fatalError("unavailable") }
    public static var label: Self { fatalError("unavailable") }
    public static var secondaryLabel: Self { fatalError("unavailable") }
    public static var tertiaryLabel: Self { fatalError("unavailable") }
    public static var quaternaryLabel: Self { fatalError("unavailable") }
    public static var placeholderText: Self { fatalError("unavailable") }
    public static var link: Self { fatalError("unavailable") }
    public static var separator: Self { fatalError("unavailable") }
    public static var opaqueSeparator: Self { fatalError("unavailable") }
    public static var tintColor: Self { fatalError("unavailable") }
    public static var systemBackground: Self { fatalError("unavailable") }
    public static var secondarySystemBackground: Self { fatalError("unavailable") }
    public static var tertiarySystemBackground: Self { fatalError("unavailable") }
    public static var systemGroupedBackground: Self { fatalError("unavailable") }
    public static var secondarySystemGroupedBackground: Self { fatalError("unavailable") }
    public static var tertiarySystemGroupedBackground: Self { fatalError("unavailable") }
    public static var systemFill: Self { fatalError("unavailable") }
    public static var secondarySystemFill: Self { fatalError("unavailable") }
    public static var tertiarySystemFill: Self { fatalError("unavailable") }
    public static var quaternarySystemFill: Self { fatalError("unavailable") }
    public static var systemBlue: Self { fatalError("unavailable") }
    public static var systemBrown: Self { fatalError("unavailable") }
    public static var systemCyan: Self { fatalError("unavailable") }
    public static var systemGreen: Self { fatalError("unavailable") }
    public static var systemIndigo: Self { fatalError("unavailable") }
    public static var systemMint: Self { fatalError("unavailable") }
    public static var systemOrange: Self { fatalError("unavailable") }
    public static var systemPink: Self { fatalError("unavailable") }
    public static var systemPurple: Self { fatalError("unavailable") }
    public static var systemRed: Self { fatalError("unavailable") }
    public static var systemTeal: Self { fatalError("unavailable") }
    public static var systemYellow: Self { fatalError("unavailable") }
    public static var systemGray: Self { fatalError("unavailable") }
    public static var systemGray2: Self { fatalError("unavailable") }
    public static var systemGray3: Self { fatalError("unavailable") }
    public static var systemGray4: Self { fatalError("unavailable") }
    public static var systemGray5: Self { fatalError("unavailable") }
    public static var systemGray6: Self { fatalError("unavailable") }
}

extension Color {
    @available(*, unavailable, message: "TUI has no UIKit. Use a Color itself: .primary, .secondary, .accentColor and the roles in Color.palette follow the app's palette.")
    @_alwaysEmitIntoClient
    public init(uiColor: UIColor) { self = .clear }

    @available(*, unavailable, message: "TUI has no UIKit. Use a Color itself: .primary, .secondary, .accentColor and the roles in Color.palette follow the app's palette.")
    @_alwaysEmitIntoClient
    public init(_ color: UIColor) { self = .clear }
}

// swiftlint:enable missing_docs line_length
