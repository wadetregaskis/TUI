//  🖥️ TUI — A Terminal UI framework for Swift
//  AlertScene.swift
//
//  SwiftUI's `AlertScene`: an alert that is a scene of its own, presented
//  over the window in front while its binding is true.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIApp
import TUIFoundation
import TUIPresentation

/// An alert that is a scene of its own, rather than one a view presents —
/// mirrors SwiftUI's `AlertScene`.
///
/// ```swift
/// @main
/// struct MyApp: App {
///     @State private var showLoginAlert = true
///
///     var body: some Scene {
///         WindowGroup { ContentView() }
///         AlertScene("Login Required", isPresented: $showLoginAlert) {
///             Button("OK") { … }
///         }
///     }
/// }
/// ```
///
/// While `isPresented` is `true` the alert is presented over the window in
/// front, whichever that is, as an alert written on a view in it would be:
/// centred, over the dimmed window, holding the keyboard until it is answered.
/// Every action dismisses it, setting `isPresented` to `false`, Escape chooses
/// its cancel button, and with no actions it has an OK button. The scene's
/// dialog modifiers — ``Scene/dialogSeverity(_:)``, ``Scene/dialogIcon(_:)``
/// and ``Scene/dialogSuppressionToggle(_:isSuppressed:)-(LocalizedStringKey,_)`` —
/// reach it, and not the window's own alerts.
public struct AlertScene<Actions: View, Message: View>: Scene {
    /// The title, as shown.
    let title: String

    /// Preserves the localised key or key-backed `Text` source so subtree `\.locale`
    /// changes re-read the alert's title at render time.
    let titleSource: LocalizedTextSource?

    /// Whether the alert is up.
    let isPresented: Binding<Bool>

    /// The actions, or `nil` for a presenting form whose data is `nil`, which
    /// presents nothing.
    let actions: Actions?

    /// The message, or `nil` for none.
    let message: Message?

    /// `AlertScene` is presented over the window in front by the app's scene
    /// presenter: this is never called.
    public var body: Never {
        fatalError("AlertScene is presented by the scene presenter")
    }
}

extension AlertScene: OverlayScene {
    package var isSettings: Bool { false }
    package var isPresenting: Bool { isPresented.wrappedValue }

    /// An empty view presenting the alert while `isPresented` is `true` and
    /// the scene has actions to show. Keeping `AlertPresentationModifier`
    /// mounted when `actions` is `nil` ensures focus-section teardown runs on
    /// dismissal of `presenting:` alerts.
    package func overlay(in presenter: ScenePresenter) -> AnyView {
        AnyView(
            EmptyView().sourcedDialog(
                title: title, titleSource: titleSource, isPresented: isPresented,
                actions: ViewBuilder.buildIf(actions), message: message))
    }
}

// MARK: - Title and Actions

extension AlertScene where Message == EmptyView {
    /// Makes an alert scene from a localised title and the alert's buttons —
    /// mirrors SwiftUI's `init(_:isPresented:actions:)`.
    ///
    /// - Parameters:
    ///   - titleKey: The key under which the alert's title is localised.
    ///   - isPresented: A binding that keeps the alert up while it is `true`.
    ///     Choosing any of the alert's actions sets it to `false`, which
    ///     dismisses the alert.
    ///   - actions: Builds the alert's buttons.
    public init(_ titleKey: LocalizedStringKey, isPresented: Binding<Bool>, @ViewBuilder actions: () -> Actions) {
        let resolved = titleKey.resolvedLocalizedTitle
        self.init(
            title: resolved.plain, titleSource: resolved.source, isPresented: isPresented,
            actions: actions(), message: nil)
    }

    /// Makes an alert scene from a title string and the alert's buttons —
    /// mirrors SwiftUI's `init(_:isPresented:actions:)`, disfavoured so a
    /// literal is a localised key.
    ///
    /// - Parameters:
    ///   - title: The alert's title, shown as written.
    ///   - isPresented: A binding that keeps the alert up while it is `true`.
    ///   - actions: Builds the alert's buttons.
    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, isPresented: Binding<Bool>, @ViewBuilder actions: () -> Actions) {
        self.init(
            title: String(title), titleSource: nil, isPresented: isPresented,
            actions: actions(), message: nil)
    }

    /// Makes an alert scene from a `Text` title and the alert's buttons —
    /// mirrors SwiftUI's `init(_:isPresented:actions:)`.
    ///
    /// - Parameters:
    ///   - title: The alert's title, as `Text`.
    ///   - isPresented: A binding that keeps the alert up while it is `true`.
    ///   - actions: Builds the alert's buttons.
    public init(_ title: Text, isPresented: Binding<Bool>, @ViewBuilder actions: () -> Actions) {
        self.init(
            title: title.content, titleSource: title.localization, isPresented: isPresented,
            actions: actions(), message: nil)
    }
}

// MARK: - Title, Actions and Message

extension AlertScene {
    /// Makes an alert scene from a localised title, the alert's buttons and its
    /// message — mirrors SwiftUI's `init(_:isPresented:actions:message:)`.
    ///
    /// - Parameters:
    ///   - titleKey: The key under which the alert's title is localised.
    ///   - isPresented: A binding that keeps the alert up while it is `true`.
    ///   - actions: Builds the alert's buttons.
    ///   - message: Builds the alert's message.
    public init(
        _ titleKey: LocalizedStringKey, isPresented: Binding<Bool>, @ViewBuilder actions: () -> Actions,
        @ViewBuilder message: () -> Message
    ) {
        let resolved = titleKey.resolvedLocalizedTitle
        self.init(
            title: resolved.plain, titleSource: resolved.source, isPresented: isPresented,
            actions: actions(), message: message())
    }

    /// Makes an alert scene from a title string, the alert's buttons and its
    /// message — mirrors SwiftUI's `init(_:isPresented:actions:message:)`,
    /// disfavoured so a literal is a localised key.
    ///
    /// - Parameters:
    ///   - title: The alert's title, shown as written.
    ///   - isPresented: A binding that keeps the alert up while it is `true`.
    ///   - actions: Builds the alert's buttons.
    ///   - message: Builds the alert's message.
    @_disfavoredOverload
    public init<S: StringProtocol>(
        _ title: S, isPresented: Binding<Bool>, @ViewBuilder actions: () -> Actions,
        @ViewBuilder message: () -> Message
    ) {
        self.init(
            title: String(title), titleSource: nil, isPresented: isPresented,
            actions: actions(), message: message())
    }

    /// Makes an alert scene from a `Text` title, the alert's buttons and its
    /// message — mirrors SwiftUI's `init(_:isPresented:actions:message:)`.
    ///
    /// - Parameters:
    ///   - title: The alert's title, as `Text`.
    ///   - isPresented: A binding that keeps the alert up while it is `true`.
    ///   - actions: Builds the alert's buttons.
    ///   - message: Builds the alert's message.
    public init(
        _ title: Text, isPresented: Binding<Bool>, @ViewBuilder actions: () -> Actions,
        @ViewBuilder message: () -> Message
    ) {
        self.init(
            title: title.content, titleSource: title.localization, isPresented: isPresented,
            actions: actions(), message: message())
    }
}

// MARK: - Presenting Data

extension AlertScene where Message == EmptyView {
    /// Makes an alert scene from a localised title, whose buttons are built from
    /// a value — mirrors SwiftUI's `init(_:isPresented:presenting:actions:)`. With
    /// `data` `nil`, nothing is presented.
    ///
    /// - Parameters:
    ///   - titleKey: The key under which the alert's title is localised.
    ///   - isPresented: A binding that keeps the alert up while it is `true`.
    ///   - data: The value the buttons are built from. While it is `nil`,
    ///     nothing is presented.
    ///   - actions: Builds the alert's buttons.
    public init<T>(
        _ titleKey: LocalizedStringKey, isPresented: Binding<Bool>, presenting data: T?,
        @ViewBuilder actions: (T) -> Actions
    ) {
        let resolved = titleKey.resolvedLocalizedTitle
        self.init(
            title: resolved.plain, titleSource: resolved.source,
            isPresented: isPresented.andPresent(data),
            actions: data.map(actions), message: nil)
    }

    /// Makes an alert scene from a title string, whose buttons are built from a
    /// value — mirrors SwiftUI's
    /// `init(_:isPresented:presenting:actions:)`, disfavoured so a literal is a
    /// localised key.
    ///
    /// - Parameters:
    ///   - title: The alert's title, shown as written.
    ///   - isPresented: A binding that keeps the alert up while it is `true`.
    ///   - data: The value the buttons are built from. While it is `nil`,
    ///     nothing is presented.
    ///   - actions: Builds the alert's buttons.
    @_disfavoredOverload
    public init<S: StringProtocol, T>(
        _ title: S, isPresented: Binding<Bool>, presenting data: T?, @ViewBuilder actions: (T) -> Actions
    ) {
        self.init(
            title: String(title), titleSource: nil,
            isPresented: isPresented.andPresent(data),
            actions: data.map(actions), message: nil)
    }

    /// Makes an alert scene from a `Text` title, whose buttons are built from
    /// a value — mirrors SwiftUI's
    /// `init(_:isPresented:presenting:actions:)`.
    ///
    /// - Parameters:
    ///   - title: The alert's title, as `Text`.
    ///   - isPresented: A binding that keeps the alert up while it is `true`.
    ///   - data: The value the buttons are built from. While it is `nil`,
    ///     nothing is presented.
    ///   - actions: Builds the alert's buttons.
    public init<T>(
        _ title: Text, isPresented: Binding<Bool>, presenting data: T?, @ViewBuilder actions: (T) -> Actions
    ) {
        self.init(
            title: title.content, titleSource: title.localization,
            isPresented: isPresented.andPresent(data),
            actions: data.map(actions), message: nil)
    }
}

extension AlertScene {
    /// Makes an alert scene from a localised title, whose buttons and message
    /// are built from a value — mirrors SwiftUI's
    /// `init(_:isPresented:presenting:actions:message:)`. With `data` `nil`,
    /// nothing is presented.
    ///
    /// - Parameters:
    ///   - titleKey: The key under which the alert's title is localised.
    ///   - isPresented: A binding that keeps the alert up while it is `true`.
    ///   - data: The value the buttons and message are built from. While it is
    ///     `nil`, nothing is presented.
    ///   - actions: Builds the alert's buttons.
    ///   - message: Builds the alert's message.
    public init<T>(
        _ titleKey: LocalizedStringKey, isPresented: Binding<Bool>, presenting data: T?,
        @ViewBuilder actions: (T) -> Actions, @ViewBuilder message: (T) -> Message
    ) {
        let resolved = titleKey.resolvedLocalizedTitle
        self.init(
            title: resolved.plain, titleSource: resolved.source,
            isPresented: isPresented.andPresent(data),
            actions: data.map(actions), message: data.map(message))
    }

    /// Makes an alert scene from a title string, whose buttons and message are
    /// built from a value — mirrors SwiftUI's
    /// `init(_:isPresented:presenting:actions:message:)`, disfavoured so a
    /// literal is a localised key.
    ///
    /// - Parameters:
    ///   - title: The alert's title, shown as written.
    ///   - isPresented: A binding that keeps the alert up while it is `true`.
    ///   - data: The value the buttons and message are built from. While it is
    ///     `nil`, nothing is presented.
    ///   - actions: Builds the alert's buttons.
    ///   - message: Builds the alert's message.
    @_disfavoredOverload
    public init<S: StringProtocol, T>(
        _ title: S, isPresented: Binding<Bool>, presenting data: T?, @ViewBuilder actions: (T) -> Actions,
        @ViewBuilder message: (T) -> Message
    ) {
        self.init(
            title: String(title), titleSource: nil,
            isPresented: isPresented.andPresent(data),
            actions: data.map(actions), message: data.map(message))
    }

    /// Makes an alert scene from a `Text` title, whose buttons and message are
    /// built from a value — mirrors SwiftUI's
    /// `init(_:isPresented:presenting:actions:message:)`.
    ///
    /// - Parameters:
    ///   - title: The alert's title, as `Text`.
    ///   - isPresented: A binding that keeps the alert up while it is `true`.
    ///   - data: The value the buttons and message are built from. While it is
    ///     `nil`, nothing is presented.
    ///   - actions: Builds the alert's buttons.
    ///   - message: Builds the alert's message.
    public init<T>(
        _ title: Text, isPresented: Binding<Bool>, presenting data: T?, @ViewBuilder actions: (T) -> Actions,
        @ViewBuilder message: (T) -> Message
    ) {
        self.init(
            title: title.content, titleSource: title.localization,
            isPresented: isPresented.andPresent(data),
            actions: data.map(actions), message: data.map(message))
    }
}
