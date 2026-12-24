//  🖥️ TUI — A Terminal UI framework for Swift
//  MenuBreathDrawingTests.swift
//
//  An open menu's breath comes back the way it went, so its cycle holds the same
//  look more than once. The menu draws each look once: how many times it draws, and
//  that every frame it hands the loop is still the one its own colours draw.
//
//  Created by Wade Tregaskis
//  License: MIT

import Synchronization
import Testing

@testable import TUICore
@testable import TUIFoundation
import TUIStyling
@testable import TUITestSupport

@MainActor
@Suite("An open menu draws each look of its breath once")
struct MenuBreathDrawingTests {
    @Test("A menu is drawn once for each different frame, not once for each point of the cycle")
    func drawsEachLookOnce() throws {
        let drawings = Mutex(0)
        let context = makeRenderContext(width: 40, height: 12) { environment, _ in
            environment.selectionIndicatorStyle = .pulse
        }
        let configuration = DropdownMenu.Configuration(
            rows: [.option(" One ", claims: []), .divider, .option(" Two ", claims: [])],
            highlightedRow: 0, innerWidth: 12, scroll: ScrollAxis(),
            followHighlight: false, autoRepeatToken: "menu")
        let popup = withColorDepth(.truecolor) {
            DropdownMenu.$drawingReporter.withValue(TaskLocalReporter { drawings.withLock { $0 += 1 } }) {
                DropdownMenu.popup(
                    configuration, context: context, onHover: { _ in }, onActivate: { _ in true }, onDismiss: {})
            }
        }
        // The highlighted row has both of the breath's colours in it: its fill and the border's.
        let row = try #require(popup.animatedCells.first { $0.offsetY == 1 })
        #expect(row.frames.count > Set(row.frames).count, "pre-condition: looks come back in a cycle")
        #expect(drawings.withLock { $0 } == Set(row.frames).count)
        #expect(row.frames.contains(popup.lines[1]), "what's drawn is one of the frames")
        // The breath goes out and comes back the same way, about its first frame.
        for run in popup.animatedCells {
            #expect(Array(run.frames.dropFirst()) == run.frames.dropFirst().reversed(), "row \(run.offsetY)")
        }
    }
}
