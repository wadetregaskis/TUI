//  🖥️ TUI — A Terminal UI framework for Swift
//  _ButtonStyleBody+ProminentFill.swift
//
//  A prominent button is filled with its colour — the accent, or a
//  destructive role's red — and its label is drawn in the page's colour on
//  it, as a Mac fills its default button. Focus breathes the fill deeper.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

// Q1215-F (owner, 2026-12-15, option a): `.borderedProminent` was the
// bordered face with bold accent text, which under Apple Basic read as the
// same button. Now it is filled, as SwiftUI's is on a Mac.
extension _ButtonStyleBody {
    /// How a prominent button is drawn where its colour can be filled: the
    /// fill, the label on it and the peak its focus breathes to.
    struct ProminentFill {
        /// The face's colour, or an outline face's lines.
        let fill: Color
        /// The label's colour on a solid face: the page's, kept readable on
        /// the fill. An outline face's label stays the fill's colour.
        let label: Color
        /// Where the focus breath goes: the fill, deeper.
        let peak: Color
    }

    /// The style's own colour for the label, or a destructive role's, which
    /// wins as SwiftUI's role does over the style's tint.
    var styleForeground: Color? {
        configuration.role == .destructive ? Color.palette.error : appearance.foregroundColor
    }

    /// ``prominentFill(base:palette:surface:)`` for this button in `context`.
    @MainActor
    func prominentFill(context: RenderContext) -> ProminentFill? {
        prominentFill(
            base: styleForeground, palette: context.environment.palette,
            surface: context.environment.enclosingSurface)
    }

    /// How this button is filled, or `nil` where it is drawn as any bordered
    /// button: not prominent (or prominent glass, which has its own tint),
    /// disabled, or where the colour or the surface is one the terminal
    /// decides, which no fill or label on it can be checked against.
    ///
    /// - Parameters:
    ///   - base: The style's colour, or the role's: what the face is filled
    ///     with.
    ///   - surface: What the button stands on.
    func prominentFill(base: Color?, palette: any Palette, surface: Color) -> ProminentFill? {
        guard appearance.variant == .borderedProminent, appearance.glassRim == nil, configuration.isEnabled,
            let base
        else { return nil }
        let ink = base.resolve(with: palette)
        let ground = surface.resolve(with: palette)
        guard ink.rgbComponents != nil, ground.rgbComponents != nil else { return nil }
        let resting = ink.spendingAlpha(over: ground)
        // The hover steps the fill away from the page, as every coloured mark's
        // hover does, so the 256-colour cube can show it.
        let fill = configuration.isHovered ? palette.hoveredForeground(resting) : resting
        let page = palette.background.resolve(with: palette)
        let label =
            page.rgbComponents != nil
            ? page.ensuringRenderedContrast(atLeast: ViewConstants.labelContrastFloor, against: fill)
            : page
        return ProminentFill(fill: fill, label: label, peak: Self.prominentPeak(of: fill, palette: palette))
    }

    /// The face a bordered button's label sits on: the surface for an
    /// outline, which has no field; the fill of a `prominent` one; else the
    /// accent's tint, a step deeper under the pointer.
    func face(prominent: ProminentFill?, palette: any Palette, surface: Color) -> Color {
        if appearance.edges.isOutline { return surface }
        if let prominent { return prominent.fill }
        return configuration.isHovered ? palette.hoveredControlFace : palette.restingControlFace
    }

    /// The fill deeper: a share of the palette's text colour over it, or of
    /// the page's, whichever moves it further. Toward the text it moves away
    /// from the label (the page's colour), which only gets easier to read; but
    /// where the accent is the text colour itself, as on a monochrome palette,
    /// that is no move at all, and toward the page is the one that shows. A
    /// face's label is floored against the peak as it breathes. Where the
    /// text colour or the page is the terminal's own, the fill stepped away
    /// from the page twice, as a hover would step it once.
    private static func prominentPeak(of fill: Color, palette: any Palette) -> Color {
        let text = palette.foreground.resolve(with: palette)
        let page = palette.background.resolve(with: palette)
        guard text.rgbComponents != nil, page.rgbComponents != nil else {
            return palette.hoveredForeground(palette.hoveredForeground(fill))
        }
        let towardText = text.opacity(prominentFocusDepth, over: fill)
        let towardPage = page.opacity(prominentFocusDepth, over: fill)
        return fill.contrastRatio(against: towardText) >= fill.contrastRatio(against: towardPage)
            ? towardText : towardPage
    }

    /// How much of the text's colour, or the page's, the focus breath's peak
    /// takes.
    private static let prominentFocusDepth = 0.45
}
