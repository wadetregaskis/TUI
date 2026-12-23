//  🖥️ TUI — A Terminal UI framework for Swift
//  ToggleLabelContentTests.swift
//
//  What a toggle's label draws besides text goes with it: a spinner turns, a
//  link is clicked and followed, a colour that shows what is behind it does.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
import TUITesting
@testable import TUITestSupport

@MainActor
@Suite("What a toggle's label holds besides text")
struct ToggleLabelContentTests {
    private func buffer(_ view: some View) -> FrameBuffer {
        renderToBuffer(view, context: makeRenderContext(width: 40, height: 6))
    }

    /// The first column of `text` in `buffer`.
    private func column(of text: String, in buffer: FrameBuffer) throws -> Int {
        let line = try #require(buffer.lines.map(\.stripped).first { $0.contains(text) })
        let start = try #require(line.range(of: text)).lowerBound
        return line.distance(from: line.startIndex, to: start)
    }

    @Test("A spinner in the label turns, where it is drawn", arguments: [false, true])
    func spinner(isSwitch: Bool) throws {
        let label = HStack(spacing: 1) {
            Text("Sync")
            Spinner()
        }
        let alone = buffer(label)
        let expected = try #require(alone.animatedCells.first)
        let toggle = Toggle(isOn: .constant(true)) { label }
        let drawn = isSwitch ? buffer(toggle.toggleStyle(.switch)) : buffer(toggle)
        let indent = try column(of: "Sync", in: drawn)
        #expect(
            drawn.animatedCells.contains { $0.offsetX == expected.offsetX + indent && $0.offsetY == expected.offsetY },
            "\(drawn.animatedCells.map(\.offsetX))")
    }

    @Test("So does one in the subtitle, on its own row")
    func spinnerBelow() throws {
        let drawn = buffer(
            Toggle(isOn: .constant(true)) {
                Text("Sync")
                HStack(spacing: 1) {
                    Text("Now")
                    Spinner()
                }
            })
        let indent = try column(of: "Now", in: drawn)
        #expect(drawn.animatedCells.contains { $0.offsetX == indent + 4 && $0.offsetY == 1 })
    }

    @Test("A click on a link in the label follows it, and one beside it flips the toggle")
    func link() throws {
        final class Log: @unchecked Sendable {
            var opened: [URL] = []
            var isOn = false
        }
        let log = Log()
        let app = TestApp(width: 50, height: 5) {
            Toggle(
                "I accept the [terms](https://example.com/terms)",
                isOn: Binding(get: { log.isOn }, set: { log.isOn = $0 })
            )
            .environment(\.openURL, OpenURLAction { log.opened.append($0); return .handled })
        }
        app.advance(by: .milliseconds(17))
        // The link last: its address pops up, and takes the click after it.
        app.click(at: try #require(app.screen.location(of: "accept")))
        #expect(log.isOn && log.opened.isEmpty)
        app.click(at: try #require(app.screen.location(of: "terms")))
        #expect(log.isOn)
        #expect(log.opened.map(\.absoluteString) == ["https://example.com/terms"])
    }

    @Test("A translucent label claims its cells, as it does on its own")
    func translucent() throws {
        let label = Text("Faint").foregroundStyle(.red.opacity(0.5))
        let alone = buffer(label)
        try #require(!alone.opacityRegions.isEmpty, "precondition")
        let drawn = buffer(Toggle(isOn: .constant(true)) { label })
        let indent = try column(of: "Faint", in: drawn)
        #expect(drawn.opacityRegions.contains { $0.offsetX == indent && $0.width == 5 })
    }
}
