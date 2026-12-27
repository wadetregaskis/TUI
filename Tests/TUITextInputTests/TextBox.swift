//  🖥️ TUI — A Terminal UI framework for Swift
//  TextBox.swift
//
//  Shared mutable string box for TUITextInputTests bindings.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

/// Mutable string storage backed by a `Binding<String>` for text-input handler tests.
final class TextBox: @unchecked Sendable {
    var text: String

    init(_ text: String = "") {
        self.text = text
    }

    var binding: Binding<String> {
        Binding(get: { self.text }, set: { self.text = $0 })
    }
}
