//  🖥️ TUI — A Terminal UI framework for Swift
//  AlertActionResolutionTests.swift
//
//  A dialog finds its buttons wherever the actions builder wrote them
//  (deviations sweep, likely bug 14; semantic audit 38). SwiftUI keeps "a
//  Button … wherever in the builder it was written"; TUI's walk knew three
//  view types, so a modified button, an `if`/`else`, a `Group` or a `ForEach`
//  drew no button at all.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUIPresentation
@testable import TUITestSupport

@MainActor
@Suite("A dialog finds its buttons wherever they are written")
struct AlertActionResolutionTests {
    private func render(_ view: some View) -> String {
        let context = RenderContext(
            availableWidth: 80, availableHeight: 24, tuiContext: TUIContext()
        ).isolatingRenderCache()
        return renderToBuffer(view, context: context)
            .compositingOverlays(maxWidth: 80, maxHeight: 24, palette: context.environment.palette)
            .lines.joined(separator: "\n").stripped
    }

    /// Buttons of the app's own, in a view of its own.
    private struct Choices: View {
        var body: some View {
            Button("Mine") {}
            Button("Yours") {}
        }
    }

    @Test("A modified button, an if/else, a Group and a ForEach are all buttons")
    func everyShape() {
        let modified = render(
            Text("base").alert("Warning", isPresented: .constant(true)) {
                Button("Defaulted") {}.keyboardShortcut(.defaultAction)
                Button("Cancelled", role: .cancel) {}
            })
        #expect(modified.contains("Defaulted") && modified.contains("Cancelled"), "\(modified)")
        let flag = true
        let branched = render(
            Text("base").alert("Warning", isPresented: .constant(true)) {
                if flag { Button("Yes") {} } else { Button("No") {} }
            })
        #expect(branched.contains("Yes") && !branched.contains("No"), "\(branched)")
        let grouped = render(
            Text("base").alert("Warning", isPresented: .constant(true)) {
                Group { Button("Grouped") {} }
            })
        #expect(grouped.contains("Grouped"), "\(grouped)")
        let looped = render(
            Text("base").confirmationDialog("Pick", isPresented: .constant(true)) {
                ForEach(["Aaa", "Bbb"], id: \.self) { Button($0) {} }
            })
        #expect(looped.contains("Aaa") && looped.contains("Bbb"), "\(looped)")
        let own = render(Text("base").alert("Warning", isPresented: .constant(true)) { Choices() })
        #expect(own.contains("Mine") && own.contains("Yours"), "\(own)")
    }

    @Test("An action that is not a button is left out, and found buttons keep their order")
    func nonButtonsLeftOut() {
        let quiet = DroppedMemberReports()
        let mixed = DroppedMember.$reporter.withValue(quiet.record) {
            render(
                Text("base").alert("Warning", isPresented: .constant(true)) {
                    Button("First") {}
                    Text("not a button")
                    Button("Second") {}
                })
        }
        #expect(!mixed.contains("not a button"), "\(mixed)")
        #expect(quiet.messages.isEmpty, "a Text is left out quietly, as SwiftUI leaves it out: \(quiet.messages)")
        let first = mixed.range(of: "First")
        let second = mixed.range(of: "Second")
        #expect(first != nil && second != nil && first!.lowerBound < second!.lowerBound, "\(mixed)")
    }

    @Test("A toggle among the actions, which SwiftUI's alert shows, is reported as left out")
    func toggleReported() {
        let reports = DroppedMemberReports()
        let drawn = DroppedMember.$reporter.withValue(reports.record) {
            render(
                Text("base").alert("Warning", isPresented: .constant(true)) {
                    Toggle("Remember", isOn: .constant(true))
                    Button("OK") {}
                })
        }
        #expect(drawn.contains("OK") && !drawn.contains("Remember"), "\(drawn)")
        #expect(
            !reports.messages.isEmpty && reports.messages.allSatisfy { $0.contains("leaves out a Toggle") },
            "\(reports.messages)")
    }

    /// A button of the app's own, the one view of its view's body.
    private struct Choice: View {
        let title: String
        var body: some View { Button(title) {} }
    }

    /// The titles a dialog over `actions` finds, in order, `*` before one that
    /// is the default.
    private func titles(@ViewBuilder _ actions: () -> some View) -> [String] {
        let context = RenderContext(
            availableWidth: 80, availableHeight: 24, tuiContext: TUIContext()
        ).isolatingRenderCache()
        return alertActions(from: actions(), in: context).map {
            ($0.shortcut == .defaultAction ? "*" : "") + $0.button.label
        }
    }

    @Test("A row of a ForEach that chooses its button gives the dialog the one it chose")
    func chosenInARow() {
        let ways = [1, 2, 3]
        #expect(
            titles {
                ForEach(ways, id: \.self) { way in
                    if way == 2 {
                        Button("Way \(way)") {}.keyboardShortcut(.defaultAction)
                    } else {
                        Button("Way \(way)") {}
                    }
                }
                Button("Cancel", role: .cancel) {}
            } == ["Way 1", "*Way 2", "Way 3", "Cancel"], "if/else")
        #expect(
            titles {
                ForEach(ways, id: \.self) { way in
                    if way != 2 { Button("Way \(way)") {} }
                }
            } == ["Way 1", "Way 3"], "if alone")
        #expect(
            titles {
                ForEach(ways, id: \.self) { way in
                    switch way {
                    case 1: Button("One") {}
                    case 2: Button("Two") {}.disabled(true)
                    default: Button("Many") {}
                    }
                }
            } == ["One", "Two", "Many"], "switch")
        #expect(
            titles {
                ForEach(ways, id: \.self) { way in
                    AnyView(Button("Way \(way)") {})
                }
            } == ["Way 1", "Way 2", "Way 3"], "AnyView")
        #expect(
            titles {
                ForEach(ways, id: \.self) { way in
                    AnyView(
                        Group {
                            Button("Way \(way)") {}
                            Button("Back from \(way)") {}
                        })
                }
            } == ["Way 1", "Back from 1", "Way 2", "Back from 2", "Way 3", "Back from 3"], "AnyView of two")
    }

    @Test("Nested choices, groups and loops in a row give their buttons in order")
    func nestedInARow() {
        #expect(
            titles {
                ForEach([1, 2], id: \.self) { outer in
                    Group {
                        if outer == 1 {
                            ForEach(["a", "b"], id: \.self) { inner in
                                if inner == "a" { Button("1a") {} } else { Choice(title: "1b") }
                            }
                        } else {
                            Group { if outer == 2 { Button("2") {} } }
                        }
                    }
                }
            } == ["1a", "1b", "2"])
    }

    @Test("A modifier round the choice reaches the button chosen")
    func modifierRoundTheChoice() {
        let context = RenderContext(
            availableWidth: 80, availableHeight: 24, tuiContext: TUIContext()
        ).isolatingRenderCache()
        let actions = alertActions(
            from: ForEach([true, false], id: \.self) { flag in
                Group { if flag { Button("Yes") {} } else { Button("No") {} } }.disabled(flag)
            }, in: context)
        #expect(actions.map(\.isDisabled) == [true, false])
    }

    @Test("A view of the app's own whose body is one button is that button")
    func ownViewOfOneButton() {
        #expect(titles { Choice(title: "Go") } == ["Go"], "alone")
        #expect(
            titles {
                Choice(title: "Go").keyboardShortcut(.defaultAction)
                ForEach(["x", "y"], id: \.self) { Choice(title: $0) }
            } == ["*Go", "x", "y"], "among others")
    }
}
