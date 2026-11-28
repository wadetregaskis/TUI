//  🖥️ TUI — A Terminal UI framework for Swift
//  HiddenTextFocusLogTests.swift
//
//  Under `TUI_DEBUG_FOCUS=1` a field logged every character typed into it and
//  its whole text before and after, and a `TextField` logged its text at each
//  draw: typed into a `SecureField`, or into a redacted field, the password
//  went to the log, and from there into the bug report the log was turned on
//  for. Hidden text is now logged as a fixed word, never as its characters or
//  its length.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUITextInput

/// The string a field is bound to.
private final class Bound: @unchecked Sendable {
    var value: String
    init(_ value: String) { self.value = value }
}

/// The fields a test types into: two that hide their text, and one that shows it.
enum FocusLogHiding: String, CaseIterable, Sendable {
    case secureField, redactedField, plainField

    var hides: Bool { self != .plainField }
}

private struct Page: View {
    let kind: FocusLogHiding
    let text: Bound

    var body: some View {
        let binding = Binding(get: { text.value }, set: { text.value = $0 })
        switch kind {
        case .secureField: SecureField("Password", text: binding)
        case .redactedField: TextField("Password", text: binding).redacted(reason: .placeholder)
        case .plainField: TextField("Password", text: binding)
        }
    }
}

@MainActor
@Suite("Hidden text stays out of the focus log")
struct HiddenTextFocusLogTests {
    @Test("What is typed into a hidden field is logged as a fixed word", arguments: FocusLogHiding.allCases)
    func typedTextIsHidden(kind: FocusLogHiding) throws {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent("tuikit-focus-log-\(UUID().uuidString).log").path
        defer { try? FileManager.default.removeItem(atPath: path) }
        let harness = InputChainHarness(width: 30, height: 3)
        let page = Page(kind: kind, text: Bound("QW"))
        harness.frame(page)
        harness.frame(page)
        let handler = try #require(harness.focusManager.currentFocused as? TextFieldHandler)
        handler.focusLogDestination = path
        for character in "JXZ" {
            harness.press(KeyEvent(key: .character(character)))
            harness.frame(page)
        }
        try #require(page.text.value == "QWJXZ", "precondition: the keys were typed")

        let log = try String(contentsOfFile: path, encoding: .utf8)
        #expect(log.contains("insertCharacter"), "the typing was logged: \(log)")
        #expect(log.contains(handler.focusID), "a line names its field as before: \(log)")
        if kind.hides {
            for secret in ["Q", "W", "J", "X", "Z"] {
                #expect(!log.contains(secret), "\(kind): \(secret) in \(log)")
            }
            #expect(log.contains(TextFieldHandler.hiddenInFocusLog))
        } else {
            #expect(log.contains("'J'") && log.contains("\"QWJXZ\""), "\(log)")
        }
    }
}
