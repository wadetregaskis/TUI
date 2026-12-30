//  🖥️ TUI — A Terminal UI framework for Swift
//  GradientRecentsTests.swift
//
//  The gradient editor's recents are kept as text, which dropped a stop's
//  opacity and rounds its position: a gradient whose stops three decimals
//  cannot place never equalled its stored copy, so each Done added another.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIColorPicker
@testable import TUIFoundation
@testable import TUITestSupport

@MainActor
@Suite("GradientEditorPanel — recents as they are stored")
struct GradientRecentsTests {
    private typealias Panel = GradientEditorPanel

    /// Four even stops, the middle two at thirds.
    private let thirds = Gradient(colors: [.rgb(1, 0, 0), .rgb(2, 0, 0), .rgb(3, 0, 0), .rgb(4, 0, 0)])

    private func stored(_ recents: [Gradient]) -> [Gradient] { Panel.decodeRecents(Panel.encodeRecents(recents)) }

    @Test("A gradient kept again takes the place of its stored copy")
    func keptAgain() {
        #expect(Panel.recordingRecent(thirds, in: stored([thirds])).count == 1)
    }

    @Test("A preset read back from storage is still a preset")
    func storedPreset() throws {
        let heat = try #require(stored([Panel.presets[1]]).first)
        #expect(Panel.recordingRecent(heat, in: []).isEmpty)
    }

    @Test("A stop's opacity survives storage")
    func opacity() throws {
        var sheer = Color.rgb(10, 20, 30)
        sheer.alpha = 128
        let read = try #require(stored([Gradient(colors: [sheer, .rgb(0, 0, 255)])]).first)
        #expect(read.stops.map(\.color) == [sheer, .rgb(0, 0, 255)] as [Color])
    }

    @Test("Two gradients that differ only in opacity are two recents")
    func opacityTellsApart() {
        var sheer = thirds.stops
        sheer[0].color.alpha = 100
        #expect(Panel.recordingRecent(Gradient(stops: sheer), in: stored([thirds])).count == 2)
    }

    @Test("Opaque stops are written as they were, and a list written before reads the same")
    func opaqueUnchanged() {
        let plain = Gradient(colors: [.rgb(255, 0, 0), .rgb(0, 0, 255)])
        #expect(Panel.encodeRecents([plain]) == "FF0000@0.000,0000FF@1.000")
        #expect(Panel.decodeRecents("FF0000@0.000,0000FF@1.000") == [plain])
        #expect(Panel.decodeRecents("FF0000ZZ@0.000,0000FF@1.000").isEmpty, "an unreadable opacity is no colour")
        #expect(Panel.decodeRecents("FF0000+F@0.000,0000FF@1.000").isEmpty, "a signed alpha byte is not hex")
    }

    @Test("Out-of-range and non-finite stored stop locations clamp into 0...1")
    func outOfRangeStoredLocationsClamp() {
        let stops = GradientStopsText.stops(from: "FF0000@-5,00FF00@nan,0000FF@1e308")
        #expect(stops.count == 3)
        #expect(stops[0].location == 0.0)
        #expect(stops[1].location == 0.5)
        #expect(stops[2].location == 1.0)
    }
}
