//  🖥️ TUI — A Terminal UI framework for Swift
//  PopoverClosedWithItsSheetTests.swift
//
//  A popover presented from a sheet does not come back with the sheet: the
//  sheet dismissed while the popover is up closes it, its binding set false.
//  SwiftUI leaves the binding true while the sheet is down, then clears it as
//  the sheet is presented again and does not show the popover
//  (`Tools/SwiftUIProbes/Stacked presentations (HUNT-PRESENT)`, steps 16 and
//  17); TUI clears it as the sheet goes, as it does an alert's. It came back
//  with the sheet.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

import TUIPresentation
import TUITesting
import TUITestSupport

@MainActor
@Observable
private final class Model {
    var sheet = false
    var popover = false
}

private struct Page: View {
    @Bindable var model: Model

    var body: some View {
        Text("page")
            .sheet(isPresented: $model.sheet) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("the sheet")
                    Button("Details") { model.popover = true }
                        .popover(isPresented: $model.popover) { Text("the popover") }
                }
            }
    }
}

@MainActor
@Suite("A popover presented from a sheet closes with the sheet")
struct PopoverClosedWithItsSheetTests {
    @Test("Dismissing the sheet with its popover up closes the popover, which the sheet does not bring back")
    func closedWithTheSheet() {
        let model = Model()
        // Regular size classes in any terminal, so a sheet stays a sheet over the page rather than a cover.
        let app = TestApp(width: 60, height: 16) { Page(model: model).inRegularSizeClasses() }
        model.sheet = true
        model.popover = true
        #expect(app.screen.contains("the popover"), "sanity: the popover is up:\n\(app.screen)")

        model.sheet = false
        #expect(!app.screen.contains("the sheet"), "\(app.screen)")
        #expect(!model.popover, "the popover's binding is still true")

        model.sheet = true
        #expect(app.screen.contains("the sheet"), "\(app.screen)")
        #expect(!app.screen.contains("the popover"), "the popover came back with the sheet:\n\(app.screen)")
    }
}
