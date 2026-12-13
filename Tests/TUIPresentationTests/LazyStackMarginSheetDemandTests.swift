//  🖥️ TUI — A Terminal UI framework for Swift
//  LazyStackMarginSheetDemandTests.swift
//
//  A sheet presented from a lazy stack's row just off screen — the row past
//  the edge the stack draws as its margin — keeps asking for the frames its
//  content wants, as one presented from a `.hidden()` view does. The margin's
//  own wakes and reads are thrown away, since nobody sees the row; the
//  sheet, drawn in the same pass, is on screen.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
import TUIPresentation
@testable import TUITestSupport
@testable import TUIView

/// A sheet's content that reads the pulse and asks the scheduler for frames,
/// as a spinner or a `TimelineView` in a sheet does.
private struct Ticker: View, Renderable {
    var body: Never { fatalError("Ticker renders via Renderable") }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        context.environment.volatileReadTracker?.recordVolatileRead()
        context.requestAnimation(token: "ticker", frameTicks: 3)
        return FrameBuffer(text: "ticking")
    }
}

/// Forty rows in a scroll view five rows high, the one at `presenting`
/// presenting a sheet: rows 0 to 4 are on screen, and row 5 is the margin.
private struct MarginSheetApp: App {
    let presenting: Int

    init() { presenting = 0 }
    init(presenting: Int) { self.presenting = presenting }

    var body: some Scene {
        WindowGroup {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(0..<40, id: \.self) { index in
                        Text(verbatim: "row \(index)")
                            .sheet(isPresented: .constant(index == presenting)) { Ticker() }
                    }
                }
            }
            .frame(height: 5)
        }
    }
}

@MainActor
@Suite("A sheet presented from a lazy stack's margin row keeps asking for frames", .serialized)
struct LazyStackMarginSheetDemandTests {
    @Test("The sheet's content asks for frames, from a row on screen or from the margin", arguments: [2, 5])
    func sheetKeepsDemand(presenting: Int) {
        let harness = RenderLoopHarness()
        let scheduler = AnimationScheduler()
        let activity = harness.loop(MarginSheetApp(presenting: presenting)).render(animationScheduler: scheduler)

        #expect(harness.terminal.allOutput.contains("ticking"), "the sheet is on screen")
        #expect(!harness.terminal.allOutput.contains("row 5"), "row 5 is past the screen's edge")
        #expect(activity.usesPulse, "the sheet's reads were thrown away with the row's")
        #expect(!scheduler.isIdle, "the sheet's wakes went to a scheduler nothing hands on")
    }
}
