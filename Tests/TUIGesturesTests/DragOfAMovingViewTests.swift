//  🖥️ TUI — A Terminal UI framework for Swift
//  DragOfAMovingViewTests.swift
//
//  Where a drag says it is, once the view it's on has moved under it.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIAppTestSupport
@testable import TUIFoundation
@testable import TUIGestures
import TUITestSupport

@MainActor
@Suite("A drag of a view that moves")
struct DragOfAMovingViewTests {
    /// Presses the handle of a `MovesWhenDragged`, two columns in, and drags it to 10 and to 11, a frame drawn after
    /// each.
    private func drag(in space: some CoordinateSpaceProtocol) -> [Int] {
        let heard = Heard()
        let harness = InputChainHarness()
        let page = {
            MovesWhenDragged(space: space.coordinateSpace, heard: heard)
                .coordinateSpace(.named("area"))
                .padding(.leading, 2)
        }
        harness.frame(page())
        harness.frame(page())
        harness.mouse(MouseEvent(button: .left, phase: .pressed, x: 4, y: 0))
        for x in [10, 11] {
            harness.mouse(MouseEvent(button: .left, phase: .dragged, x: x, y: 0))
            harness.frame(page())
            harness.frame(page())
        }
        harness.mouse(MouseEvent(button: .left, phase: .released, x: 11, y: 0))
        return heard.columns
    }

    @Test("A drag located in a named space is where the pointer is once the view it's on has moved")
    func dragOfAMovingView() {
        // The area starts two columns in.
        #expect(drag(in: .named("area")) == [8, 9, 9])
        #expect(drag(in: .global) == [10, 11, 11])
        #expect(drag(in: .named("missing")) == [10, 11, 11])
    }
}

/// The columns a drag was reported in.
@MainActor
private final class Heard {
    var columns: [Int] = []
}

/// A handle that jumps twenty columns to the right when it's first dragged.
private struct MovesWhenDragged: View {
    @State private var isMoved = false
    let space: CoordinateSpace
    let heard: Heard

    var body: some View {
        HStack(spacing: 0) {
            Text("HANDLE")
                .gesture(
                    DragGesture(minimumDistance: 1, coordinateSpace: space)
                        .onChanged { hear($0) }
                        .onEnded { hear($0) }
                )
                .padding(.leading, isMoved ? 20 : 0)
            Spacer()
        }
    }

    private func hear(_ drag: DragGesture.Value) {
        heard.columns.append(Int(drag.location.x))
        isMoved = true
    }
}
