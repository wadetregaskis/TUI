//  🖥️ TUI — A Terminal UI framework for Swift
//  PickerDisabledOptionsTests.swift
//
//  `.selectionDisabled()` on a `Picker`'s option dimmed it and left it to be
//  chosen. SwiftUI's option is disabled in every style (measured on macOS 15.8,
//  `Tools/SwiftUIProbes/Disabled picker options/options.swift`).
//
//  Here rather than beside the pickers' own tests because it takes the lists'
//  module too, whose modifier it is.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUILists
import TUIMenus
import TUINavigation
import TUIPickers
import TUITesting

@MainActor
@Suite("A Picker's disabled options cannot be chosen", .serialized)
struct PickerDisabledOptionsTests {
    private final class Plan {
        var name = "Free"
        var binding: Binding<String> { Binding(get: { self.name }, set: { self.name = $0 }) }
    }

    enum Style: CaseIterable, Sendable {
        case menu, segmented, palette, radioGroup, inline

        /// The key that goes to the next option.
        var next: Key { self == .segmented || self == .palette ? .right : .down }
    }

    @ViewBuilder
    private static func styled(_ picker: some View, _ style: Style) -> some View {
        switch style {
        case .menu: picker.pickerStyle(.menu)
        case .segmented: picker.pickerStyle(.segmented)
        case .palette: picker.pickerStyle(.palette)
        case .radioGroup: picker.pickerStyle(.radioGroup)
        case .inline: picker.pickerStyle(.inline)
        }
    }

    /// Three plans, the middle one disabled.
    private static func picker(_ plan: Plan) -> some View {
        Picker("Plan", selection: plan.binding) {
            Text("Free").tag("Free")
            Text("Team").tag("Team").selectionDisabled()
            Text("Works").tag("Works")
        }
    }

    private func app(_ plan: Plan, _ style: Style) -> TestApp {
        let app = TestApp(width: 40, height: 12) { Self.styled(Self.picker(plan), style) }
        if style == .menu { app.press(.enter) }
        return app
    }

    @Test("The keys pass over it", arguments: Style.allCases)
    func keysPassOver(_ style: Style) {
        let plan = Plan()
        let app = app(plan, style)
        app.press(style.next)
        app.press(.enter)
        #expect(plan.name == "Works", "\(app.screen.text)")
    }

    @Test("A click on it chooses nothing, and one on its neighbour does", arguments: Style.allCases)
    func clicks(_ style: Style) throws {
        let plan = Plan()
        let app = app(plan, style)
        try app.click("Team")
        #expect(plan.name == "Free", "\(app.screen.text)")
        try app.click("Works")
        #expect(plan.name == "Works", "\(app.screen.text)")
    }

    @Test("A letter typed in the drop-down doesn't find it")
    func typing() {
        let plan = Plan()
        let app = app(plan, .menu)
        app.type("t")
        app.press(.enter)
        #expect(plan.name == "Free")
    }

    @Test("Selected already, it stays selected and shown, and the keys go on from it", arguments: Style.allCases)
    func selectedAndDisabled(_ style: Style) {
        let plan = Plan()
        plan.name = "Team"
        let app = app(plan, style)
        #expect(plan.name == "Team")
        #expect(app.screen.contains("Team"), "\(app.screen.text)")
        app.press(style.next)
        app.press(.enter)
        #expect(plan.name != "Team", "\(app.screen.text)")
    }

    @Test("Every option disabled, Return chooses nothing")
    func allDisabled() {
        let plan = Plan()
        let app = TestApp(width: 40, height: 12) {
            Picker("Plan", selection: plan.binding) {
                Group {
                    Text("Team").tag("Team")
                    Text("Works").tag("Works")
                }
                .selectionDisabled()
            }
        }
        app.press(.enter)
        app.press(.down)
        app.press(.enter)
        #expect(plan.name == "Free", "\(app.screen.text)")
    }

    @Test("The modifier nearest the option wins, on either side of the tag")
    func nearestWins() throws {
        let plan = Plan()
        let app = TestApp(width: 60, height: 6) {
            Picker("Plan", selection: plan.binding) {
                Text("Free").tag("Free")
                Text("Team").selectionDisabled().tag("Team").selectionDisabled(false)
                Text("Works").tag("Works").selectionDisabled(false).selectionDisabled()
            }
            .pickerStyle(.segmented)
        }
        try app.click("Team")
        #expect(plan.name == "Free", "\(app.screen.text)")
        try app.click("Works")
        #expect(plan.name == "Works", "\(app.screen.text)")
    }

    @Test("`.disabled(_:)` on an option leaves it to be chosen, as in SwiftUI")
    func disabledDoesNot() throws {
        let plan = Plan()
        let app = TestApp(width: 60, height: 6) {
            Picker("Plan", selection: plan.binding) {
                Text("Free").tag("Free")
                Text("Team").tag("Team").disabled(true)
            }
            .pickerStyle(.segmented)
        }
        try app.click("Team")
        #expect(plan.name == "Team", "\(app.screen.text)")
    }

    @Test("In a pop-up menu its row is disabled", arguments: [Style.inline, .palette])
    func inAMenu(_ style: Style) throws {
        let plan = Plan()
        let app = TestApp(width: 40, height: 14) {
            Menu("View") {
                Self.styled(Self.picker(plan), style)
                Button("Close") {}
            }
        }
        try app.click("View")
        try app.click("Team")
        #expect(plan.name == "Free", "\(app.screen.text)")
        try app.click("Works")
        #expect(plan.name == "Works", "\(app.screen.text)")
    }

    @Test("On a navigation link picker's screen its row is disabled")
    func navigationLink() throws {
        let plan = Plan()
        let app = TestApp(width: 40, height: 14) {
            NavigationStack { Self.picker(plan).pickerStyle(.navigationLink) }
        }
        app.press(.tab)
        app.press(.enter)
        try app.click("Team")
        #expect(plan.name == "Free", "\(app.screen.text)")
        try app.click("Works")
        #expect(plan.name == "Works", "\(app.screen.text)")
    }

    @Test("A disabled option leaves the list row its picker is in to be selected", arguments: [Style.menu, .segmented])
    func inAListRow(_ style: Style) throws {
        let plan = Plan()
        plan.name = "Team"
        var selected: String?
        let app = TestApp(width: 60, height: 8) {
            List(selection: Binding(get: { selected }, set: { selected = $0 })) {
                HStack {
                    Text("Account")
                    Self.styled(Self.picker(plan), style)
                }
                .tag("account")
            }
        }
        try app.click("Account")
        #expect(selected == "account", "\(app.screen.text)")
    }
}
