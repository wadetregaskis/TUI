//  🖥️ TUI — A Terminal UI framework for Swift
//  InspectorPlacementTests.swift
//
//  `inspectorPlacement(_:)`: an inspector at the leading edge, or as a band at
//  the top or the bottom, resized and hidden from the keyboard as the trailing
//  column is, with the view's state kept when the inspector moves.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIAppTestSupport
@testable import TUIFoundation
@testable import TUINavigation
@testable import TUITestSupport

/// Whether the inspector shows, and where, by reference so a frame's view
/// reads what the test last set.
private final class Settings {
    var shown = true
    var edge = Edge.trailing
    var binding: Binding<Bool> { Binding(get: { self.shown }, set: { self.shown = $0 }) }
}

/// A view with state of its own, to see it survive the inspector moving.
private struct Editor: View {
    @State private var count = 0

    var body: some View {
        Button("count \(count)") { count += 1 }
    }
}

@MainActor
@Suite("Inspector placement", .rendersEnglishUI)
struct InspectorPlacementTests {
    /// The row and column of the first `text` in `buffer`.
    private func position(of text: String, in buffer: FrameBuffer) -> (row: Int, column: Int)? {
        for (row, line) in buffer.lines.map(\.stripped).enumerated() {
            if let range = line.range(of: text) {
                return (row, line.distance(from: line.startIndex, to: range.lowerBound))
            }
        }
        return nil
    }

    private var defaultHeight: Int { _InspectorModifier<Editor, Text>.defaultHeight }
    private var defaultWidth: Int { _InspectorModifier<Editor, Text>.defaultWidth }

    @Test("At the leading edge, the inspector is the first column and the view follows its divider")
    func leading() throws {
        let harness = InputChainHarness(width: 60, height: 6)
        let page = {
            Editor().inspector(isPresented: .constant(true)) { Text("traits") }.inspectorPlacement(.leading)
        }
        harness.frame(page())
        let buffer = harness.frame(page())
        #expect(try #require(position(of: "traits", in: buffer)).column == 0)
        #expect(try #require(position(of: "count 0", in: buffer)).column > defaultWidth, "\(buffer.lines.map(\.stripped))")
        #expect(buffer.lines.map(\.stripped).contains { $0.contains("◀") }, "the divider's arrow hides it leftwards")
    }

    @Test("At the bottom, the inspector is a band under a rule; Up and Down move the rule")
    func bottomBand() throws {
        let harness = InputChainHarness(width: 40, height: 24)
        let page = {
            Editor().inspector(isPresented: .constant(true)) { Text("traits") }.inspectorPlacement(.bottom)
        }
        harness.frame(page())
        let buffer = harness.frame(page())
        let traits = try #require(position(of: "traits", in: buffer), "\(buffer.lines.map(\.stripped))")
        #expect(traits.row == 24 - defaultHeight && traits.column == 0)
        let rule = buffer.lines.map(\.stripped)[24 - defaultHeight - 1]
        #expect(rule.contains("─") && rule.contains("▼"), "a rule with the arrow that hides it: \(rule)")
        // The editor's button is the first stop, the rule the second.
        harness.play([KeyEvent(key: .tab), KeyEvent(key: .up, shift: true)]) { page() }
        #expect(try #require(position(of: "traits", in: harness.frame(page()))).row == 24 - defaultHeight - 5)
        harness.play([KeyEvent(key: .down)]) { page() }
        #expect(try #require(position(of: "traits", in: harness.frame(page()))).row == 24 - defaultHeight - 4)
    }

    @Test("At the top, the band's rule carries a ▲ that hides it, from Return")
    func topHides() throws {
        let harness = InputChainHarness(width: 40, height: 24)
        let settings = Settings()
        settings.edge = .top
        let page = {
            Editor().inspector(isPresented: settings.binding) { Text("traits") }.inspectorPlacement(settings.edge)
        }
        harness.frame(page())
        let buffer = harness.frame(page())
        let traits = try #require(position(of: "traits", in: buffer))
        #expect(traits.row == 0 && traits.column == 0)
        #expect(buffer.lines.map(\.stripped)[defaultHeight].contains("▲"), "\(buffer.lines.map(\.stripped))")
        // The rule is the first stop: the inspector above it has none.
        harness.play([KeyEvent(key: .enter)]) { page() }
        #expect(settings.shown == false)
        #expect(position(of: "traits", in: harness.frame(page())) == nil)
    }

    @Test("A frame on the content bounds the band: it starts at the ideal height and stops at the maximum")
    func bandBounds() throws {
        let harness = InputChainHarness(width: 40, height: 24)
        let page = {
            Editor()
                .inspector(isPresented: .constant(true)) {
                    Text("traits").frame(minHeight: 4, idealHeight: 6, maxHeight: 8, alignment: .topLeading)
                }
                .inspectorPlacement(.bottom)
        }
        harness.frame(page())
        #expect(try #require(position(of: "traits", in: harness.frame(page()))).row == 24 - 6)
        harness.play([KeyEvent(key: .tab), KeyEvent(key: .up, shift: true)]) { page() }
        #expect(try #require(position(of: "traits", in: harness.frame(page()))).row == 24 - 8, "no taller than 8")
    }

    @Test("Moved to another edge, the view keeps its state, and each edge keeps the size it was left at")
    func movingKeepsState() throws {
        let harness = InputChainHarness(width: 60, height: 24)
        let settings = Settings()
        let page = {
            Editor().inspector(isPresented: settings.binding) { Text("traits") }.inspectorPlacement(settings.edge)
        }
        harness.frame(page())
        // The count goes up once, and the trailing column widens five cells.
        harness.play([KeyEvent(key: .enter), KeyEvent(key: .tab), KeyEvent(key: .left, shift: true)]) { page() }
        let widened = try #require(position(of: "traits", in: harness.frame(page()))).column
        #expect(widened == 60 - defaultWidth - 5)
        settings.edge = .bottom
        harness.frame(page())
        let band = harness.frame(page())
        #expect(position(of: "count 1", in: band) != nil, "the editor's count survived: \(band.lines.map(\.stripped))")
        let traits = try #require(position(of: "traits", in: band))
        #expect(traits.row == 24 - defaultHeight && traits.column == 0)
        settings.edge = .trailing
        harness.frame(page())
        #expect(try #require(position(of: "traits", in: harness.frame(page()))).column == widened)
    }
}
