//  🖥️ TUI — A Terminal UI framework for Swift
//  OpacityModifier.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIStyling
import TUIView

// MARK: - opacity

extension View {
    /// Sets the transparency of this view. Matches SwiftUI's `opacity(_:)`.
    ///
    /// A terminal cell is opaque — it holds one character in one foreground
    /// colour on one background colour, and there is no alpha channel to write.
    /// So this is real compositing done with the two things a cell does have:
    /// the subtree renders to its own layer, and where that layer is drawn onto
    /// what is behind it, each cell is resolved against the cell beneath.
    ///
    /// ```swift
    /// Text("Not yet available")
    ///     .opacity(0.4)
    /// ```
    ///
    /// The blend preserves hue: a red heading at `0.5` stays recognisably red,
    /// halfway to what it sits on, rather than flattening to grey. Text with no
    /// colour of its own blends from the palette's foreground, so a whole
    /// subtree fades evenly whether or not its parts were styled. Nesting
    /// multiplies, as in SwiftUI: `0.5` inside `0.5` shows at `0.25`.
    ///
    /// > Important: Colours compose exactly; **characters cannot**. Two
    ///   characters cannot share one cell at half strength each, so where a
    ///   character behind this view contests the same cell, alpha becomes a
    ///   decision rather than a mix: **at or above `0.5` this view's character
    ///   is drawn, and below it the character behind shows instead** — colours
    ///   keep blending at every alpha; only the choice of character snaps.
    ///   Text over different text therefore swaps characters at the midpoint
    ///   rather than dissolving through it — there is no way around that in a
    ///   cell grid — though where the characters MATCH there is no contest and
    ///   the cell cross-fades exactly, so a colour change on unchanged text
    ///   never snaps.
    ///   Over anything blank there is no contest and nothing snaps: this
    ///   view's characters simply fade all the way out, and `opacity(0)`
    ///   genuinely reveals what is behind, rather than painting an
    ///   invisible-coloured rectangle over it.
    ///
    /// > Note: A space is not a character for this purpose. A faded view's
    ///   blank cells composite their background and let what is behind them
    ///   show through, so fading a `VStack` does not blank the rectangle it
    ///   occupies. And what is behind keeps its own foreground colour: a
    ///   translucent pane over text tints the surface under the text, not the
    ///   text.
    ///
    /// Changed inside ``withAnimation(_:_:)``, it fades rather than jumps —
    /// this view is ``Animatable``, and opacity is what it interpolates:
    ///
    /// ```swift
    /// Text("Saved")
    ///     .opacity(hasSaved ? 1 : 0)
    ///     .animation(.easeInOut(duration: 0.4), value: hasSaved)
    /// ```
    ///
    /// > Note: `1` is fully opaque rather than a no-op. A cell that names no
    ///   background of its own has none to paint with, so what is behind it
    ///   shows through at every value including `1` — which is what makes the
    ///   top of the range continuous with the rest of it, and is the same thing
    ///   ``View/background(_:)-(S)`` does one level down. What an opaque layer does
    ///   win outright is the character: a blank cell *with* a background hides
    ///   what is behind it, where a translucent one would have tinted it.
    ///
    /// Below `1/48` the view takes no clicks, as SwiftUI's takes none: a
    /// button at `.opacity(0)`, or under an ancestor's, is not clicked, as
    /// under ``View/allowsHitTesting(_:)`` with `false`, and one at `0.05` is.
    /// Each `.opacity(_:)` is asked on its own, as in SwiftUI, so
    /// `.opacity(0.1).opacity(0.1)`, `0.01` in all, still takes them. It
    /// keeps its place in the focus ring, as SwiftUI's does: Tab still stops
    /// on a text field at opacity 0.
    ///
    /// - Parameter opacity: `0` (invisible) through `1` (fully opaque).
    /// - Returns: A view composited at that opacity over whatever it is drawn on.
    nonisolated public func opacity(_ opacity: Double) -> some View {
        _OpacityView(content: self, opacity: opacity)
    }
}

/// Marks everything `content` draws as translucent, for the compositor to
/// resolve against what is behind it. See ``FrameBuffer/resolvingOpacity(over:at:surface:palette:)``.
nonisolated package struct _OpacityView<Content: View>: View {
    let content: Content
    var opacity: Double

    @MainActor package var body: Never {
        fatalError("_OpacityView renders via Renderable")
    }
}

extension _OpacityView: Animatable {
    /// Opacity is the one continuous thing about this view, so a change to it
    /// inside ``withAnimation(_:_:)`` is a fade rather than a jump.
    ///
    /// A `var` rather than a `let` above only so this setter has somewhere to
    /// write; nothing else mutates it.
    package var animatableData: Double {
        get { opacity }
        set { opacity = newValue }
    }
}

extension _OpacityView {
    // Hunt H-68b, measured: `Tools/SwiftUIProbes/A control at opacity zero (H-68b)/faded.out`.
    /// The opacity below which this view's subtree takes no clicks: SwiftUI
    /// takes none under an `.opacity(_:)` of `0.0208` or less and takes it
    /// from `0.0209` up, each modifier asked on its own value, not on the
    /// product of the fades it is under (measured). `1/48` lies between the
    /// two.
    static var leastHitTestedOpacity: Double { 1.0 / 48 }
}

@MainActor extension _OpacityView: Renderable {
    package func renderToBuffer(context: RenderContext) -> FrameBuffer {
        // Glass faded here joins no shape in a glass container: a joined shape
        // has one surface, and the container draws what lies between its
        // members, which would not fade with this view.
        var contentContext = context
        if opacity < 1 { contentContext.environment.leaveGlassEffectContainer() }
        var buffer = TUIView.renderToBuffer(content, context: contentContext)
        // `isEmpty` asks about the LINES, and a subtree can draw nothing in
        // flow while drawing plenty in an overlay: `.offset` and `.position`
        // return a placeholder of zero-width lines and put the content in a
        // layer. Short-circuiting on that made `Text("x").offset(x: 2)
        // .opacity(0.5)` a complete no-op — the fade never ran at all.
        guard !buffer.isEmpty || !buffer.overlays.isEmpty else { return buffer }

        // A repeating fade is stamped as the WHOLE cycle rather than as this
        // frame's value, so the compositor can colour every phase once and hand
        // the run loop the lot. Otherwise a fade that never ends costs a render
        // pass for as long as the view is on screen.
        let repeating = cycling(context)
        // In this order, the constant FIRST: `max(0, .nan)` is 0, where
        // `max(.nan, 0)` is NaN. `.opacity(done / total)` with both zero was
        // drawn whole over the bare page and not at all over a sibling; it is
        // invisible everywhere now, before `fading` multiplies it into every
        // region inside (hunt 11-20, BLEND-14).
        let factor = min(1, max(0, repeating?.current ?? opacity))
        // Too faint to be hit, so none of it takes a click, as in SwiftUI
        // (``leastHitTestedOpacity``). Not on a repeating fade: its buffer is
        // served for every phase of the cycle, and a fade that only passes
        // through zero would lose its clicks at the phases it is opaque.
        if repeating == nil, factor < Self.leastHitTestedOpacity { buffer.removeSubtreeHitTargets() }
        // Fully opaque is NOT the identity, and short-circuiting it here as
        // though it were put a discontinuity at exactly one point of the range.
        //
        // The composite's rule for a cell that names no background of its own
        // is that what is behind it shows: the blend keeps the destination's
        // background at EVERY alpha, because a colour that is not there cannot
        // be blended. So `Text` over a coloured block reads as text ON the
        // block for every value up to but not including 1 — and at 1, with no
        // region marked, the plain composite replaced those cells outright and
        // the block's colour under the letters was gone. Reported as "slide the
        // opacity up and the text suddenly gets a black background at 100%",
        // and as a one-frame flicker per cycle in a fade that breathes up to 1
        // and back.
        //
        // The cost of no longer skipping is paid where it is real rather than
        // here: `resolvingOpacity` drops a fully-opaque region when there is
        // nothing behind it to inherit, which is the case at a root and is what
        // the overwhelming majority of `.opacity(1)` subtrees are drawn over.

        buffer.opacityRegions = OpacityFading.fading(
            buffer.opacityRegions, by: factor, cycle: repeating?.cycle,
            wholeOf: buffer, appendingRectangle: !buffer.isEmpty)
        // A layer is its own picture at its own place, so it gets the cycle
        // too: the compositor bakes its phases where the layer lands.
        buffer.overlays = OpacityFading.fadingOverlays(
            buffer.overlays, by: factor, cycle: repeating?.cycle)
        return buffer
    }

    /// The repeating fade this view is on, if it is on one — the values it
    /// passes through, and the one this frame is drawn at.
    ///
    /// Declining leaves the ordinary path, which renders per frame. That is
    /// correct, just not cheap, and is what a cycle too long to hold as frames
    /// falls back to.
    private func cycling(_ context: RenderContext) -> (cycle: OpacityCycle, current: Double)? {
        guard !context.isMeasuring, let storage = context.stateStorage else { return nil }
        let key = AnimationStore.Key(
            identity: context.identity, owner: ObjectIdentifier(Self.self))
        guard
            let cycle: AnimationCycle<Double> = storage.animations.cycle(
                for: key,
                nowNanos: context.environment.frameNowNanos,
                step: context.environment.animationStep)
        else { return nil }
        // Told now rather than after the bake: the bake happens at the
        // compositor, frames later in the same pass and out of this view's
        // reach, and a cycle still marked "needs rendering" wakes the loop
        // every tick regardless of what the compositor went on to produce.
        //
        // The compositor may still build no run for it
        // (`OpacityResolution.cyclingRuns`: a row the fade covers no cell of,
        // or a fade merged with others past the frame budget, which holds
        // while the innermost one animates), in which case the fade freezes at
        // the value drawn. That is the one thing this ordering costs.
        storage.animations.noteServedByRuns(key)
        return (OpacityCycle(phases: cycle.values, clock: .content), cycle.current)
    }
}

/// Rewrites every colour a rendered line names, leaving everything else — bold,
/// dim, underline, inverse, cursor moves — exactly as it was.
///
/// The one place that knows how an SGR sequence carries a colour: the basic
/// 30–37 / 90–97 forms and their background twins, the extended `38;5;n` and
/// `38;2;r;g;b`, and the "default" 39 / 49 (which are the palette's own colours
/// here, so they transform rather than snapping back to full strength).
///
/// Everything that changes how a subtree *looks* without changing what it draws
/// goes through here — opacity, brightness, contrast, saturation, greyscale,
/// inversion, hue rotation, transitions' fades. Each is a function from colour
/// to colour; none of them has to learn ANSI.
package enum SGRColorRewrite {
    /// `line` with `transform` applied to every colour it names.
    ///
    /// - Parameters:
    ///   - line: A rendered line, escapes and all.
    ///   - defaultForeground: What `39` (default foreground) means here.
    ///   - defaultBackground: What `49` (default background) means here.
    ///   - transform: The colour effect. Called with resolved colours only.
    package static func rewriting(
        _ line: String, defaultForeground: Color, defaultBackground: Color,
        transform: (Color) -> Color
    ) -> String {
        var result = ""
        result.reserveCapacity(line.utf8.count)
        line.forEachANSISegment { segment in
            switch segment {
            case .visible(let character):
                result.append(character)
            case .ansi(let sequence, _):
                result += Self.rewritingSGR(
                    sequence, defaultForeground: defaultForeground,
                    defaultBackground: defaultBackground, transform: transform)
            }
            return true
        }
        return result
    }

    /// One escape sequence, transformed if it is an SGR that names a colour.
    ///
    /// `emitted` hears each colour the RESULT sets, in order: a transformed
    /// colour, a colon-form colour passed through as it was written, and
    /// `.reset` for SGR 0. What a later glyph is drawn in is that, not what
    /// the original sequence named.
    ///
    /// `keepsUnderline` passes an underline colour (`58`) through as written:
    /// on a row of picture cells (Kitty's Unicode placeholders) it is no colour
    /// but the picture's placement id, which a changed value points at no
    /// placement (`KittyGraphics.placeholderRows(id:columns:rows:placement:)`).
    package static func rewritingSGR(
        _ sequence: String, defaultForeground: Color, defaultBackground: Color, keepsUnderline: Bool = false,
        transform: (Color) -> Color, emitted: (ColorSlot, Color?) -> Void = { _, _ in }
    ) -> String {
        // Only SGR (`ESC [ … m`) carries colour; anything else passes through
        // untouched rather than being guessed at.
        unsafe sequence.withUTF8Buffer { bytes in
            guard bytes.count >= 3, unsafe bytes[0] == 0x1B, unsafe bytes[1] == 0x5B,
                unsafe bytes[bytes.count - 1] == 0x6D
            else { return sequence }
            let parameters = unsafe UnsafeBufferPointer(rebasing: bytes[2..<(bytes.count - 1)])
            var rewritten: [String] = []
            unsafe SGRState.forEachParameter(in: parameters) { parameter, range in
                func rawSlice() -> String {
                    unsafe String.utf8Decoded(UnsafeBufferPointer(rebasing: parameters[range]))
                }
                switch parameter {
                case .colour(58, _, _) where keepsUnderline:
                    // A picture's placement id, not a colour (see `keepsUnderline`).
                    rewritten.append(rawSlice())
                case .colour(let slot, let colour?, _):
                    let colorSlot: ColorSlot = slot == 38 ? .foreground : (slot == 48 ? .background : .underline)
                    let decoded: Color
                    switch colour {
                    case .indexed(let index):
                        decoded = .palette256(index)
                    case .rgb(let red, let green, let blue):
                        decoded = .rgb(red, green, blue)
                    case .named:
                        rewritten.append(rawSlice())
                        return true
                    }
                    let faded = transform(decoded)
                    emitted(colorSlot, faded)
                    rewritten += Self.codes(colorSlot, faded)
                case .colour(_, nil, _):
                    rewritten.append(rawSlice())
                case .code(let code) where (30...37).contains(code) || (90...97).contains(code)
                    || (40...47).contains(code) || (100...107).contains(code):
                    rewritten += Self.rewrittenBasic(code, transform: transform, emitted: emitted)
                case .code(39):
                    // "Default foreground" — which IS the palette foreground
                    // here, so it transforms rather than snapping back to full
                    // strength.
                    let faded = transform(defaultForeground)
                    emitted(.foreground, faded)
                    rewritten += faded.foregroundCodes()
                case .code(49):
                    let faded = transform(defaultBackground)
                    emitted(.background, faded)
                    rewritten += faded.backgroundCodes()
                case .code(0):
                    emitted(.reset, nil)
                    rewritten.append(rawSlice())
                case .code, .text:
                    rewritten.append(rawSlice())
                }
                return true
            }
            return "\u{1B}[" + rewritten.joined(separator: ";") + "m"
        }
    }

    /// `color` as the parameters that set `slot` to it, at the depth in force.
    private static func codes(_ slot: ColorSlot, _ color: Color) -> [String] {
        switch slot {
        case .foreground: color.foregroundCodes()
        case .background: color.backgroundCodes()
        case .underline: underlineCodes(color)
        case .reset: ["0"]
        }
    }

    /// `color` as an underline colour's parameters at the depth in force: none
    /// at `.noColor`, where nothing has a colour, and `59` — the underline's
    /// default, the text's colour — for the terminal's foreground, which `58`
    /// has no spelling for (`.named(39)` spelled as an index is 9, bright red).
    private static func underlineCodes(_ color: Color) -> [String] {
        guard ColorDepth.current != .noColor else { return [] }
        let sgr = color.sgrForeground(depth: .current)
        if case .named(39) = sgr { return ["59"] }
        var parameter = ""
        sgr.appendUnderlineColour(to: &parameter)
        return [parameter]
    }

    /// Which colour an SGR parameter set, for ``readingColors(_:_:)`` and for
    /// what ``rewritingSGR(_:defaultForeground:defaultBackground:transform:emitted:)``
    /// emits.
    package enum ColorSlot {
        case foreground
        case background
        case underline
        /// SGR 0 — both colours back to the terminal's default at once.
        case reset
    }

    /// ``readingColors(_:_:)`` of a sequence's bytes.
    static func readingColors(
        utf8 sequence: UnsafeBufferPointer<UInt8>, _ report: (ColorSlot, Color?) -> Void
    ) {
        _ = unsafe readingNumericColors(utf8: sequence, report)
    }

    /// Reports every colour `sequence` names, in order, WITHOUT rewriting it.
    ///
    /// `nil` in the callback means the terminal's default, which is what 39 and
    /// 49 select; the caller decides what that means for it.
    static func readingColors(_ sequence: String, _ report: (ColorSlot, Color?) -> Void) {
        _ = readingNumericColors(sequence, report)
    }

    /// The terminal slot a basic colour code names, from the code's last digit
    /// (`base`, 0–7, in SGR order, which is also slot order) and whether it is
    /// one of the bright codes (90–97 / 100–107), or `nil` for a digit that
    /// names no slot.
    static func basicColor(base: Int, isBright: Bool) -> Color? {
        guard let slot = UInt8(exactly: base).flatMap(ANSIColor.init(rawValue:)), !slot.isBright else {
            return nil
        }
        return .ansi(isBright ? slot.brightTwin : slot)
    }

    /// A basic (30–37 / 90–97) or background (40–47 / 100–107) colour code,
    /// transformed. The code is read back as its slot, `.ansi(_:)`, which has no
    /// fixed RGB: the terminal's palette decides. So `transform` sees what every
    /// rule sees for a slot: the colour the terminal reported for it, or no RGB
    /// until it has, where a fade snaps to its heavier end (a cut at ½) and a
    /// colour effect leaves the slot as it is. The faded colour is reported to
    /// `emitted`, so a fade over the terminal's unreported page can drop a glyph
    /// that snapped to it (`OpacityFade`).
    private static func rewrittenBasic(
        _ parameter: Int, transform: (Color) -> Color, emitted: (ColorSlot, Color?) -> Void
    ) -> [String] {
        let isBackground = (40...47).contains(parameter) || (100...107).contains(parameter)
        let isBright = parameter >= 90
        let base = parameter - (isBright ? (isBackground ? 100 : 90) : (isBackground ? 40 : 30))
        guard let color = Self.basicColor(base: base, isBright: isBright) else { return ["\(parameter)"] }
        let faded = transform(color)
        emitted(isBackground ? .background : .foreground, faded)
        return isBackground
            ? faded.backgroundCodes()
            : faded.foregroundCodes()
    }
}

@MainActor extension _OpacityView: Layoutable {
    /// Fading rewrites colours in place: same characters, same cells, same
    /// size. An invisible view still occupies its space, as in SwiftUI.
    package func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: context)
    }
}

// MARK: - Seeing Through the Wrapper

/// - Note: Distributing the fade rather than compositing the pair as one layer
///   is what SwiftUI does even where the two differ. Measured with
///   `ImageRenderer` on two FULLY overlapping members — `ZStack { Color.black;
///   Group { Color.green; Color.red }.opacity(0.5) }` and the same with the
///   opacity written on each member — both give rgb(156,99,53) at the centre
///   pixel, against rgb(255,84,62) with no opacity at all.
@MainActor extension _OpacityView: ContentRewrapping {
    /// Its content's geometry is its own — it fades the cells its content drew, where they are — so a guide
    /// inside it passes unmoved (``SingleContentWrapper/_keepsContentGeometry``).
    package static var _keepsContentGeometry: Bool { true }

    package var wrappedContent: Content { content }

    /// Its content is laid out in its own context (``SingleContentWrapper/wrappedContentContext(_:)``).
    package func wrappedContentContext(_ context: RenderContext) -> RenderContext? { context }

    package func rewrapping<V: View>(_ view: V) -> any View {
        _OpacityView<V>(content: view, opacity: opacity)
    }
}

/// Body deliberately empty: `ChildViewProvider` has the whole implementation
/// for a ``SingleContentWrapper``.
@MainActor extension _OpacityView: ChildViewProvider where Content: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``SingleContentWrapper``.
@MainActor extension _OpacityView: GridRowProviding where Content: GridRowProviding {}
