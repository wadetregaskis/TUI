//  🖥️ TUI — A Terminal UI framework for Swift
//  UIKit+SwiftUIUnavailable.swift
//
//  UIKit's names that iOS SwiftUI code reaches for, and SwiftUI's bridges to
//  UIKit, each with a compile error that names TUI's own way to do the same.
//  View+SwiftUIUnavailable.swift says why these exist and how they are written;
//  TUIStyling's Color+SwiftUIUnavailable.swift has `UIColor`, and says how a
//  UIKit type is stubbed so that any member of it gets the message.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

import TUIStyling
import TUIView

// No documentation, and long lines. Nothing here reaches a reader except its message,
// and a message has to be one string literal.
// swiftlint:disable missing_docs line_length

// MARK: - Pictures

/// UIKit's picture, there only for its compile error.
@available(*, unavailable, message: "TUI has no UIKit. Show a picture with Image(.file(path)), Image(.url(url)) or Image(name, bundle:).")
@dynamicMemberLookup
public struct UIImage {
    public static subscript(dynamicMember name: String) -> Self { fatalError("unavailable") }
    public subscript(dynamicMember name: String) -> _UIKitMember { fatalError("unavailable") }

    public init?(named name: String) { nil }
    public init?(systemName name: String) { nil }
    public init?(contentsOfFile path: String) { nil }
    public init?(data: Data) { nil }
}

extension Image {
    @available(*, unavailable, message: "TUI has no UIKit. Show a picture with Image(.file(path)), Image(.url(url)) or Image(name, bundle:).")
    @_alwaysEmitIntoClient
    public init(uiImage: UIImage) { self.init(systemName: "photo") }
}

/// SwiftUI's renderer of a view into an image, there only for its compile error.
@available(*, unavailable, message: "A view renders to cells, not to an image. Use renderOnceToString { … }, which returns the view as text, with its colours if you ask for .escapeSequences.")
@dynamicMemberLookup
public final class ImageRenderer<Content: View> {
    public init(content view: Content) {}
    public var uiImage: UIImage? { nil }
    public subscript(dynamicMember name: String) -> _UIKitMember { fatalError("unavailable") }
}

// MARK: - The app, the screen and the device

/// UIKit's app, there only for its compile error.
@available(*, unavailable, message: "TUI has no UIKit. To open a URL, use @Environment(\\.openURL); to move the focus out of a text field, use @FocusState.")
@dynamicMemberLookup
public struct UIApplication {
    public static subscript(dynamicMember name: String) -> _UIKitMember { fatalError("unavailable") }
    public subscript(dynamicMember name: String) -> _UIKitMember { fatalError("unavailable") }

    public static var shared: Self { fatalError("unavailable") }
    public static var openSettingsURLString: String { "" }

    // Named in the signature of an app delegate's launch method.
    public struct LaunchOptionsKey: Hashable {}
}

/// UIKit's screen, there only for its compile error.
@available(*, unavailable, message: "A terminal app can't see the screen, only the space it's given. To size a view to that space, use GeometryReader or .containerRelativeFrame.")
@dynamicMemberLookup
public struct UIScreen {
    public static subscript(dynamicMember name: String) -> _UIKitMember { fatalError("unavailable") }
    public subscript(dynamicMember name: String) -> _UIKitMember { fatalError("unavailable") }

    public static var main: Self { fatalError("unavailable") }
}

/// UIKit's device, there only for its compile error.
@available(*, unavailable, message: "A terminal says nothing of the device it runs on. To fit a layout to the space it's given, read @Environment(\\.horizontalSizeClass).")
@dynamicMemberLookup
public struct UIDevice {
    public static subscript(dynamicMember name: String) -> _UIKitMember { fatalError("unavailable") }
    public subscript(dynamicMember name: String) -> _UIKitMember { fatalError("unavailable") }

    public static var current: Self { fatalError("unavailable") }
    // Declared, as dynamic lookup can't serve `== .pad`.
    public var userInterfaceIdiom: UIUserInterfaceIdiom { .unspecified }
}

/// The kinds of device `UIDevice` tells apart, there only for its compile error.
@available(*, unavailable, message: "A terminal says nothing of the device it runs on. To fit a layout to the space it's given, read @Environment(\\.horizontalSizeClass).")
public enum UIUserInterfaceIdiom {
    case unspecified, phone, pad, tv, carPlay, mac, vision
}

// MARK: - Haptics

/// UIKit's impact haptics, there only for its compile error.
@available(*, unavailable, message: "A terminal can't make feedback felt. To get attention, use .sensoryFeedback(.error, trigger:) or @Environment(\\.ringBell), which ring the terminal's bell.")
@dynamicMemberLookup
public struct UIImpactFeedbackGenerator {
    public enum FeedbackStyle {
        case light, medium, heavy, soft, rigid
    }

    public init() {}
    public init(style: FeedbackStyle) {}
    public subscript(dynamicMember name: String) -> _UIKitMember { fatalError("unavailable") }
}

/// UIKit's notification haptics, there only for its compile error.
@available(*, unavailable, message: "A terminal can't make feedback felt. To get attention, use .sensoryFeedback(.error, trigger:) or @Environment(\\.ringBell), which ring the terminal's bell.")
@dynamicMemberLookup
public struct UINotificationFeedbackGenerator {
    public enum FeedbackType {
        case success, warning, error
    }

    public init() {}
    // Declared, as dynamic lookup can't serve `(.success)`.
    public func notificationOccurred(_ notificationType: FeedbackType) {}
    public subscript(dynamicMember name: String) -> _UIKitMember { fatalError("unavailable") }
}

/// UIKit's selection haptics, there only for its compile error.
@available(*, unavailable, message: "A terminal can't make feedback felt. To get attention, use .sensoryFeedback(.error, trigger:) or @Environment(\\.ringBell), which ring the terminal's bell.")
@dynamicMemberLookup
public struct UISelectionFeedbackGenerator {
    public init() {}
    public subscript(dynamicMember name: String) -> _UIKitMember { fatalError("unavailable") }
}

// MARK: - UIKit's views in a SwiftUI view

// The protocols refine `View`, so that a representable used in a body is no further
// error there. Their conformance line also reports a missing `body`: a default one,
// in an extension, would itself be unavailable, and an unavailable witness is an
// error of its own.

/// SwiftUI's host for a UIKit view, there only for its compile error.
@available(*, unavailable, message: "TUI draws in a terminal, so it can't show a UIKit view. Write a View instead, or draw with a Canvas.")
@preconcurrency @MainActor
public protocol UIViewRepresentable: View where Body == Never {
    associatedtype UIViewType
    typealias Context = UIViewRepresentableContext<Self>
    func makeUIView(context: Context) -> UIViewType
    func updateUIView(_ uiView: UIViewType, context: Context)
}

/// SwiftUI's host for a UIKit view controller, there only for its compile error.
@available(*, unavailable, message: "TUI draws in a terminal, so it can't show a UIKit view controller. Write a View instead, or draw with a Canvas.")
@preconcurrency @MainActor
public protocol UIViewControllerRepresentable: View where Body == Never {
    associatedtype UIViewControllerType
    typealias Context = UIViewControllerRepresentableContext<Self>
    func makeUIViewController(context: Context) -> UIViewControllerType
    func updateUIViewController(_ uiViewController: UIViewControllerType, context: Context)
}

/// What a `UIViewRepresentable` is given, there only for its compile error.
@available(*, unavailable, message: "TUI draws in a terminal, so it can't show a UIKit view. Write a View instead, or draw with a Canvas.")
@dynamicMemberLookup
public struct UIViewRepresentableContext<Representable> {
    public subscript(dynamicMember name: String) -> _UIKitMember { fatalError("unavailable") }
}

/// What a `UIViewControllerRepresentable` is given, there only for its compile error.
@available(*, unavailable, message: "TUI draws in a terminal, so it can't show a UIKit view controller. Write a View instead, or draw with a Canvas.")
@dynamicMemberLookup
public struct UIViewControllerRepresentableContext<Representable> {
    public subscript(dynamicMember name: String) -> _UIKitMember { fatalError("unavailable") }
}

// The two classes every representable names. Open, so that a subclass of either
// reports the message too.

/// UIKit's view, there only for its compile error.
@available(*, unavailable, message: "TUI draws in a terminal, so it can't show a UIKit view. Write a View instead, or draw with a Canvas.")
@dynamicMemberLookup
open class UIView {
    public init() {}
    public static subscript(dynamicMember name: String) -> _UIKitMember { fatalError("unavailable") }
    public subscript(dynamicMember name: String) -> _UIKitMember { fatalError("unavailable") }
}

/// UIKit's view controller, there only for its compile error.
@available(*, unavailable, message: "TUI draws in a terminal, so it can't show a UIKit view controller. Write a View instead, or draw with a Canvas.")
@dynamicMemberLookup
open class UIViewController {
    public init() {}
    public static subscript(dynamicMember name: String) -> _UIKitMember { fatalError("unavailable") }
    public subscript(dynamicMember name: String) -> _UIKitMember { fatalError("unavailable") }
}

// swiftlint:enable missing_docs line_length
