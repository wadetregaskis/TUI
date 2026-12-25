//  🖥️ TUI — A Terminal UI framework for Swift
//  OpacityBlendCellsWalkTests.swift
//
//  Created by LAYERED.work
//  License: MIT

import Testing
import TUICore

@testable import TUIFoundation

@Suite("OpacityBlend cells walk")
struct OpacityBlendCellsWalkTests {
    @Test("SGRState.Colour.asColor() decodes both foreground and background named codes")
    func asColorHandlesAllNamedRanges() {
        #expect(SGRState.Colour.named(31).asColor() == SGRColorRewrite.basicColor(base: 1, isBright: false))
        #expect(SGRState.Colour.named(41).asColor() == SGRColorRewrite.basicColor(base: 1, isBright: false))
        #expect(SGRState.Colour.named(91).asColor() == SGRColorRewrite.basicColor(base: 1, isBright: true))
        #expect(SGRState.Colour.named(101).asColor() == SGRColorRewrite.basicColor(base: 1, isBright: true))
        #expect(SGRState.Colour.named(39).asColor() == nil)
        #expect(SGRState.Colour.named(49).asColor() == nil)
    }
}
