//  🖥️ TUI — A Terminal UI framework for Swift
//  TabViewIdleRenderTests.swift
//
//  A settled TabView must not ask for another frame. Its per-width size memo
//  is written during the MEASURE pass; it was a StateBox, and writing one
//  invalidates the render cache and requests a render — so a memo that
//  compared unequal to itself was a render loop, not a slow path. The memo is
//  now a class in the box, written without writing the box (TABMEMO), and
//  this pins that it stays quiet.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIFoundation
import TUITabs
@testable import TUITestSupport

@MainActor
@Suite("TabView idle renders")
struct TabViewIdleRenderTests {

    /// Renders one frame the way the loop does — the cache's pass boundary
    /// first — and answers how many subtree clears that boundary applied.
    ///
    /// That count is the oracle, in place of the app's `needsRender`. Two
    /// reasons, and the second is why it is the DRAIN rather than the total:
    ///
    /// - `needsRender` was process-wide when this was written. A `@State` write
    ///   in any test running beside this one set it, so a NEGATIVE assertion on
    ///   it failed for someone else's reason — which is what happened here
    ///   under a parallel run. Every app has its own now, but the count says
    ///   more: which writes were made, not merely that one was.
    /// - The total number of subtree clears grows by one every frame for
    ///   reasons that are not this bug: a tint, a focus registration, a theme
    ///   and an environment write all clear DURING a render, by design.
    ///   A `@State` write does not — it enqueues, and `beginRenderPass` applies
    ///   it at the next boundary. So measuring across that boundary with no
    ///   render in between isolates exactly the writes a frame made.
    @discardableResult
    private func frame(_ view: some View, tui: TUIContext, width: Int) -> Int {
        let before = tui.renderCache.stats.subtreeClears
        tui.renderCache.beginRenderPass()
        let drained = tui.renderCache.stats.subtreeClears - before
        var env = EnvironmentValues()
        env.focusManager = FocusManager()
        env.applyRuntimeServices(from: tui)
        let context = RenderContext(
            availableWidth: width, availableHeight: 12, environment: env, tuiContext: tui)
        tui.stateStorage.beginRenderPass()
        _ = renderToBuffer(view, context: context)
        tui.stateStorage.endRenderPass()
        return drained
    }

    @Test("A settled TabView asks for no further frames")
    func settledTabViewIsQuiet() {
        // The bug: the size memo's LRU order moves on every `set`, and a
        // TabView measures at more than one width per frame (the panel sizes to
        // its widest tab, then renders at the panel's width). So the memo
        // compared unequal to itself every frame, the guarded write fired, the
        // write asked for another render — and a page with a TabView on it
        // rendered forever, drawing an identical picture. 14% of a core on the
        // Example's Tab Views page with nothing animating.
        let tui = TUIContext()
        // Bordered, because that style measures its content at the interior
        // width while the view is measured at the full one — two widths per
        // frame, which is what makes the LRU order flip.
        // Inside a ScrollView that overflows, which is how the Example's pages
        // are built: the bar takes a column, so the tabs are measured at one
        // width and rendered at another — two entries in the memo per frame,
        // and that is what makes the LRU order flip.
        let view = ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                TabView(selection: .constant(0)) {
                    Tab("One", value: 0) { Text("a short tab") }
                    Tab("Two", value: 1) { Text("a considerably wider tab body") }
                }
                .tabViewStyle(.bordered)
                ForEach(0..<30, id: \.self) { Text("filler \($0)") }
            }
        }

        // Two frames to settle: the first fills the memo and builds the
        // TabView's own `@State`, and the second is where that write is
        // applied. Each later frame's boundary reports what the frame BEFORE
        // it wrote, so the assertions below are about frames three and four.
        // Three, not two, here: the tab view takes the focus during the first
        // frame, and the scroll view, with the focus inside it, lays out beside
        // its bar from the second, which a running app's frame settling would
        // have done within the first (`settleScrollIndicatorPlacement`); this
        // harness walks once a frame, so the tabs' memo meets the new width a
        // frame later.
        frame(view, tui: tui, width: 60)
        frame(view, tui: tui, width: 60)
        frame(view, tui: tui, width: 60)

        #expect(
            frame(view, tui: tui, width: 60) == 0,
            "a settled TabView dirtied state, so the loop would render again")
        #expect(
            frame(view, tui: tui, width: 60) == 0,
            "...and it is still doing it on the frame after that")
    }

    /// Beside a sidebar the strip is not drawn and registers no focus stop,
    /// and that registration was what kept the tab view's own state from one
    /// frame to the next. Nothing kept it, so the size memo the measure pass
    /// wrote was gone by the next pass, which wrote it again: every frame of
    /// a page with a `.sidebarAdaptable` tab view asked for another, and the
    /// write cleared every memo around the tab view as it did.
    @Test("A settled sidebar tab view asks for no further frames")
    func settledSidebarTabViewIsQuiet() {
        let tui = TUIContext()
        let view = TabView(selection: .constant(0)) {
            Tab("One", value: 0) { Text("a short tab") }
            Tab("Two", value: 1) { Text("a considerably wider tab body") }
        }
        .tabViewStyle(.sidebarAdaptable)

        frame(view, tui: tui, width: 60)
        frame(view, tui: tui, width: 60)

        #expect(
            frame(view, tui: tui, width: 60) == 0,
            "a settled sidebar tab view dirtied state, so the loop would render again")
        #expect(
            frame(view, tui: tui, width: 60) == 0,
            "...and it is still doing it on the frame after that")
    }
}
