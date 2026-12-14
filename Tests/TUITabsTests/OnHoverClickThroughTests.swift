//  🖥️ TUI — A Terminal UI framework for Swift
//  OnHoverClickThroughTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing
import TUICore

@testable import TUIApp
@testable import TUIFoundation
import TUITabs
@testable import TUITestSupport

/// A declined mouse event falls through to the region beneath — for every
/// button. `.onHover` wraps its content in a full-size region that declines
/// everything but hover, and with the left button stopping at the first
/// matching region, a hover-wrapped Button was unclickable.
@MainActor
@Suite("Declined clicks fall through")
struct OnHoverClickThroughTests {

    @Test("A hover-wrapped Button still takes its click")
    func hoverWrappedButtonClicks() {
        var pressed = 0
        var hovered = false
        let context = makeRenderContext(width: 20, height: 4) { environment, tui in
            environment.mouseEventDispatcher = tui.mouseEventDispatcher
            environment.focusManager = FocusManager()
        }
        let view = Button("hit me") { pressed += 1 }
            .onHover { hovered = $0 }

        let buffer = renderToBuffer(view, context: context)
        let dispatcher = context.environment.mouseEventDispatcher!
        dispatcher.setRegions(buffer.hitTestRegions)

        _ = dispatcher.dispatch(MouseEvent(button: .left, phase: .pressed, x: 3, y: 0))
        _ = dispatcher.dispatch(MouseEvent(button: .left, phase: .released, x: 3, y: 0))
        #expect(pressed == 1, "the hover wrapper shielded the click")
        _ = hovered
    }
}

/// The "N more above / below" lines are chrome painted OVER a content row:
/// the cells change but the row's hit regions used to stay, so a click on the
/// indicator pressed whatever control was scrolled exactly under it —
/// invisible, and still clickable.
@MainActor
@Suite("Indicator line shield")
struct IndicatorLineShieldTests {
    @Test("A click on an 'N more' line pages instead of pressing the hidden row")
    func indicatorClickPages() {
        var pressed: Set<Int> = []
        let tui = TUIContext()
        let focusManager = FocusManager()
        let view = ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(0..<40, id: \.self) { i in
                    Button("row \(i)") { pressed.insert(i) }
                }
            }
        }
        .scrollIndicatorStyle(.text)
        // Beside the content: this clicks the lines drawn at rest, which the default (.overContent)
        // draws only for the pointer or the focus — and the focus here goes to a row's button.
        .scrollIndicatorPlacement(.besideContent)
        .frame(height: 6)

        func frame() -> FrameBuffer {
            var env = EnvironmentValues()
            env.applyRuntimeServices(from: tui)
            env.mouseEventDispatcher = tui.mouseEventDispatcher
            env.focusManager = focusManager
            let context = RenderContext(
                availableWidth: 24, availableHeight: 6, environment: env, tuiContext: tui)
            tui.stateStorage.beginRenderPass()
            focusManager.beginRenderPass()
            let buffer = renderToBuffer(view, context: context)
            focusManager.endRenderPass()
            tui.stateStorage.endRenderPass()
            return buffer
        }

        _ = frame()
        let handler = focusManager.activeSection?.focusables
            .compactMap { $0 as? ScrollViewHandler }.first
        #expect(handler != nil)
        handler?.scrollOffset = 10
        let buffer = frame()
        #expect(
            buffer.lines.first?.stripped.contains("more") == true,
            "precondition: the top indicator is drawn: \(buffer.lines.map(\.stripped))")

        let dispatcher = tui.mouseEventDispatcher
        dispatcher.setRegions(buffer.hitTestRegions)
        let before = handler?.scrollOffset ?? -1
        _ = dispatcher.dispatch(MouseEvent(button: .left, phase: .pressed, x: 3, y: 0))
        _ = dispatcher.dispatch(MouseEvent(button: .left, phase: .released, x: 3, y: 0))
        #expect(pressed.isEmpty, "the hidden row took the indicator's click: \(pressed)")
        #expect(
            (handler?.scrollOffset ?? -1) < before,
            "the indicator click pages up: \(handler?.scrollOffset ?? -1) vs \(before)")

        // And the bottom indicator pages down.
        handler?.scrollOffset = 10
        let buffer2 = frame()
        dispatcher.setRegions(buffer2.hitTestRegions)
        _ = dispatcher.dispatch(MouseEvent(button: .left, phase: .pressed, x: 3, y: 5))
        _ = dispatcher.dispatch(MouseEvent(button: .left, phase: .released, x: 3, y: 5))
        #expect(pressed.isEmpty, "\(pressed)")
        #expect((handler?.scrollOffset ?? -1) > 10, "pages down: \(handler?.scrollOffset ?? -1)")

        // The wheel is NOT the shield's business: it falls through to the
        // viewport handler and scrolls as it does everywhere else.
        handler?.scrollOffset = 10
        let buffer3 = frame()
        dispatcher.setRegions(buffer3.hitTestRegions)
        _ = dispatcher.dispatch(MouseEvent(button: .scrollUp, phase: .pressed, x: 3, y: 0))
        #expect((handler?.scrollOffset ?? -1) < 10, "wheel over the indicator still scrolls")
    }
}

/// The three small dispatch fixes from the second hunt, pinned together:
/// taps fire on every Nth click, uncaptured drags are inert for every
/// button, and an unchanged hover answers nothing.
@MainActor
@Suite("Dispatch small print")
struct DispatchSmallPrintTests {

    @Test("onTapGesture(count: 1) fires on every click of a rapid burst")
    func rapidTapsAllFire() {
        var taps = 0
        let context = makeRenderContext(width: 20, height: 4) { environment, tui in
            environment.mouseEventDispatcher = tui.mouseEventDispatcher
        }
        let view = Text("target").onTapGesture(count: 1) { taps += 1 }
        let buffer = renderToBuffer(view, context: context)
        let dispatcher = context.environment.mouseEventDispatcher!
        dispatcher.setRegions(buffer.hitTestRegions)

        // Three quick clicks at one cell: the dispatcher stamps 1, 2, 3 —
        // an exact ==1 match dropped every release after the first.
        for _ in 0..<3 {
            _ = dispatcher.dispatch(MouseEvent(button: .left, phase: .pressed, x: 2, y: 0))
            _ = dispatcher.dispatch(MouseEvent(button: .left, phase: .released, x: 2, y: 0))
        }
        #expect(taps == 3, "a rapid burst dropped clicks: \(taps)")
    }

    @Test("Motion inside an already-lit tab answers nothing")
    func unchangedTabHoverIsQuiet() {
        // The tab's hover handler consumed every .moved even when the box
        // already held that tab — and a consumed event is a render request,
        // so a cursor travelling inside a tab re-rendered the app once per
        // motion drain.
        let context = makeRenderContext(width: 40, height: 8) { environment, tui in
            environment.mouseEventDispatcher = tui.mouseEventDispatcher
            environment.focusManager = FocusManager()
        }
        let view = TabView(selection: .constant(0)) {
            Tab("Alpha", value: 0) { Text("a") }
            Tab("Beta", value: 1) { Text("b") }
        }
        let dispatcher = context.environment.mouseEventDispatcher!
        dispatcher.setActiveSupport(.full)
        let buffer = renderToBuffer(view, context: context)
        dispatcher.setRegions(buffer.hitTestRegions)
        guard let tab = buffer.hitTestRegions.first else {
            Issue.record("no tab region")
            return
        }

        let first = dispatcher.dispatch(
            MouseEvent(button: .none, phase: .moved, x: tab.offsetX, y: tab.offsetY))
        let second = dispatcher.dispatch(
            MouseEvent(button: .none, phase: .moved, x: tab.offsetX + 1, y: tab.offsetY))
        #expect(first, "the first motion lights the tab")
        #expect(!second, "an unchanged hover must not request a render")
    }

    @Test("An uncaptured right-button drag is inert, like the left's")
    func uncapturedRightDragIsInert() {
        let dispatcher = MouseEventDispatcher()
        dispatcher.setActiveSupport(.full)
        dispatcher.beginRenderPass()
        var phases: [MousePhase] = []
        let id = dispatcher.register { event in
            phases.append(event.phase)
            return true
        }
        dispatcher.setRegions([
            HitTestRegion(offsetX: 0, offsetY: 0, width: 10, height: 2, handlerID: id)
        ])

        // No press was captured (nothing consumed one); the drag must not be
        // hit-tested live into a handler that never saw a press.
        _ = dispatcher.dispatch(MouseEvent(button: .right, phase: .dragged, x: 3, y: 0))
        _ = dispatcher.dispatch(MouseEvent(button: .middle, phase: .dragged, x: 3, y: 0))
        #expect(phases.isEmpty, "an uncaptured drag reached a handler: \(phases)")
    }
}

/// Regions describe in-flow cells, so every final clip trims them: the clamp
/// at a container boundary and the scroll viewport's columns. A region kept
/// for cells that were clipped away is a phantom click target sitting
/// wherever later content lands.
@MainActor
@Suite("Regions are clipped with their cells")
struct RegionClippingTests {

    private func region(x: Int, y: Int, w: Int, h: Int) -> HitTestRegion {
        HitTestRegion(
            offsetX: x, offsetY: y, width: w, height: h,
            handlerID: HitTestRegion.HandlerID(UInt64(x * 100 + y)))
    }

    @Test("clamped trims regions to the box and drops the clipped-away")
    func clampedTrimsRegions() throws {
        var buffer = FrameBuffer(lines: ["0123456789", "0123456789", "0123456789"])
        buffer.hitTestRegions = [
            region(x: 0, y: 0, w: 4, h: 1),  // wholly inside
            region(x: 8, y: 0, w: 4, h: 1),  // straddles the right edge
            region(x: 0, y: 2, w: 4, h: 1),  // on a clipped-away row
        ]
        let clamped = buffer.clamped(toWidth: 9, height: 2)

        try #require(clamped.hitTestRegions.count == 2, "\(clamped.hitTestRegions)")
        #expect(clamped.hitTestRegions[0].width == 4)
        #expect(clamped.hitTestRegions[1].offsetX == 8)
        #expect(clamped.hitTestRegions[1].width == 1, "trimmed to the box, not kept whole")
    }

    @Test("A horizontally scrolled region is clipped to the viewport's columns")
    func horizontalWindowClipsRegions() {
        var cache: RenderCache?
        let context = makeRenderContext(width: 8, height: 4) { environment, tui in
            environment.mouseEventDispatcher = tui.mouseEventDispatcher
            environment.focusManager = FocusManager()
            cache = tui.renderCache
        }
        let view = ScrollView([.horizontal]) {
            HStack(spacing: 0) {
                Button("aaaa") {}
                Button("bbbb") {}
                Button("cccc") {}
            }
        }
        // Twice: the first button takes the focus during the first render, and
        // the scroll view, with the focus inside it, lays out beside its bar
        // from the second — as an app's frame settles before it is drawn. The
        // scroll below is then a scroll of the view as it stands, not one the
        // bar's arrival re-reveals the focused button over.
        _ = renderToBuffer(view, context: context)
        _ = renderToBuffer(view, context: context)
        let handler = context.environment.focusManager?.activeSection?.focusables
            .compactMap { $0 as? ScrollViewHandler }.first
        #expect(handler != nil)
        handler?.horizontal.scrollOffset = 5
        cache?.clearAll()
        let buffer = renderToBuffer(view, context: context)

        for region in buffer.hitTestRegions {
            #expect(region.offsetX >= 0, "phantom columns left of the viewport: \(region)")
            #expect(
                region.offsetX + region.width <= 8,
                "phantom columns past the viewport: \(region)")
        }
        // The straddler keeps its true origin for local coordinates.
        #expect(
            buffer.hitTestRegions.contains { $0.leftClip > 0 },
            "the clipped edge must be recorded, not forgotten")
    }
}

/// Hover across a tree reshape: handler ids are per-frame numbers, so the
/// dispatcher re-resolves the resting cursor against each frame's regions by
/// the region's own identity, exiting what left and entering what arrived.
@MainActor
@Suite("Hover survives a reshape")
struct HoverReshapeTests {

    @Test("The hovered control keeps its hover when ids shift under it")
    func hoverSurvivesIDShift() {
        let dispatcher = MouseEventDispatcher()
        dispatcher.setActiveSupport(.full)
        var events: [MousePhase] = []

        func frame(withExtraSiblingFirst extra: Bool) {
            dispatcher.beginRenderPass()
            if extra {
                _ = dispatcher.register { _ in false }  // shifts every later id
            }
            let id = dispatcher.register { event in
                events.append(event.phase)
                return true
            }
            var regions: [HitTestRegion] = []
            if extra {
                regions.append(
                    HitTestRegion(offsetX: 0, offsetY: 5, width: 4, height: 1,
                                  handlerID: HitTestRegion.HandlerID(0)))
            }
            regions.append(
                HitTestRegion(offsetX: 2, offsetY: 0, width: 6, height: 2, handlerID: id))
            dispatcher.setRegions(regions)
        }

        frame(withExtraSiblingFirst: false)
        _ = dispatcher.dispatch(MouseEvent(button: .none, phase: .moved, x: 3, y: 1))
        #expect(events == [.entered], "\(events)")

        // Next frame: an extra sibling registers first, shifting the ids.
        // The same rectangle is the same control — no exit, no re-enter.
        events = []
        frame(withExtraSiblingFirst: true)
        #expect(events.isEmpty, "a reshape must not flicker an unchanged hover: \(events)")

        // Motion inside it still routes to the RIGHT handler after the shift.
        _ = dispatcher.dispatch(MouseEvent(button: .none, phase: .moved, x: 4, y: 1))
        #expect(events == [.moved], "\(events)")
    }

    @Test("A control that leaves the resting cursor is exited; the newcomer entered")
    func reshapeMovesHover() {
        let dispatcher = MouseEventDispatcher()
        dispatcher.setActiveSupport(.full)
        var aEvents: [MousePhase] = []
        var bEvents: [MousePhase] = []

        dispatcher.beginRenderPass()
        let aID = dispatcher.register { aEvents.append($0.phase); return true }
        dispatcher.setRegions([
            HitTestRegion(
                offsetX: 0, offsetY: 0, width: 6, height: 1, handlerID: aID, focusID: "a")
        ])
        _ = dispatcher.dispatch(MouseEvent(button: .none, phase: .moved, x: 2, y: 0))
        #expect(aEvents == [.entered])

        // Next frame the tree reshapes: A moved away, B sits under the cursor.
        aEvents = []
        dispatcher.beginRenderPass()
        let bID = dispatcher.register { bEvents.append($0.phase); return true }
        dispatcher.setRegions([
            HitTestRegion(offsetX: 0, offsetY: 3, width: 6, height: 1,
                          handlerID: HitTestRegion.HandlerID(99), focusID: "a"),
            HitTestRegion(
                offsetX: 0, offsetY: 0, width: 6, height: 1, handlerID: bID, focusID: "b"),
        ])
        #expect(aEvents == [.exited], "the control that left must be exited: \(aEvents)")
        #expect(bEvents == [.entered], "the newcomer under the cursor lights up: \(bEvents)")
    }

    /// Only a lane that hovered something was re-resolved, so a view slid
    /// under a cursor resting on blank space heard nothing until the cursor
    /// moved (decisions-HELP A-HELP-1, "Left open"): a control and a hover
    /// observer (`.onHover`, `help(_:)`) alike.
    ///
    /// Each frame sets the support as the app does: the scene's base mid-frame,
    /// before the regions are published (`.standard`, no motion, which is what
    /// a scene that declares nothing gets), and what the frame asked for once
    /// it is drawn (`.full`: an `.onHover` asks for motion). The first fix read
    /// the mid-frame base, so in an app that declared no motion of its own the
    /// reshape entered nothing (found by the BUGS13 lane's review).
    @Test("A reshape that puts a control or a hover observer under a cursor resting on nothing enters it, once",
          arguments: [false, true])
    func reshapeEntersFromNothing(observer: Bool) {
        let dispatcher = MouseEventDispatcher()
        var events: [MousePhase] = []

        func frame(withRegionUnderTheCursor present: Bool) {
            dispatcher.beginRenderPass()
            dispatcher.setActiveSupport(.standard)
            let id = dispatcher.register { events.append($0.phase); return true }
            if observer { dispatcher.noteHoverObserver(id) }
            dispatcher.setRegions(
                present ? [HitTestRegion(offsetX: 0, offsetY: 2, width: 6, height: 1, handlerID: id)] : [])
            dispatcher.setActiveSupport(.full, isFrameFinal: true)
        }

        frame(withRegionUnderTheCursor: false)
        _ = dispatcher.dispatch(MouseEvent(button: .none, phase: .moved, x: 2, y: 2))
        #expect(events.isEmpty, "precondition: the cursor rests on nothing")
        frame(withRegionUnderTheCursor: true)
        #expect(events == [.entered], "the view the reshape put under the cursor: \(events)")
        frame(withRegionUnderTheCursor: true)
        #expect(events == [.entered], "entered once, not again by the next frame: \(events)")
        frame(withRegionUnderTheCursor: false)
        #expect(events == [.entered, .exited], "and exited when a reshape takes it away: \(events)")
    }

    /// Found by the BUGS13 lane's review: once a lane resting on nothing
    /// entered what a reshape put under the cursor, a hover whose change moved
    /// its own view out from under the cursor flickered for ever — entered,
    /// moved away and exited, moved back and entered again — where it used to
    /// settle after the exit. A reshape that took the lane off a control does
    /// not put it back on that control until the cursor moves; it enters any
    /// other control it slides under the cursor.
    @Test("A reshape does not put a lane back on the control a reshape took it off until the cursor moves",
          arguments: [false, true])
    func reshapeDoesNotReenterWhatItLeft(observer: Bool) {
        let dispatcher = MouseEventDispatcher()
        dispatcher.setActiveSupport(.full, isFrameFinal: true)
        // Interned ids, as a render walk's are: a control keeps its id.
        let hovering = dispatcher.handlerIDs.freshID()
        let other = dispatcher.handlerIDs.freshID()
        var events: [String] = []

        func frame(_ placed: [(id: HitTestRegion.HandlerID, y: Int)]) {
            dispatcher.beginRenderPass()
            var regions: [HitTestRegion] = []
            for (id, y) in placed {
                let name = id == hovering ? "hovering" : "other"
                _ = dispatcher.register(id: id) { events.append("\(name) \($0.phase)"); return true }
                if observer { dispatcher.noteHoverObserver(id) }
                regions.append(HitTestRegion(offsetX: 0, offsetY: y, width: 6, height: 1, handlerID: id))
            }
            dispatcher.setRegions(regions)
        }

        frame([(hovering, 2)])
        _ = dispatcher.dispatch(MouseEvent(button: .none, phase: .moved, x: 2, y: 2))
        #expect(events == ["hovering entered"], "precondition: \(events)")
        // Its hover moves it down a row, off the cursor; its exit moves it back.
        frame([(hovering, 3)])
        frame([(hovering, 2)])
        frame([(hovering, 3)])
        frame([(hovering, 2)])
        #expect(events == ["hovering entered", "hovering exited"], "it flickers: \(events)")
        // A move to another of its cells enters it again.
        _ = dispatcher.dispatch(MouseEvent(button: .none, phase: .moved, x: 3, y: 2))
        #expect(events.last == "hovering entered", "a move enters it again: \(events)")
        // Taken off it by a reshape again, the lane enters another control the
        // next reshape slides under the cursor.
        frame([(hovering, 3)])
        frame([(other, 2), (hovering, 3)])
        #expect(Array(events.suffix(2)) == ["hovering exited", "other entered"] as [String], "the newcomer: \(events)")
    }

    /// Found by the INPUT lane's review: an input forgot every control a
    /// reshape had taken a lane off, the one resting unentered under the
    /// pointer included, so a hover whose change moves its own view off the
    /// pointer was entered again, and flickered once more, at every key.
    @Test("An input does not put a lane back on a control a reshape left resting under the pointer",
          arguments: [false, true])
    func inputDoesNotReenterWhatSettledUnderThePointer(observer: Bool) {
        let dispatcher = MouseEventDispatcher()
        dispatcher.setActiveSupport(.full, isFrameFinal: true)
        let row = dispatcher.handlerIDs.freshID()
        var events: [MousePhase] = []

        func frame(rowAt y: Int) {
            dispatcher.beginRenderPass()
            _ = dispatcher.register(id: row) { events.append($0.phase); return true }
            if observer { dispatcher.noteHoverObserver(row) }
            dispatcher.setRegions([HitTestRegion(offsetX: 0, offsetY: y, width: 6, height: 1, handlerID: row)])
        }

        frame(rowAt: 2)
        _ = dispatcher.dispatch(MouseEvent(button: .none, phase: .moved, x: 2, y: 2))
        // Its hover moves it down a row, off the pointer; its exit moves it back.
        frame(rowAt: 3)
        frame(rowAt: 2)
        #expect(events == [.entered, .exited], "precondition: settled: \(events)")
        for _ in 0..<3 {
            dispatcher.noteInput()  // a key typed somewhere else
            frame(rowAt: 2)
        }
        #expect(events == [.entered, .exited], "a key entered it again: \(events)")
    }

    /// decisions-BUGS13 B-BUGS13-2: a loop through two hover views — one
    /// whose change puts the other under the resting cursor and takes it
    /// away as it leaves — moved the lane from one to the other at every
    /// reshape, and never rested on nothing. Every control a reshape took a
    /// lane off since the last input is kept from it.
    @Test("A reshape loop through two controls settles", arguments: [false, true])
    func reshapeLoopThroughTwoControlsSettles(observer: Bool) {
        let dispatcher = MouseEventDispatcher()
        dispatcher.setActiveSupport(.full, isFrameFinal: true)
        let first = dispatcher.handlerIDs.freshID()
        let second = dispatcher.handlerIDs.freshID()
        var events: [String] = []

        func frame(underCursor id: HitTestRegion.HandlerID) {
            dispatcher.beginRenderPass()
            var regions: [HitTestRegion] = []
            for (each, name) in [(first, "first"), (second, "second")] {
                _ = dispatcher.register(id: each) { events.append("\(name) \($0.phase)"); return true }
                if observer { dispatcher.noteHoverObserver(each) }
                // Of different widths: a region with no focus id is told
                // from another by its rectangle.
                regions.append(
                    HitTestRegion(
                        offsetX: 0, offsetY: each == id ? 2 : 5, width: each == first ? 6 : 7, height: 1,
                        handlerID: each))
            }
            dispatcher.setRegions(regions)
        }

        frame(underCursor: first)
        _ = dispatcher.dispatch(MouseEvent(button: .none, phase: .moved, x: 2, y: 2))
        for index in 0..<8 { frame(underCursor: index.isMultiple(of: 2) ? second : first) }
        #expect(
            events == ["first entered", "first exited", "second entered", "second exited"],
            "the loop goes round: \(events)")
    }

    /// The other half: a key, a click or the wheel is an input, and the
    /// reshape that follows it is its effect. A row a reshape took the lane
    /// off and a key brings back under the resting cursor is entered; it
    /// waited for the cursor to move.
    @Test("A row an input brings back under the resting cursor is entered", arguments: [false, true])
    func inputLetsALeftControlBeEnteredAgain(observer: Bool) {
        let dispatcher = MouseEventDispatcher()
        dispatcher.setActiveSupport(.full, isFrameFinal: true)
        let row = dispatcher.handlerIDs.freshID()
        var events: [MousePhase] = []

        func frame(rowAt y: Int) {
            dispatcher.beginRenderPass()
            _ = dispatcher.register(id: row) { events.append($0.phase); return true }
            if observer { dispatcher.noteHoverObserver(row) }
            dispatcher.setRegions([HitTestRegion(offsetX: 0, offsetY: y, width: 6, height: 1, handlerID: row)])
        }

        frame(rowAt: 2)
        _ = dispatcher.dispatch(MouseEvent(button: .none, phase: .moved, x: 2, y: 2))
        dispatcher.noteInput()  // a key scrolls the row away
        frame(rowAt: 5)
        #expect(events == [.entered, .exited])
        dispatcher.noteInput()  // and back
        frame(rowAt: 2)
        #expect(events == [.entered, .exited, .entered], "the row came back unlit: \(events)")
    }

    /// Found by the BUGS13 lane's second review: a reshape entered what it
    /// slid under the cell of the last `.moved`, which a drag (its moves
    /// arrive as `.dragged`) and a suspend (the terminal reports nothing
    /// until the resume) leave behind, so a view heard `.entered` for a
    /// pointer that was not on it. A drag's report is where the pointer
    /// rests; after a suspend nothing is known until the next report.
    @Test("A reshape enters what it slides under where the pointer last reported, not where it last moved",
          arguments: [false, true])
    func reshapeEntersOnlyWhereThePointerIsKnown(suspends: Bool) {
        let dispatcher = MouseEventDispatcher()
        dispatcher.setActiveSupport(.full, isFrameFinal: true)
        var events: [String] = []

        func frame(viewAt y: Int?) {
            dispatcher.beginRenderPass()
            let id = dispatcher.register { events.append("\($0.phase) at \($0.y)"); return true }
            dispatcher.noteHoverObserver(id)
            dispatcher.setRegions(
                y.map { [HitTestRegion(offsetX: 0, offsetY: $0, width: 6, height: 1, handlerID: id)] } ?? [])
        }

        frame(viewAt: nil)
        _ = dispatcher.dispatch(MouseEvent(button: .none, phase: .moved, x: 2, y: 2))
        if suspends {
            dispatcher.forgetRestingPointer()
        } else {
            // A drag on nothing from the cell it moved to, to two rows below.
            _ = dispatcher.dispatch(MouseEvent(button: .left, phase: .pressed, x: 2, y: 2))
            _ = dispatcher.dispatch(MouseEvent(button: .left, phase: .dragged, x: 2, y: 3))
            _ = dispatcher.dispatch(MouseEvent(button: .left, phase: .dragged, x: 2, y: 4))
            _ = dispatcher.dispatch(MouseEvent(button: .left, phase: .released, x: 2, y: 4))
        }
        #expect(events.isEmpty, "precondition: the pointer rests on nothing: \(events)")
        // A view slid under the cell of the last move.
        frame(viewAt: 2)
        #expect(events.isEmpty, "entered where the pointer no longer is: \(events)")
        frame(viewAt: 4)
        #expect(events == (suspends ? [] : ["entered at 0"]), "where the drag left it: \(events)")
    }

    /// A held help asks whether a pointer could still rest on its view
    /// (`TooltipState.held`), and the question probed the view's top-left
    /// cell alone: a region in front of that one cell that takes the hover
    /// made the whole view unreachable (decisions-HELP A-HELP-1, "Left
    /// open"). An observer in front of it does not take the hover: nested
    /// observers each hear the pointer.
    @Test("A hover observer whose first cell another covers is still reachable on the rest")
    func hoverObserverReachablePastACoveredCell() {
        let dispatcher = MouseEventDispatcher()
        dispatcher.setActiveSupport(.full)
        dispatcher.beginRenderPass()
        let view = dispatcher.register { _ in true }
        dispatcher.noteHoverObserver(view)
        let corner = dispatcher.register { _ in true }
        let observer = dispatcher.register { _ in true }
        dispatcher.noteHoverObserver(observer)
        // Outermost first: the corner's region is in front of the view's.
        dispatcher.setRegions([
            HitTestRegion(offsetX: 0, offsetY: 0, width: 6, height: 2, handlerID: view),
            HitTestRegion(offsetX: 0, offsetY: 0, width: 1, height: 1, handlerID: corner),
        ])
        #expect(dispatcher.reachesHoverObserver(view), "the view's other cells are heard by it")
        // Covered whole by a region that takes the hover, it is not.
        dispatcher.setRegions([
            HitTestRegion(offsetX: 0, offsetY: 0, width: 6, height: 2, handlerID: view),
            HitTestRegion(offsetX: 0, offsetY: 0, width: 6, height: 2, handlerID: corner),
        ])
        #expect(!dispatcher.reachesHoverObserver(view), "nothing of the view is reachable")
        // Covered whole by another observer, it still hears the pointer.
        dispatcher.setRegions([
            HitTestRegion(offsetX: 0, offsetY: 0, width: 6, height: 2, handlerID: view),
            HitTestRegion(offsetX: 0, offsetY: 0, width: 6, height: 2, handlerID: observer),
        ])
        #expect(dispatcher.reachesHoverObserver(view), "an observer in front takes no hover")
    }
}
