//  🖥️ TUI — A Terminal UI framework for Swift
//  TrackStyleEditorTests.swift
//
//  The track editor's preview bar.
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
@Suite("The track editor's preview")
struct TrackStyleEditorTests {
    /// The longest run of the fill on a line of the editor, after `ticks` of
    /// its preview.
    private func fill(after ticks: Int) -> Int {
        let clock = DemoProgressClock()
        for _ in 0..<ticks { clock.advance() }
        let app = TestApp(width: 90, height: 20) { TrackStyleEditor(preview: .progress, previewClock: clock) }
        return app.screen.lines.map { line in line.count { $0 == "█" } }.max() ?? 0
    }

    /// A hundred additions of 0.01 come to more than 1, so the full bar was
    /// passed over.
    @Test("It fills on its hundredth step, and starts again on the next")
    func fills() {
        #expect(fill(after: 99) == 89)
        #expect(fill(after: 100) == 90)
        #expect(fill(after: 101) <= 1, "one is the Fill field's")
    }
}

#endif
