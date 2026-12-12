//  🖥️ TUI — A Terminal UI framework for Swift
//  RowContextMenuTeardownTests.swift
//
//  A row context menu whose items become empty or whose menu modifier goes
//  away while the menu is open closes cleanly, tears down its focus section,
//  and leaves the focus on the presenting control rather than stranding or
//  jumping to another section.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Observation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
import TUITables
@testable import TUITesting
@testable import TUITestSupport

@Observable
@MainActor
private final class TeardownModel {
    var selection: Set<Int> = [2]
    var offerMenu = true
    var offerItems = true
    var otherTaps = 0
}

private enum TeardownMode: CaseIterable, Sendable {
    case itemsDisappearTable
    case itemsDisappearList
    case featureTogglesOffTable
    case featureTogglesOffList
    case selectionTogglesOffList
}

private struct TeardownItem: Identifiable, Equatable {
    let id: Int
    var name: String { "item\(id)" }
}

private struct TeardownApp: App {
    let model: TeardownModel?
    let mode: TeardownMode

    init() {
        model = nil
        mode = .itemsDisappearTable
    }

    init(_ model: TeardownModel, mode: TeardownMode) {
        self.model = model
        self.mode = mode
    }

    var body: some Scene {
        WindowGroup {
            if let model {
                HStack {
                    Button("OTHER") { model.otherTaps += 1 }
                        .focusSection()
                    Group {
                        switch mode {
                        case .itemsDisappearTable:
                            Table((1...3).map(TeardownItem.init), selection: Bindable(model).selection) {
                                TableColumn("Name", value: \.name)
                            }
                            .contextMenu(forSelectionType: Int.self) { ids in
                                if model.offerItems {
                                    Button("sel \(ids.sorted().description)") {}
                                }
                            }
                        case .itemsDisappearList:
                            List(selection: Bindable(model).selection) {
                                ForEach((1...3).map(TeardownItem.init)) { item in
                                    Text(item.name)
                                }
                            }
                            .contextMenu(forSelectionType: Int.self) { ids in
                                if model.offerItems {
                                    Button("sel \(ids.sorted().description)") {}
                                }
                            }
                        case .featureTogglesOffTable:
                            if model.offerMenu {
                                Table((1...3).map(TeardownItem.init), selection: Bindable(model).selection) {
                                    TableColumn("Name", value: \.name)
                                }
                                .contextMenu(forSelectionType: Int.self) { ids in
                                    Button("sel \(ids.sorted().description)") {}
                                }
                            } else {
                                Table((1...3).map(TeardownItem.init), selection: Bindable(model).selection) {
                                    TableColumn("Name", value: \.name)
                                }
                            }
                        case .featureTogglesOffList:
                            if model.offerMenu {
                                List(selection: Bindable(model).selection) {
                                    ForEach((1...3).map(TeardownItem.init)) { item in
                                        Text(item.name)
                                    }
                                }
                                .contextMenu(forSelectionType: Int.self) { ids in
                                    Button("sel \(ids.sorted().description)") {}
                                }
                            } else {
                                List(selection: Bindable(model).selection) {
                                    ForEach((1...3).map(TeardownItem.init)) { item in
                                        Text(item.name)
                                    }
                                }
                            }
                        case .selectionTogglesOffList:
                            List(selection: model.offerMenu ? Bindable(model).selection : nil) {
                                ForEach((1...3).map(TeardownItem.init)) { item in
                                    Text(item.name)
                                }
                            }
                            .contextMenu(forSelectionType: Int.self) { ids in
                                Button("sel \(ids.sorted().description)") {}
                            }
                        }
                    }
                    .focusSection()
                }
                .frame(height: 9)
            }
        }
        .inRegularSizeClasses()
        .mouseSupport(.full)
    }
}

@MainActor
@Suite("Row context menu section teardown when closed by data or condition change")
struct RowContextMenuTeardownTests {
    @Test(
        "Closing an open row context menu via empty items or removed menu tears down the menu section and restores focus",
        arguments: TeardownMode.allCases)
    private func openRowMenuTeardownRestoresFocus(_ mode: TeardownMode) throws {
        let model = TeardownModel()
        let app = TestApp(TeardownApp(model, mode: mode), width: 60, height: 14)
        var now: Int64 = 0
        func frame() {
            now += 16_666_667
            app.frame(atNanos: now)
        }
        frame()
        // Focus the Table/List section (second sibling section after OTHER).
        app.send(KeyEvent(key: .f6))
        frame()

        // Open the row context menu via secondary click on item2.
        let pos = try #require(
            app.screen.lines.enumerated().compactMap { y, line -> (Int, Int)? in
                guard let range = line.range(of: "item2") else { return nil }
                return (line.distance(from: line.startIndex, to: range.lowerBound), y)
            }.first)
        app.send(MouseEvent(button: .right, phase: .pressed, x: pos.0, y: pos.1))
        app.send(MouseEvent(button: .right, phase: .released, x: pos.0, y: pos.1))
        frame()
        #expect(app.screen.lines.contains { $0.contains("sel [2]") })

        switch mode {
        case .itemsDisappearTable, .itemsDisappearList:
            model.offerItems = false
        case .featureTogglesOffTable, .featureTogglesOffList, .selectionTogglesOffList:
            model.offerMenu = false
        }
        frame()
        frame()
        #expect(!app.screen.lines.contains { $0.contains("sel [2]") }, "menu should dismiss")

        // Space must act on the Table/List (not jump to OTHER, and not stay stuck on a torn-down menu section).
        let beforeSelection = model.selection
        app.send(KeyEvent(key: .space))
        frame()
        #expect(model.otherTaps == 0, "focus jumped back to first section (OTHER)")
        if mode != .selectionTogglesOffList {
            #expect(model.selection != beforeSelection, "Table/List did not regain keyboard focus after menu teardown")
        }
    }
}
