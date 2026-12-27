//  🖥️ TUI — A Terminal UI framework for Swift
//  FocusedWithFocusIDTests.swift
//
//  A control named with `.focusID(_:)` and bound with `.focused(_:equals:)`
//  answers to its `@FocusState`. The binding offers an id of its own to the
//  control below it, and a control with an id of its app's ranks that one
//  first, as it should; but the binding went on mapping its value to the id it
//  had offered, which no control registered under. Writing the state moved the
//  focus nowhere and reading it never saw the control focused — for a test
//  that named its fields to read `TestApp.focusedID`, the whole `@FocusState`.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUITesting
import TUITextInput

private enum Field: Hashable { case name, email }

private struct NamedFields: View {
    @FocusState var field: Field?
    @FocusState var flagged: Bool

    var body: some View {
        VStack {
            TextField("Name", text: .constant("")).focusID("name").focused($field, equals: .name)
            TextField("Email", text: .constant("")).focusID("email").focused($field, equals: .email)
            Button("Flag") {}.focusID("flag").focused($flagged)
            Button("To email") { field = .email }.focusID("to-email")
            Button("To flag") { flagged = true }.focusID("to-flag")
            Text(verbatim: "field=\(field.map { "\($0)" } ?? "none") flagged=\(flagged)")
        }
    }
}

/// A field that watches its own focus, as a component does to tint its label.
private struct LabelledField: View {
    let title: String
    @FocusState private var isEditing: Bool

    var body: some View {
        HStack {
            Text(verbatim: "\(title)\(isEditing ? "*" : "-")")
            TextField(title, text: .constant("")).focused($isEditing)
        }
    }
}

/// A form that steers the focus between two such components.
private struct SignUp: View {
    @FocusState private var field: Field?

    var body: some View {
        VStack {
            LabelledField(title: "Name").focused($field, equals: .name)
            LabelledField(title: "Email").focused($field, equals: .email)
            Button("Next") { field = .email }.focusID("next")
            Text(verbatim: "field=\(field.map { "\($0)" } ?? "none")")
        }
    }
}

/// Two states on one named control: the inner follows the name, and so must
/// the outer.
private struct TwiceBound: View {
    @FocusState private var isEditing: Bool
    @FocusState private var field: Field?

    var body: some View {
        VStack {
            TextField("Name", text: .constant("")).focusID("name").focused($isEditing).focused($field, equals: .name)
            Button("Other") {}.focusID("other")
            Button("To name") { field = .name }.focusID("to-name")
            Text(verbatim: "field=\(field.map { "\($0)" } ?? "none") editing=\(isEditing)")
        }
    }
}

/// A container whose first focusable is not the one a `.focused` inside it
/// is on: the outer state names the first, the inner the second.
private struct FirstKeepsIt: View {
    @FocusState private var outer: Bool
    @FocusState private var inner: Bool

    var body: some View {
        VStack {
            VStack {
                Button("First") {}.focusID("first")
                Button("Second") {}.focusID("second").focused($inner)
            }
            .focused($outer)
            Text(verbatim: "outer=\(outer) inner=\(inner)")
        }
    }
}

@MainActor
@Suite("`.focused` reaches a control named with `.focusID`")
struct FocusedWithFocusIDTests {
    @Test("Writing the state focuses the named control")
    func writeFocuses() throws {
        let app = TestApp(width: 40, height: 10) { NamedFields() }
        try app.click("To email")
        #expect(app.focusedID == "email")
        try app.click("To flag")
        #expect(app.focusedID == "flag")
    }

    @Test("The state reads the named control's focus")
    func readsFocus() {
        let app = TestApp(width: 40, height: 10) { NamedFields() }
        #expect(app.focusedID == "name")
        #expect(app.screen.contains("field=name flagged=false"))
        app.press(.tab)
        #expect(app.focusedID == "email")
        #expect(app.screen.contains("field=email flagged=false"))
        app.press(.tab)
        #expect(app.focusedID == "flag")
        #expect(app.screen.contains("field=none flagged=true"))
    }

    /// The component's own `.focused` took the place of the form's offer, so
    /// the form's state was bound to an id nothing registered.
    @Test("A state bound round a component that binds its own follows the component's control")
    func outerStateFollowsAComponentsControl() throws {
        let app = TestApp(width: 40, height: 10) { SignUp() }
        #expect(app.screen.contains("field=name"), "\(app.screen.text)")
        #expect(app.screen.contains("Name*") && app.screen.contains("Email-"), "\(app.screen.text)")
        try app.click("Next")
        #expect(app.screen.contains("field=email"), "\(app.screen.text)")
        #expect(app.screen.contains("Name-") && app.screen.contains("Email*"), "\(app.screen.text)")
        app.press(.tab, modifiers: .shift)
        #expect(app.screen.contains("field=name"), "\(app.screen.text)")
    }

    @Test("Two states on one named control both follow it")
    func twoStatesOnOneNamedControl() throws {
        let app = TestApp(width: 40, height: 10) { TwiceBound() }
        #expect(app.focusedID == "name")
        #expect(app.screen.contains("field=name editing=true"), "\(app.screen.text)")
        app.press(.tab)
        #expect(app.screen.contains("field=none editing=false"), "\(app.screen.text)")
        try app.click("To name")
        #expect(app.focusedID == "name")
        #expect(app.screen.contains("field=name editing=true"), "\(app.screen.text)")
    }

    @Test("An outer state still names the first focusable below it, not one bound further in")
    func firstFocusableKeepsTheOuterOffer() {
        let app = TestApp(width: 40, height: 10) { FirstKeepsIt() }
        #expect(app.focusedID == "first")
        #expect(app.screen.contains("outer=true inner=false"), "\(app.screen.text)")
        app.press(.tab)
        #expect(app.focusedID == "second")
        #expect(app.screen.contains("outer=false inner=true"), "\(app.screen.text)")
    }
}
