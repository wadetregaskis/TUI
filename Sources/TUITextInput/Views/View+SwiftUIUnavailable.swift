//  🖥️ TUI — A Terminal UI framework for Swift
//  View+SwiftUIUnavailable.swift
//
//  SwiftUI's settings for an on-screen keyboard, each with a compile error that
//  says what to write instead: a terminal is typed on with a real one.
//  TUIFoundation's file of this name says why these exist and how they are
//  written.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

// No documentation, and long lines. Nothing here reaches a reader except its message,
// and a message has to be one string literal.
// swiftlint:disable missing_docs line_length

extension View {
    // `.textContentType` is not this modifier under TUI's name: it filters what can be
    // typed, where a keyboard type only chooses the keys on offer, and a person can
    // still paste anything. The message says so.
    @available(*, unavailable, message: "A terminal has no on-screen keyboard to choose. Use .textContentType with .integer, .decimal, .emailAddress or .URL, which, unlike this, also filters what can be typed.")
    @_alwaysEmitIntoClient
    nonisolated public func keyboardType(_ type: UIKeyboardType) -> Self { self }

    @available(*, unavailable, message: "A terminal has no on-screen keyboard to capitalise words as they're typed, so delete this.")
    @_alwaysEmitIntoClient
    nonisolated public func textInputAutocapitalization(_ autocapitalization: TextInputAutocapitalization?) -> Self { self }

    @available(*, unavailable, message: "A terminal has no on-screen keyboard to capitalise words as they're typed, so delete this. SwiftUI has deprecated this form too.")
    @_alwaysEmitIntoClient
    nonisolated public func autocapitalization(_ style: UITextAutocapitalizationType) -> Self { self }

    @available(*, unavailable, message: "A terminal has no on-screen keyboard whose Return key could show a label, so delete this. Return still runs .onSubmit.")
    @_alwaysEmitIntoClient
    nonisolated public func submitLabel(_ submitLabel: SubmitLabel) -> Self { self }

    @available(*, unavailable, message: "A terminal has no on-screen keyboard for scrolling to put away, so delete this.")
    @_alwaysEmitIntoClient
    nonisolated public func scrollDismissesKeyboard(_ mode: ScrollDismissesKeyboardMode) -> Self { self }
}

/// The keyboards `keyboardType(_:)` offers, there only for that modifier's compile
/// error.
@available(*, unavailable, message: "A terminal has no on-screen keyboard to choose.")
public enum UIKeyboardType {
    case `default`, asciiCapable, numbersAndPunctuation, URL, numberPad, phonePad, namePhonePad, emailAddress
    case decimalPad, twitter, webSearch, asciiCapableNumberPad
}

/// The capitalisations `textInputAutocapitalization(_:)` offers, there only for
/// that modifier's compile error.
@available(*, unavailable, message: "A terminal has no on-screen keyboard to capitalise words as they're typed.")
public enum TextInputAutocapitalization {
    case never, words, sentences, characters
}

/// The capitalisations `autocapitalization(_:)` offers, there only for that
/// modifier's compile error.
@available(*, unavailable, message: "A terminal has no on-screen keyboard to capitalise words as they're typed.")
public enum UITextAutocapitalizationType {
    case none, words, sentences, allCharacters
}

/// The labels `submitLabel(_:)` offers, there only for that modifier's compile
/// error.
@available(*, unavailable, message: "A terminal has no on-screen keyboard whose Return key could show a label.")
public enum SubmitLabel {
    case done, go, send, join, route, search, `return`, next, `continue`
}

/// The modes `scrollDismissesKeyboard(_:)` offers, there only for that modifier's
/// compile error.
@available(*, unavailable, message: "A terminal has no on-screen keyboard for scrolling to put away.")
public enum ScrollDismissesKeyboardMode {
    case automatic, immediately, interactively, never
}

// swiftlint:enable missing_docs line_length
