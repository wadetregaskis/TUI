//  🖥️ TUI — A Terminal UI framework for Swift
//  CanvasPointerLocationTests.swift
//
//  A location on a canvas is in the canvas's own square units, as what it
//  draws is: a tap's, a drag's and a hover's, with the fraction of the cell a
//  pixel report gives. Distances, other spaces and other views stay in cells.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
@testable import TUIGestures
import TUITesting
@testable import TUITestSupport

private final class Log: @unchecked Sendable {
    var locations: [CGPoint] = []
    var phases: [HoverPhase] = []
    var drags: [DragGesture.Value] = []
}

/// A report at a place within a cell, as a terminal reporting pixels gives one.
private func report(
    _ phase: MousePhase, _ x: Double, _ y: Double, button: MouseButton = .left
) -> MouseEvent {
    MouseEvent(
        button: button, phase: phase, x: Int(x), y: Int(y),
        subcellX: x - x.rounded(.down), subcellY: y - y.rounded(.down))
}

/// A canvas that draws nothing, 10 × 4 cells.
@MainActor private var blank: some View {
    Canvas { _, _ in }.frame(width: 10, height: 4)
}

/// Draws a mark where the canvas was tapped, at the location the tap gave:
/// remora's repro (its TUI-FEEDBACK.md, item 2).
private struct TapMark: View {
    @State private var tapped: CGPoint?

    var body: some View {
        Canvas { context, _ in
            guard let tapped else { return }
            context.fill(Path(CGRect(x: tapped.x, y: tapped.y, width: 1, height: 2)), with: .color(.red))
        }
        .frame(width: 20, height: 10)
        .onTapGesture { location in tapped = location }
    }
}

@MainActor
@Suite("A location on a canvas, in its units")
struct CanvasPointerLocationTests {
    /// `content` one row down and two columns across, so local and global differ.
    private func padded(_ content: some View) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("top")
            HStack(spacing: 0) {
                Text("ab")
                content
            }
        }
    }

    @Test("A mark drawn where the canvas was tapped is under the click")
    func markUnderTheClick() {
        let app = TestApp(width: 20, height: 10) { TapMark() }
        let blank = app.screen.styledLines[0]
        app.click(at: CellPoint(x: 5, y: 8))
        let rows = app.screen.styledLines.indices.filter { app.screen.styledLines[$0] != blank }
        #expect(rows == [8], "rows with the mark: \(rows)")
    }

    @Test("A tap's location is in the canvas's units, with the fraction a pixel report gives")
    func tapInCanvasUnits() {
        let log = Log()
        let harness = InputChainHarness()
        // The aspect set between the canvas and the gesture: the one the canvas drew with.
        harness.frame(padded(blank.imageCellAspect(2.125).onTapGesture { log.locations.append($0) }))
        harness.mouse(report(.pressed, 3.25, 2.5))
        harness.mouse(report(.released, 3.25, 2.5))
        #expect(log.locations == [CGPoint(x: 1.25, y: 1.5 * 2.125)] as [CGPoint])
    }

    @Test("Where the terminal reports cells, a location is the cell's top-left, as on any view")
    func wholeCells() {
        let log = Log()
        let harness = InputChainHarness()
        harness.frame(padded(blank.imageCellAspect(2).gesture(SpatialTapGesture().onEnded { log.locations.append($0.location) })))
        harness.mouse(MouseEvent(button: .left, phase: .pressed, x: 4, y: 3))
        harness.mouse(MouseEvent(button: .left, phase: .released, x: 4, y: 3))
        #expect(log.locations == [CGPoint(x: 2, y: 4)] as [CGPoint])
    }

    @Test("A drag's locations and translation are in the canvas's units; its minimum distance in cells")
    func dragInCanvasUnits() {
        let log = Log()
        let harness = InputChainHarness()
        harness.frame(padded(blank.imageCellAspect(2).gesture(DragGesture().onChanged { log.drags.append($0) })))
        harness.mouse(report(.pressed, 3, 1))
        harness.mouse(report(.dragged, 3, 1.75))
        #expect(log.drags.isEmpty, "three quarters of a row is 1.5 units, but less than the one cell a drag needs")
        harness.mouse(report(.dragged, 5.5, 3.25))
        let value = log.drags.last
        #expect(value?.startLocation == CGPoint(x: 1, y: 0))
        #expect(value?.location == CGPoint(x: 3.5, y: 4.5))
        #expect(value?.translation == CGSize(width: 2.5, height: 4.5))
    }

    @Test("A continuous hover's location is in the canvas's units")
    func hoverInCanvasUnits() {
        let log = Log()
        let harness = InputChainHarness()
        harness.frame(padded(blank.imageCellAspect(2).onContinuousHover { log.phases.append($0) }))
        harness.mouse(report(.moved, 3.25, 1.5, button: .none))
        harness.mouse(report(.moved, 4.75, 3.25, button: .none))
        #expect(log.phases == [.active(CGPoint(x: 1.25, y: 1)), .active(CGPoint(x: 2.75, y: 4.5))] as [HoverPhase])
    }

    @Test("The global space, and a view a canvas does not fill, stay in cells")
    func otherSpacesAndViews() {
        let global = Log()
        let padding = Log()
        let text = Log()
        let harness = InputChainHarness()
        harness.frame(
            VStack(alignment: .leading, spacing: 0) {
                blank.imageCellAspect(2).onTapGesture(coordinateSpace: .global) { global.locations.append($0) }
                blank.imageCellAspect(2).padding(.leading, 1).onTapGesture { padding.locations.append($0) }
                Text("plain text").onTapGesture { text.locations.append($0) }
            })
        for (x, y) in [(3.5, 1.5), (3.5, 5.5), (3.5, 8.5)] {
            harness.mouse(report(.pressed, x, y))
            harness.mouse(report(.released, x, y))
        }
        #expect(global.locations == [CGPoint(x: 3.5, y: 1.5)] as [CGPoint])
        #expect(padding.locations == [CGPoint(x: 3.5, y: 1.5)] as [CGPoint])
        #expect(text.locations == [CGPoint(x: 3.5, y: 0.5)] as [CGPoint])
    }

    @Test("A location-reporting gesture or hover on a canvas asks for locations within a cell")
    func asksForSubCellLocations() {
        func asks(_ view: some View) -> Bool {
            let harness = InputChainHarness()
            harness.frame(view)
            return harness.tui.mouseEventDispatcher.effectiveSupport(baseConfig: .standard).subCellLocations
        }
        #expect(asks(blank.onTapGesture { (_: CGPoint) in }))
        #expect(asks(blank.gesture(DragGesture())))
        #expect(asks(blank.onContinuousHover { _ in }))
        #expect(!asks(blank.onTapGesture {}))
    }

    /// Carried in 32 bits, a cell of an aspect no `Float` holds came back a
    /// little off, and a long way down the canvas the error grew with the row.
    @Test("A location far down a canvas is the row times the cell's height, exactly")
    func exactFarDown() {
        let log = Log()
        let app = TestApp(width: 10, height: 40) {
            Canvas { _, _ in }.frame(width: 10, height: 40).onTapGesture { log.locations.append($0) }
                .environment(\.imageCellAspect, 2.1)
        }
        app.click(at: CellPoint(x: 0, y: 30))
        // At the cell's top or its middle, whichever a click is taken for.
        let y = log.locations.first.map { Double($0.y) }
        #expect(y == 30 * 2.1 || y == 30.5 * 2.1, "\(log.locations)")
    }
}
