//  🖥️ TUI — A Terminal UI framework for Swift
//  SliderTests.swift
//
//  Created by LAYERED.work
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUINumericControls
@testable import TUITestSupport

/// Creates a default render context for testing.
private func testContext(width: Int = 40, height: Int = 24) -> RenderContext {
    makeBareRenderContext(width: width, height: height)
}

@MainActor
@Suite("Slider Tests")
struct SliderTests {

    // MARK: - Basic Rendering

    @Test("Slider renders as single line")
    func rendersSingleLine() {
        var value = 0.5
        let view = Slider(value: Binding(get: { value }, set: { value = $0 }))
        let context = testContext()
        let buffer = renderToBuffer(view, context: context)

        #expect(buffer.height == 1)
    }

    @Test("Slider contains left arrow")
    func containsLeftArrow() {
        var value = 0.5
        let view = Slider(value: Binding(get: { value }, set: { value = $0 }))
        let context = testContext()
        let buffer = renderToBuffer(view, context: context)

        #expect(buffer.lines[0].contains("◀"))
    }

    @Test("Slider contains right arrow")
    func containsRightArrow() {
        var value = 0.5
        let view = Slider(value: Binding(get: { value }, set: { value = $0 }))
        let context = testContext()
        let buffer = renderToBuffer(view, context: context)

        #expect(buffer.lines[0].contains("▶"))
    }

    @Test("Slider shows percentage value")
    func showsPercentageValue() {
        var value = 0.5
        let view = Slider(value: Binding(get: { value }, set: { value = $0 }))
        let context = testContext()
        let buffer = renderToBuffer(view, context: context)

        #expect(buffer.lines[0].contains("50%"))
    }

    @Test("Slider displays accurate percentage for wide finite bounds without span overflow")
    func wideFiniteBoundsPercentage() {
        let wide = -1e308...1e308
        var midValue = 0.0
        let midBuffer = renderToBuffer(
            Slider(value: Binding(get: { midValue }, set: { midValue = $0 }), in: wide),
            context: testContext(width: 40)
        )
        #expect(midBuffer.lines[0].stripped.contains("50%"), "midpoint: \(midBuffer.lines[0].stripped)")

        var maxValue = 1e308
        let maxBuffer = renderToBuffer(
            Slider(value: Binding(get: { maxValue }, set: { maxValue = $0 }), in: wide),
            context: testContext(width: 40)
        )
        #expect(maxBuffer.lines[0].stripped.contains("100%"), "upper bound: \(maxBuffer.lines[0].stripped)")

        var nanValue = Double.nan
        let nanBuffer = renderToBuffer(
            Slider(value: Binding(get: { nanValue }, set: { nanValue = $0 }), in: wide),
            context: testContext(width: 40)
        )
        #expect(nanBuffer.lines[0].stripped.contains("0%"), "NaN: \(nanBuffer.lines[0].stripped)")
    }

    @Test("A narrow frame compresses the track, never the chrome")
    func narrowFrameKeepsChrome() {
        // The slider REQUESTS at least `minTrackWidth` of track via
        // sizeThatFits, but must FIT whatever layout actually grants — an
        // explicit frame narrower than that used to overflow and clip the
        // trailing " ▶" (and overlap whatever view came next).
        var value = 0.5
        let view = Slider(value: Binding(get: { value }, set: { value = $0 }))
            .frame(width: 12)
            .sliderShowsValue(false)
        let buffer = renderToBuffer(view, context: testContext(width: 40))
        let line = buffer.lines[0].stripped

        #expect(line.contains("◀"), "left arrow: \(line)")
        #expect(line.contains("▶"), "right arrow survives a narrow frame: \(line)")
        #expect(line.count <= 12, "renders within the granted width: '\(line)'")
    }

    // MARK: - Track Styles

    @Test("Default knob style shows a rail with a round handle")
    func knobStyleShowsHandle() {
        var value = 0.5
        let view = Slider(value: Binding(get: { value }, set: { value = $0 }))
        let context = testContext()
        let buffer = renderToBuffer(view, context: context)

        let line = buffer.lines[0].stripped
        #expect(line.contains("●"))  // the knob
        #expect(line.contains("━"))  // the filled rail
        #expect(line.contains("─"))  // the empty rail
    }

    @Test("Dot style shows track with dot head")
    func dotStyleShowsDotHead() {
        var value = 0.5
        let view = Slider(value: Binding(get: { value }, set: { value = $0 }))
            .trackStyle(.dot)
        let context = testContext()
        let buffer = renderToBuffer(view, context: context)

        let line = buffer.lines[0].stripped
        #expect(line.contains("●"))
        #expect(line.contains("▬") || line.contains("─"))
    }

    @Test("Shade style shows shade characters")
    func shadeStyleShowsShadeChars() {
        var value = 0.5
        let view = Slider(value: Binding(get: { value }, set: { value = $0 }))
            .trackStyle(.shade)
        let context = testContext()
        let buffer = renderToBuffer(view, context: context)

        let line = buffer.lines[0].stripped
        #expect(line.contains("▓"))
        #expect(line.contains("░"))
    }

    // MARK: - Value Display

    @Test("0% value shows 0%")
    func zeroValueShowsZeroPercent() {
        var value = 0.0
        let view = Slider(value: Binding(get: { value }, set: { value = $0 }))
        let context = testContext()
        let buffer = renderToBuffer(view, context: context)

        #expect(buffer.lines[0].contains("0%"))
    }

    @Test("100% value shows 100%")
    func fullValueShowsHundredPercent() {
        var value = 1.0
        let view = Slider(value: Binding(get: { value }, set: { value = $0 }))
        let context = testContext()
        let buffer = renderToBuffer(view, context: context)

        #expect(buffer.lines[0].contains("100%"))
    }

    @Test("Custom range shows correct percentage")
    func customRangeShowsCorrectPercentage() {
        var value = 50.0
        let view = Slider(value: Binding(get: { value }, set: { value = $0 }), in: 0...100)
        let context = testContext()
        let buffer = renderToBuffer(view, context: context)

        #expect(buffer.lines[0].contains("50%"))
    }

    // MARK: - Track Width

    @Test("Track uses default width without explicit frame")
    func usesDefaultWidth() {
        var value = 0.5
        let view = Slider(value: Binding(get: { value }, set: { value = $0 }))
        let context = testContext()
        let buffer = renderToBuffer(view, context: context)

        // Default track width is 20, plus arrows, spaces, value label
        // Total should be around 30+ characters
        #expect(buffer.width > 25)
    }

    // MARK: - Title Initializer

    @Test("Slider with title compiles and renders")
    func titleInitializerWorks() {
        var value = 0.5
        let view = Slider("Volume", value: Binding(get: { value }, set: { value = $0 }))
        let context = testContext()
        let buffer = renderToBuffer(view, context: context)

        #expect(buffer.height == 1)
        #expect(buffer.lines[0].contains("50%"))
    }

    @Test("Slider clamps percentage when value exceeds upper bound")
    func clampsPercentageAboveUpperBound() {
        var value = 1.5  // Above the default 0...1 range
        let view = Slider(value: Binding(get: { value }, set: { value = $0 }))
        let context = testContext()
        let buffer = renderToBuffer(view, context: context)

        // Should show 100%, not 150%
        #expect(
            buffer.lines[0].contains("100%"),
            "Slider should clamp to 100% when value exceeds upper bound"
        )
        #expect(
            !buffer.lines[0].contains("150%"),
            "Slider should not show 150%"
        )
    }

    @Test("Slider clamps percentage when value is below lower bound")
    func clampsPercentageBelowLowerBound() {
        var value = -0.5  // Below the default 0...1 range
        let view = Slider(value: Binding(get: { value }, set: { value = $0 }))
        let context = testContext()
        let buffer = renderToBuffer(view, context: context)

        // Should show 0%, not -50%
        #expect(
            buffer.lines[0].contains("0%"),
            "Slider should clamp to 0% when value is below lower bound"
        )
    }
}

@MainActor
@Suite("Slider Track Style Tests")
struct SliderTrackStyleTests {

    @Test("trackStyle modifier changes style")
    func trackStyleModifierChangesStyle() {
        var value = 0.5
        let view = Slider(value: Binding(get: { value }, set: { value = $0 }))
            .trackStyle(.bar)
        let context = testContext()
        let buffer = renderToBuffer(view, context: context)

        let line = buffer.lines[0].stripped
        #expect(line.contains("▌") || line.contains("─"))
    }

    @Test("All track styles render without crashing")
    func allStylesRenderWithoutCrashing() {
        let styles: [TrackStyle] = [.block, .blockFine, .shade, .bar, .dot]

        for style in styles {
            var value = 0.5
            let view = Slider(value: Binding(get: { value }, set: { value = $0 }))
                .trackStyle(style)
            let context = testContext()
            let buffer = renderToBuffer(view, context: context)

            #expect(buffer.height == 1, "Style \(style) should render one line")
            #expect(buffer.lines[0].contains("◀"), "Style \(style) should contain left arrow")
            #expect(buffer.lines[0].contains("▶"), "Style \(style) should contain right arrow")
        }
    }

    // MARK: - Scroll wheel

    /// Wheel direction must match every other wheel control (Stepper, Menu,
    /// List, ScrollView): wheel DOWN advances (increases), wheel UP retreats
    /// (decreases). The slider previously had this inverted, so a horizontal
    /// slider adjusted the opposite way from the wheel everywhere else.
    /// The persisted-handler stale-field class (StepperHandler had the same
    /// bug and the same fix): `bounds`/`step` were set only at handler
    /// creation, so after the app widened the range and set a value beyond the
    /// OLD maximum, it was brought back inside a range the view no longer
    /// declares.
    @Test("A runtime range change is honoured — no stale clamp of the app's value")
    func dynamicRangeIsResynced() {
        var value = 0.5
        let binding = Binding(get: { value }, set: { value = $0 })
        let context = makeRenderContext(width: 40, height: 1)

        // First render creates the handler against 0...1.
        _ = renderToBuffer(Slider(value: binding, in: 0...1, step: 0.1), context: context)

        // A mode switch widens the range and moves the value beyond the old max.
        value = 200
        _ = renderToBuffer(Slider(value: binding, in: 0...255, step: 5), context: context)
        #expect(
            value == 200,
            "the stale range snapped it to \(value)")
    }

    @Test("Scroll wheel down increases the value, up decreases it")
    func wheelDirectionMatchesEverythingElse() {
        var value = 0.5
        let binding = Binding(get: { value }, set: { value = $0 })
        let context = makeRenderContext(width: 40, height: 1)
        let dispatcher = context.environment.mouseEventDispatcher!
        dispatcher.setActiveSupport(.standard)

        let buffer = renderToBuffer(Slider(value: binding, in: 0...1, step: 0.1), context: context)
        dispatcher.setRegions(buffer.hitTestRegions)
        guard let region = buffer.hitTestRegions.max(by: { $0.width < $1.width }) else {
            Issue.record("expected a slider hit-test region"); return
        }
        let x = region.offsetX + region.width / 2
        let y = region.offsetY

        _ = dispatcher.dispatch(MouseEvent(button: .scrollDown, phase: .scrolled, x: x, y: y))
        #expect(value > 0.5, "wheel down should increase the value, got \(value)")

        value = 0.5
        _ = dispatcher.dispatch(MouseEvent(button: .scrollUp, phase: .scrolled, x: x, y: y))
        #expect(value < 0.5, "wheel up should decrease the value, got \(value)")
    }

    @Test("Pressing and dragging the track writes under a continuous transaction")
    func trackDragIsContinuous() {
        var continuous: [Bool] = []
        let binding = Binding<Double>(
            get: { 0.5 }, set: { _ in continuous.append(Transaction.ambient?.isContinuous ?? false) })
        let context = makeRenderContext(width: 40, height: 1)
        let dispatcher = context.environment.mouseEventDispatcher!
        dispatcher.setActiveSupport(.standard)
        let buffer = renderToBuffer(Slider(value: binding, in: 0...1), context: context)
        dispatcher.setRegions(buffer.hitTestRegions)
        guard let region = buffer.hitTestRegions.max(by: { $0.width < $1.width }) else {
            Issue.record("expected a slider hit-test region"); return
        }
        // The track starts after the two cells of "◀ ".
        let x = region.offsetX + 4
        _ = dispatcher.dispatch(MouseEvent(button: .left, phase: .pressed, x: x, y: region.offsetY))
        _ = dispatcher.dispatch(MouseEvent(button: .left, phase: .dragged, x: x + 2, y: region.offsetY))
        _ = dispatcher.dispatch(MouseEvent(button: .left, phase: .released, x: x + 2, y: region.offsetY))
        #expect(continuous == [true, true])
    }
}

/// The slider's three click zones. The arrows are GLYPHS, one cell each — not
/// the half-planes either side of the track, which is what the handler used to
/// test: everything from the track's right edge onwards (the two spaces and all
/// four cells of the `"42%"` read-out) counted as a press on `▶`, so clicking
/// the read-out to focus the control incremented the value and holding there
/// auto-repeated it.
@MainActor
@Suite("Slider arrow click zones", .serialized)
struct SliderArrowZoneTests {

    /// Waits for `AutoRepeatTimer`'s task to fire its immediate action —
    /// without it the assertions pass vacuously, because nothing has run yet —
    /// by waiting for the value to move, where it should.
    private static func settle(until moved: @MainActor () -> Bool) async {
        await TUITestSupport.settle(until: moved)
    }

    /// Gives that action its chance to run where it should NOT move the value:
    /// a budget, which can only weaken an assertion that nothing happened.
    private static func settle() async {
        await yieldToSpawnedWork()
    }

    /// Chrome is a constant 9 columns with the value shown at `.regular`
    /// (`"◀ "`, `" ▶ "`, and the 4-cell value field), so the geometry is
    /// derivable from the buffer width alone — see
    /// `_SliderCore.chromeWidth(showsValue:gap:)`.
    private static let chromeWidth = 9

    @Test("Only the ▶ cell is the right arrow — the value read-out is not")
    func valueReadOutIsNotTheRightArrow() async {
        var value = 42.0
        let binding = Binding(get: { value }, set: { value = $0 })
        let context = makeRenderContext(width: 30, height: 1)
        let dispatcher = context.environment.mouseEventDispatcher!
        dispatcher.setActiveSupport(.full)

        let buffer = renderToBuffer(
            Slider(value: binding, in: 0...100, step: 1), context: context)
        dispatcher.setRegions(buffer.hitTestRegions)

        let trackRight = 2 + (buffer.width - Self.chromeWidth)
        let arrow = trackRight + 1

        for x in trackRight..<buffer.width where x != arrow {
            value = 42
            let claimed = dispatcher.dispatch(
                MouseEvent(button: .left, phase: .pressed, x: x, y: 0))
            _ = dispatcher.dispatch(MouseEvent(button: .left, phase: .released, x: x, y: 0))
            await Self.settle()
            #expect(claimed, "x=\(x) is the slider's own row, so the press is claimed")
            #expect(value == 42, "x=\(x) is chrome or read-out, not ▶ — value moved to \(value)")
        }

        value = 42
        _ = dispatcher.dispatch(MouseEvent(button: .left, phase: .pressed, x: arrow, y: 0))
        await Self.settle(until: { value != 42 })
        _ = dispatcher.dispatch(MouseEvent(button: .left, phase: .released, x: arrow, y: 0))
        #expect(value == 43, "the ▶ cell itself still increments, got \(value)")
    }

    @Test("A drag from the track reaches either end however far it goes, and one from an arrow or the read-out moves nothing")
    func dragsPastTheTrack() async {
        var value = 50.0
        let binding = Binding(get: { value }, set: { value = $0 })
        let context = makeRenderContext(width: 30, height: 1)
        let dispatcher = context.environment.mouseEventDispatcher!
        dispatcher.setActiveSupport(.full)
        let buffer = renderToBuffer(Slider(value: binding, in: 0...100, step: 1), context: context)
        dispatcher.setRegions(buffer.hitTestRegions)
        let trackRight = 2 + (buffer.width - Self.chromeWidth)
        func send(_ phase: MousePhase, _ x: Int) {
            _ = dispatcher.dispatch(MouseEvent(button: .left, phase: phase, x: x, y: 0))
        }
        for (near, far, end) in [(trackRight - 4, buffer.width + 10, 100.0), (6, -10, 0)] {
            send(.pressed, 10)
            send(.dragged, near)
            send(.dragged, far)
            #expect(value == end, "dragged to \(far)")
            send(.dragged, trackRight + 1)
            #expect(value == 100, "over the arrow it is past the end")
            send(.released, far)
        }
        // The read-out, then an arrow, whose own step is all it does.
        value = 40
        send(.pressed, buffer.width - 1)
        send(.dragged, 5)
        send(.released, 5)
        #expect(value == 40)
        send(.pressed, trackRight + 1)
        await Self.settle(until: { value != 40 })
        send(.dragged, trackRight - 1)
        send(.released, trackRight - 1)
        #expect(value == 41)
    }

    @Test("At a control size with no gap the track starts at the cell after ◀, and its ▶ zone moves with it")
    func zonesFollowTheGap() async {
        var value = 50.0
        let binding = Binding(get: { value }, set: { value = $0 })
        for (size, gap) in [(ControlSize.small, 0), (.extraLarge, 2)] {
            let context = makeRenderContext(width: 30, height: 1)
            let dispatcher = context.environment.mouseEventDispatcher!
            dispatcher.setActiveSupport(.full)
            let buffer = renderToBuffer(
                Slider(value: binding, in: 0...100, step: 1).controlSize(size), context: context)
            dispatcher.setRegions(buffer.hitTestRegions)
            // The track's first cell is the lowest value.
            value = 50
            _ = dispatcher.dispatch(MouseEvent(button: .left, phase: .pressed, x: 1 + gap, y: 0))
            _ = dispatcher.dispatch(MouseEvent(button: .left, phase: .released, x: 1 + gap, y: 0))
            #expect(value == 0, "\(size): the track's first cell set \(value)")
            // ▶ is past the track and the gap after it.
            let arrow = 1 + gap + (buffer.width - (2 + 2 * gap + 5)) + gap
            value = 50
            _ = dispatcher.dispatch(MouseEvent(button: .left, phase: .pressed, x: arrow, y: 0))
            await Self.settle(until: { value != 50 })
            _ = dispatcher.dispatch(MouseEvent(button: .left, phase: .released, x: arrow, y: 0))
            #expect(value == 51, "\(size): ▶ at \(arrow) set \(value)")
        }
    }

    @Test("A coarse track's ▶ click zone is on the ▶ it drew")
    func coarseTrackRightArrowZone() async {
        // A multi-cell fill quantises the track: `TrackRenderer` shrinks it to a
        // whole number of glyphs, so the drawn track is up to `quantum - 1`
        // cells shorter than the width it was handed and the ▶ moves left with
        // it. A click zone placed from the REQUESTED width lands on the blank
        // beside the arrow instead — the arrow reads as inert, and the gap
        // increments.
        var value = 42.0
        let binding = Binding(get: { value }, set: { value = $0 })
        let context = makeRenderContext(width: 30, height: 1)
        let dispatcher = context.environment.mouseEventDispatcher!
        dispatcher.setActiveSupport(.full)

        let slider = Slider(value: binding, in: 0...100, step: 1)
            .trackStyle(.custom(TrackConfiguration(fill: "😃", background: .glyph("·"))))
        let buffer = renderToBuffer(slider, context: context)
        dispatcher.setRegions(buffer.hitTestRegions)

        // Read the arrow's column off what was painted, not off arithmetic —
        // the arithmetic is the thing under test. In CELLS, not characters: the
        // track is made of a two-cell glyph, so a character offset would be the
        // very mistake this is here to catch.
        let painted = buffer.lines[0].stripped
        let mark = painted.lastIndex(of: Character(TerminalSymbols.rightArrow))!
        let arrow = String(painted[painted.startIndex..<mark]).strippedLength

        _ = dispatcher.dispatch(MouseEvent(button: .left, phase: .pressed, x: arrow, y: 0))
        await Self.settle(until: { value != 42 })
        _ = dispatcher.dispatch(MouseEvent(button: .left, phase: .released, x: arrow, y: 0))
        #expect(value == 43, "the drawn ▶ did not increment, got \(value)")

        value = 42
        _ = dispatcher.dispatch(MouseEvent(button: .left, phase: .pressed, x: arrow + 1, y: 0))
        await Self.settle()
        _ = dispatcher.dispatch(MouseEvent(button: .left, phase: .released, x: arrow + 1, y: 0))
        #expect(value == 42, "the blank beside ▶ incremented, got \(value)")
    }

    @Test("Only the ◀ cell is the left arrow — the space beside it is not")
    func spaceBesideLeftArrowIsNotTheArrow() async {
        var value = 42.0
        let binding = Binding(get: { value }, set: { value = $0 })
        let context = makeRenderContext(width: 30, height: 1)
        let dispatcher = context.environment.mouseEventDispatcher!
        dispatcher.setActiveSupport(.full)

        let buffer = renderToBuffer(
            Slider(value: binding, in: 0...100, step: 1), context: context)
        dispatcher.setRegions(buffer.hitTestRegions)

        // x == 1 is the space between `◀` and the track's first column.
        _ = dispatcher.dispatch(MouseEvent(button: .left, phase: .pressed, x: 1, y: 0))
        _ = dispatcher.dispatch(MouseEvent(button: .left, phase: .released, x: 1, y: 0))
        await Self.settle()
        #expect(value == 42, "x=1 is the gap, not ◀ — value moved to \(value)")

        value = 42
        _ = dispatcher.dispatch(MouseEvent(button: .left, phase: .pressed, x: 0, y: 0))
        await Self.settle(until: { value != 42 })
        _ = dispatcher.dispatch(MouseEvent(button: .left, phase: .released, x: 0, y: 0))
        #expect(value == 41, "the ◀ cell itself still decrements, got \(value)")
    }

    // MARK: - Value Labels

    @Test("The minimum and maximum value labels sit either side of the slider")
    func valueLabels() {
        let slider = Slider(value: .constant(0.5)) {
            Text("Vol")
        } minimumValueLabel: {
            Text("lo")
        } maximumValueLabel: {
            Text("hi")
        }
        let line = renderToBuffer(slider, context: testContext()).lines[0].stripped
            .replacingOccurrences(of: #" +$"#, with: "", options: .regularExpression)
        #expect(line.hasPrefix("Vol lo ◀"), "\(line)")
        #expect(line.hasSuffix("50%  hi"), "the read-out pads to four cells, then a cell's gap: \(line)")
    }

    @Test("The step form steps by its step")
    func valueLabelsWithStep() {
        var value = 4.0
        let slider = Slider(value: Binding(get: { value }, set: { value = $0 }), in: 0...10, step: 2) {
            Text("Vol")
        } minimumValueLabel: {
            Text("0")
        } maximumValueLabel: {
            Text("10")
        }
        #expect(slider.step == 2)
        #expect(Slider(value: .constant(4.0), in: 0...10) {
            Text("Vol")
        } minimumValueLabel: {
            Text("0")
        } maximumValueLabel: {
            Text("10")
        }.step == nil, "without one, a continuous slider, as the other initialisers make")
    }
}
