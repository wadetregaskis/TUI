//  🖥️ TUI — A Terminal UI framework for Swift
//  HeadlessAnimationStepTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUICore
@testable import TUIFoundation
@testable import TUIView

/// An app whose whole window is one page.
private struct PageApp<Content: View>: App {
    let page: @MainActor () -> Content
    /// `App`'s requirement; these apps are built with ``init(_:)``.
    init() { self.page = { fatalError("built with init(_:)") } }
    init(@ViewBuilder _ page: @escaping @MainActor () -> Content) { self.page = page }
    var body: some Scene { WindowGroup { page() } }
}

/// A headless app has no cursor timer to count the animation steps, and counts
/// them off the time each frame is given.
@MainActor
@Suite("Animation steps in a headless app")
struct HeadlessAnimationStepTests {

    /// The frame each render was told it was.
    private final class Frames {
        var seen: [AnimationFrame] = []
    }

    private struct Probe: View, Renderable {
        let frames: Frames
        var body: Never { fatalError("Probe renders via Renderable") }
        func renderToBuffer(context: RenderContext) -> FrameBuffer {
            if !context.isMeasuring { frames.seen.append(context.environment.animationFrame) }
            return FrameBuffer(lines: ["probe"])
        }
    }

    private struct Page: View {
        let frames: Frames
        var body: some View {
            // The date, so that each frame draws the probe again.
            TimelineView(.animation) { _ in Probe(frames: frames) }
        }
    }

    @Test("The step goes on with the frame's time, one every 50 ms")
    func stepFollowsTheTime() throws {
        let frames = Frames()
        let app = HeadlessApp(PageApp { Page(frames: frames) }, width: 20, height: 3)
        for milliseconds in [10_000, 10_049, 10_050, 10_399] as [Int64] {
            app.frame(atNanos: milliseconds * 1_000_000)
            let frame = try #require(frames.seen.last)
            #expect(frame.nowNanos == milliseconds * 1_000_000)
            #expect(frame.step == Int(milliseconds / 50))
        }
    }
}
