//  🖥️ TUI — A Terminal UI framework for Swift
//  Character+TmuxVariationSelectors.swift
//
//  How far tmux advances a cluster carrying U+FE0F, under either setting of
//  its server option `variation-selector-always-wide`. Beside
//  `Character+CursorAdvance.swift`, whose `tmuxCursorAdvance` asks this.
//
//  Created by Wade Tregaskis
//  License: MIT

extension Character {
    // Measured 2026-12-14, tmux 3.8, the whole `advance_probe.py` battery in a
    // detached session: `data/tmux-3.8-alternate.json` (the option on, tmux's
    // default) and `data/tmux-3.8-alternate-wide-off.json` (off). tmux's
    // `screen_write_combine` (3.6 and later) widens the cell a selector joins
    // only when the cell is one cell wide and the option is on; 3.4 and 3.5
    // always widen, and older tmux never does (their source, as cited in the
    // survey's "tmux and U+FE0F").
    /// How far tmux advances this character for carrying the emoji
    /// presentation selector, U+FE0F, or `nil` when it carries none.
    ///
    /// - With `variation-selector-always-wide` on, tmux widens a cluster it
    ///   would hold in one cell to two, whatever its base: `A️` and `⚠️` are
    ///   both two.
    /// - With it off, tmux joins the selector to the cell without widening it,
    ///   so the cluster takes the cells its first scalar takes alone: one for
    ///   `⚠️` `©️` `1️` `1️⃣` `🖥️`, and for a sequence led by one (`❤️‍🔥`,
    ///   `🏳️‍🌈`); two for a wide base (`〰️`, `⌚️`, `😀️`) and for the
    ///   modifier bases tmux makes wide even bare (`☝️`, `✌️`).
    ///
    /// A skin-tone cluster is answered before this, by its base
    /// (``tmuxCursorAdvance``), and is the same under either setting.
    func tmuxVariationSelectorAdvance(widening: Bool) -> Int? {
        let scalars = unicodeScalars
        guard scalars.count > 1, let first = scalars.first, scalars.contains(where: { $0.value == 0xFE0F }) else {
            return nil
        }
        if widening {
            // Raw truth, for the records' test: the walk sends a one-cell
            // cluster without its selector (``tmuxRespelling``), which tmux
            // then advances one, as claimed.
            let claim = terminalWidth
            return claim == 1 ? 2 : claim
        }
        // tmux's width for the first scalar alone: its table, which
        // `tmuxCursorAdvance` models, but for the text-default modifier bases
        // (☝ ✌ ✍ ⛹ 🏋 🏌 🕴 🕵 🖐), which tmux makes two cells wide although
        // the model answers the claim of one for the bare ☝ it cannot repair.
        if first.properties.isEmojiModifierBase { return 2 }
        return Character(first).tmuxCursorAdvance >= 2 ? 2 : 1
    }
}
