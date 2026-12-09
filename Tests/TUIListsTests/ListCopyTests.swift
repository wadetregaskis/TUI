//  🖥️ TUI — A Terminal UI framework for Swift
//  ListCopyTests.swift
//
//  `listCopyCommands(_:)`: a list's Copy — the selected rows, or the rows a
//  row menu acts on, as the text they show — from the Copy key and the row
//  menu. Off unless asked for, as a SwiftUI list copies nothing of its own,
//  where `.copyable(_:)` around it still copies what the app gives.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
@testable import TUILists
import TUITesting
@testable import TUITestSupport

// MARK: - The text

@MainActor
@Suite("A list row's copied text")
struct ListRowCopiedTextTests {
    @Test("A row's drawn lines, without their styling, trailing spaces, shared indent or blank lines around them")
    func drawnLines() {
        let buffer = FrameBuffer(lines: ["", "  \u{1B}[1mtitle\u{1B}[0m   ", "    detail  ", "", ""])
        #expect(LazyListRowContent.copiedText(drawnIn: buffer) == "title\n  detail")
    }
}

// MARK: - The command

@Observable
@MainActor
private final class Model {
    var selection: Set<Int> = []
    var copies: Visibility = .visible
    var selectionMenu = false
    var outerCopyable = false
    var ran: [String] = []
}

private struct CopyApp: App {
    let model: Model?

    init() { model = nil }

    init(_ model: Model) { self.model = model }

    var body: some Scene {
        WindowGroup {
            if let model { CopyPage(model: model) }
        }
    }
}

private struct CopyPage: View {
    let model: Model

    var body: some View {
        if model.outerCopyable {
            menued.copyable(["outer"])
        } else {
            menued
        }
    }

    @ViewBuilder private var menued: some View {
        if model.selectionMenu {
            list.contextMenu(forSelectionType: Int.self) { ids in
                Button("act \(ids.sorted().description)") { model.ran.append("act") }
            }
        } else {
            list
        }
    }

    private var list: some View {
        List(selection: Bindable(model).selection) {
            Section("Head") {
                ForEach(1...30, id: \.self) { id in
                    if id == 2 {
                        // A row of two lines, the second indented.
                        VStack(alignment: .leading, spacing: 0) {
                            Text(verbatim: "item2")
                            Text(verbatim: "  more")
                        }
                    } else {
                        HStack(spacing: 0) {
                            Text(verbatim: "item")
                            Text(verbatim: "\(id)")
                        }
                    }
                }
            }
        }
        .frame(height: 8)
        .listCopyCommands(model.copies)
    }
}

@MainActor
private final class Harness {
    let model = Model()
    let app: TestApp
    private var now: Int64 = 0

    init(_ configure: (Model) -> Void = { _ in }) {
        configure(model)
        app = TestApp(CopyApp(model), width: 40, height: 12)
        frame()
        frame()
    }

    func frame() {
        now += 16_666_667
        app.frame(atNanos: now)
    }

    var lines: [String] { app.screen.lines }

    var screen: String { lines.joined(separator: "\n") }

    func shows(_ text: String) -> Bool { lines.contains { $0.contains(text) } }

    func position(of text: String) throws -> (x: Int, y: Int) {
        let y = try #require(lines.firstIndex { $0.contains(text) }, "\(text) is not drawn:\n\(screen)")
        let range = try #require(lines[y].range(of: text))
        return (lines[y].distance(from: lines[y].startIndex, to: range.lowerBound), y)
    }

    func key(_ event: KeyEvent) {
        app.send(event)
        frame()
    }

    func copyKey() { key(KeyEvent(key: .character("c"), ctrl: true)) }

    func rightClick(_ point: (x: Int, y: Int)) {
        app.send(MouseEvent(button: .right, phase: .pressed, x: point.x, y: point.y))
        app.send(MouseEvent(button: .right, phase: .released, x: point.x, y: point.y))
        frame()
    }
}

@MainActor
@Suite("A list's Copy")
struct ListCopyCommandTests {
    @Test("Off unless asked for: no menu on a row, and the Copy key goes on to .copyable around the list")
    func offByDefault() throws {
        let harness = Harness {
            $0.copies = .automatic
            $0.selection = [3]
            $0.outerCopyable = true
        }
        harness.copyKey()
        #expect(harness.app.clipboard == "outer", "SwiftUI's own copyable copies what the app gives")
        harness.rightClick(try harness.position(of: "item1"))
        #expect(!harness.shows("Copy"), "\(harness.screen)")
    }

    @Test("The Copy key copies the selected rows in order, those out of sight too; with none it goes on")
    func copyKey() {
        let harness = Harness {
            $0.selection = [25, 2, 1]
            $0.outerCopyable = true
        }
        #expect(!harness.shows("item25"), "row 25 is out of sight:\n\(harness.screen)")
        harness.copyKey()
        #expect(harness.app.clipboard == "item1\nitem2\n  more\nitem25")
        harness.model.selection = []
        harness.frame()
        harness.copyKey()
        #expect(harness.app.clipboard == "outer", "with nothing selected, the key goes on to what is around")
    }

    @Test("A row's menu offers Copy for that row, where it is not selected")
    func rowMenu() throws {
        let harness = Harness { $0.selection = [1] }
        harness.rightClick(try harness.position(of: "item3"))
        #expect(harness.shows("Copy"), "\(harness.screen)")
        // Opened by the pointer, with no item lit: Down lights Copy.
        harness.key(KeyEvent(key: .down))
        harness.key(KeyEvent(key: .enter))
        #expect(harness.app.clipboard == "item3")
    }

    @Test("Shift+F10 opens the menu on the cursor row, acting on the selection it is in")
    func keyboardRowMenu() {
        let harness = Harness { $0.selection = [1, 3] }
        harness.key(KeyEvent(key: .f10, shift: true))
        #expect(harness.shows("Copy"), "\(harness.screen)")
        harness.key(KeyEvent(key: .enter))
        #expect(harness.app.clipboard == "item1\nitem3")
    }

    @Test("A selection menu keeps its items, with Copy after them")
    func afterTheSelectionMenu() throws {
        let harness = Harness { $0.selectionMenu = true }
        harness.rightClick(try harness.position(of: "item3"))
        #expect(harness.shows("act [3]") && harness.shows("Copy"), "\(harness.screen)")
        // The app's item, then Copy past the divider.
        for _ in 0..<2 { harness.key(KeyEvent(key: .down)) }
        harness.key(KeyEvent(key: .enter))
        #expect(harness.app.clipboard == "item3")
        #expect(harness.model.ran.isEmpty)
    }

    @Test("A press on no row opens no menu that would hold Copy alone, disabled")
    func noRowNoMenu() throws {
        let harness = Harness()
        harness.rightClick(try harness.position(of: "Head"))
        #expect(!harness.shows("Copy"), "\(harness.screen)")
    }
}

// MARK: - An outline

private struct Node: Identifiable, Hashable {
    let id: String
    var children: [Self]?
}

private struct OutlinePage: View {
    @State private var selection: Set<String> = ["TUI", "Core"]
    let tree = [
        Node(id: "TUI", children: [Node(id: "Views", children: nil), Node(id: "Core", children: nil)])
    ]

    var body: some View {
        List(tree, children: \.children, selection: $selection) { node in
            Text(verbatim: node.id)
        }
        .listCopyCommands(.visible)
    }
}

private struct OutlineApp: App {
    var body: some Scene {
        WindowGroup { OutlinePage() }
    }
}

@MainActor
@Suite("An outline list's Copy")
struct ListOutlineCopyTests {
    @Test("An outline's rows give their labels, without the triangle or the indent")
    func labels() {
        let app = TestApp(OutlineApp(), width: 40, height: 10)
        app.frame(atNanos: 16_666_667)
        // Opens the root, so its children are rows.
        app.send(KeyEvent(key: .right))
        app.frame(atNanos: 33_333_334)
        #expect(app.screen.lines.contains { $0.contains("Views") }, "\(app.screen.lines.joined(separator: "\n"))")
        app.send(KeyEvent(key: .character("c"), ctrl: true))
        app.frame(atNanos: 50_000_001)
        #expect(app.clipboard == "TUI\nCore")
    }
}
