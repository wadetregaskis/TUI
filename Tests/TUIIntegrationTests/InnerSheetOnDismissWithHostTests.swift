//  🖥️ TUI — A Terminal UI framework for Swift
//  InnerSheetOnDismissWithHostTests.swift
//
//  A sheet presented from a sheet goes when the outer one is dismissed, and
//  its `onDismiss` runs then, as SwiftUI runs it — though its binding is left
//  true, as SwiftUI leaves it (measured on macOS 15.8.3,
//  `Tools/SwiftUIProbes/Stacked presentations (HUNT-PRESENT)`). It never ran:
//  `onDismiss` watched the binding, which did not change. The inner one's
//  runs first, as SwiftUI's does (steps 3 and 7 of the probe).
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
    var outer = false
    var inner = false
    @ObservationIgnored var log: [String] = []
}

private struct Page: View {
    @Bindable var model: Model
    let innerIsACover: Bool

    var body: some View {
        Text("page")
            .sheet(isPresented: $model.outer, onDismiss: { model.log.append("outer onDismiss") }, content: { outer })
    }

    @ViewBuilder private var outer: some View {
        let content = Text("the outer sheet")
        if innerIsACover {
            content.fullScreenCover(
                isPresented: $model.inner, onDismiss: { model.log.append("inner onDismiss") },
                content: { Text("the inner one") })
        } else {
            content.sheet(
                isPresented: $model.inner, onDismiss: { model.log.append("inner onDismiss") },
                content: { Text("the inner one") })
        }
    }
}

@MainActor
@Suite("A sheet presented from a sheet runs its onDismiss when the outer one is dismissed")
struct InnerSheetOnDismissWithHostTests {
    @Test("Dismissing the outer sheet runs the inner one's onDismiss once, and leaves its binding", arguments: [false, true])
    func innerOnDismissRuns(innerIsACover: Bool) {
        let model = Model()
        let app = TestApp(width: 60, height: 16) { Page(model: model, innerIsACover: innerIsACover) }
        model.outer = true
        model.inner = true
        #expect(app.screen.contains("the inner one"), "sanity: both are up:\n\(app.screen)")

        model.outer = false
        #expect(!app.screen.contains("the outer sheet"), "the outer sheet is still up:\n\(app.screen)")
        #expect(model.log == ["inner onDismiss", "outer onDismiss"], "ran: \(model.log)")
        #expect(model.inner, "the inner binding was written")

        // Nothing more on the frames after.
        model.log = []
        app.advance(by: .seconds(1))
        #expect(model.log.isEmpty, "ran again: \(model.log)")

        // Each dismissed on its own runs its own, once.
        model.outer = true
        #expect(app.screen.contains("the inner one"), "the inner one is presented again with it:\n\(app.screen)")
        model.inner = false
        _ = app.screen
        model.outer = false
        _ = app.screen
        #expect(model.log == ["inner onDismiss", "outer onDismiss"], "ran: \(model.log)")
    }
}
