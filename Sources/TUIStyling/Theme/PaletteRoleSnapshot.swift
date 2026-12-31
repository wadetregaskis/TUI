//  🖥️ TUI — A Terminal UI framework for Swift
//  PaletteRoleSnapshot.swift
//
//  The roles of a palette a stripe is derived from, by value: the key of the
//  memo that answers before the derivation runs.
//
//  Created by Wade Tregaskis
//  License: MIT

/// Every role of a palette that ``Palette/stripeFill(over:at:)`` reads, by value
/// — through `steppedStripe(over:)`, ``Palette/lifted(from:)``'s ladder,
/// ``Palette/rowFills(at:over:)``, `statedFocusWash()` and `washPulse(_:)` — as
/// the palette resolves it, and as it states it where a derivation compares the
/// role as stated: `statedFocusWash()` asks whether the wash is the derived
/// default or a shipped palette's own, and `rowFills` whether the text is the
/// terminal's. So two palettes with one snapshot derive one stripe: the
/// derivations read nothing else of the palette, and the steps, shares and
/// floors they use are statics and constants, not requirements a palette could
/// override.
struct PaletteRoleSnapshot: Hashable {
    /// `background`, as stated.
    let background: Color
    /// `background`, resolved: the page.
    let page: Color
    /// `appHeaderBackground`, resolved: the ladder's stated tone.
    let stated: Color
    /// `foreground`, as stated.
    let foreground: Color
    /// `foreground`, resolved.
    let text: Color
    /// `foregroundSecondary`, resolved.
    let secondary: Color
    /// `foregroundTertiary`, resolved: the derived wash's ink.
    let tertiary: Color
    /// `accent`, resolved.
    let accent: Color
    /// `focus`, resolved.
    let focus: Color
    /// `focusBackground`, as stated.
    let focusBackground: Color
    /// `focusBackground`, resolved: a stated wash's dim end.
    let wash: Color

    init<P: Palette>(_ palette: P) {
        background = palette.background
        page = palette.background.resolve(with: palette)
        stated = palette.appHeaderBackground.resolve(with: palette)
        foreground = palette.foreground
        text = palette.foreground.resolve(with: palette)
        secondary = palette.foregroundSecondary.resolve(with: palette)
        tertiary = palette.foregroundTertiary.resolve(with: palette)
        accent = palette.accent.resolve(with: palette)
        focus = palette.focus.resolve(with: palette)
        focusBackground = palette.focusBackground
        wash = palette.focusBackground.resolve(with: palette)
    }
}
