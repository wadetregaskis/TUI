//  🖥️ TUI — A Terminal UI framework for Swift
//  NavigationCoveredScreenTests.swift
//
//  Measured: `Tools/SwiftUIProbes/Covered navigation root (NAV-HIDDEN)/covered-middle.out`.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
@testable import TUINavigation
import TUITesting
@testable import TUITestSupport

/// A screen between the root and the one on top: its body runs while it is
/// covered, as the covered root's does and as SwiftUI's does, so what it
/// declares for the screen over it is declared from the values it holds now.
///
/// It was kept but not drawn. A screen pushed from a pushed screen (by a link
/// with a view, by `navigationDestination(isPresented:)` or `(item:)`, or
/// through a `navigationDestination(for:)` written there) went on showing the
/// values it was opened with, where the same code on the root followed at once.
@MainActor
@Suite("NavigationStack: a covered screen's body runs")
struct NavigationCoveredScreenTests {

    struct Place: Hashable {
        let name: String
    }

    /// What the test changes between frames, and what the screens report:
    /// observable, as an app's is, since a covered screen is drawn again only
    /// for a change it can hear of.
    @Observable
    final class Model {
        var path = NavigationPath()
        var caption = "first"
        var showing = false
        var item: Place?
        var heard = 0
    }

    /// How the middle screen opens the one over it.
    private enum Opening {
        case flag, item, value, link
    }

    /// The pushed screen the tests cover: it is handed `caption` as a plain
    /// value, and declares the screen over it from that.
    private struct Middle: View {
        let caption: String
        let opening: Opening
        let model: Model

        var body: some View {
            let model = model
            let caption = caption
            let screen = Text("middle \(caption)")
                .navigationTitle("Middle")
                .onKeyEvent(keys: [.character("b")]) { _ in
                    model.heard += 1
                    return true
                }
            switch opening {
            case .flag:
                screen.navigationDestination(
                    isPresented: Binding(get: { model.showing }, set: { model.showing = $0 })
                ) { Text("detail \(caption)") }
            case .item:
                screen.navigationDestination(
                    item: Binding(get: { model.item }, set: { model.item = $0 })
                ) { Text("about \($0.name) \(caption)") }
            case .value:
                screen.navigationDestination(for: Int.self) { Text("number \($0) of \(caption)") }
            case .link:
                VStack(spacing: 0) {
                    screen
                    NavigationLink("Open") { Text("linked \(caption)") }
                }
            }
        }
    }

    private func stack(_ model: Model, _ opening: Opening) -> some View {
        NavigationStack(path: Binding(get: { model.path }, set: { model.path = $0 })) {
            Text("root")
                .navigationTitle("Inbox")
                .navigationDestination(for: Place.self) { _ in
                    Middle(caption: model.caption, opening: opening, model: model)
                }
        }
    }

    /// A frame of the stack, as its lines.
    private func lines(_ harness: InputChainHarness, _ model: Model, _ opening: Opening) -> [String] {
        harness.frame(stack(model, opening)).lines.map(\.stripped)
    }

    /// Two frames: the one a change is seen in, and the one that shows it.
    private func settled(_ harness: InputChainHarness, _ model: Model, _ opening: Opening) -> String {
        _ = lines(harness, model, opening)
        return lines(harness, model, opening).joined(separator: "\n")
    }

    @Test("A screen a pushed screen's flag opened follows that screen's values")
    func flagDestinationFollows() {
        let model = Model()
        let harness = InputChainHarness(width: 60, height: 8)
        model.path.append(Place(name: "S"))
        _ = settled(harness, model, .flag)
        model.showing = true
        #expect(settled(harness, model, .flag).contains("detail first"))

        model.caption = "second"
        let shown = settled(harness, model, .flag)
        #expect(shown.contains("detail second"), "the screen kept the values it was opened with:\n\(shown)")
    }

    @Test("A screen a pushed screen's item opened follows the item")
    func itemDestinationFollowsTheItem() {
        let model = Model()
        let harness = InputChainHarness(width: 60, height: 8)
        model.path.append(Place(name: "S"))
        _ = settled(harness, model, .item)
        model.item = Place(name: "A")
        #expect(settled(harness, model, .item).contains("about A first"))

        model.item = Place(name: "B")
        let shown = settled(harness, model, .item)
        #expect(shown.contains("about B first"), "the item changed and the screen still shows the old one:\n\(shown)")
        #expect(model.item == Place(name: "B"))
    }

    @Test("A destination declared on a pushed screen is built from what that screen holds now")
    func declaredDestinationFollows() {
        let model = Model()
        let harness = InputChainHarness(width: 60, height: 8)
        model.path.append(Place(name: "S"))
        _ = settled(harness, model, .value)
        model.path.append(7)
        #expect(settled(harness, model, .value).contains("number 7 of first"))

        model.caption = "second"
        let shown = settled(harness, model, .value)
        #expect(shown.contains("number 7 of second"), "the closure's captured values are stale:\n\(shown)")
    }

    @Test("A view a pushed screen's link pushed follows that screen's values")
    func linkedViewFollows() throws {
        let model = Model()
        let harness = InputChainHarness(width: 60, height: 8)
        model.path.append(Place(name: "S"))
        _ = settled(harness, model, .link)
        let drawn = lines(harness, model, .link)
        let row = try #require(drawn.firstIndex { $0.contains("Open") })
        let column = try #require(drawn[row].range(of: "Open")).lowerBound.utf16Offset(in: drawn[row]) + 1
        harness.mouse(MouseEvent(button: .left, phase: .pressed, x: column, y: row))
        harness.mouse(MouseEvent(button: .left, phase: .released, x: column, y: row))
        #expect(settled(harness, model, .link).contains("linked first"))

        model.caption = "second"
        let shown = settled(harness, model, .link)
        #expect(shown.contains("linked second"), "the linked view kept the values it was opened with:\n\(shown)")
    }

    @Test("A covered screen that was never on top is named in the trail")
    func jumpNamesTheMiddle() {
        let model = Model()
        let harness = InputChainHarness(width: 60, height: 8)
        _ = settled(harness, model, .value)
        model.path.append(Place(name: "S"))
        model.path.append(7)
        let bar = settled(harness, model, .value).split(separator: "\n").first.map(String.init) ?? ""
        #expect(bar.contains("Inbox › Middle ›"), "the bar: \(bar)")
    }

    @Test("A covered screen takes no keys, and is there to come back to")
    func coveredScreenIsIsolated() {
        let model = Model()
        let harness = InputChainHarness(width: 60, height: 8)
        model.path.append(Place(name: "S"))
        _ = settled(harness, model, .value)
        harness.press(KeyEvent(key: .character("b")))
        #expect(model.heard == 1, "on top, the screen hears its key")

        model.path.append(7)
        _ = settled(harness, model, .value)
        harness.press(KeyEvent(key: .character("b")))
        #expect(model.heard == 1, "a covered screen heard a key")

        model.path.removeLast()
        #expect(settled(harness, model, .value).contains("middle first"))
        harness.press(KeyEvent(key: .character("b")))
        #expect(model.heard == 2, "back on top, it hears its key again")
    }

    @Test("In a collapsed split view, a view a linked screen pushed follows that screen's values")
    func collapsedSplitFollows() throws {
        let model = Model()
        let app = TestApp(width: 30, height: 8) {
            NavigationSplitView {
                NavigationLink("One") { Middle(caption: model.caption, opening: .link, model: model) }
            } detail: {
                Text("DETL")
            }
        }
        try app.click("One")
        #expect(app.screen.contains("middle first"), "\(app.screen)")
        try app.click("Open")
        #expect(app.screen.contains("linked first"), "\(app.screen)")

        model.caption = "second"
        app.advance(by: .milliseconds(50))
        #expect(app.screen.contains("linked second"), "the linked view kept the values it was opened with: \(app.screen)")
    }
}
