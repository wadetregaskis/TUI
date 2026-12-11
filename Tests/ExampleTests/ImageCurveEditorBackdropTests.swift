//  🖥️ TUI — A Terminal UI framework for Swift
//  ImageCurveEditorBackdropTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

// Only where the package can depend on the app (see Package.swift).
#if canImport(Example)

import Testing

@testable import Example
import TUI
import TUITesting

@MainActor
@Suite("Example curve editor modals leave backdrop image preview undimmed")
struct ImageCurveEditorBackdropTests {
    private struct Harness: View {
        @State private var settings: ImageDemoSettings = {
            var initial = ImageDemoSettings()
            initial.tone = .lut
            return initial
        }()

        var body: some View {
            HStack(alignment: .top, spacing: 2) {
                Text(verbatim: "\u{2588}\u{2588}\u{2588}\u{2588}")
                    .foregroundStyle(.red)
                ImageRenderingControls(settings: $settings)
                    .frame(width: 60, height: 100)
            }
        }
    }

    private func trimTrailingSpaces(_ line: String) -> String {
        String(line.reversed().drop { $0 == " " }.reversed())
    }

    private func editButtonPoint(in app: TestApp, below toneKey: String) throws -> CellPoint {
        let lines = app.screen.lines
        let toneIndex = try #require(lines.firstIndex { $0.contains(toneKey) }, "missing \(toneKey):\n\(app.screen)")
        let editLabel = L("component.imageControls.lutEdit")
        for row in toneIndex..<min(lines.count, toneIndex + 4) {
            if let range = lines[row].range(of: editLabel) {
                let col = lines[row].distance(from: lines[row].startIndex, to: range.lowerBound)
                return CellPoint(x: col + 1, y: row)
            }
        }
        Issue.record("missing Edit button near \(toneKey):\n\(app.screen)")
        return CellPoint(x: 0, y: 0)
    }

    @Test("Opening Tone Curve and Channel Curve modals leaves the preview cells undimmed and keeps focus in the editor")
    func curveModalsKeepBackdropUndimmed() throws {
        let app = TestApp(width: 110, height: 110) {
            Harness()
                .theme(Theme(palette: SystemPalette(.green)))
        }
        let blocks = "\u{2588}\u{2588}\u{2588}\u{2588}"
        let previewPoint = try #require(app.screen.location(of: blocks))
        let initialStyle = try #require(app.screen.style(at: previewPoint))
        let initialRow = trimTrailingSpaces(app.screen.styledLines[previewPoint.y])

        // Open Tone Curve editor.
        let lutButton = try editButtonPoint(in: app, below: "component.imageControls.toneLUT")
        app.click(at: lutButton)
        #expect(app.screen.contains(L("component.imageControls.lutTitle")), "\(app.screen)")
        #expect(app.screen.style(at: previewPoint) == initialStyle, "preview style changed under tone curve modal")
        #expect(app.screen.lines[previewPoint.y].contains(blocks))
        #expect(trimTrailingSpaces(app.screen.styledLines[previewPoint.y]).hasPrefix(initialRow))
        app.press(.escape)
        #expect(!app.screen.contains(L("component.imageControls.lutTitle")))

        // Switch Tone mode to Channels, then open Channel Curves editor.
        let channelsKey = "component.imageControls.toneChannels"
        let channelPoint = try #require(app.screen.location(of: channelsKey))
        app.click(at: channelPoint)
        let cancelLabel = LocalizationService.shared.string(for: LocalizationKey.Button.cancel)
        #expect(!app.screen.contains(cancelLabel))
        let channelButton = try editButtonPoint(in: app, below: channelsKey)
        app.click(at: channelButton)
        #expect(app.screen.contains(cancelLabel), "channel curve modal did not open:\n\(app.screen)")
        #expect(app.screen.contains(L(channelsKey)), "channel curve modal title missing:\n\(app.screen)")
        #expect(app.screen.style(at: previewPoint) == initialStyle, "preview style changed under channel curve modal")
        #expect(app.screen.lines[previewPoint.y].contains(blocks))
        #expect(trimTrailingSpaces(app.screen.styledLines[previewPoint.y]).hasPrefix(initialRow))
        app.press(.escape)
        #expect(!app.screen.contains(cancelLabel))
    }
}

#endif
