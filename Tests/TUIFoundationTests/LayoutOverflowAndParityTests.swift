//  🖥️ TUI — A Terminal UI framework for Swift
//  LayoutOverflowAndParityTests.swift
//
//  Created by Testing
//  License: MIT

import Testing

import TUICore
@testable import TUIFoundation
@testable import TUIView

@MainActor
@Suite("Layout overflow clamping and Stack/Flow/Position parity", .serialized)
struct LayoutOverflowAndParityTests {

    @Test("OffsetView and PositionView animatableData clamp infinite and huge values to heldToStatedLength")
    func offsetAndPositionAnimatableDataClamp() {
        var offset = OffsetView(content: Text("x"), x: 0, y: 0)
        offset.animatableData = AnimatablePair(.infinity, -.infinity)
        #expect(offset.x == Int.cellReach.heldToStatedLength)
        #expect(offset.y == (-Int.cellReach).heldToStatedLength)
        offset.animatableData = AnimatablePair(.nan, 1e18)
        #expect(offset.x == 0)
        #expect(offset.y == Int.cellReach.heldToStatedLength)

        var position = PositionView(content: Text("x"), x: 0, y: 0)
        position.animatableData = AnimatablePair(.infinity, -.infinity)
        #expect(position.x == Int.cellReach.heldToStatedLength)
        #expect(position.y == (-Int.cellReach).heldToStatedLength)
        position.animatableData = AnimatablePair(.nan, 1e18)
        #expect(position.x == 0)
        #expect(position.y == Int.cellReach.heldToStatedLength)
    }

    @Test("PositionView returns 0 natural height under natural-extent budget like GeometryReader")
    func positionViewNaturalExtentHeight() {
        let view = PositionView(content: Text("hi"), x: 2, y: 1)
        let context = RenderContext(availableWidth: 40, availableHeight: NaturalExtent.startingBudget(forVisible: 0))
        let size = view.sizeThatFits(proposal: ProposedViewSize(width: 40, height: nil), context: context)
        #expect(size.height == 0, "PositionView under natural-extent budget must match GeometryReader (0), got \(size.height)")
        #expect(size.isHeightFlexible)
    }

    @Test("ZStackLayout ignores Spacer when non-spacer children exist")
    func zStackLayoutSkipsSpacerWithSiblings() {
        let context = RenderContext(availableWidth: 40, availableHeight: 10)
        let view = ZStackLayout {
            Text("Hello")
            Spacer()
        }
        let size = measureChild(view, proposal: ProposedViewSize(width: 40, height: 10), context: context)
        #expect(size.width == 5, "ZStackLayout with Text + Spacer should size to Text (5), got \(size.width)")
        #expect(size.height == 1, "ZStackLayout with Text + Spacer should size to Text (1), got \(size.height)")
        #expect(!size.isWidthFlexible, "Spacer must not make ZStackLayout width-flexible")
        #expect(!size.isHeightFlexible, "Spacer must not make ZStackLayout height-flexible")

        let onlySpacer = ZStackLayout {
            Spacer()
        }
        let spacerSize = measureChild(onlySpacer, proposal: ProposedViewSize(width: 40, height: 10), context: context)
        #expect(spacerSize.isWidthFlexible && spacerSize.isHeightFlexible)
    }

    @Test("VStackLayout with negative spacing clamps size and y placement to non-negative")
    func vStackLayoutNegativeSpacingClamps() {
        let context = RenderContext(availableWidth: 20, availableHeight: 10)
        let view = VStackLayout(spacing: -100) {
            Text("A")
            Text("B")
            Text("C")
        }
        let size = measureChild(view, proposal: .unspecified, context: context)
        #expect(size.height >= 0, "VStackLayout height must not be negative, got \(size.height)")
        let buffer = TUIView.renderToBuffer(view, context: context)
        #expect(buffer.height >= 1)
    }

    @Test("FlowLayout with negative spacing and lineSpacing clamps dimensions to non-negative")
    func flowLayoutNegativeSpacingClamps() {
        let context = RenderContext(availableWidth: 20, availableHeight: 10)
        let view = FlowLayout(spacing: -50, lineSpacing: -50) {
            Text("One")
            Text("Two")
            Text("Three")
        }
        let size = measureChild(view, proposal: ProposedViewSize(width: 20, height: nil), context: context)
        #expect(size.width >= 0, "FlowLayout width must not be negative, got \(size.width)")
        #expect(size.height >= 0, "FlowLayout height must not be negative, got \(size.height)")
        let buffer = TUIView.renderToBuffer(view, context: context)
        #expect(buffer.height >= 1)
    }

    @Test("VStackLayout re-measures squeezed subviews whose width follows their height")
    func vStackLayoutRemeasuresSqueezedAspectChild() {
        // AspectRatioView (2:1, contentMode: .fit) has widthFollowsItsHeight == true:
        // at natural height (10), width is 20; squeezed to height 2, width shrinks to 4.
        var context = RenderContext(availableWidth: 20, availableHeight: 3)
        var env = context.environment
        env.stateStorage = StateStorage()
        context = context.withEnvironment(env)
        let view = VStackLayout(alignment: .center, spacing: 0) {
            Text("Header")
            Color.red.aspectRatio(2.0, contentMode: .fit)
        }
        let buffer = TUIView.renderToBuffer(view, context: context)
        #expect(buffer.height == 3)
        // Row 1 & 2 hold the 4x2 aspect-fit box centered in width 20 (leading spaces around it),
        // NOT a 20-wide un-squeezed box filling column 0.
        let row1 = buffer.lines[1].stripped
        #expect(row1.hasPrefix(" "), "squeezed aspect-fit child should be centered at shrunk width, got '\(row1)'")
    }
}
