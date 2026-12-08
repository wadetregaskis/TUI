//  🖥️ TUI — A Terminal UI framework for Swift
//  App+SwiftUIUnavailable.swift
//
//  SwiftUI's way into a UIKit app delegate, with a compile error that says where
//  a TUI app does the same work. TUIFoundation's View+SwiftUIUnavailable.swift
//  says why these exist and how they are written.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

// No documentation, and long lines. Nothing here reaches a reader except its message,
// and a message has to be one string literal.
// swiftlint:disable missing_docs line_length

/// SwiftUI's owner of a UIKit app delegate, there only for its compile error.
@available(*, unavailable, message: "A TUI app has no app delegate. Do your set-up in the App's init or a .task, and read @Environment(\\.scenePhase) to follow the app's state.")
@propertyWrapper
public struct UIApplicationDelegateAdaptor<DelegateType> {
    public init(_ delegateType: DelegateType.Type = DelegateType.self) {}
    public var wrappedValue: DelegateType { fatalError("unavailable") }
}

/// UIKit's app delegate, there only for its compile error. An adaptor's delegate
/// conforms to it.
@available(*, unavailable, message: "A TUI app has no app delegate. Do your set-up in the App's init or a .task, and read @Environment(\\.scenePhase) to follow the app's state.")
public protocol UIApplicationDelegate: AnyObject {}

// swiftlint:enable missing_docs line_length
