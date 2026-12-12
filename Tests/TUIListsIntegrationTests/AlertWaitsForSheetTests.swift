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

import TUILists
import TUIPresentation
import TUITesting
import TUIView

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

// MARK: - Served beside an unrelated change

/// What the render cache can serve in an alert's content: the sheet's
/// presenter in a view of its own, drawn beside a row that changes on every
/// frame. The alert learns the sheet is up only from the presenter's write
/// into its `AlertHold` as it draws presented, and the hold is the same
/// object on every frame it waits, so a memo serving the presenter's view
/// would skip that write and present the alert over the sheet.
@MainActor
@Observable
private final class TickingModel {
    var sheet = false
    var alert = false
    var tick = 0
    /// How many times ``SheetPresenter``'s body ran.
    @ObservationIgnored var presenterBodies = 0
}

/// Where the sheet's presenter sits in the alert's content.
enum AlertHoldPresenterPlace: CaseIterable, Sendable {
    /// A composite of its own, in a stack.
    case composite
    /// `.equatable()`: the buffer memo.
    case equatable
    /// A row of a `List`: a memoized row, re-checked by its value.
    case listRow
}

private struct Ticker: View {
    let model: TickingModel
    var body: some View { Text(verbatim: "tick \(model.tick)") }
}

private struct SheetPresenter: View, Equatable {
    let model: TickingModel

    var body: some View {
        model.presenterBodies += 1
        // No control beside the sheet or in it: a focusable's registration
        // keeps every memo above it from storing, so the presenter's view would
        // never be served, and a memo would be kept from serving the presented
        // sheet by its control rather than by the presenter itself.
        return Text("page").sheet(isPresented: Bindable(model).sheet) { Text("the sheet") }
    }

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool { lhs.model === rhs.model }
}

private struct TickingPage: View {
    let model: TickingModel
    let place: AlertHoldPresenterPlace

    var body: some View {
        content.alert("The question", isPresented: Bindable(model).alert) { Button("Answer") {} }
    }

    @ViewBuilder private var content: some View {
        switch place {
        case .composite:
            VStack(alignment: .leading, spacing: 0) {
                Ticker(model: model)
                SheetPresenter(model: model)
            }
        case .equatable:
            VStack(alignment: .leading, spacing: 0) {
                Ticker(model: model)
                SheetPresenter(model: model).equatable()
            }
        case .listRow:
            List {
                Ticker(model: model)
                SheetPresenter(model: model)
            }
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

    /// The hold is a mailbox the alert reads after drawing its content, and the
    /// same object on every frame it waits: a memo between the alert and the
    /// sheet's presenter that served the presenter's view would skip its
    /// write. None can: a presented sheet is an overlay in its presenter's
    /// buffer, which no memo stores (`RenderCache.isStorable`), and it declares
    /// render side effects no memo can replay on every frame it draws
    /// (`takeKeyboard`, `joinThePage`, its Resize and Move stops), so the
    /// presenter draws, and writes, on every frame. The overlay alone holds the
    /// alert: with every side-effect declaration dropped, this passed; with the
    /// overlay gate lifted too, the presenter was served and the alert came
    /// over a sheet gone from the screen, in all three places.
    @Test(
        "The alert waits through frames the cache serves beside an unrelated change",
        arguments: AlertHoldPresenterPlace.allCases)
    func heldThroughServedFrames(place: AlertHoldPresenterPlace) {
        let model = TickingModel()
        let app = TestApp(width: 60, height: 16) { TickingPage(model: model, place: place) }
        #expect(app.screen.contains("tick 0"), "\(app.screen)")
        // The cache serves the presenter's view while nothing it reads changes,
        // once the first frames have stored it.
        for _ in 0..<3 {
            model.tick += 1
            _ = app.screen
        }
        let bodiesBefore = model.presenterBodies
        for _ in 0..<5 {
            model.tick += 1
            #expect(app.screen.contains("tick \(model.tick)"), "\(app.screen)")
        }
        // A memo verifier draws every serve again to compare it, body and all.
        let verifying = RenderCache.verifiesRenderMemo || RenderCache.verifiesMeasureMemo
        #expect(
            verifying || model.presenterBodies == bodiesBefore,
            "the presenter's view was not served: this proves nothing")

        model.sheet = true
        model.alert = true
        _ = app.screen
        let bodiesHeld = model.presenterBodies
        for _ in 0..<20 {
            model.tick += 1
            let screen = app.screen
            #expect(screen.contains("the sheet"), "\(screen)")
            #expect(!screen.contains("The question"), "the alert came over the sheet at tick \(model.tick):\n\(screen)")
        }
        // Drawn on every frame it is up, never served: so it says so each time.
        #expect(model.presenterBodies - bodiesHeld >= 20, "the presenter was served while its sheet was up")

        app.press(.escape)
        #expect(!model.sheet)
        for _ in 0..<5 {
            model.tick += 1
            let screen = app.screen
            #expect(screen.contains("The question"), "the alert did not come:\n\(screen)")
            #expect(!screen.contains("the sheet"), "\(screen)")
        }
        app.press(.escape)
        #expect(!model.alert)
        #expect(!app.screen.contains("The question"), "\(app.screen)")
    }
}
