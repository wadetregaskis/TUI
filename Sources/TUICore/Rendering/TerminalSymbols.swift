//  🖥️ TUI — A Terminal UI framework for Swift
//  TerminalSymbols.swift
//
//  Created by LAYERED.work
//  License: MIT

// MARK: - Terminal Symbols

/// Centralized Unicode symbols used throughout TUI's rendering.
///
/// Keeping all terminal drawing characters in one place ensures consistency
/// and makes it easy to adjust the visual style globally.
package enum TerminalSymbols {

    // MARK: - Half-Block Caps

    /// Right half block (U+2590), used as opening cap for input controls.
    package static let openCap: Character = "\u{2590}"

    /// Left half block (U+258C), used as closing cap for input controls.
    package static let closeCap: Character = "\u{258C}"

    /// The two half-block caps, or, where text is spelled in ASCII
    /// (`TUI_PLAIN_TEXT`), the brackets a control's ends are there
    /// (``ASCII/openCap``): what every control that ends in them draws.
    package static func caps(ascii: Bool) -> (open: Character, close: Character) {
        ascii ? (ASCII.openCap, ASCII.closeCap) : (openCap, closeCap)
    }

    // MARK: - Quadrants

    /// The quadrant glyphs by which quadrants of a cell are inked: bit 0
    /// top-leading, 1 top-trailing, 2 bottom-leading, 3 bottom-trailing —
    /// from the space (none) to the full block (all four). What a solid
    /// button's three-row face and a filled shape's corners are drawn in.
    package static let quadrants: [Character] = [
        " ", "\u{2598}", "\u{259D}", "\u{2580}", "\u{2596}", "\u{258C}", "\u{259E}", "\u{259B}",
        "\u{2597}", "\u{259A}", "\u{2590}", "\u{259C}", "\u{2584}", "\u{2599}", "\u{259F}", "\u{2588}",
    ]

    // MARK: - Arrows

    /// Left-pointing triangle (U+25C0), used by Stepper and Slider.
    package static let leftArrow = "\u{25C0}"

    /// Right-pointing triangle (U+25B6), used by Stepper and Slider.
    package static let rightArrow = "\u{25B6}"

    /// Up-pointing triangle (U+25B2): the arrow on the divider of a panel at
    /// the top, and on its bar button, as ``leftArrow`` is on a sidebar's.
    package static let upArrow = "\u{25B2}"

    /// Down-pointing triangle (U+25BC): the arrow for a panel at the bottom.
    package static let downArrow = "\u{25BC}"

    // MARK: - Disclosure Triangles

    /// Right-pointing triangle (U+25B6) marking a **collapsed** disclosure —
    /// the same glyph ``rightArrow`` draws, named apart because it says
    /// "there is more under here", not "step this value up".
    package static let disclosureCollapsed = "\u{25B6}"

    /// Down-pointing triangle (U+25BC) marking an **expanded** disclosure.
    package static let disclosureExpanded = "\u{25BC}"

    // MARK: - Radio Button Indicators

    /// Filled circle for selected/focused radio button.
    package static let radioSelected = "\u{25CF}"

    /// Empty circle for unselected radio button.
    package static let radioUnselected = "\u{25EF}"

    /// Dotted circle (U+25CC) for a *disabled* unselected radio button — its
    /// broken outline reads as "not available to pick" versus the solid empty
    /// circle of an enabled-but-unselected one.
    package static let radioDisabledUnselected = "\u{25CC}"

    // MARK: - Tone Curves

    /// Up-pointing triangle (U+25B2) marking where a tone-curve stop sits on
    /// the tone axis — it points UP at the input strip it names, which is the
    /// whole of why it is not the disclosure triangle's direction.
    ///
    /// East-Asian *ambiguous* width, like the radio indicators beside it, so it
    /// takes one cell wherever those do.
    package static let toneCurveStop = "\u{25B2}"

    // MARK: - Text Masking

    /// Bullet character (U+25CF) used for masking text in SecureField.
    package static let maskBullet: Character = "\u{25CF}"
}
