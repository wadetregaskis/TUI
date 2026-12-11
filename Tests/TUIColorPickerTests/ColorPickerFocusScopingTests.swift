//  🖥️ TUI — A Terminal UI framework for Swift
//  ColorPickerFocusScopingTests.swift
//
//  Verifies multiple _ColorPickerBody instances in one tree receive distinct
//  focus IDs.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIColorPicker
@testable import TUICore
@testable import TUIFoundation
@testable import TUIStyling
@testable import TUITestSupport

@MainActor
@Suite("ColorPicker body focus scoping")
struct ColorPickerFocusScopingTests {
    @Test("Two _ColorPickerBody instances in one tree receive distinct focus IDs")
    func multipleColorPickerBodiesScopeFocusIDs() {
        let ctx = makeRenderContext(width: 80, height: 60)
        let fm = ctx.environment.focusManager!
        let bodyPair = VStack(spacing: 1) {
            _ColorPickerBody(selection: .constant(.rgb(10, 20, 30)))
            _ColorPickerBody(selection: .constant(.rgb(40, 50, 60)))
        }
        fm.beginRenderPass()
        _ = renderToBuffer(bodyPair, context: ctx)
        fm.endRenderPass()

        var singleSeen: [String] = []
        let singleCtx = makeRenderContext(width: 80, height: 40)
        let singleFM = singleCtx.environment.focusManager!
        singleFM.beginRenderPass()
        _ = renderToBuffer(_ColorPickerBody(selection: .constant(.rgb(10, 20, 30))), context: singleCtx)
        singleFM.endRenderPass()
        for _ in 0..<24 {
            if let id = singleFM.currentFocusedID { singleSeen.append(id) }
            _ = singleFM.dispatchKeyEvent(KeyEvent(key: .tab))
        }
        let singleDistinct = Set(singleSeen).count

        var pairSeen: [String] = []
        for _ in 0..<(singleDistinct * 2 + 4) {
            if let id = fm.currentFocusedID { pairSeen.append(id) }
            _ = fm.dispatchKeyEvent(KeyEvent(key: .tab))
        }
        #expect(
            Set(pairSeen).count >= singleDistinct * 2,
            "expected \(singleDistinct * 2) distinct focus IDs across two bodies, got \(Set(pairSeen))")
    }
}
