//  🖥️ TUI — A Terminal UI framework for Swift
//  ListEscapeFallsThroughTests.swift
//
//  Escape on a focused `List` or `Table` with rows selected keeps the
//  selection and goes on to what is around the control, an `.onExitCommand`
//  or a sheet's dismissal, as SwiftUI's does on macOS (measured,
//  `Tools/SwiftUIProbes/Escape in a focused list or field (HUNT-ESCAPE)/`;
//  the owner's HE-LISTESC, 2026-12-05). Until then a multiple selection took
//  the first Escape and emptied itself.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUICore
import TUIPresentation
import TUITables
import TUITesting

/// A row of the lists and tables under test.
struct ListEscapeRow: Identifiable {
    let id: Int
    let name: String
}

/// What the views under test are bound to, and what they heard.
final class ListEscapeModel: @unchecked Sendable {
    var set: Set<Int> = [2, 3]
    var single: Int? = 2
    var exits = 0
    var presented = true

    var setBinding: Binding<Set<Int>> { Binding(get: { self.set }, set: { self.set = $0 }) }
    var singleBinding: Binding<Int?> { Binding(get: { self.single }, set: { self.single = $0 }) }
    var presentedBinding: Binding<Bool> { Binding(get: { self.presented }, set: { self.presented = $0 }) }
}

/// The four controls the probe measured, less the field: a list and a table,
/// each bound to a `Set` and to an `Optional`.
enum ListEscapeControl: CaseIterable, CustomTestStringConvertible {
    case listSet, listSingle, tableSet, tableSingle

    var testDescription: String {
        switch self {
        case .listSet: "List bound to a Set"
        case .listSingle: "List bound to an Optional"
        case .tableSet: "Table bound to a Set"
        case .tableSingle: "Table bound to an Optional"
        }
    }

    private static let rows = (1...4).map { ListEscapeRow(id: $0, name: "Row \($0)") }

    @MainActor @ViewBuilder
    func view(_ model: ListEscapeModel) -> some View {
        switch self {
        case .listSet:
            List(Self.rows, selection: model.setBinding) { Text($0.name) }
        case .listSingle:
            List(Self.rows, selection: model.singleBinding) { Text($0.name) }
        case .tableSet:
            Table(Self.rows, selection: model.setBinding) { TableColumn("Name", value: \ListEscapeRow.name) }
        case .tableSingle:
            Table(Self.rows, selection: model.singleBinding) { TableColumn("Name", value: \ListEscapeRow.name) }
        }
    }
}

@MainActor
@Suite("Escape on a focused list or table falls through, keeping the selection")
struct ListEscapeFallsThroughTests {

    @Test(
        "Escape reaches the exit command around the control, twice, the selection kept",
        arguments: ListEscapeControl.allCases)
    func exitCommand(_ control: ListEscapeControl) {
        let model = ListEscapeModel()
        let app = TestApp(width: 40, height: 12) {
            control.view(model).onExitCommand { model.exits += 1 }
        }
        app.press(.escape)
        #expect(model.exits == 1, "the first Escape went on to the exit command")
        #expect(model.set == [2, 3] && model.single == 2, "the selection stayed")
        app.press(.escape)
        #expect(model.exits == 2)
        #expect(model.set == [2, 3] && model.single == 2)
    }

    @Test("Escape dismisses a sheet holding the control, the selection kept", arguments: ListEscapeControl.allCases)
    func sheetDismissal(_ control: ListEscapeControl) {
        let model = ListEscapeModel()
        let app = TestApp(width: 40, height: 16) {
            Text("PAGE").sheet(isPresented: model.presentedBinding) {
                control.view(model).frame(height: 8)
            }
        }
        app.press(.escape)
        #expect(!model.presented, "the first Escape dismissed the sheet")
        #expect(model.set == [2, 3] && model.single == 2, "the selection stayed")
    }

    @Test("Escape in extend mode ends the mode alone, and the next one falls through")
    func extendModeFirst() {
        let model = ListEscapeModel()
        let app = TestApp(width: 40, height: 12) {
            ListEscapeControl.listSet.view(model).onExitCommand { model.exits += 1 }
        }
        app.press(.character("v"), modifiers: .control)
        let extended = model.set
        app.press(.escape)
        #expect(model.exits == 0, "the first Escape ended extend mode")
        #expect(model.set == extended)
        app.press(.escape)
        #expect(model.exits == 1)
        #expect(model.set == extended)
    }
}
