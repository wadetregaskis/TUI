//  🖥️ TUI — A Terminal UI framework for Swift
//  CanvasPictureRendererRunsTests.swift
//
//  How often a `Canvas` runs its renderer a frame where the terminal places
//  pictures: once, unless the drawing used a colour a pixel cannot hold, when
//  the picture is declined and the drawing is made again in cells (hunt H-86,
//  LEAF-6, which this measures).
//
//  Created by Wade Tregaskis
//  License: MIT

#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import Testing

@testable import TUIApp
@testable import TUICore
@testable import TUIFoundation
@testable import TUIStyling
@testable import TUITestSupport

@MainActor
@Suite("Canvas: renderer runs a frame where pictures are placed")
struct CanvasPictureRendererRunsTests {
    /// How many times a canvas filled with `color` runs its renderer in one
    /// frame, the terminal placing pictures.
    private func runs(filling color: Color?, shading: GraphicsContext.Shading? = nil) -> Int {
        let tui = TUIContext(
            lifecycle: LifecycleManager(firesEffects: false), keyEventDispatcher: KeyEventDispatcher(),
            preferences: PreferenceStorage(), stateStorage: StateStorage())
        var environment = EnvironmentValues()
        environment.focusManager = FocusManager()
        environment.applyRuntimeServices(from: tui)
        environment.imageCellPixels = TerminalCellPixels(width: 8, height: 16)
        let context = RenderContext(
            availableWidth: 10, availableHeight: 3, environment: environment, tuiContext: tui, identity: ViewIdentity(path: "Root"))
        var count = 0
        let canvas = Canvas { context, size in
            count += 1
            let fill = shading ?? .color(color ?? .red)
            context.fill(Path(CGRect(origin: .zero, size: size)), with: fill)
        }
        tui.stateStorage.beginRenderPass()
        defer { tui.stateStorage.endRenderPass() }
        _ = KittyGraphics.withSupport(true) { renderToBuffer(canvas, context: context) }
        return count
    }

    @Test("With the default palette, a stated colour, the foreground and a semantic colour run the renderer once")
    func statedColoursRunOnce() {
        #expect(runs(filling: .red) == 1)
        #expect(runs(filling: .rgb(10, 20, 30)) == 1)
        #expect(runs(filling: .primary) == 1)
        #expect(runs(filling: nil, shading: .foreground) == 1)
    }
}
