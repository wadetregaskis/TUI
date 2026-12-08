//  🖥️ TUI — A Terminal UI framework for Swift
//  View+SwiftUIUnavailable.swift
//
//  SwiftUI's older alerts and action sheets, built from `Alert` and `ActionSheet`
//  values, and `\.presentationMode`, each with a compile error that says what to
//  write instead. TUIFoundation's file of this name says why these exist and how
//  they are written.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

// No documentation: nothing here reaches a reader except its message. A message has
// to be one string literal, so the longest are given a line of their own.
// swiftlint:disable missing_docs

extension View {
    @available(*, unavailable, message: "Use .alert(_:isPresented:actions:message:), with a Button for each action. SwiftUI has deprecated this form too.")
    @_alwaysEmitIntoClient
    nonisolated public func alert(isPresented: Binding<Bool>, content: () -> Alert) -> Self { self }

    @available(
        *, unavailable,
        message: "Use .alert(_:isPresented:presenting:actions:message:), with a Button for each action. SwiftUI has deprecated this form too."
    )
    @_alwaysEmitIntoClient
    nonisolated public func alert<Item: Identifiable>(item: Binding<Item?>, content: (Item) -> Alert) -> Self { self }

    @available(
        *, unavailable,
        message: "Use .confirmationDialog(_:isPresented:actions:), with a Button for each choice. SwiftUI has deprecated actionSheet too."
    )
    @_alwaysEmitIntoClient
    nonisolated public func actionSheet(isPresented: Binding<Bool>, content: () -> ActionSheet) -> Self { self }

    @available(
        *, unavailable,
        message: "Use .confirmationDialog(_:isPresented:presenting:actions:), with a Button for each choice. SwiftUI has deprecated actionSheet too."
    )
    @_alwaysEmitIntoClient
    nonisolated public func actionSheet<Item: Identifiable>(item: Binding<Item?>, content: (Item) -> ActionSheet) -> Self { self }
}

/// SwiftUI's description of an alert, there only for its compile error.
@available(*, unavailable, message: "Use .alert(_:isPresented:actions:message:), with a Button for each action. SwiftUI has deprecated Alert too.")
public struct Alert {
    public init(title: Text, message: Text? = nil, dismissButton: Button? = nil) {}
    public init(title: Text, message: Text? = nil, primaryButton: Button, secondaryButton: Button) {}

    /// A button of an alert or an action sheet.
    public struct Button {
        public static func `default`(_ label: Text, action: (() -> Void)? = {}) -> Self { Self() }
        public static func cancel(_ label: Text, action: (() -> Void)? = {}) -> Self { Self() }
        public static func cancel(_ action: (() -> Void)? = {}) -> Self { Self() }
        public static func destructive(_ label: Text, action: (() -> Void)? = {}) -> Self { Self() }
    }
}

/// SwiftUI's description of an action sheet, there only for its compile error.
@available(*, unavailable, message: "Use .confirmationDialog(_:isPresented:actions:), with a Button for each choice. SwiftUI has deprecated ActionSheet too.")
public struct ActionSheet {
    public typealias Button = Alert.Button

    public init(title: Text, message: Text? = nil, buttons: [Button] = [.cancel()]) {}
}

extension EnvironmentValues {
    @available(*, unavailable, message: "Use @Environment(\\.dismiss) to close the presentation. SwiftUI has deprecated presentationMode too.")
    public var presentationMode: Binding<PresentationMode> { fatalError("unavailable") }
}

/// What `\.presentationMode` gives, there only for its compile error.
@available(*, unavailable, message: "Use @Environment(\\.dismiss) to close the presentation. SwiftUI has deprecated PresentationMode too.")
public struct PresentationMode {
    public var isPresented: Bool { false }
    public mutating func dismiss() {}
}

// swiftlint:enable missing_docs
