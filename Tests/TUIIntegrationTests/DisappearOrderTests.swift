//  🖥️ TUI — A Terminal UI framework for Swift
//  DisappearOrderTests.swift
//
//  Views that leave in one frame run their `onDisappear` in a fixed order:
//  each after the views inside it — a presentation's content counting as
//  inside the view it was presented from — and views side by side in the
//  order they were drawn. SwiftUI's order where it was measured:
//  `Tools/SwiftUIProbes/Stacked presentations (HUNT-PRESENT)`, step 3, the
//  inner sheet's content before the outer's; `Navigation identities (H-69)`,
//  3A and 3C, the lower of two popped screens first. They ran in a `Set`'s
//  order, which changes from run to run.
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
    var shown = true
    var first = false
    var second = false
    var third = false
    @ObservationIgnored var log: [String] = []
}

/// Six rows side by side, the third holding two of its own, all going at once.
private struct Rows: View {
    let model: Model

    var body: some View {
        if model.shown {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(0..<6, id: \.self) { row in
                    if row == 2 {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("inside a").onDisappear { model.log.append("2a") }
                            Text("inside b").onDisappear { model.log.append("2b") }
                        }
                        .onDisappear { model.log.append("2") }
                    } else {
                        Text("row \(row)").onDisappear { model.log.append("\(row)") }
                    }
                }
            }
            .onDisappear { model.log.append("stack") }
        } else {
            Text("gone")
        }
    }
}

/// Three sheets, each presented from the one before, its `onDisappear` written
/// on the view the next is presented from — as the probe writes it.
private struct Sheets: View {
    @Bindable var model: Model

    var body: some View {
        Text("page")
            .sheet(isPresented: $model.first) {
                Text("the first sheet")
                    .onDisappear { model.log.append("first") }
                    .sheet(isPresented: $model.second) {
                        Text("the second sheet")
                            .onDisappear { model.log.append("second") }
                            .sheet(isPresented: $model.third) {
                                Text("the third sheet").onDisappear { model.log.append("third") }
                            }
                    }
            }
    }
}

@MainActor
@Suite("The order onDisappear runs in")
struct DisappearOrderTests {
    @Test("Views side by side in drawing order, each after the views inside it")
    func rowsInOrder() {
        let model = Model()
        let app = TestApp(width: 40, height: 12) { Rows(model: model) }
        #expect(app.screen.contains("row 5"))
        model.shown = false
        #expect(app.screen.contains("gone"))
        #expect(model.log == ["0", "1", "2a", "2b", "2", "3", "4", "5", "stack"], "ran: \(model.log)")
    }

    @Test("Sheets dismissed together: the innermost content's first, as SwiftUI's")
    func innerSheetFirst() {
        let model = Model()
        let app = TestApp(width: 40, height: 12) { Sheets(model: model) }
        model.first = true
        model.second = true
        model.third = true
        #expect(app.screen.contains("the third sheet"), "\(app.screen)")
        model.first = false
        #expect(!app.screen.contains("the first sheet"), "\(app.screen)")
        #expect(model.log == ["third", "second", "first"], "ran: \(model.log)")
    }
}
