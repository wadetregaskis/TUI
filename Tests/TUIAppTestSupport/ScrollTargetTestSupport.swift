//  🖥️ TUI — A Terminal UI framework for Swift
//  ScrollTargetTestSupport.swift
//
//  What the scroll target behaviour suites share: a harness that renders
//  frames and drives the wheel and keys, and a marked stack of numbered rows.
//
//  Created by Wade Tregaskis
//  License: MIT

// Built for tests only: a plain `swift build -c release` compiles this file empty (see TUITestSupport in Package.swift).
#if TUI_TEST_SUPPORT && canImport(Testing)

@testable import TUIApp
@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUIView

/// Renders frames of one view, and drives its wheel and keys: the harness of
/// the scroll target behaviour suites.
@MainActor
final class ScrollTargetFrames {
    let tui = TUIContext()
    let focusManager = FocusManager()
    var last = FrameBuffer()
    var width: Int
    var height: Int
    /// Whether each frame installs a volatile-read tracker, as the render
    /// loop does: without one the pass's measure memo is off, and a size it
    /// would serve from another question is never seen.
    let memoisesMeasures: Bool

    init(width: Int = 30, height: Int = 10, memoisesMeasures: Bool = false) {
        self.width = width
        self.height = height
        self.memoisesMeasures = memoisesMeasures
    }

    @discardableResult
    func render<V: View>(_ view: V) -> FrameBuffer {
        var environment = EnvironmentValues()
        environment.focusManager = focusManager
        environment.verticalScrollIndicatorVisibility = .hidden
        environment.horizontalScrollIndicatorVisibility = .hidden
        environment.applyRuntimeServices(from: tui)
        if memoisesMeasures { environment.installVolatileReadTracker(VolatileReadTracker()) }
        // Rooted as the run loop roots a frame (`RenderLoop.rootIdentity`), at a
        // type, not at `RenderContext`'s default of the empty raw path: under a
        // raw root every ancestry check (`ViewIdentity.isAncestor(of:)`, which
        // the frame's state and cache sweeps ask of every entry) renders both
        // paths as strings to compare them, which no app's frame does. That
        // was 30% of `ColumnOfSeveralTargetLandingTests`.
        let context = RenderContext(
            availableWidth: width, availableHeight: height, environment: environment, tuiContext: tui,
            identity: ViewIdentity(rootType: ScrollTargetFrames.self))
        tui.stateStorage.beginRenderPass()
        tui.renderCache.beginRenderPass()
        focusManager.beginRenderPass()
        last = tui.stateStorage.inRenderPass { renderToBuffer(view, context: context) }
        focusManager.endRenderPass()
        tui.stateStorage.endRenderPass()
        tui.renderCache.removeInactive()
        tui.mouseEventDispatcher.setRegions(last.hitTestRegions)
        return last
    }

    /// One wheel tick over the middle of the view.
    func wheel(_ button: MouseButton) {
        tui.mouseEventDispatcher.setActiveSupport(.standard)
        _ = tui.mouseEventDispatcher.dispatch(
            MouseEvent(button: button, phase: .scrolled, x: width / 2, y: height / 2))
    }

    var scrollView: ScrollViewHandler? {
        focusManager.activeSection?.focusables.compactMap { $0 as? ScrollViewHandler }.first
    }

    /// The first row number drawn on the frame's first line that has one.
    var topRow: Int? {
        for line in last.lines {
            let text = line.stripped
            if let marker = text.range(of: "row ") {
                return Int(text[marker.upperBound...].prefix { $0.isNumber })
            }
        }
        return nil
    }
}

/// A stack of `count` rows marked with `scrollTargetLayout()`, lazy unless
/// asked otherwise, each `height` lines tall with its number on its first line.
@MainActor
func scrollTargetRows(_ count: Int, height: @escaping (Int) -> Int = { _ in 1 }, lazy: Bool = true) -> AnyView {
    let rows = ForEach(0..<count, id: \.self) { index in
        Text("row \(index)").frame(height: height(index), alignment: .top)
    }
    return lazy
        ? AnyView(LazyVStack(alignment: .leading, spacing: 0) { rows }.scrollTargetLayout())
        : AnyView(VStack(alignment: .leading, spacing: 0) { rows }.scrollTargetLayout())
}

#endif
