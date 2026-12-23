//  🖥️ TUI — A Terminal UI framework for Swift
//  PresentationVariantsTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

import TUIForms
@testable import TUIFoundation
@testable import TUIPresentation
@testable import TUITestSupport

/// The three presentations that are not a plain sheet: an anchored `popover`, a
/// `fullScreenCover`, and the `presentationDetents` that decide a sheet's height.
///
/// What separates them is *where the content lands*, so that is what these
/// assert — an overlay's level, offset and dimming, not merely that something
/// was drawn.
@MainActor
@Suite("Presentation variants")
struct PresentationVariantsTests {

    private func context(width: Int = 40, height: Int = 20) -> RenderContext {
        makeRenderContext(width: width, height: height) { environment, tuiContext in
            // A presentation needs a mouse dispatcher: the dismiss backdrop and
            // every click region go through it, and a popover declines to
            // present at all without one.
            environment.mouseEventDispatcher = MouseEventDispatcher()
            environment.terminalWidth = width
            environment.overlayContentHeight = height
            _ = tuiContext
        }
    }

    // MARK: - Popover

    @Test("A popover is an undimmed overlay anchored below its view")
    func popoverAnchorsBelow() throws {
        let buffer = renderToBuffer(
            Text("anchor")
                .popover(isPresented: .constant(true)) { Text("detail") },
            context: context())

        try #require(buffer.overlays.count == 1)
        let overlay = buffer.overlays[0]
        // A popover belongs beside the thing it came from, so it must NOT be
        // the centred, dimming presentation a sheet is.
        #expect(overlay.level == .popover)
        #expect(overlay.dimsBackground == false)
        #expect(overlay.centered == false)
        // Directly under the one-line anchor, declaring that line's height so
        // the compositor's flip and a ScrollView's culling both work.
        #expect(overlay.offsetY == 1)
        #expect(overlay.anchorHeight == 1)
    }

    @Test("arrowEdge chooses the side the popover sits on")
    func arrowEdgePlacesThePanel() {
        func offset(_ edge: Edge) -> (x: Int, y: Int) {
            let buffer = renderToBuffer(
                Text("anchor")
                    .popover(isPresented: .constant(true), arrowEdge: edge) { Text("d") },
                context: context())
            // The side is settled on the screen, where there may be no room.
            guard let layer = buffer.overlays.first else { return (0, 0) }
            let placed = layer.shifted(byX: 15, y: 8).placed(maxWidth: 40, maxHeight: 20)
            return (placed.x - 15, placed.y - 8)
        }

        // Below the anchor (its height is 1); above it by the panel's own
        // height; and beside it by the anchor's width either way.
        #expect(offset(.bottom).y == 1)
        #expect(offset(.top).y < 0)
        #expect(offset(.leading).x < 0)
        #expect(offset(.trailing).x > 0)
    }

    @Test("attachmentAnchor .rect(.rect(_:)) centres the popover on that rectangle, starts a wider one where it starts, and flips around it")
    func popoverAttachesToARectangle() {
        func overlay(_ anchor: PopoverAttachmentAnchor, _ edge: Edge = .bottom) -> OverlayLayer? {
            renderToBuffer(
                VStack(alignment: .leading, spacing: 0) {
                    Text("first line, wider")
                    Text("second")
                }
                .popover(isPresented: .constant(true), attachmentAnchor: anchor, arrowEdge: edge) { Text("d") },
                context: context()
            ).overlays.first
        }
        // The panel is seven wide.
        let source = Anchor<CellRect>.Source.rect(CellRect(x: 2, y: 1, width: 9, height: 1))
        let below = overlay(.rect(source))
        #expect(below?.content.width == 7)
        #expect(below?.offsetX == 3)
        #expect(below?.offsetY == 2)
        // Flipped, it goes above the rectangle, not above the view.
        #expect(below?.anchorHeight == 1)
        let aboveTheRectangle: Int = 1 - (below?.content.height ?? 0)
        // The other two sides are settled on the screen.
        func placed(_ edge: Edge) -> (x: Int, y: Int)? {
            overlay(.rect(source), edge).map {
                let placed = $0.shifted(byX: 15, y: 8).placed(maxWidth: 40, maxHeight: 20)
                return (placed.x - 15, placed.y - 8)
            }
        }
        #expect(placed(.top)?.y == aboveTheRectangle)
        #expect(placed(.leading)?.x == -5)
        let trailing = overlay(.rect(source), .trailing)
        #expect(trailing?.offsetX == 11)
        #expect(trailing?.offsetY == 1)
        // The view's bounds, as before: centred on the whole view, flipping
        // around both its rows.
        let bounds = overlay(.rect(.bounds))
        #expect(bounds?.offsetX == 5)
        #expect(bounds?.offsetY == 2)
        #expect(bounds?.anchorHeight == 2)
        // Wider than the rectangle, it starts where the rectangle starts, as a
        // keyboard-opened menu and a tooltip do, rather than hanging centred off
        // it: the alignment a `Link`'s destination already had, its rectangle
        // being the link's bounds (owner, 2026-10-24).
        let wide = renderToBuffer(
            VStack(alignment: .leading, spacing: 0) {
                Text("first line, wider")
                Text("second")
            }
            .popover(isPresented: .constant(true), attachmentAnchor: .rect(source)) { Text("a wider detail") },
            context: context()
        ).overlays.first
        #expect((wide?.content.width ?? 0) > 9)
        #expect(wide?.offsetX == 2)
        #expect(PopoverAttachmentAnchor.rect(source) == .rect(source))
        #expect(PopoverAttachmentAnchor.rect(source) != .rect(.bounds))
    }

    @Test("A dismissed popover adds no overlay")
    func dismissedPopoverIsInert() {
        let buffer = renderToBuffer(
            Text("anchor").popover(isPresented: .constant(false)) { Text("detail") },
            context: context())
        #expect(buffer.overlays.isEmpty)
        #expect(buffer.lines.first?.stripped.contains("anchor") == true)
    }

    // MARK: - Full-screen cover

    @Test("A cover fills the content area and dims nothing")
    func coverFillsTheScreen() throws {
        let height = 12
        let buffer = renderToBuffer(
            Text("page").fullScreenCover(isPresented: .constant(true)) { Text("cover") },
            context: context(width: 30, height: height))

        try #require(buffer.overlays.count == 1)
        let overlay = buffer.overlays[0]
        // Nothing shows through a cover, so dimming would be painting under an
        // opaque thing — and there is nowhere to drag it to.
        #expect(overlay.dimsBackground == false)
        #expect(overlay.offsetX == 0)
        #expect(overlay.offsetY == 0)
        #expect(overlay.content.height == height)
        #expect(overlay.content.width == 30)
    }

    /// Content smaller than the screen sits in the MIDDLE of it. The fixed
    /// `frame(width:height:)` the cover is built on defaults to `.topLeading`
    /// — deliberately, for fixed-width columns — so the cover has to ask for
    /// centring, and did not: a short message huddled in the top-left corner
    /// of an otherwise empty terminal.
    @Test("A cover centres content smaller than the screen")
    func coverCentresItsContent() {
        let height = 11
        let width = 21
        let buffer = renderToBuffer(
            Text("page").fullScreenCover(isPresented: .constant(true)) { Text("hi") },
            context: context(width: width, height: height))

        let lines = buffer.overlays[0].content.lines.map(\.stripped)
        let row = lines.firstIndex { $0.contains("hi") }
        #expect(row != nil, "cover content missing: \(lines)")
        guard let row else { return }
        let line = lines[row]
        // 11 rows, 1 of content → 5 above and 5 below; "hi" is 2 cells in 21 →
        // 9 before and 10 after (the odd cell falls to the trailing side, as
        // every centring here floors once).
        #expect(row == 5, "content row \(row), lines: \(lines)")
        let leading = line.prefix { $0 == " " }.count
        #expect(leading == 9, "leading spaces \(leading) in \(line.debugDescription)")
    }

    @Test("A sheet still dims and centres — the cover did not change it")
    func sheetIsUnchanged() throws {
        let buffer = renderToBuffer(
            Text("page").sheet(isPresented: .constant(true)) { Text("sheet") },
            context: context())
        try #require(buffer.overlays.count == 1)
        #expect(buffer.overlays[0].dimsBackground == true)
        #expect(buffer.overlays[0].centered == true)
    }

    // MARK: - Detents

    @Test("Detent heights are a floor of the extent, never over it")
    func detentArithmetic() {
        #expect(PresentationDetent.large.resolved(in: 20) == 20)
        #expect(PresentationDetent.medium.resolved(in: 20) == 10)
        // 7 × 0.5 = 3.5 → 3. Rounding up would ask for a row the arithmetic
        // downstream would then have to defend against.
        #expect(PresentationDetent.fraction(0.5).resolved(in: 7) == 3)
        #expect(PresentationDetent.height(4).resolved(in: 20) == 4)
        // Clamped at both ends: never taller than the screen, never zero.
        #expect(PresentationDetent.height(999).resolved(in: 20) == 20)
        #expect(PresentationDetent.fraction(0).resolved(in: 20) == 1)
    }

    @Test("A fraction no row count describes resolves within the extent rather than trapping")
    func detentFractionsNeverTrap() {
        // `Int(_:)` traps on NaN, on an infinity and past `Int`'s range, and it
        // ran before the clamp. A ratio computed as 0 / 0 is NaN.
        #expect(PresentationDetent.fraction(.nan).resolved(in: 20) == 1)
        #expect(PresentationDetent.fraction(.infinity).resolved(in: 20) == 20)
        #expect(PresentationDetent.fraction(-.infinity).resolved(in: 20) == 1)
        #expect(PresentationDetent.fraction(1e30).resolved(in: 20) == 20)
    }

    /// A quarter of the content area, and taller when presented — so the
    /// context's environment is seen as well as its maximum.
    private struct QuarterDetent: CustomPresentationDetent {
        static func height(in context: Context) -> Int? {
            context.maxDetentValue / 4 + (context.isPresented ? 1 : 0)
        }
    }

    /// Never available.
    private struct UnavailableDetent: CustomPresentationDetent {
        static func height(in context: Context) -> Int? { nil }
    }

    private struct Detented: PresentationDetentsProviding {
        let detents: Set<PresentationDetent>
        var detentSelection: Binding<PresentationDetent>?
    }

    @Test("A custom detent answers from its context, and one that answers nil is not available")
    func customDetents() {
        var presented = EnvironmentValues()
        presented.isPresented = true
        #expect(PresentationDetent.custom(QuarterDetent.self).resolved(in: 20) == 5)
        #expect(PresentationDetent.custom(QuarterDetent.self).resolved(in: 20, environment: presented) == 6)
        #expect(PresentationDetent.custom(UnavailableDetent.self).resolved(in: 20) == nil)
        #expect(PresentationDetent.custom(QuarterDetent.self) == .custom(QuarterDetent.self))
        #expect(PresentationDetent.custom(QuarterDetent.self) != .custom(UnavailableDetent.self))

        let offered = Detented(detents: [.custom(UnavailableDetent.self), .large])
        #expect(
            offered.resolvedHeight(in: 20, environment: presented) == 20,
            "the smallest AVAILABLE detent: the unavailable one is skipped")
        let chosen = Detented(
            detents: [.custom(UnavailableDetent.self), .medium],
            detentSelection: .constant(.custom(UnavailableDetent.self)))
        #expect(
            chosen.resolvedHeight(in: 20, environment: presented) == 10,
            "a selected detent that is not available falls back to the smallest one that is")
    }

    /// A detent is a height for the sheet, and the sheet here is the content's
    /// own box — so the BOX is that tall, enclosing the leftover as empty
    /// interior. It used to be imposed as a fixed frame around the box instead,
    /// which is top-aligned: the dialog stayed content-sized and the remaining
    /// rows went out as blank, unstyled, opaque overlay lines that punched a
    /// hole through the page below it.
    @Test("A detent sizes the sheet's box, and the box encloses the slack")
    func detentSizesTheSheet() throws {
        let buffer = renderToBuffer(
            Text("page").sheet(isPresented: .constant(true)) {
                Panel("title") { Text("one line") }
                    .presentationDetents([.medium])
            },
            context: context(width: 30, height: 20))
        try #require(buffer.overlays.count == 1)
        // Half of 20, not the three rows the panel would take by itself.
        let lines = buffer.overlays[0].content.lines.map(\.stripped)
        #expect(lines.count == 10)
        // Every row belongs to the box: the last one is its bottom border, and
        // the slack rows before it carry side walls, not blanks.
        #expect(lines.last?.contains("─") == true, "last row is not the border: \(lines)")
        #expect(lines.allSatisfy { !$0.trimmingCharacters(in: .whitespaces).isEmpty },
                "a blank row escaped the box: \(lines)")
    }

    /// Content with no box is laid on one of its detent's size: a sheet is
    /// as tall as its detent whatever it holds, as SwiftUI's is.
    @Test("Boxless sheet content fills its detent")
    func detentSizesBoxlessContent() {
        let buffer = renderToBuffer(
            Text("page").sheet(isPresented: .constant(true)) {
                Text("one line").presentationDetents([.medium])
            },
            context: context(width: 30, height: 20))
        #expect(buffer.overlays[0].content.height == 10)
    }

    @Test("Without a selection the smallest detent wins")
    func smallestDetentIsTheDefault() {
        let buffer = renderToBuffer(
            Text("page").sheet(isPresented: .constant(true)) {
                Panel("t") { Text("x") }
                    .presentationDetents([.large, .medium, .height(5)])
            },
            context: context(width: 30, height: 20))
        #expect(buffer.overlays[0].content.height == 5)
    }

    @Test("A selection binding chooses among the detents")
    func selectionChoosesTheDetent() {
        // A bound selection: what the grabber writes, and what moves the sheet.
        let buffer = renderToBuffer(
            Text("page").sheet(isPresented: .constant(true)) {
                Panel("t") { Text("x") }
                    .presentationDetents([.large, .medium], selection: .constant(.large))
            },
            context: context(width: 30, height: 20))
        #expect(buffer.overlays[0].content.height == 20)
    }

    /// The height belongs to the sheet's own box and to that box alone: a panel
    /// nested inside a detented one must not stretch to the sheet's height too.
    @Test("Only the outermost box takes the detent's height")
    func nestedBoxesDoNotAlsoStretch() throws {
        let buffer = renderToBuffer(
            Text("page").sheet(isPresented: .constant(true)) {
                Panel("outer") { Panel("inner") { Text("x") } }
                    .presentationDetents([.large])
            },
            context: context(width: 30, height: 20))
        let lines = buffer.overlays[0].content.lines.map(\.stripped)
        #expect(lines.count == 20)
        // The inner panel is three rows near the top, not a second 18-row box:
        // its bottom border lands well above the outer one.
        let borders = lines.enumerated().filter { $0.element.contains("─") }.map(\.offset)
        try #require(borders.count == 4, "expected two boxes' worth of borders: \(lines)")
        #expect(borders[2] < 8, "the inner box stretched too: \(lines)")
    }

    @Test("Detents are read only from the content's outermost view")
    func detentsMustBeOutermost() {
        // The same rule `.alignmentGuide` and `.zIndex` follow, and the reason
        // is the same: the value has to be readable without rendering, so it is
        // read off the type the presenter is handed. Buried under a `.padding`
        // it is invisible — the sheet sizes to its content instead, which is
        // the documented behaviour, not a silent half-application.
        let buried = renderToBuffer(
            Text("page").sheet(isPresented: .constant(true)) {
                Panel("t") { Text("x") }.presentationDetents([.large]).padding()
            },
            context: context(width: 30, height: 20))
        let outermost = renderToBuffer(
            Text("page").sheet(isPresented: .constant(true)) {
                Panel("t") { Text("x") }.padding().presentationDetents([.large])
            },
            context: context(width: 30, height: 20))
        #expect(outermost.overlays[0].content.height == 20)
        #expect(buried.overlays[0].content.height < 20)
    }
}
