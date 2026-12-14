//  🖥️ TUI — A Terminal UI framework for Swift
//  NavigationListReturnAfterPopTests.swift
//
//  A `List` of `NavigationLink` rows at a `NavigationStack`'s root follows a
//  row's link again after the pop (LIST-RETURN-AFTER-POP, 2026-11-30). SwiftUI
//  keeps the row selected over the push and the pop
//  (`Tools/SwiftUIProbes/NavigationLink as a list row/links.out`, case B), and
//  Return on the row pushes again.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Observation
import Testing
@testable import TUIAppTestSupport

@testable import TUIApp
@testable import TUIFoundation
import TUILists
import TUINavigation
import TUITesting
@testable import TUITestSupport
@testable import TUIView

/// What the pages read and the tests write.
@Observable
private final class Model: @unchecked Sendable {
    var selection: Int?
    var selections: Set<Int> = []
    var path: [Int] = []
}

/// How the root's rows are listed.
enum ReturnAfterPopRoot: String, CaseIterable, Sendable, CustomTestStringConvertible {
    /// A `List` with a single selection, of links to values.
    case selectingList
    /// A `List` with a multiple selection, of links to values.
    case multiSelectingList
    /// A `List` with no selection, of links to values.
    case plainList
    /// A `List` with a single selection, of links to views.
    case selectingListOfViews
    /// A lazy stack in a scroll view, of links to values.
    case lazyStack
    var testDescription: String { rawValue }
}

/// How a test goes back.
enum ReturnAfterPopBack: String, CaseIterable, Sendable, CustomTestStringConvertible {
    case escape, backControl, path
    var testDescription: String { rawValue }
}

private struct Page: View {
    let model: Model
    let root: ReturnAfterPopRoot

    var body: some View {
        NavigationStack(path: Binding(get: { model.path }, set: { model.path = $0 })) {
            rows
                .navigationTitle("Rows")
                .navigationDestination(for: Int.self) { Text("screen \($0)").navigationTitle("Pushed") }
        }
    }

    private var selection: Binding<Int?> {
        Binding(get: { model.selection }, set: { model.selection = $0 })
    }

    private var selections: Binding<Set<Int>> {
        Binding(get: { model.selections }, set: { model.selections = $0 })
    }

    @ViewBuilder private var rows: some View {
        switch root {
        case .selectingList:
            List(selection: selection) {
                ForEach(0..<5, id: \.self) { number in NavigationLink("row \(number)", value: number) }
            }
        case .multiSelectingList:
            List(selection: selections) {
                ForEach(0..<5, id: \.self) { number in NavigationLink("row \(number)", value: number) }
            }
        case .plainList:
            List {
                ForEach(0..<5, id: \.self) { number in NavigationLink("row \(number)", value: number) }
            }
        case .selectingListOfViews:
            List(selection: selection) {
                ForEach(0..<5, id: \.self) { number in
                    NavigationLink("row \(number)") { Text("view screen \(number)").navigationTitle("Pushed") }
                }
            }
        case .lazyStack:
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(0..<5, id: \.self) { number in NavigationLink("row \(number)", value: number) }
                }
            }
        }
    }
}

@MainActor
@Suite("A List of NavigationLinks follows a row's link again after the pop")
struct NavigationListReturnAfterPopTests {
    /// A headless app over the page, with its frames 1/60 s apart.
    @MainActor
    private final class Driver {
        let app: TestApp
        let model: Model
        let root: ReturnAfterPopRoot
        private var now: Int64 = 0

        init(_ root: ReturnAfterPopRoot) {
            self.root = root
            let model = Model()
            self.model = model
            app = TestApp(width: 60, height: 12) { Page(model: model, root: root) }
            frames()
        }

        func frames(_ count: Int = 2) {
            for _ in 0..<count {
                now += 16_666_667
                app.frame(atNanos: now)
            }
        }

        /// Sends `key`, then draws twice: one frame for the key's write, one
        /// for what it showed.
        func press(_ key: Key) {
            app.send(KeyEvent(key: key))
            frames()
        }

        /// Presses and releases the left button on the first cell showing `text`.
        func click(_ text: String) {
            guard let y = lines.firstIndex(where: { $0.contains(text) }), let range = lines[y].range(of: text) else {
                Issue.record("\(text) is not on screen:\n\(screen)")
                return
            }
            let x = lines[y].distance(from: lines[y].startIndex, to: range.lowerBound)
            app.send(MouseEvent(button: .left, phase: .pressed, x: x, y: y))
            app.send(MouseEvent(button: .left, phase: .released, x: x, y: y))
            frames()
        }

        var lines: [String] { app.screen.styledLines.map(\.stripped) }
        var screen: String { lines.joined(separator: "\n") }
        func shows(_ text: String) -> Bool { app.screen.contains(text) }

        /// What row `number`'s screen shows.
        func screenText(_ number: Int) -> String {
            root == .selectingListOfViews ? "view screen \(number)" : "screen \(number)"
        }

        /// Goes back from the pushed screen.
        func pop(_ back: ReturnAfterPopBack) {
            switch back {
            case .escape: press(.escape)
            // The bar's trail: its first crumb goes back to the root.
            case .backControl: click("Rows")
            case .path: model.path = []; frames()
            }
        }
    }

    @Test(
        "Return on the same row after the pop pushes again",
        arguments: ReturnAfterPopRoot.allCases, ReturnAfterPopBack.allCases)
    func returnOnTheSameRow(root: ReturnAfterPopRoot, back: ReturnAfterPopBack) {
        // A link to a view pushes a token the typed path cannot hold, so
        // emptying the path does not pop its screen.
        if root == .selectingListOfViews, back == .path { return }
        let driver = Driver(root)
        driver.press(.down)
        driver.press(.enter)
        #expect(driver.shows(driver.screenText(1)), "the first Return pushed nothing:\n\(driver.screen)")
        driver.pop(back)
        #expect(!driver.shows(driver.screenText(1)), "the pop left the screen up:\n\(driver.screen)")
        driver.press(.enter)
        #expect(driver.shows(driver.screenText(1)), "Return after the pop pushed nothing:\n\(driver.screen)")
    }

    @Test("Return on another row after the pop pushes that row", arguments: ReturnAfterPopRoot.allCases)
    func returnOnAnotherRow(root: ReturnAfterPopRoot) {
        let driver = Driver(root)
        driver.press(.down)
        driver.press(.enter)
        #expect(driver.shows(driver.screenText(1)), "the first Return pushed nothing:\n\(driver.screen)")
        driver.pop(.escape)
        driver.press(.down)
        driver.press(.enter)
        #expect(driver.shows(driver.screenText(2)), "Return after the pop pushed nothing:\n\(driver.screen)")
    }

    @Test("A click on the same row after the pop pushes again", arguments: ReturnAfterPopRoot.allCases)
    func clickOnTheSameRow(root: ReturnAfterPopRoot) {
        let driver = Driver(root)
        driver.click("row 3")
        #expect(driver.shows(driver.screenText(3)), "the first click pushed nothing:\n\(driver.screen)")
        driver.pop(.escape)
        driver.click("row 3")
        #expect(driver.shows(driver.screenText(3)), "a click after the pop pushed nothing:\n\(driver.screen)")
    }

    @Test("The row stays selected over the push, the pop and the second push", arguments: [ReturnAfterPopRoot.selectingList])
    func selectionIsKept(root: ReturnAfterPopRoot) {
        let driver = Driver(root)
        driver.press(.down)
        driver.press(.enter)
        #expect(driver.model.selection == 1)
        driver.pop(.escape)
        #expect(driver.model.selection == 1, "the pop cleared the selection")
        driver.press(.enter)
        #expect(driver.model.selection == 1, "Return on the selected link row cleared it")
        #expect(driver.model.path == [1] as [Int])
    }

    @Test("Space on the selected row still clears it and pushes nothing", arguments: [ReturnAfterPopRoot.selectingList])
    func spaceStillClears(root: ReturnAfterPopRoot) {
        let driver = Driver(root)
        driver.press(.down)
        driver.press(.enter)
        driver.pop(.escape)
        driver.press(.space)
        #expect(driver.model.selection == nil, "Space on the selected row kept it")
        #expect(driver.model.path.isEmpty, "\(driver.screen)")
    }
}
