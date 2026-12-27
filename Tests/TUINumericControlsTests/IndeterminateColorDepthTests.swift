//  🖥️ TUI — A Terminal UI framework for Swift
//  IndeterminateColorDepthTests.swift
//
//  An indeterminate bar's kept cycle is built at a colour depth, and is not
//  served at another: the frames are finished text, spelled at the depth of
//  the build.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUICore
@testable import TUIFoundation
@testable import TUINumericControls
@testable import TUITestSupport

@MainActor
@Suite("An indeterminate bar's cycle follows the colour depth")
struct IndeterminateColorDepthTests {
    /// The bar's frames at `depth`, its state kept in `tui` at one identity.
    private func frames(at depth: ColorDepth, tui: TUIContext) -> [String] {
        var environment = EnvironmentValues()
        environment.focusManager = FocusManager()
        environment.applyRuntimeServices(from: tui)
        let context = RenderContext(
            availableWidth: 12, availableHeight: 1, environment: environment,
            tuiContext: tui, identity: ViewIdentity(path: "Root"))
        tui.stateStorage.beginRenderPass()
        defer { tui.stateStorage.endRenderPass() }
        return ColorDepth.withCurrent(depth) {
            renderToBuffer(ProgressView(), context: context).animatedCells.first?.frames ?? []
        }
    }

    private static func freshContext() -> TUIContext {
        TUIContext(
            lifecycle: LifecycleManager(firesEffects: false), keyEventDispatcher: KeyEventDispatcher(),
            preferences: PreferenceStorage(), stateStorage: StateStorage())
    }

    @Test("A bar drawn again at a lower depth has that depth's frames", arguments: [ColorDepth.palette256, .basic16, .noColor])
    func cycleIsRebuiltAtTheNewDepth(depth: ColorDepth) {
        let tui = Self.freshContext()
        let truecolor = frames(at: .truecolor, tui: tui)
        #expect(truecolor.contains { $0.contains("38;2;") }, "the bar is in 24-bit colour to begin with")
        let lowered = frames(at: depth, tui: tui)
        #expect(!lowered.isEmpty)
        #expect(!lowered.contains { $0.contains("38;2;") || $0.contains("48;2;") })
        // What a bar first drawn at that depth has.
        #expect(lowered == frames(at: depth, tui: Self.freshContext()))
    }
}
