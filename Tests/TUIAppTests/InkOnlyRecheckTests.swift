//  🖥️ TUI — A Terminal UI framework for Swift
//  InkOnlyRecheckTests.swift
//
//  A kept row's SIZE is served across a change of ink above it — a paint
//  slot, the tint — and its buffer is drawn again in the new ink
//  (SIDEBAR-GRAD). Stress `gradients` rotates a ramp every frame, and every
//  row under it used to be measured again on every frame, its size's re-check
//  refused on `EnvironmentValues.ForegroundStyleKey`.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIFoundation
import TUITesting
@testable import TUITestSupport
@testable import TUIView

/// What the page reads: the ink its rows are drawn in, and whether they are
/// upper-cased, a change that moves cells.
@Observable
private final class Look {
    var ink = Color.red
    var upper = false
}

/// A dozen rows in a scroll view, in `look`'s ink.
private struct InkPage: View {
    let look: Look

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(0..<12, id: \.self) { index in
                    Text("row \(index)" + String(repeating: " ß", count: index % 3)).padding(.leading, index % 2)
                }
            }
        }
        .textCase(look.upper ? .uppercase : nil)
        .foregroundStyle(look.ink)
    }
}

@MainActor
@Suite("A kept size is served across a change of ink")
struct InkOnlyRecheckTests {
    @MainActor
    private final class Driver {
        let warm: TestApp
        let cold: TestApp
        private var now: Int64 = 0

        init(look: Look) {
            warm = TestApp(width: 30, height: 10) { InkPage(look: look) }
            cold = TestApp(width: 30, height: 10) { InkPage(look: look) }
            cold.clearsRenderCacheEachFrame = true
            frame()
            frame()
        }

        func frame() {
            now += 16_666_667
            warm.frame(atNanos: now)
            cold.frame(atNanos: now)
        }

        var counts: RevalidationState.Counts { warm.renderCache.revalidation.counts }
    }

    @Test("Rows in a new ink are served their sizes, and drawn in the new ink")
    func inkChangeServesSizes() {
        let look = Look()
        let driver = Driver(look: look)
        for ink in [Color.green, .blue, .red, .yellow] {
            let before = driver.counts
            look.ink = ink
            driver.frame()
            #expect(driver.warm.screen.styledLines == driver.cold.screen.styledLines, "drawn in the old ink")
            #expect(
                driver.counts.servedApartFromInk >= before.servedApartFromInk + 12,
                "the rows were measured again: \(driver.counts)")
        }
    }

    @Test("A change that moves cells is no change of ink: the rows are measured again")
    func cellChangeMeasuresAgain() {
        let look = Look()
        let driver = Driver(look: look)
        let before = driver.counts
        look.upper = true
        driver.frame()
        #expect(driver.counts.servedApartFromInk == before.servedApartFromInk, "\(driver.counts)")
        #expect(driver.warm.screen.styledLines == driver.cold.screen.styledLines)
        #expect(driver.warm.screen.styledLines.contains { $0.contains("ROW 2 SS SS") }, "\(driver.warm.screen.styledLines)")
    }
}
