//  🖥️ TUI — A Terminal UI framework for Swift
//  AlertWaitsForSheetTests.swift
//
//  A sheet and an alert asked for from one view in one change: the sheet is
//  presented and the alert waits, to be presented once the sheet is
//  dismissed, whichever modifier is written first — as SwiftUI does on macOS
//  (`Tools/SwiftUIProbes/Stacked presentations (HUNT-PRESENT)`, steps 19 to
//  26). TUI presented both, the alert over the sheet or under it by the
//  modifiers' order.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

import TUI
import TUITesting

@MainActor
@Observable
private final class Model {
    var sheet = false
    var alert = false
}

private struct Page: View {
    @Bindable var model: Model
    let alertWrittenFirst: Bool

    var body: some View {
        if alertWrittenFirst {
            page.alert("The question", isPresented: $model.alert) { Button("Answer") {} }
                .sheet(isPresented: $model.sheet) { sheet }
        } else {
            page.sheet(isPresented: $model.sheet) { sheet }
                .alert("The question", isPresented: $model.alert) { Button("Answer") {} }
        }
    }

    private var page: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button("Opener") {}.focusID("opener")
            Text("page")
        }
    }

    private var sheet: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("the sheet")
            Button("Inside") {}.focusID("inside")
        }
    }
}

@MainActor
@Suite("An alert asked for with a sheet waits for the sheet")
struct AlertWaitsForSheetTests {
    @Test("The sheet first, then the alert once it goes, whichever is written first", arguments: [false, true])
    func sheetFirst(alertWrittenFirst: Bool) {
        let model = Model()
        let app = TestApp(width: 60, height: 16) { Page(model: model, alertWrittenFirst: alertWrittenFirst) }
        #expect(app.focusedID == "opener")
        model.sheet = true
        model.alert = true
        #expect(app.screen.contains("the sheet"), "\(app.screen)")
        #expect(!app.screen.contains("The question"), "the alert did not wait:\n\(app.screen)")
        #expect(app.focusedID == "inside", "\(app.focusedID ?? "nil")")
        #expect(model.alert, "the alert's binding is still true while it waits")

        app.press(.escape)
        #expect(!model.sheet)
        #expect(app.screen.contains("The question"), "the alert did not come:\n\(app.screen)")
        #expect(!app.screen.contains("the sheet"), "\(app.screen)")

        app.press(.escape)
        #expect(!model.alert)
        #expect(!app.screen.contains("The question"), "\(app.screen)")
        #expect(app.focusedID == "opener", "the focus came back to \(app.focusedID ?? "nil")")
    }

    @Test("An alert asked for alone is presented at once")
    func alone() {
        let model = Model()
        let app = TestApp(width: 60, height: 16) { Page(model: model, alertWrittenFirst: false) }
        model.alert = true
        #expect(app.screen.contains("The question"), "\(app.screen)")
        app.press(.escape)
        model.alert = true
        #expect(app.screen.contains("The question"), "asked for again:\n\(app.screen)")
    }
}
