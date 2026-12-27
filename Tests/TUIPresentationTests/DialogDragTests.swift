//  🖥️ TUI — A Terminal UI framework for Swift
//  DialogDragTests.swift
//
//  Created by LAYERED.work
//  License: MIT

import Testing
@testable import TUICore
@testable import TUIFoundation
@testable import TUIPresentation
@testable import TUITestSupport

@MainActor
@Suite("Dialog drag and resize behaviour")
struct DialogDragTests {
    @Test("Symmetrical width resizing when centred in viewport")
    func symmetricalWidthResizingWhenCentred() {
        let handler = _DialogDragHandler()
        handler.currentWidth = 60
        handler.currentHeight = 20

        // Begin resize drag while centred (offsetX == 0)
        handler.beginDrag(mode: .resizeWidth, atX: 59, y: 19)

        // Drag right by 3 cells (atX: 62) in a viewport of width 100
        handler.updateDrag(toX: 62, y: 19, screenWidth: 100, screenHeight: 40)

        // Symmetrical: width expands by 2 * 3 = 6 cells
        #expect(handler.userWidth == 66)
        // Offset remains 0 so the dialog remains centred
        #expect(handler.offsetX == 0)
    }

    @Test("Symmetrical height resizing when centred in viewport")
    func symmetricalHeightResizingWhenCentred() {
        let handler = _DialogDragHandler()
        handler.currentWidth = 60
        handler.currentHeight = 20

        // Begin resize drag while centred vertically (offsetY == 0)
        handler.beginDrag(mode: .resizeHeight, atX: 59, y: 19)

        // Drag down by 2 cells (atY: 21) in a viewport of height 40
        handler.updateDrag(toX: 59, y: 21, screenWidth: 100, screenHeight: 40)

        // Symmetrical: height expands by 2 * 2 = 4 cells
        #expect(handler.userHeight == 24)
        // Offset remains 0 so the dialog remains centred vertically
        #expect(handler.offsetY == 0)
    }

    @Test("Anchored width resizing when off-centre")
    func anchoredWidthResizingWhenOffCentre() {
        let handler = _DialogDragHandler()
        handler.currentWidth = 60
        handler.currentHeight = 20

        // Move dialog off-centre first
        handler.beginDrag(mode: .move, atX: 0, y: 0)
        handler.updateDrag(toX: 5, y: 0, screenWidth: 100, screenHeight: 40)
        handler.endDrag()
        #expect(handler.offsetX == 5)

        // Begin resize drag while off-centre
        handler.beginDrag(mode: .resizeWidth, atX: 59, y: 19)

        // Drag right by 3 cells (atX: 62)
        handler.updateDrag(toX: 62, y: 19, screenWidth: 100, screenHeight: 40)

        // Normal/anchored resize: width expands by 3 cells
        #expect(handler.userWidth == 63)
        // Left edge position: pressCentre = (100 - 60) / 2 = 20; placed at 20 + 5 = 25.
        // New targetCentre = (100 - 63) / 2 = 18.
        // New offsetX = 5 + (20 - 18) = 7. Placed at 18 + 7 = 25 (left edge anchored at 25).
        #expect(handler.offsetX == 7)
    }

    @Test("Resize commits dimensions and invokes onResize callback on endDrag")
    func resizeCommitsAndInvokesOnResize() {
        let handler = _DialogDragHandler()
        handler.currentWidth = 60
        handler.currentHeight = 20

        var reportedWidth: Int?
        var reportedHeight: Int?
        handler.onResize = { w, h in
            reportedWidth = w
            reportedHeight = h
        }

        handler.beginDrag(mode: .resizeBoth, atX: 59, y: 19)
        handler.updateDrag(toX: 62, y: 22, screenWidth: 100, screenHeight: 40)
        handler.endDrag()

        #expect(handler.userWidth == 66)
        #expect(handler.userHeight == 26)
        #expect(reportedWidth == 66)
        #expect(reportedHeight == 26)
    }

    @Test("Plain click on resize border does not commit size or invoke onResize")
    func plainClickOnResizeBorderDoesNotCommitSize() {
        let handler = _DialogDragHandler()
        handler.currentWidth = 60
        handler.currentHeight = 20

        var resizeCalled = false
        handler.onResize = { _, _ in
            resizeCalled = true
        }

        // Click on right border (resizeWidth) with no movement
        handler.beginDrag(mode: .resizeWidth, atX: 59, y: 10)
        handler.endDrag()

        #expect(!resizeCalled)
        #expect(handler.userWidth == nil)
        #expect(handler.userHeight == nil)

        // Click on bottom-right corner (resizeBoth) with no movement
        handler.beginDrag(mode: .resizeBoth, atX: 59, y: 19)
        handler.endDrag()

        #expect(!resizeCalled)
        #expect(handler.userWidth == nil)
        #expect(handler.userHeight == nil)
    }

    @Test("endDrag without beginDrag does nothing")
    func endDragWithoutBeginDragDoesNothing() {
        let handler = _DialogDragHandler()
        handler.currentWidth = 60
        handler.currentHeight = 20

        var resizeCalled = false
        handler.onResize = { _, _ in
            resizeCalled = true
        }

        // updateDrag without beginDrag should be ignored
        handler.updateDrag(toX: 70, y: 30, screenWidth: 100, screenHeight: 40)
        #expect(handler.userWidth == nil)
        #expect(handler.userHeight == nil)
        #expect(handler.offsetX == 0)
        #expect(handler.offsetY == 0)

        // endDrag without beginDrag should do nothing
        handler.endDrag()
        #expect(!resizeCalled)
        #expect(handler.userWidth == nil)
        #expect(handler.userHeight == nil)

        // Also test: after a successful resize, a subsequent stray endDrag does not re-commit
        handler.beginDrag(mode: .resizeBoth, atX: 59, y: 19)
        handler.updateDrag(toX: 62, y: 22, screenWidth: 100, screenHeight: 40)
        handler.endDrag()

        #expect(resizeCalled)
        resizeCalled = false

        // Stray endDrag later
        handler.endDrag()
        #expect(!resizeCalled)
    }

    @Test("Dismissing mid-drag and then releasing saves nothing")
    func dismissingMidDragAndReleasingSavesNothing() {
        let handler = _DialogDragHandler()
        handler.currentWidth = 60
        handler.currentHeight = 20

        var resizeCalled = false
        handler.onResize = { _, _ in
            resizeCalled = true
        }

        // Drag begins and resizes
        handler.beginDrag(mode: .resizeBoth, atX: 59, y: 19)
        handler.updateDrag(toX: 62, y: 22, screenWidth: 100, screenHeight: 40)
        #expect(handler.userWidth == 66)
        #expect(handler.userHeight == 26)

        // Esc or dismissal runs reset() mid-drag
        handler.reset()
        #expect(handler.userWidth == nil)
        #expect(handler.userHeight == nil)
        #expect(handler.offsetX == 0)
        #expect(handler.offsetY == 0)

        // Late release arrives
        handler.endDrag()

        #expect(!resizeCalled)
        #expect(handler.userWidth == nil)
        #expect(handler.userHeight == nil)
        #expect(handler.offsetX == 0)
        #expect(handler.offsetY == 0)
    }

    @Test("Resize drag starts from drawn size rather than stored size")
    func resizeDragStartsFromDrawnSize() {
        let handler = _DialogDragHandler()
        handler.setUserWidth(100)
        handler.setUserHeight(50)
        handler.currentWidth = 80
        handler.currentHeight = 24

        // Drag right by 2 while centred
        handler.beginDrag(mode: .resizeWidth, atX: 79, y: 23)
        handler.updateDrag(toX: 81, y: 23, screenWidth: 120, screenHeight: 40)

        // Should expand from drawn width (80), not stored width (100):
        // 80 + 2 * 2 = 84 (symmetrical)
        #expect(handler.userWidth == 84)

        // Drag down by 3 while centred
        let handlerH = _DialogDragHandler()
        handlerH.setUserWidth(100)
        handlerH.setUserHeight(50)
        handlerH.currentWidth = 80
        handlerH.currentHeight = 24
        handlerH.beginDrag(mode: .resizeHeight, atX: 79, y: 23)
        handlerH.updateDrag(toX: 79, y: 26, screenWidth: 120, screenHeight: 40)

        // Should expand from drawn height (24), not stored height (50):
        // 24 + 2 * 3 = 30 (symmetrical)
        #expect(handlerH.userHeight == 30)
    }

    @Test("A drag of one border reports that axis, and the other only where the user set it")
    func oneAxisDragReportsOneAxis() {
        let handler = _DialogDragHandler()
        handler.currentWidth = 60
        handler.currentHeight = 20
        var reported: [(Int?, Int?)] = []
        handler.onResize = { reported.append(($0, $1)) }

        handler.beginDrag(mode: .resizeWidth, atX: 59, y: 10)
        handler.updateDrag(toX: 62, y: 10, screenWidth: 100, screenHeight: 40)
        handler.endDrag()
        // The drawn height, 20, may be a small terminal's cut: not saved.
        #expect(reported.count == 1 && reported[0].0 == 66 && reported[0].1 == nil)

        handler.beginDrag(mode: .resizeHeight, atX: 30, y: 19)
        handler.updateDrag(toX: 30, y: 21, screenWidth: 100, screenHeight: 40)
        handler.endDrag()
        #expect(reported.count == 2 && reported[1].0 == 66 && reported[1].1 == 24)
    }

    /// A sheet of a line or two of text is drawn smaller than the resize
    /// minimum. A step inward was held up to the minimum, so the key for
    /// narrower made it wider.
    @Test("A step inward on a dialog smaller than the minimum leaves it as it is")
    func shrinkingBelowTheMinimumDoesNotGrow() {
        let handler = _DialogDragHandler()
        handler.screenWidth = 80
        handler.screenHeight = 24
        handler.currentWidth = 6
        handler.currentHeight = 3
        handler.resize(width: -1, height: 0)
        #expect(handler.userWidth == nil)
        #expect(handler.currentWidth == 6)
        handler.resize(width: 0, height: -1)
        #expect(handler.userHeight == nil)
        #expect(handler.currentHeight == 3)
        // Outward it grows: to the minimum where the step falls short of it,
        // and by the step on each side, being centred, where it does not.
        handler.resize(width: 1, height: 1)
        #expect(handler.userWidth == _DialogDragHandler.minWidth)
        #expect(handler.userHeight == 5)
    }

    @Test("Dragging a small dialog's edge inward, or not at all, leaves it as it is")
    func draggingASmallDialogInward() {
        let handler = _DialogDragHandler()
        handler.currentWidth = 6
        handler.currentHeight = 3
        handler.beginDrag(mode: .resizeBoth, atX: 5, y: 2)
        handler.updateDrag(toX: 4, y: 1, screenWidth: 80, screenHeight: 24)
        #expect(handler.userWidth == nil)
        #expect(handler.userHeight == nil)
        handler.updateDrag(toX: 5, y: 2, screenWidth: 80, screenHeight: 24)
        #expect(handler.userWidth == nil)
        #expect(handler.userHeight == nil)
        handler.endDrag()
    }

    @Test("A dialog at or above the minimum still stops at it")
    func shrinkingStopsAtTheMinimum() {
        let handler = _DialogDragHandler()
        handler.screenWidth = 80
        handler.screenHeight = 24
        handler.currentWidth = 18
        handler.currentHeight = 5
        handler.resize(width: -4, height: -4)
        #expect(handler.userWidth == _DialogDragHandler.minWidth)
        #expect(handler.userHeight == _DialogDragHandler.minHeight)
    }
}
