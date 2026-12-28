//  🖥️ TUI — A Terminal UI framework for Swift
//  Character+Emoji.swift
//
//  Which characters are emoji: drawn as a picture rather than in the text's
//  colour.
//
//  Created by Wade Tregaskis
//  License: MIT

extension Unicode.Scalar {
    /// One of the five Fitzpatrick skin-tone modifiers, U+1F3FB…U+1F3FF.
    package var isSkinToneModifier: Bool { (0x1F3FB...0x1F3FF).contains(value) }
}

extension Character {
    /// How far a host that detaches every skin tone moves the cursor for this cluster: however far the bare
    /// base advances (`baseAdvance`, the host's own answer for the cluster without its tones), plus 2 for each
    /// swatch.
    ///
    /// For a cluster that leads with something other than a tone, which every caller has found (a modifier
    /// base comes first): a cluster of tones alone has no base to ask about.
    package func detachedToneAdvance(baseAdvance: (Character) -> Int) -> Int {
        var base = String.UnicodeScalarView()
        var modifiers = 0
        for scalar in unicodeScalars {
            if scalar.isSkinToneModifier {
                modifiers += 1
            } else {
                base.append(scalar)
            }
        }
        return baseAdvance(Character(String(base))) + 2 * modifiers
    }
}

extension Character {
    /// Whether this character asks to be drawn as an emoji: one that is an
    /// emoji by default (`🎉`, `✅`, a flag), one whose emoji presentation
    /// selector, U+FE0F, asks for it (`ℹ️`, `❤️`), or a keycap (`1️⃣`).
    ///
    /// A skin tone after a base makes an emoji too: a raised finger (U+261D)
    /// is text alone, and an emoji with one (`☝🏽`).
    ///
    /// `©` and `™` are not: they are text by default, and are emoji only with
    /// the selector. Nor is a bare digit, `#` or `*`; with the selector and no
    /// keycap mark (`1️`) one is, as it is two cells wide
    /// (``terminalWidth``), and iTerm2 and Warp draw it from the emoji font,
    /// in colours of its own. A letter's selector asks for nothing.
    package var isEmojiPresented: Bool {
        let scalars = unicodeScalars
        guard let first = scalars.first else { return false }
        // A keycap: the key, a digit or `#` or `*`, the selector, then U+20E3.
        // Or the key and the selector alone, which `terminalWidth`'s VS-16 rule
        // makes two cells, as it is an emoji base. Measured 2026-12-14
        // (`vs16_colour_card.py`): Apple Terminal draws it in the text's colour,
        // iTerm2 black and Warp pale whatever the colour; blank during a fade
        // costs the first nothing, and full strength was the others' defect.
        if first.isASCII {
            return scalars.contains("\u{20E3}") || (first.properties.isEmoji && scalars.contains("\u{FE0F}"))
        }
        return first.properties.isEmojiPresentation
            || (first.properties.isEmoji && scalars.contains("\u{FE0F}"))
            || (first.properties.isEmojiModifierBase
                && scalars.dropFirst().contains { $0.isSkinToneModifier })
    }

    /// Whether a terminal draws this character in colours of its own, which no
    /// foreground colour reaches, so no fade does: an emoji
    /// (``isEmojiPresented``), or a bare pictograph from the supplementary
    /// planes (`🖥` without its selector), which terminals paint from a colour
    /// emoji font for want of a text glyph (`isBarePictographUnderAdvancer`).
    package var drawsInItsOwnColours: Bool {
        isEmojiPresented || isBarePictographUnderAdvancer
    }
}
