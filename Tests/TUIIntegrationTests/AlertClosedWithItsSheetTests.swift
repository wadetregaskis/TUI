//  🖥️ TUI — A Terminal UI framework for Swift
//  AlertClosedWithItsSheetTests.swift
//
//  An alert or a confirmation dialog presented from a sheet closes with the
//  sheet: dismissed while the alert is up, the sheet takes the alert with it,
//  and the alert's binding is false, as SwiftUI sets it (measured on macOS
//  15.8.3, `Tools/SwiftUIProbes/Stacked presentations (HUNT-PRESENT)`). Left
//  true, the alert came back on its own the next time the sheet was presented.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

import TUIPresentation
import TUITesting

@MainActor
@Observable
private final class Model {
    var sheet = false
    var alert = false
}

/// A page whose sheet asks a question: an alert, or a confirmation dialog.
private struct Page: View {
    @Bindable var model: Model
    let asksWithADialog: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button("Open") { model.sheet = true }
            Text("page")
        }
        .sheet(isPresented: $model.sheet) { sheet }
    }

    @ViewBuilder private var sheet: some View {
        let content = VStack(alignment: .leading, spacing: 0) {
            Text("the sheet")
            Button("Ask") { model.alert = true }
        }
        if asksWithADialog {
            content.confirmationDialog("The question", isPresented: $model.alert) {
                Button("Answer") {}
            }
        } else {
            content.alert("The question", isPresented: $model.alert) {
                Button("Answer") {}
            }
        }
    }
}

@MainActor
@Suite("An alert presented from a sheet closes with the sheet")
struct AlertClosedWithItsSheetTests {
    @Test(
        "Dismissing the sheet while its alert is up sets the alert's binding false",
        arguments: [false, true])
    func closedWithTheSheet(asksWithADialog: Bool) {
        let model = Model()
        let app = TestApp(width: 60, height: 16) { Page(model: model, asksWithADialog: asksWithADialog) }
        model.sheet = true
        model.alert = true
        #expect(app.screen.contains("The question"), "sanity: the alert is up:\n\(app.screen)")

        model.sheet = false
        #expect(!app.screen.contains("the sheet"), "the sheet is still up:\n\(app.screen)")
        #expect(!model.alert, "the alert's binding is still true")

        // Presented again, the sheet does not bring the question back.
        model.sheet = true
        #expect(app.screen.contains("the sheet"), "sanity: the sheet is up again:\n\(app.screen)")
        #expect(!app.screen.contains("The question"), "the alert came back with the sheet:\n\(app.screen)")
        #expect(!model.alert)
    }
}
