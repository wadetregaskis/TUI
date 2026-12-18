//  🖥️ TUI — A Terminal UI framework for Swift
//  ImageThresholdControlsTests.swift
//
//  Verifies that Mono colour's Ink threshold and Characters -> Braille's Ink
//  threshold operate as independent settings and UI controls.
//
//  Created by Wade Tregaskis
//  License: MIT

#if canImport(Example)

import Testing

@testable import Example
import TUI
@testable import TUICore
import TUITesting

@MainActor
@Suite("Images page Ink threshold controls")
struct ImageThresholdControlsTests {
    @Test("Mono colour and Braille character Ink thresholds stay independent in ImageDemoSettings")
    func settingsThresholdsAreIndependent() {
        var settings = ImageDemoSettings()
        settings.colour = .mono
        settings.blockStyleIndex = ImageDemoHelpers.blockStyles.firstIndex(of: .braille) ?? 4

        #expect(settings.isBraille)
        #expect(settings.usesInkThreshold)
        #expect(!settings.statesInkThreshold)
        #expect(!settings.statesMonoThreshold)
        #expect(settings.colorMode == .mono)

        settings.statesMonoThreshold = true
        settings.monoThreshold = 0.75
        #expect(!settings.statesInkThreshold)
        #expect(settings.inkThreshold == 0.5)
        #expect(settings.colorMode == .mono(threshold: 0.75))

        settings.statesInkThreshold = true
        settings.inkThreshold = 0.25
        #expect(settings.monoThreshold == 0.75)
        #expect(settings.colorMode == .mono(threshold: 0.75))

        settings.colour = .trueColor
        settings.blockStyleIndex = 0
        #expect(!settings.isBraille)
        #expect(!settings.usesInkThreshold)
    }

    @Test("Toggling and adjusting Mono's Ink threshold in ImageRenderingControls leaves Braille's threshold untouched")
    func uiControlsAreUntied() throws {
        final class Box {
            var latest = ImageDemoSettings()
        }
        struct Harness: View {
            @State private var settings: ImageDemoSettings = {
                var initial = ImageDemoSettings()
                initial.colour = .mono
                initial.blockStyleIndex = ImageDemoHelpers.blockStyles.firstIndex(of: .braille) ?? 4
                return initial
            }()
            let box: Box

            var body: some View {
                let _ = (box.latest = settings)  // swiftlint:disable:this redundant_discardable_let
                ImageRenderingControls(settings: $settings)
                    .frame(width: 60, height: 100)
            }
        }

        let box = Box()
        let app = TestApp(width: 70, height: 110) { Harness(box: box) }
        let label = "component.imageControls.inkThreshold"
        let rows = app.screen.lines.enumerated().compactMap { index, line -> CellPoint? in
            guard let range = line.range(of: label) else { return nil }
            let col = line.distance(from: line.startIndex, to: range.lowerBound)
            return CellPoint(x: col + 2, y: index)
        }
        try #require(rows.count == 2, "expected Characters and Colour Ink threshold rows, got:\n\(app.screen)")

        // Click the second ("Colour -> Mono") Ink threshold toggle.
        app.click(at: rows[1])
        #expect(box.latest.statesMonoThreshold)
        #expect(!box.latest.statesInkThreshold)

        // Increase Mono's slider (next line below Mono's toggle) without changing Braille's.
        let beforeMono = box.latest.monoThreshold
        let monoSliderRow = rows[1].y + 1
        app.click(at: CellPoint(x: 45, y: monoSliderRow))
        #expect(box.latest.monoThreshold != beforeMono)
        #expect(box.latest.inkThreshold == 0.5)
        #expect(!box.latest.statesInkThreshold)
    }

    @Test("Braille Ink threshold toggle is disabled when terminal graphics mode is active")
    func brailleInkThresholdDisabledInGraphicsMode() throws {
        try KittyGraphics.withSupport(true) {
            final class Box {
                var latest = ImageDemoSettings()
            }
            struct Harness: View {
                @State private var settings: ImageDemoSettings = {
                    var initial = ImageDemoSettings()
                    initial.terminalGraphics = true
                    initial.blockStyleIndex = ImageDemoHelpers.blockStyles.firstIndex(of: .braille) ?? 4
                    return initial
                }()
                let box: Box

                var body: some View {
                    let _ = (box.latest = settings)  // swiftlint:disable:this redundant_discardable_let
                    ImageRenderingControls(settings: $settings)
                        .frame(width: 60, height: 100)
                }
            }

            let box = Box()
            let app = TestApp(width: 70, height: 110) { Harness(box: box) }
            let row = try #require(app.screen.location(of: "component.imageControls.inkThreshold"), "\(app.screen)")
            app.click(at: CellPoint(x: row.x + 2, y: row.y))
            #expect(!box.latest.statesInkThreshold)
        }
    }
}

#endif
