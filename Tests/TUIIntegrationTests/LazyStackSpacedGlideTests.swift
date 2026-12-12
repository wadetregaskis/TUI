//  🖥️ TUI — A Terminal UI framework for Swift
//  LazyStackSpacedGlideTests.swift
//
//  Verifies spaced LazyVStack rows keep their exact position on the first
//  frame of an animated removal.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
@testable import TUICore
import TUIEffects
@testable import TUIFoundation
@testable import TUITesting
@testable import TUITestSupport

@MainActor
@Suite("LazyVStack spaced removal glide")
struct LazyStackSpacedGlideTests {
    @Test("Spaced LazyVStack rows keep their place on the first frame of an animated removal")
    func spacedLazyStackGlideStartsFromTrueSlotY() throws {
        struct Harness: View {
            @State private var showsPanel = false

            var body: some View {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        Button("Toggle") {
                            withAnimation(.linear(duration: 1)) { showsPanel.toggle() }
                        }
                        VStack(alignment: .leading, spacing: 0) {
                            if showsPanel {
                                Text(verbatim: "Panel")
                                    .frame(height: 4)
                                    .transition(.opacity)
                            }
                        }
                        Text(verbatim: "Below")
                    }
                }
            }
        }

        let app = TestApp(width: 40, height: 20) { Harness() }
        let hiddenBelow = try #require(app.screen.location(of: "Below")?.y)
        try app.click("Toggle")
        app.headless.frame(atNanos: app.headless.lastFrameNanos + 1_100_000_000)
        let shownBelow = try #require(app.screen.location(of: "Below")?.y)
        #expect(shownBelow == hiddenBelow + 6)

        try app.click("Toggle")
        // Advance one frame into the 1s linear removal: with `spacing: 2`, "Below" must
        // stay at `shownBelow` (not jump down by `spacing` from `slot.y + spacingBefore`).
        app.headless.frame(atNanos: app.headless.lastFrameNanos + 17_000_000)
        let firstFrameBelow = try #require(app.screen.location(of: "Below")?.y)
        #expect(firstFrameBelow == shownBelow)

        app.headless.frame(atNanos: app.headless.lastFrameNanos + 500_000_000)
        let midGlideBelow = try #require(app.screen.location(of: "Below")?.y)
        #expect(midGlideBelow < shownBelow && midGlideBelow > hiddenBelow)

        app.headless.frame(atNanos: app.headless.lastFrameNanos + 600_000_000)
        let settledBelow = try #require(app.screen.location(of: "Below")?.y)
        #expect(settledBelow == hiddenBelow)
    }
}
