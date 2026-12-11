//  🖥️ TUI — A Terminal UI framework for Swift
//  ColorPickerChannelInputBoundsTests.swift
//
//  Verifies ColorPickerPanel caps long fractional/integer numeric pastes
//  without Double overflow.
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
@Suite("ColorPicker channel input bounds")
struct ColorPickerChannelInputBoundsTests {
    @Test("Long fractional pastes in channelValue do not overflow Double to NaN or 255")
    func channelValueLongFractionPasteDoesNotOverflow() {
        let longFraction = "2." + String(repeating: "0", count: 310)
        #expect(ColorPickerPanel.channelValue(parsing: longFraction, into: 0...255) == 2)
        let longPrecision = "12." + String(repeating: "5", count: 320)
        let parsed = ColorPickerPanel.channelValue(parsing: longPrecision, into: 0...255)
        #expect(parsed > 12.5 && parsed < 12.6, "expected ~12.555…, got \(parsed)")
        let bigWhole = String(repeating: "9", count: 400)
        #expect(ColorPickerPanel.channelValue(parsing: bigWhole, into: 0...255) == 255)
    }
}
