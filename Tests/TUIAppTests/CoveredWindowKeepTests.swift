//  🖥️ TUI — A Terminal UI framework for Swift
//  CoveredWindowKeepTests.swift
//
//  Verifies that a window covered behind another skips its hidden render on
//  clean frames (via `keepingCoveredScreen`) while still re-rendering when its
//  own observed state changes, preserving `@State` and modal presentation state.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIFoundation
import TUITesting

@Observable
@MainActor
private final class CoveredWindowModel {
    var coveredLabel = "Initial"
    var coveredSheet = false
}

private final class RenderCounter: @unchecked Sendable {
    var count = 0
}

private struct BackWindowPage: View {
    let model: CoveredWindowModel
    let counter: RenderCounter
    @State private var localCount = 0
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        counter.count += 1
        return VStack {
            Text("Back: \(model.coveredLabel) Local: \(localCount)")
            Button("IncBack") { localCount += 1 }
            Button("OpenFront") { openWindow(id: "front") }
        }
        .sheet(isPresented: Binding(get: { model.coveredSheet }, set: { model.coveredSheet = $0 })) {
            Text("CoveredSheet")
        }
    }
}

private struct FrontWindowPage: View {
    @State private var frontClicks = 0
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack {
            Text("FrontClicks: \(frontClicks)")
            Button("BumpFront") { frontClicks += 1 }
            Button("CloseFront") { dismiss() }
        }
    }
}

private struct TwoWindowKeepApp: App {
    let model: CoveredWindowModel?
    let counter: RenderCounter?

    init() {
        self.model = nil
        self.counter = nil
    }

    init(model: CoveredWindowModel, counter: RenderCounter) {
        self.model = model
        self.counter = counter
    }

    var body: some Scene {
        WindowGroup("Back") {
            if let model, let counter {
                BackWindowPage(model: model, counter: counter)
            }
        }
        Window("Front", id: "front") {
            FrontWindowPage()
        }
    }
}

@MainActor
@Suite("Covered window render keep")
struct CoveredWindowKeepTests {
    @Test("Covered window skips hidden render on front-window edits, re-renders on own writes, and keeps @State")
    func coveredWindowSkipsCleanFramesAndReactsToOwnWrites() throws {
        let model = CoveredWindowModel()
        let counter = RenderCounter()
        let app = TestApp(TwoWindowKeepApp(model: model, counter: counter), width: 60, height: 14)

        // Increment @State in back window, then open front window over it.
        try app.click("IncBack")
        #expect(app.screen.contains("Local: 1"))

        try app.click("OpenFront")
        #expect(app.screen.contains("FrontClicks: 0"))

        // One more front click settles the covered-window keep entry.
        try app.click("BumpFront")
        #expect(app.screen.contains("FrontClicks: 1"))
        let countAfterSettle = counter.count

        // Four more front-window edits: covered back window must not re-run its body.
        for step in 2...5 {
            try app.click("BumpFront")
            #expect(app.screen.contains("FrontClicks: \(step)"))
        }
        #expect(
            counter.count == countAfterSettle,
            "covered window re-rendered \(counter.count - countAfterSettle) times during front-window edits")

        // Writing state observed by the covered window invalidates its keep and re-renders it.
        model.coveredLabel = "Updated"
        app.stepFrame(by: 50_000_000)
        #expect(counter.count > countAfterSettle, "covered window must re-render when its observed state changes")

        // Closing the front window reveals the updated back window with its @State intact.
        try app.click("CloseFront")
        #expect(app.screen.contains("Back: Updated Local: 1"))
    }
}
