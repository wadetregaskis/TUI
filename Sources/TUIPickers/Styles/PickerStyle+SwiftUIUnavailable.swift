//  🖥️ TUI — A Terminal UI framework for Swift
//  PickerStyle+SwiftUIUnavailable.swift
//
//  SwiftUI's wheel styles for pickers and date pickers, each with a compile
//  error that names the style to use instead. TUIFoundation's
//  View+SwiftUIUnavailable.swift says why these exist and how they are written.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

// No documentation, and long lines. Nothing here reaches a reader except its message,
// and a message has to be one string literal.
// swiftlint:disable missing_docs line_length

// Not aliases of `.inline` and `.field`: those look and work differently from a wheel,
// so the messages name them and say how.

/// SwiftUI's spinning wheel of options, there only for its compile error.
@available(*, unavailable, message: "A terminal can't draw a spinning wheel. Use .inline, which lists every option at once, or .menu, which opens them in a drop-down.")
public struct WheelPickerStyle: PickerStyle {
    public init() {}
}

// The extension is unavailable because the type it names is; the property's own
// message is the one a call reports.
@available(*, unavailable)
extension PickerStyle where Self == WheelPickerStyle {
    @available(*, unavailable, message: "A terminal can't draw a spinning wheel. Use .inline, which lists every option at once, or .menu, which opens them in a drop-down.")
    public static var wheel: WheelPickerStyle { WheelPickerStyle() }
}

/// SwiftUI's spinning wheels of a date's parts, there only for its compile error.
@available(*, unavailable, message: "A terminal can't draw spinning wheels. Use .field, where Up and Down step each part of the date as a wheel would.")
public struct WheelDatePickerStyle: DatePickerStyle {
    public init() {}

    @MainActor public func makeBody(configuration: Configuration) -> EmptyView { EmptyView() }
}

@available(*, unavailable)
extension DatePickerStyle where Self == WheelDatePickerStyle {
    @available(*, unavailable, message: "A terminal can't draw spinning wheels. Use .field, where Up and Down step each part of the date as a wheel would.")
    public static var wheel: WheelDatePickerStyle { WheelDatePickerStyle() }
}

// swiftlint:enable missing_docs line_length
