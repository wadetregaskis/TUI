//  🖥️ TUI — A Terminal UI framework for Swift
//  _ButtonStyleBody.swift
//
//  The procedural rendering core of the built-in button styles.
//
//  Created by LAYERED.work
//  License: MIT

/// The procedural rendering core shared by the built-in button styles.
///
/// - Important: Framework infrastructure. The built-in ``ButtonStyle`` types
///   return this from `makeBody`; it is never used directly.
struct _ButtonStyleBody: View, Renderable {
    /// The button being styled.
    let configuration: ButtonStyleConfiguration

    /// The resolved visual parameters to draw with.
    let appearance: _ButtonAppearance

    /// Whether ``appearance`` is already at the control size and border shape
    /// in force (``sized(in:)``), so a second resolve leaves it as it is.
    var isSized = false

    /// Whether the button is a `.button` toggle that is on, or `nil` for a
    /// button: a toggle's label is marked with its state when it is sized
    /// (``markingToggle(_:isOn:in:)``).
    var toggleIsOn: Bool?

    var body: Never {
        fatalError("_ButtonStyleBody renders via Renderable")
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        let sized = sized(in: context)
        var buffer = sized.statingStateWithoutColor(sized.draw(context: context), context: context)
        // A title cut to fit shows the whole of itself as a tooltip; a label
        // view's `Text`s do so themselves.
        if !context.isMeasuring, configuration.labelView == nil, let title = sized.cutTitle(in: context) {
            buffer.fileCutText(title, context: context)
        }
        return buffer
    }

    /// This body with its appearance at the ``ControlSize`` and
    /// ``ButtonBorderShape`` in force under `context` — read here, at the one
    /// place a measure and a render both pass, so the two cannot disagree.
    func sized(in context: RenderContext) -> Self {
        // A plain appearance has no face to size, only, under
        // `.focusable(false)`, the cells of a focus bullet to give up.
        guard !isSized, !appearance.isPlain else { return isSized ? self : decliningFocus(in: context) }
        let environment = context.environment
        return Self(
            configuration: toggleIsOn.map { Self.markingToggle(configuration, isOn: $0, in: environment) }
                ?? configuration,
            appearance: appearance.sized(
                environment.controlSize, shape: environment.buttonBorderShape,
                family: ButtonFaceFamily(environment),
                raster: SolidRaster(environment), spellsASCII: environment.textSpelling.isASCII,
                segment: environment.isControlSegment),
            isSized: true)
    }

    // Probe: `Tools/SwiftUIProbes/Foreground style on controls (FGSWEEP)/fgsweep.out`.
    // Colouring macOS's bordered buttons too was approved by the owner on 2026-11-18
    // (FGSWEEP; Deliberate deviations from SwiftUI.md).
    /// The label colour the app stated for this button, or `nil` for the
    /// style's own: a `.style(.control(.button))` cascade foreground, else the
    /// ``View/foregroundStyle(_:)-(S)`` in force (one colour, a ramp's
    /// representative), in that order, as a ``Text`` takes them. It is drawn as
    /// stated in every button style, as SwiftUI's borderless, plain and link
    /// buttons draw it on macOS and its bordered ones on iOS (macOS's bordered
    /// buttons, AppKit's, do not; measured on macOS 15.8).
    /// Colouring the bordered ones too is a deliberate deviation from macOS.
    /// A destructive role's error colour stays load-bearing, and wins over both.
    func statedForeground(_ cascaded: StyleAttributes, in environment: EnvironmentValues) -> Color? {
        configuration.role == .destructive ? nil : cascaded.foreground ?? environment.statedForegroundStyle?.representative
    }

    /// The style-cascade scopes a button's label reads: `.control(.button)` and
    /// this style's variant.
    var cascadeScopes: Set<StyleScope> { [.all, .text, .control(.button), .buttonVariant(appearance.variant)] }

    private func draw(context: RenderContext) -> FrameBuffer {
        // A `@ViewBuilder` label renders via view composition, preserving its own
        // styling; plain string labels keep the procedural path below unchanged.
        if let labelView = configuration.labelView {
            return renderViewLabel(labelView, context: context)
        }

        let palette = context.environment.palette
        // What the ink lands on, which is the page only until a container
        // paints something — a `TabView` body is on the strip's own surface.
        let surface = context.environment.enclosingSurface
        let isDisabled = !configuration.isEnabled
        let isFocused = configuration.isFocused
        // Focus and hover are two different questions — where the KEYBOARD
        // goes, and where the MOUSE would — so a button that is both shows
        // both. They do not compete here because they are answered in
        // different ink: focus moves the caps (pulsing them to accent) and the
        // weight, hover moves the FACE. Disabled buttons never show hover
        // (Button._ButtonCore clamps it to false before constructing the
        // configuration).
        let isHovered = configuration.isHovered

        // A destructive role always wins on colour, matching SwiftUI, where
        // the role overrides whatever tint the style would otherwise use.

        // Scoped style cascade for this button (.control(.button) + this style's
        // variant). The label's weight inherits it as a soft override, and its
        // colour is the app's where one is stated (``statedForeground(_:in:)``).
        let cascaded = context.environment.styleCascade.resolve(for: cascadeScopes)
        let cascadeForeground = statedForeground(cascaded, in: context.environment)

        // Focused buttons render bold — this replaces the old explicit "focused
        // style" that was a bold variant of the normal style. A cascade `.bold`
        // (e.g. `.style(.control(.button)) { $0.bold = true }`) adds to that.
        let isBold = appearance.isBold || isFocused || (cascaded.bold ?? false)

        let padding = String.spaces(appearance.horizontalPadding)

        // Plain: focus indicator prefix + label, no brackets, no background.
        if appearance.isPlain {
            return renderPlainStringLabel(
                context: context,
                StringLabelState(
                    palette: palette, surface: surface, cascadeForeground: cascadeForeground,
                    baseForeground: styleForeground, isDisabled: isDisabled, isFocused: isFocused,
                    isHovered: isHovered, isBold: isBold, padding: padding))
        }

        // The standard variant wraps the label in `▐ … ▌` end caps plus
        // `horizontalPadding` cells of padding either side. If the cell
        // can't fit the full label the label is ellipsis-truncated so
        // the caps still align and the truncation is visible to the user.
        let chromeWidth = Self.chromeWidth(for: appearance)
        let labelText = Self.fitLabel(
            configuration.title, into: context.availableWidth, chrome: chromeWidth)
        let paddedLabel = Self.filling(
            padding + labelText + padding, context: context, caps: chromeWidth - 2 * padding.count)

        // Standard: half-block caps around an accent-tinted
        // background. Hover bumps the tint slightly so the
        // affordance reads as "I am clickable" without the
        // pulsing animation that focus uses.
        // An outline face has no field: its label sits on the surface. A
        // prominent face is filled with its colour.
        let prominent = prominentFill(base: styleForeground, palette: palette, surface: surface)
        let buttonBg = face(prominent: prominent, palette: palette, surface: surface)

        // Label foreground: a scoped cascade colour wins (in every state);
        // otherwise the style/role's own colour is used in every state too. A
        // semantic tint — a destructive button's error red, a success button's
        // green — is load-bearing: it must not drop to a neutral grey just
        // because the button is unfocused, or `.buttonStyle(.destructive)` would
        // be indistinguishable from `.default` until focused (and a bare
        // `role: .destructive` likewise). Focus changes the *weight* (`isBold`,
        // applied below) and the caps/background pulse, not whether the tint
        // shows. The default style's own colour already IS `foregroundSecondary`,
        // so an unfocused default button still reads as a dim, recessive control.
        // Framework-chosen colours are floored (hue-preserving) against the
        // face they sit on — a mid-tone palette's secondary text over its
        // accent-tinted face can land tone-on-tone (Red Sands' parchment on
        // gold-over-brick). An explicit cascade colour is the app author's
        // and is left alone.
        let labelFg: Color
        if isDisabled {
            // Floored against the FACE, like every other framework-chosen
            // colour here. The fade is computed over the page background — the
            // recessive look this state wants — but the label is painted on
            // the button's accent tint, and unfloored the two land 1.0–1.6:1
            // apart on every built-in palette. Five of them then quantise to
            // the same 256-colour entry and the label disappears completely.
            labelFg = palette.disabledInk
                .ensuringRenderedContrast(
                    atLeast: ViewConstants.disabledLabelContrastFloor, against: buttonBg)
        } else if let cascadeForeground {
            // On a face that cannot be measured the hover has no fill to show, so the
            // label lifts instead, the app's colour too: it is then the only thing that
            // can answer the pointer, as on a plain button (Opacity as composition §82).
            let ink = cascadeForeground.resolve(with: palette)
            labelFg = isHovered ? hoverLift(ink, palette: palette) : ink
        } else if let prominent, !appearance.edges.isOutline {
            // The page's colour on the fill, which shows the hover itself.
            labelFg = prominent.label
        } else {
            let ink = (styleForeground?.resolve(with: palette) ?? palette.foregroundSecondary)
                .ensuringRenderedContrast(atLeast: ViewConstants.labelContrastFloor, against: buttonBg)
            labelFg = isHovered ? hoverLift(ink, palette: palette) : ink
        }

        let bold = context.environment.legibilityWeight.applied(bold: isBold && !isDisabled, faint: false).bold
        // A rounded rectangle: lines and the label, no field.
        if appearance.edges.isOutline {
            return outlineStringFace(
                paddedLabel, label: labelFg, authored: cascadeForeground != nil, bold: bold, context: context)
        }
        // A face with no caps (`.mini`) shows the focus in its label, as a link does.
        guard let capGlyphs = appearance.edges.caps else {
            return Self.capless(paddedLabel, label: labelFg, face: buttonBg, bold: bold, context: context, focused: isFocused && !isDisabled)
        }

        // A face whose ends are its own cells — three rows of it, or a
        // rectangle's square ends — is drawn whole in one colour, and breathes
        // whole.
        if appearance.edges.capsAreFace {
            return wholeStringFace(
                paddedLabel, label: labelFg, authored: cascadeForeground != nil,
                face: buttonBg, bold: bold, context: context)
        }

        // Caps match the background normally, pulsing to accent when focused —
        // as a whole cycle, so the run loop can breathe those two cells without
        // re-rendering the screen. On a face the terminal decides they rest in
        // the tertiary tier and hold the accent instead. See ``ButtonCapCycle``.
        let caps = ButtonCapCycle(
            isFocused: isFocused && !isDisabled,
            background: buttonBg, palette: palette, context: context, peak: prominent?.peak)

        // The caps are always opaque: both faces are composites over the page, or
        // an opaque accent kept at its own spelling (`hoveredControlFace`, §49),
        // and `ButtonCapCycle` spends a translucent tint's or tier's alpha against
        // that face, so every phase of the breath states a concrete colour (§29).
        // They therefore need no spelling and earn no claim.
        //
        // One introducer for the pair: both caps are the same colour, and a
        // `colorize` each derived the identical sequence twice per button per
        // render. Wrapped as `colorize` wraps (`ANSIRenderer.wrap` is what
        // `render` returns), so the bytes are the same.
        let capSequence = Self.capSequence(caps)
        let openCap = ANSIRenderer.wrap(String(capGlyphs.open), in: capSequence)
        let closeCap = ANSIRenderer.wrap(String(capGlyphs.close), in: capSequence)
        // The label's ink is not: `labelFg` is the app author's cascade colour
        // where there is one, left unfloored on purpose, or a palette slot through
        // `ensuringRenderedContrast`, a re-spelling that carries its alpha (§28).
        // The face is opaque (above), so as the field it claims nothing.
        let styledLabel = ANSIRenderer.colorize(
            paddedLabel,
            foreground: labelFg.opaqueSpelling,
            background: buttonBg.opaqueSpelling,
            // A tier heavier under a bold legibility weight, as every label is.
            bold: bold
        )

        var buffer = FrameBuffer(lines: [openCap + styledLabel + closeCap])
        // Between the caps: one cell in, and exactly the label's own width. The
        // caps are their own colour and, while the button holds the focus, their
        // own runs — so they are never part of this rectangle.
        if let claim = OpacityRegion.claim(
            offsetX: 1, width: paddedLabel.strippedLength, height: 1,
            ink: labelFg, field: buttonBg)
        {
            buffer.opacityRegions.append(claim)
        }
        if !context.isMeasuring {
            buffer.animatedCells = caps.runs(width: 2 + paddedLabel.strippedLength, caps: capGlyphs, row: 0)
        }
        return buffer
    }

    /// A solid face drawn whole round a string label — its ends cells of the
    /// face, and the shape's rows above and below where it is three rows tall
    /// — breathing whole to the accent while it holds the focus
    /// (``breathingFace(_:context:draw:)``). Focused, a label colour
    /// the framework chose is floored against the accent it then sits on; an
    /// `authored` one — the app's own — is left as it is, as on any face.
    @MainActor
    private func wholeStringFace(
        _ paddedLabel: String, label: Color, authored: Bool, face: Color, bold: Bool, context: RenderContext
    ) -> FrameBuffer {
        let (breath, ink) = wholeBreath(face: face, label: label, authored: authored, context: context)
        let labelWidth = paddedLabel.strippedLength
        let ring = appearance.edges.ring
        let caps = appearance.edges.caps ?? (" ", " ")
        return Self.breathingFace(breath, context: context) { colour in
            var middle = FrameBuffer(lines: [
                Self.wholeFaceCap(caps.open, colour)
                    + ANSIRenderer.colorize(
                        paddedLabel, foreground: ink.opaqueSpelling, background: colour.opaqueSpelling, bold: bold)
                    + Self.wholeFaceCap(caps.close, colour)
            ])
            if let claim = OpacityRegion.claim(offsetX: 1, width: labelWidth, height: 1, ink: ink, field: colour) {
                middle.opacityRegions.append(claim)
            }
            guard case .solid(let shape, let raster)? = ring else { return middle }
            return Self.solidFace(around: middle, shape: shape, raster: raster, face: colour)
        }
    }

    /// A cap of a face drawn whole in `colour`: a cell of the face where the
    /// cap is a space, and the glyph in the face's colour where it is not (a
    /// three-row circle's half blocks), so that it breathes with the face.
    private static func wholeFaceCap(_ glyph: Character, _ colour: Color) -> String {
        glyph == " "
            ? ANSIRenderer.colorize(" ", background: colour) : ANSIRenderer.colorize(String(glyph), foreground: colour)
    }

    /// An outline face round a string label — its caps and any box in lines,
    /// the label on the surface — the lines and the label breathing together
    /// while the button holds the focus
    /// (``breathingOutline(_:context:draw:)``).
    @MainActor
    private func outlineStringFace(
        _ paddedLabel: String, label: Color, authored: Bool, bold: Bool, context: RenderContext
    ) -> FrameBuffer {
        let edges = appearance.edges
        let labelWidth = paddedLabel.strippedLength
        let breath = outlineBreath(label: label, authored: authored, context: context)
        let lineSupport = context.environment.lineStyleSupport
        return Self.breathingOutline(breath, context: context) { lineInk, ink in
            let open = edges.caps.map { ANSIRenderer.colorize(String($0.open), foreground: lineInk) } ?? ""
            let close = edges.caps.map { ANSIRenderer.colorize(String($0.close), foreground: lineInk) } ?? ""
            let label =
                edges.underlinesLabel
                ? Self.underlining(paddedLabel, ink: ink, lines: lineInk, bold: bold, support: lineSupport)
                : ANSIRenderer.colorize(paddedLabel, foreground: ink.opaqueSpelling, bold: bold)
            var middle = FrameBuffer(lines: [open + label + close])
            if let claim = OpacityRegion.claim(
                offsetX: edges.caps == nil ? 0 : 1, width: labelWidth, height: 1, ink: ink)
            {
                middle.opacityRegions.append(claim)
            }
            return Self.outline(around: middle, edges: edges, lines: lineInk)
        }
    }

    /// The breath of this button's outline face, its label `label`, drawn as
    /// stated where it is `authored` — worked out once, for the drawing and
    /// for the measure's probe of it.
    func outlineBreath(label: Color, authored: Bool, context: RenderContext) -> OutlineBreath {
        // A glass button's lines are its glass's rim; disabled, they fade as
        // every button's do.
        let rim =
            configuration.isEnabled
            ? appearance.glassRim?.rimInk(hovered: configuration.isHovered, in: context.environment) : nil
        // A prominent outline is drawn in its colour, and breathes deeper.
        let prominent = prominentFill(context: context)
        let lines =
            rim ?? prominent?.fill
            ?? Self.outlineInk(
                palette: context.environment.palette, surface: context.environment.enclosingSurface,
                hovered: configuration.isHovered, disabled: !configuration.isEnabled)
        // On tinted glass the label stays its own colour, floored against the
        // tint, and the lines alone breathe: the accent it would breathe to is
        // the tint itself on the prominent glass button.
        let onTint = appearance.glassRim?.tintColor != nil
        return OutlineBreath(
            focused: configuration.isFocused && configuration.isEnabled, hovered: configuration.isHovered,
            lines: lines, label: label, labelBreathes: !authored && !onTint, context: context,
            peak: prominent?.peak)
    }

    /// The breath of this button's solid face drawn whole, and its label's ink:
    /// focused, a label colour the framework chose is floored against the
    /// accent it then sits on, and an `authored` one is left as it is.
    func wholeBreath(
        face: Color, label: Color, authored: Bool, context: RenderContext
    ) -> (breath: FaceBreath, ink: Color) {
        let focused = configuration.isFocused && configuration.isEnabled
        // A prominent face breathes deeper, away from its label, not to the
        // accent it is already filled with.
        let peak = focused ? prominentFill(context: context)?.peak : nil
        let accent = peak ?? context.environment.palette.accent.spendingAlpha(over: face)
        let ink =
            focused && !authored
            ? label.ensuringRenderedContrast(atLeast: ViewConstants.labelContrastFloor, against: accent) : label
        return (FaceBreath(focused: focused, face: face, context: context, peak: peak), ink)
    }

    /// A label's ink under the pointer. On a face, the face shows the hover
    /// and the label keeps its colour wherever the face can be measured
    /// (``Palette/hoveredLabel(_:)``); an outline face has none, so its label
    /// lifts as a plain button's does (``Palette/hoveredForeground(_:)``).
    func hoverLift(_ ink: Color, palette: any Palette) -> Color {
        appearance.edges.isOutline ? palette.hoveredForeground(ink) : palette.hoveredLabel(ink)
    }

    /// What the string-label path resolved before it chose a variant: the state and
    /// the colours the plain arm draws from.
    ///
    /// A struct rather than nine parameters, because nine parameters is not a
    /// signature — and because these are one thing (what this button looks like
    /// right now) rather than nine unrelated ones.
    private struct StringLabelState {
        let palette: any Palette
        /// What the ink lands on, which is not the page wherever a container
        /// painted one.
        let surface: Color
        let cascadeForeground: Color?
        let baseForeground: Color?
        let isDisabled: Bool
        let isFocused: Bool
        let isHovered: Bool
        let isBold: Bool
        let padding: String
    }

    /// The PLAIN variant of the string-label path: a focus-indicator prefix and
    /// the label, with no caps and no fill.
    ///
    /// Its own function because the two variants together outgrew the body-length
    /// limit once each gained its opacity claim — and they were already two
    /// independent halves of one `if`, sharing only the palette and the cascade
    /// colour this passes in.
    @MainActor
    private func renderPlainStringLabel(
        context: RenderContext, _ resolved: StringLabelState
    ) -> FrameBuffer {
        let (palette, surface) = (resolved.palette, resolved.surface)
        let (cascadeForeground, baseForeground) = (resolved.cascadeForeground, resolved.baseForeground)
        let (isDisabled, isFocused, isHovered) = (
            resolved.isDisabled, resolved.isFocused, resolved.isHovered)
        let (isBold, padding) = (resolved.isBold, resolved.padding)
        // The plain variant has no caps; chrome is the focus-indicator
        // prefix (which always reserves 2 cells — `BorderRenderer` pads
        // with spaces when unfocused so things stay aligned) plus the
        // horizontal padding either side of the label.
        let chromeWidth = Self.chromeWidth(for: appearance)
        let labelText = Self.fitLabel(
            configuration.title, into: context.availableWidth, chrome: chromeWidth)
        let paddedLabel = padding + labelText + padding

        let restingColor: Color =
            isDisabled
            ? palette.disabledInk
            : (cascadeForeground?.resolve(with: palette)
                ?? baseForeground?.resolve(with: palette) ?? palette.accent)
        // A plain button has no face to light up — no caps, no fill, it
        // draws straight onto the page — so the pointer lifts the colour it
        // already has (``Palette/hoveredForeground(_:)``), which is also
        // what gives `Link` its hover: a link IS a plain button. The lift
        // keeps whatever hue is in force, so a cascade colour or a
        // destructive role still reads as itself.
        let foregroundColor =
            isHovered ? palette.hoveredForeground(restingColor) : restingColor

        var textStyle = TextStyle()
        textStyle.foregroundColor = foregroundColor
        textStyle.isBold = context.environment.legibilityWeight.applied(
            bold: isBold && !isDisabled, faint: false
        ).bold

        // The focus indicator is handed to the run loop as a finished cycle
        // rather than re-derived every tick: the two prefix cells are the
        // ONLY thing that changes while a focused button sits still, and
        // re-rendering the screen 20 times a second to move them is what
        // made an idle page cost a third of a core. See ``AnimatedCellRun``.
        let indicating = isFocused && !isDisabled
        let cycle = context.environment.selectionEmphasis.cycle(indicating)

        // The label breathes, and nothing sits in front of it. Same clock
        // and same frames as the bullet — only the cells it lands on
        // differ, which is the whole of the difference between the two
        // affordances.
        if appearance.indicatesFocusInLabel {
            return BreathingLabel.draw(
                paddedLabel, style: textStyle,
                ends: BorderRenderer.breathEnds(from: foregroundColor, on: surface),
                cycle: cycle, indicating: indicating, isMeasuring: context.isMeasuring)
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
        // Opaque bytes plus a region, the pairing §26.1 states: an SGR
        // emitter has no backdrop, so a translucent cascade colour —
        // `.style(.control(.button)) { $0.foreground = .red.opacity(0.5) }`, or a
        // faded `.tint` reaching `palette.accent` through `restingColor` —
        // goes into the claim below and never into the escape.
        let styledLabel = ANSIRenderer.render(paddedLabel, with: textStyle.opaqueColours)
        var buffer = FrameBuffer(lines: [nowPrefix + styledLabel])
        // The label's own cells begin past the two the focus prefix always
        // reserves — it pads with spaces when unfocused, which is what keeps
        // a row of buttons aligned. Nothing animates over the label here;
        // the prefix is the only thing that moves.
        if let claim = OpacityRegion.claim(
            offsetX: BorderRenderer.focusIndicatorWidth,
            width: paddedLabel.strippedLength, height: 1, ink: foregroundColor)
        {
            buffer.opacityRegions.append(claim)
        }
        // Between the two ends, not only the frames: where the accent or the surface has
        // no RGB they are one colour, and sixteen prefixes of it are a still picture.
        if animates {
            buffer.animatedCells = [
                AnimatedCellRun(
                    offsetX: 0, offsetY: 0,
                    width: BorderRenderer.focusIndicatorWidth, frames: prefixes,
                    frameTicks: cycle.frameTicks, clock: cycle.clock)
            ]
        }
        // §18.4 lists the focus ● as an open question, and it is now ANSWERED
        // rather than claimed: `focusIndicatorEnds` goes through
        // `Color.breathEnds`, so both ends of the bullet's breath are opaque
        // (§29) — a still ● under `.selectionIndicatorStyle(.none)` included.
        // There is no alpha left at these two cells to put in a region, and a
        // claim over them would be worse than useless while the button is
        // unfocused: the prefix is then two bare spaces, and an ink claim on a
        // cell with no ink of its own lets what is behind it through.
        return buffer
    }

    /// The cells this style's chrome occupies around the label.
    ///
    /// The ONE place the arithmetic lives. Both string branches of
    /// `renderToBuffer` read it, and so does ``sizeThatFits`` — the same bargain
    /// `FieldChrome` strikes for a text field's caps, and for the same reason:
    /// a measure and a render that each work the number out for themselves
    /// drift, and the drift shows as a button laid out one cell from where it
    /// draws.
    static func chromeWidth(for appearance: _ButtonAppearance) -> Int {
        appearance.isPlain
            // No caps; the focus-indicator prefix always reserves its cells
            // (`BorderRenderer` pads with spaces when unfocused so things stay
            // aligned), unless the variant marks focus in the label instead.
            ? (appearance.indicatesFocusInLabel ? 0 : BorderRenderer.focusIndicatorWidth)
                + 2 * appearance.horizontalPadding
            // The end caps (none at `.mini`) plus the padding either side.
            : appearance.edges.capsWidth + 2 * appearance.horizontalPadding
    }

    /// `padded` centred in the width a flexible button fills — everything it is
    /// offered less its `caps` — or as it is when buttons fit their labels
    /// (``ButtonSizing``). Only a variant with a face calls this; a plain one
    /// has nothing to widen.
    fileprivate static func filling(_ padded: String, context: RenderContext, caps: Int) -> String {
        let spare = context.availableWidth - caps - padded.strippedLength
        guard context.environment.buttonSizing.fills, spare > 0 else { return padded }
        return String.spaces(spare / 2) + padded
            + String.spaces(spare - spare / 2)
    }

    /// Truncates a button label so it fits in `availableWidth` after
    /// reserving `chrome` cells for the button's chrome (caps + padding).
    ///
    /// Labels that already fit are returned unchanged. Labels longer than
    /// the available space are truncated to one less than their budget and
    /// suffixed with `…` so the user can see the truncation. If the cell
    /// is so narrow that even the chrome doesn't fit, the label is
    /// dropped entirely — the parent's clamping safety net will then clip
    /// the chrome itself.
    static func fitLabel(_ label: String, into availableWidth: Int, chrome: Int) -> String {
        let labelBudget = availableWidth - chrome
        guard labelBudget > 0 else { return "" }
        let labelWidth = label.strippedLength
        if labelWidth <= labelBudget { return label }
        // truncatedToWidth places the ellipsis itself; with a tiny budget it
        // returns just `…` which still keeps the chrome aligned.
        return label.truncatedToWidth(labelBudget)
    }

    /// The title, where ``fitLabel(_:into:chrome:)`` cuts it to the width
    /// `context` offers; `nil` where it is shown whole.
    private func cutTitle(in context: RenderContext) -> String? {
        let title = configuration.title
        let room = context.availableWidth - Self.chromeWidth(for: appearance)
        // No text is wider than its bytes are many, which spares most titles a second measure.
        guard title.utf8.count > max(0, room), title.strippedLength > max(0, room) else { return nil }
        return title
    }
}
