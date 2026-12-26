//  🖥️ TUI — A Terminal UI framework for Swift
//  _ButtonStyleBody+ViewLabel.swift
//
//  How the built-in button styles draw a `@ViewBuilder` label.
//
//  Created by LAYERED.work
//  License: MIT

import TUICore
import TUIView

extension _ButtonStyleBody {
    /// What a `@ViewBuilder` label is drawn in: the palette and the surface
    /// under the button, and the two colours the style resolves for it.
    struct ViewLabelInk {
        let palette: any Palette
        /// What the ink lands on, which is not the page wherever a container
        /// painted one.
        let surface: Color
        /// The label's colour.
        let label: Color
        /// The standard variant's face. The plain variant draws none.
        let face: Color
        /// Whether ``label`` is the app's own colour (a cascade's), drawn as
        /// stated rather than breathed.
        let authored: Bool
    }

    /// The colours a `@ViewBuilder` label is drawn in under `context`, by the
    /// string path's rules.
    func viewLabelInk(context: RenderContext) -> ViewLabelInk {
        let palette = context.environment.palette
        // …as in the string path: what the ink lands on, not the page.
        let surface = context.environment.enclosingSurface
        let isDisabled = !configuration.isEnabled
        // Both, for the reason given in the string path above.
        let isHovered = configuration.isHovered

        let cascadeForeground = statedForeground(
            context.environment.styleCascade.resolve(for: cascadeScopes), in: context.environment)

        // Computed up front so the standard path can floor its default label
        // colour against the face it sits on; the plain path ignores it.
        let prominent = prominentFill(base: styleForeground, palette: palette, surface: surface)
        let buttonBg = face(prominent: prominent, palette: palette, surface: surface)

        // Same rules as the string path: cascade wins untouched; framework
        // colours are floored against the face (see makeStandardBody).
        let labelFg: Color
        if isDisabled {
            // See makeStandardBody. Floored only for the STANDARD variant: a
            // plain button has no face, so its label sits on the page
            // background and flooring it against `buttonBg` — a fill that is
            // never drawn — would brighten it against nothing.
            let faded = palette.foregroundTertiary
                .opacity(ViewConstants.disabledForeground, over: palette.background)
            labelFg = appearance.isPlain
                ? faded
                : faded.ensuringRenderedContrast(
                    atLeast: ViewConstants.disabledLabelContrastFloor, against: buttonBg)
        } else if appearance.isPlain {
            // Ahead of the cascade branch, not after it: a plain button's only
            // affordance IS the colour of its label — no caps, no fill, it
            // draws straight onto the page — so the pointer has to be able to
            // lift whatever colour is in force, the app's included. The lift
            // keeps the hue, so the label still reads as itself.
            let resting =
                cascadeForeground?.resolve(with: palette)
                ?? styleForeground?.resolve(with: palette) ?? palette.foregroundSecondary
            labelFg = isHovered ? palette.hoveredForeground(resting) : resting
        } else if let cascadeForeground {
            // On a face that cannot be measured the hover has no fill to show, so the
            // label lifts instead, the app's colour too: it is then the only thing that
            // can answer the pointer, as on a plain button (Opacity as composition §82).
            let ink = cascadeForeground.resolve(with: palette)
            labelFg = isHovered ? hoverLift(ink, palette: palette) : ink
        } else if let prominent, !appearance.edges.isOutline {
            labelFg = prominent.label
        } else {
            let ink = (styleForeground?.resolve(with: palette) ?? palette.foregroundSecondary)
                .ensuringRenderedContrast(atLeast: ViewConstants.labelContrastFloor, against: buttonBg)
            labelFg = isHovered ? hoverLift(ink, palette: palette) : ink
        }
        return ViewLabelInk(
            palette: palette, surface: surface, label: labelFg, face: buttonBg, authored: cascadeForeground != nil)
    }

    /// Renders a `@ViewBuilder` button label (``ButtonStyleConfiguration/labelView``)
    /// by composing TUI views, so the label's own styling and structure are
    /// preserved. A plain `Text` label still picks up the style's tint because it
    /// is rendered under a `.foregroundStyle(_:)` the explicit colours override.
    /// The procedural string path above is left untouched for string labels.
    func renderViewLabel(_ labelView: AnyView, context: RenderContext) -> FrameBuffer {
        let ink = viewLabelInk(context: context)
        let (palette, surface, labelFg) = (ink.palette, ink.surface, ink.label)
        let isDisabled = !configuration.isEnabled
        let isFocused = configuration.isFocused

        // Plain: focus-indicator prefix + the label, no caps or background.
        if appearance.isPlain {
            let indicating = isFocused && !isDisabled
            let cycle = context.environment.selectionEmphasis.cycle(indicating)

            // The label breathes, and reserves nothing in front of itself —
            // see ``_ButtonAppearance/indicatesFocusInLabel``. Rendered once
            // per frame of the cycle rather than recoloured after the fact,
            // because the label is a VIEW: its cells can carry an underline (a
            // link's does), a symbol, or bold, and a string-level recolour
            // would have to reproduce all of it. That is `frames.count`
            // renders of a short label, for the one control that holds the
            // focus, on the passes where it re-renders.
            if appearance.indicatesFocusInLabel {
                let ends = BorderRenderer.breathEnds(from: labelFg, on: surface)
                return BreathingLabel.draw(
                    ends: ends,
                    cycle: cycle, indicating: indicating, isMeasuring: context.isMeasuring
                ) { colour in
                    // A picture in the label keeps the bright end while the
                    // glyphs breathe. See ``PictureInkHold``.
                    TUIView.renderToBuffer(
                        labelView.breathingForegroundStyle(colour, holdingPicturesAt: ends.bright),
                        context: plainLabelContext(labelView, context: context))
                }
            }

            // One ramp for the cycle, not one per frame: `focusIndicatorPrefix`
            // used to resolve its own colour from a `SelectionEmphasis`, so
            // drawing sixteen frames rebuilt the identical ramp sixteen times.
            // Skip building all sixteen prefixes while measuring or when still.
            let ends = BorderRenderer.focusIndicatorEnds(palette: palette, on: surface)
            let animates = !context.isMeasuring && cycle.isAnimating(dim: ends.dim, bright: ends.bright)
            let prefixes: [String]
            let nowPrefix: String
            if animates {
                prefixes = cycle.colors(dim: ends.dim, bright: ends.bright).map {
                    BorderRenderer.focusIndicatorPrefix(isFocused: indicating, color: $0)
                }
                nowPrefix = prefixes[cycle.step % prefixes.count]
            } else {
                prefixes = []
                nowPrefix = BorderRenderer.focusIndicatorPrefix(
                    isFocused: indicating, color: cycle.colorNow(dim: ends.dim, bright: ends.bright))
            }
            let body = TUIView.renderToBuffer(
                labelView.foregroundStyle(labelFg),
                context: plainLabelContext(labelView, context: context))
            // The marker on the label's first row only, as a `List` marks a
            // multi-line row: repeated down a tall label — a picture, say —
            // it drew a column of dots. The rows below keep its width blank,
            // so the label stays square.
            let blank = BorderRenderer.focusIndicatorPrefix(isFocused: false, color: ends.dim)
            var buffer = FrameBuffer(
                lines: body.lines.enumerated().map { row, line in
                    (row == 0 ? nowPrefix : blank) + line
                })
            guard !context.isMeasuring else { return buffer }
            // The label's own runs ride the prefix's width to the right.
            buffer.animatedCells = body.shiftedAnimatedCells(
                byX: BorderRenderer.focusIndicatorWidth, y: 0)
            buffer.opacityRegions = body.shiftedOpacityRegions(
                byX: BorderRenderer.focusIndicatorWidth, y: 0)
            // All FOUR payloads, not the two that were remembered: a label that
            // presents a sheet or holds a control has overlays and hit regions
            // of its own, and they ride the prefix's width exactly as the runs
            // and regions above do.
            buffer.overlays = body.shiftedOverlays(byX: BorderRenderer.focusIndicatorWidth, y: 0)
            buffer.hitTestRegions = body.shiftedHitTestRegions(
                byX: BorderRenderer.focusIndicatorWidth, y: 0)
            // The ends asked too, as for a string label: one colour is a still prefix.
            if animates, !body.lines.isEmpty {
                buffer.animatedCells.append(
                    AnimatedCellRun(
                        offsetX: 0, offsetY: 0,
                        width: BorderRenderer.focusIndicatorWidth, frames: prefixes,
                        frameTicks: cycle.frameTicks, clock: cycle.clock))
            }
            return buffer
        }

        // A rounded rectangle: lines and the label, no field.
        if appearance.edges.isOutline {
            return outlineViewFace(labelView, ink: ink, context: context)
        }

        // A face with no caps (`.mini`): the label breathes, as a link's does.
        if appearance.edges.caps == nil {
            return caplessViewLabel(labelView, ink: ink, context: context)
        }

        // A face whose ends are its own cells, drawn whole and breathing whole.
        if appearance.edges.capsAreFace {
            return wholeViewFace(labelView, ink: ink, context: context)
        }

        // Standard: half-block caps around the background-tinted, padded label.
        let row = standardRow(labelView, ink: ink, context: context)
        return drawStandardRow(row.view, caps: row.caps, context: context)
    }

    /// A solid face drawn whole round a `@ViewBuilder` label: ``wholeRow(_:label:face:fills:)``,
    /// in one colour throughout, with the shape's rows above and below where
    /// it is three rows tall, breathing whole while the button holds the
    /// focus — the label drawn once per colour of the breath, as a plain
    /// button's breathing label is (``BreathingLabel``).
    func wholeViewFace(_ labelView: AnyView, ink: ViewLabelInk, context: RenderContext) -> FrameBuffer {
        let ring = appearance.edges.ring
        let (breath, label) = wholeBreath(face: ink.face, label: ink.label, authored: ink.authored, context: context)
        return Self.breathingFace(breath, context: context) { colour in
            let caps = appearance.edges.caps ?? (" ", " ")
            let middle = Self.sided(
                TUIView.renderToBuffer(
                    wholeRow(labelView, label: label, face: colour, fills: context.environment.buttonSizing.fills),
                    context: context),
                by: caps, drawnBy: { Self.wholeCap($0, face: colour) })
            guard case .solid(let shape, let raster)? = ring else { return middle }
            return Self.solidFace(around: middle, shape: shape, raster: raster, face: colour)
        }
    }

    /// An outline face round a `@ViewBuilder` label: ``outlineRow(_:lines:label:resting:fills:)``
    /// with any box round it, the lines and the label breathing together while
    /// the button holds the focus — the label drawn once per step of the
    /// breath, as a plain button's breathing label is (``BreathingLabel``).
    func outlineViewFace(_ labelView: AnyView, ink: ViewLabelInk, context: RenderContext) -> FrameBuffer {
        let fills = context.environment.buttonSizing.fills
        let resting = ink.label
        let breath = outlineBreath(label: resting, authored: ink.authored, context: context)
        return Self.breathingOutline(breath, context: context) { line, label in
            let middle = Self.sided(
                TUIView.renderToBuffer(
                    outlineRow(labelView, lines: line, label: label, resting: resting, fills: fills),
                    context: context),
                by: appearance.edges.caps, drawnBy: { ANSIRenderer.colorize(String($0), foreground: line) })
            return Self.outline(around: middle, edges: appearance.edges, lines: line)
        }
    }

    /// `row`, a label between its caps, with the caps on each of its rows. The
    /// stack that laid it out centres caps one row tall against the label, and a
    /// label of two rows or more was left with gaps in its sides.
    private static func sided(
        _ row: FrameBuffer, by caps: (open: Character, close: Character)?, drawnBy draw: (Character) -> String
    ) -> FrameBuffer {
        guard row.lines.count > 1, row.width >= 2, let caps else { return row }
        func side(_ glyph: Character) -> FrameBuffer {
            FrameBuffer(lines: Array(repeating: draw(glyph), count: row.lines.count))
        }
        return row.composited(with: side(caps.open), at: (x: 0, y: 0))
            .composited(with: side(caps.close), at: (x: row.width - 1, y: 0))
    }

    /// A whole face's cap, as ``wholeRowCap(_:face:)`` draws it.
    private static func wholeCap(_ glyph: Character, face: Color) -> String {
        glyph == " " ? ANSIRenderer.colorize(" ", background: face) : ANSIRenderer.colorize(String(glyph), foreground: face)
    }

    /// An outline face's label row for a `@ViewBuilder` label: the label,
    /// padded, between its caps drawn in `lines` — no field. A picture in the
    /// label keeps its `resting` ink while the glyphs breathe (``PictureInkHold``).
    func outlineRow(
        _ labelView: AnyView, lines: Color, label: Color, resting: Color, fills: Bool
    ) -> some View {
        HStack(spacing: 0) {
            if let caps = appearance.edges.caps {
                Text(String(caps.open)).foregroundStyle(lines)
            }
            centred(underlined(labelView, lines: lines), fills: fills)
                .breathingForegroundStyle(label, holdingPicturesAt: resting)
                .padding(.horizontal, appearance.horizontalPadding)
            if let caps = appearance.edges.caps {
                Text(String(caps.close)).foregroundStyle(lines)
            }
        }
    }

    /// `labelView` over a line in `lines` where the face underlines its label
    /// (``ButtonBorderShape/underline``), and as it is where it does not.
    private func underlined(_ labelView: AnyView, lines: Color) -> AnyView {
        appearance.edges.underlinesLabel ? AnyView(labelView.underline(color: lines)) : labelView
    }

    /// A whole solid face's label row for a `@ViewBuilder` label: the label,
    /// padded, on the face, between two cells of the face.
    func wholeRow(_ labelView: AnyView, label: Color, face: Color, fills: Bool) -> some View {
        let caps = appearance.edges.caps ?? (" ", " ")
        return HStack(spacing: 0) {
            wholeRowCap(caps.open, face: face)
            centred(labelView, fills: fills)
                .foregroundStyle(label)
                .padding(.horizontal, appearance.horizontalPadding)
                .background(face)
            wholeRowCap(caps.close, face: face)
        }
    }

    /// A whole face's cap for a `@ViewBuilder` label, as
    /// ``wholeFaceCap(_:_:)`` draws one for a string.
    @ViewBuilder
    private func wholeRowCap(_ glyph: Character, face: Color) -> some View {
        if glyph == " " {
            Text(" ").background(face)
        } else {
            Text(String(glyph)).foregroundStyle(face)
        }
    }

    /// A `.mini` face around a `@ViewBuilder` label: the label padded on the
    /// face, breathing while the button holds the focus. See
    /// ``capless(_:label:face:bold:context:focused:)``.
    private func caplessViewLabel(_ labelView: AnyView, ink: ViewLabelInk, context: RenderContext) -> FrameBuffer {
        let focused = configuration.isFocused && configuration.isEnabled
        let ends = BorderRenderer.breathEnds(from: ink.label, on: ink.face)
        return BreathingLabel.draw(
            ends: ends, cycle: context.environment.selectionEmphasis.cycle(focused),
            indicating: focused, isMeasuring: context.isMeasuring
        ) { colour in
            TUIView.renderToBuffer(
                HStack(spacing: 0) {
                    centred(labelView, fills: context.environment.buttonSizing.fills)
                        .breathingForegroundStyle(colour, holdingPicturesAt: ends.bright)
                        .padding(.horizontal, appearance.horizontalPadding)
                        .background(ink.face)
                },
                context: context)
        }
    }

    /// The standard variant's row for a `@ViewBuilder` label in `ink`, and the
    /// cycle its caps breathe on: full accent at the bright end, and the
    /// tertiary tier at rest on a face the terminal decides — see
    /// ``ButtonCapCycle``.
    func standardRow(
        _ labelView: AnyView, ink: ViewLabelInk, context: RenderContext
    ) -> (view: some View, caps: ButtonCapCycle) {
        let caps = ButtonCapCycle(
            isFocused: configuration.isFocused && configuration.isEnabled,
            // A prominent face breathes deeper, not to the accent it is filled with.
            background: ink.face, palette: ink.palette, context: context, peak: prominentFill(context: context)?.peak)
        let row = standardRow(
            labelView, caps: caps.colorNow, label: ink.label, face: ink.face,
            fills: context.environment.buttonSizing.fills)
        return (row, caps)
    }

    /// Draws the standard variant's row, and hands its caps' breath to the run
    /// loop when there is one.
    func drawStandardRow<Row: View>(
        _ row: Row, caps: ButtonCapCycle, context: RenderContext
    ) -> FrameBuffer {
        let glyphs = appearance.edges.caps ?? (TerminalSymbols.openCap, TerminalSymbols.closeCap)
        var buffer = Self.sided(
            TUIView.renderToBuffer(row, context: context), by: glyphs,
            drawnBy: { ANSIRenderer.colorize(String($0), foreground: caps.colorNow) })
        guard !context.isMeasuring, caps.isAnimating else { return buffer }
        // One run a cap, on every row of the label.
        let width = buffer.lines.count == 1 ? buffer.lines[0].strippedLength : buffer.width
        for row in buffer.lines.indices { buffer.animatedCells += caps.runs(width: width, caps: glyphs, row: row) }
        return buffer
    }

    // The @State collision below is 778699f5's collision class, missed here.
    /// Where a plain variant draws a `@ViewBuilder` label, and at what width.
    ///
    /// Under a child identity: the plain path renders the caller's label
    /// directly (the standard path's HStack pushes one implicitly), and at the
    /// core's identity a composite label's @State landed on the
    /// focusID/isHovered slots.
    ///
    /// Offered what the chrome leaves (``chromeWidth(for:)``), as the string
    /// path's `fitLabel` offers its text. Offered the whole width, a label as
    /// wide as that — one that fills it, or a long `Text` truncated to it —
    /// was drawn with the focus prefix in front and lost its last two cells to
    /// the parent's clip: `Text`, `Spacer`, `Text` lost the end of its second
    /// text, and a truncated one its ellipsis.
    func plainLabelContext(_ labelView: AnyView, context: RenderContext) -> RenderContext {
        var labelContext = context.withChildIdentity(erasedType: type(of: labelView), index: 0)
        labelContext.availableWidth = max(0, context.availableWidth - Self.chromeWidth(for: appearance))
        return labelContext
    }

    /// The standard variant's row for a `@ViewBuilder` label: the label,
    /// padded on the button's face, between the two half-block caps.
    ///
    /// When buttons are flexible (``ButtonSizing/flexible``) the label is
    /// centred between spacers, which the face is painted under too, so the
    /// face widens to what the row is offered.
    func standardRow(
        _ labelView: AnyView, caps: Color, label: Color, face: Color, fills: Bool
    ) -> some View {
        // Only a face with caps is drawn here (``renderViewLabel(_:context:)``).
        let glyphs = appearance.edges.caps ?? (TerminalSymbols.openCap, TerminalSymbols.closeCap)
        return HStack(spacing: 0) {
            Text(String(glyphs.open)).foregroundStyle(caps)
            centred(labelView, fills: fills)
                .foregroundStyle(label)
                .padding(.horizontal, appearance.horizontalPadding)
                .background(face)
            Text(String(glyphs.close)).foregroundStyle(caps)
        }
    }

    /// The label between spacers when the button fills its offer, and the
    /// label alone — no stack to lay out — when it fits it, which is nearly
    /// every button.
    @ViewBuilder
    private func centred(_ labelView: AnyView, fills: Bool) -> some View {
        if fills {
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                labelView
                Spacer(minLength: 0)
            }
        } else {
            labelView
        }
    }
}
