//  🖥️ TUI — A Terminal UI framework for Swift
//  TerminalIdentity.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

// MARK: - What the terminal said about itself

/// A terminal's answers to the identity queries in ``TerminalIdentityQuery``.
///
/// Deliberately holds the replies verbatim rather than a verdict: the parse is
/// mechanical and testable, the verdict is a judgement about measured terminal
/// behaviour, and keeping them apart means the judgement can be argued with
/// (and unit-tested) without a terminal in the room.
package struct TerminalIdentity: Equatable {
    /// The Primary Device Attributes reply (`ESC[?…c`), verbatim, or `nil` if
    /// the terminal did not answer.
    package var primaryAttributes: String?

    /// The Secondary Device Attributes reply (`ESC[>…c`), verbatim, or `nil`.
    package var secondaryAttributes: String?

    /// Whether the terminal answered XTVERSION at all. The *content* is not
    /// needed here — under ``TerminalHost/hostProgram(environment:)`` a
    /// terminal that answers XTVERSION either named itself in the environment
    /// or is one tmux's client identification already handles; what matters to
    /// the fingerprint below is that Apple Terminal answers **nothing**.
    package var answeredVersion: Bool = false

    /// The XTVERSION reply's text, after its `>|` (`WezTerm 20240203-…`), or
    /// `nil` where the terminal gave none. It names a terminal known only by
    /// a profile (``TerminalHost/detectProfile(environment:identity:among:)``),
    /// never a measured program: that verdict is the Device Attributes'.
    package var version: String?

    /// Whether the status fence's reply, `CSI 0 n`, was seen. The exchange is
    /// complete once it has been: every terminal answers DSR, and it is sent
    /// last, so its arrival means every earlier query has either answered or
    /// declined to.
    package var sawFence: Bool = false

    /// Bytes that arrived during the exchange and are not replies to it —
    /// keystrokes typed while the app was starting. They belong to the input
    /// parser, and dropping them would silently eat a keypress.
    package var unconsumed: [UInt8] = []

    /// The memberwise initializer, spelled out because the synthesized one is
    /// internal and the identity exchange (TUIFoundation) starts from an
    /// empty identity: every parameter defaults as its property does.
    package init(
        primaryAttributes: String? = nil,
        secondaryAttributes: String? = nil,
        answeredVersion: Bool = false,
        version: String? = nil,
        sawFence: Bool = false,
        unconsumed: [UInt8] = []
    ) {
        self.primaryAttributes = primaryAttributes
        self.secondaryAttributes = secondaryAttributes
        self.answeredVersion = answeredVersion
        self.version = version
        self.sawFence = sawFence
        self.unconsumed = unconsumed
    }
}

// MARK: - The verdict

extension TerminalHost {

    // Apple Terminal measured 2026-08-26 with `Tools/TerminalProbes/identity_probe.py`;
    // Ghostty and Warp asked 2026-10-19. The XTVERSION column is the measured table
    // in `Documentation/Terminals/Terminal compatibility survey.md`.
    /// The `TERM_PROGRAM`-style name of the terminal that gave these answers,
    /// or `nil` for one they do not positively identify.
    ///
    /// `nil` is the overwhelmingly common answer and the safe one: absent
    /// explicit evidence, a terminal is assumed to render correctly, and every
    /// compensation gated on a host name works around a *measured defect*.
    /// Naming a terminal that does not have those defects would break rows that
    /// were fine, so this identifies exactly one host and does it by
    /// conjunction.
    ///
    /// **Apple Terminal**, measured (Terminal.app 455.1, macOS 15.7, through an
    /// ssh hop, `identity_probe.py`):
    ///
    /// | Query | Apple Terminal | Ghostty | Warp | iTerm2 |
    /// |---|---|---|---|---|
    /// | XTVERSION | *silent* | answers | answers | answers |
    /// | DA1 | `ESC[?1;2c` | `ESC[?62;22;52c` | `ESC[?62c` | `ESC[?62;…c` |
    /// | DA2 | `ESC[>1;95;0c` | `ESC[>1;10;0c` | — | `ESC[>…;…;0c` |
    ///
    /// (Ghostty's and Warp's DA replies were first read out of their shipped
    /// binaries, where Ghostty's DA1 is `ESC[?62;22c`; asked, Ghostty 1.3.1
    /// answered `ESC[?62;22;52c` and Warp `ESC[?62c`. The XTVERSION column is
    /// measured.)
    ///
    /// All three clauses carry weight, and each excludes something the others
    /// do not:
    ///
    /// - **XTVERSION silence** excludes every terminal that answers it — the
    ///   three above, and kitty, WezTerm, foot and contour besides.
    /// - **DA1 `ESC[?1;2c`** is "VT100 with the Advanced Video Option", a 1978
    ///   feature set. Modern emulators report VT220 or later (`?62`, `?63`,
    ///   `?64`) because applications gate features on it, so this is the clause
    ///   that does most of the work.
    /// - **DA2 `ESC[>1;…;0c`** excludes the multiplexers, which are the real
    ///   collision risk for the DA1 clause: GNU screen also reports VT100+AVO,
    ///   but identifies itself as terminal type 83 (`'S'`), and xterm as 41.
    ///   tmux never reaches here — it is detected from `$TMUX` first — but
    ///   screen is not detected at all, and applying Apple Terminal's
    ///   compensation inside a multiplexer would corrupt its grid.
    ///
    /// The firmware field of DA2 is deliberately **not** pinned to the measured
    /// `95`: it is a version number by definition, and matching it exactly
    /// would mean a macOS update silently switching the compensation back off —
    /// which is precisely the failure this whole path exists to end. The
    /// identifying fields are the terminal type (`1`) and the ROM cartridge
    /// (`0`).
    ///
    /// Before any of them, an XTVERSION answer that starts with the name of a
    /// terminal TUI has measured is that terminal, which says so itself: Warp's,
    /// Ghostty's and iTerm2's, whose Device Attributes are shared.
    package static func nameFromDeviceAttributes(_ identity: TerminalIdentity) -> String? {
        if let version = identity.version {
            let names = [("iTerm2 ", "iTerm.app"), ("ghostty ", "ghostty"), ("Warp(", "WarpTerminal")]
            if let named = names.first(where: { version.hasPrefix($0.0) }) { return named.1 }
        }
        if !identity.answeredVersion,
            identity.primaryAttributes == "\u{1B}[?1;2c",
            let secondary = identity.secondaryAttributes,
            secondary.hasPrefix("\u{1B}[>1;"), secondary.hasSuffix(";0c")
        {
            return "Apple_Terminal"
        }
        if identity.answeredVersion,
            identity.primaryAttributes?.hasPrefix("\u{1B}[?61;") == true,
            let secondary = identity.secondaryAttributes,
            secondary.hasPrefix("\u{1B}[>61;"), secondary.hasSuffix(";1c")
        {
            return "gnome-terminal"
        }
        // xterm.js answers as xterm patch 276 and has no XTVERSION: read from
        // it (`Tools/Web/glyph-probe.html`). A real xterm that old is the only
        // thing this could also name, and one recent enough to matter has
        // moved on from 276.
        if !identity.answeredVersion,
            identity.primaryAttributes == "\u{1B}[?1;2c",
            identity.secondaryAttributes == "\u{1B}[>0;276;0c"
        {
            return "xterm.js"
        }
        // Windows Terminal and the classic console (conhost) are one codebase
        // (`microsoft/terminal`), answer the same DA2, `ESC[>0;10;1c`, and no
        // XTVERSION. Their DA1s part on two attributes (measured 2026-11-16,
        // 1.24.12741.0 and build 26300, `identity_probe.py`): Windows Terminal
        // lists `4`, Sixel, which it draws and conhost does not, and conhost
        // lists `1`, 132 columns, which only a console window can be resized
        // to. A reply listing both, or neither, names neither.
        if !identity.answeredVersion,
            identity.secondaryAttributes == "\u{1B}[>0;10;1c",
            let attributes = Self.primaryAttributeList(identity.primaryAttributes),
            attributes.first == "61"
        {
            switch (attributes.contains("4"), attributes.contains("1")) {
            case (true, false): return "WindowsTerminal"
            case (false, true): return "conhost"
            default: return nil
            }
        }
        return nil
    }

    /// The attributes a Primary Device Attributes reply lists — `["61", "4",
    /// "6", …]` for `ESC[?61;4;6;…c` — or `nil` for anything not shaped as one.
    private static func primaryAttributeList(_ reply: String?) -> [Substring]? {
        guard let reply, reply.hasPrefix("\u{1B}[?"), reply.hasSuffix("c") else { return nil }
        return reply.dropFirst(3).dropLast().split(separator: ";")
    }
}

// MARK: - Seeding what was discovered

extension TerminalHost {

    /// What the startup Device Attributes exchange asked and was told, kept for
    /// the diagnostic surface (``TerminalClient/current``).
    ///
    /// `nil` when the exchange never ran — the environment already named the
    /// host, or we are in a tmux pane, or there is no terminal at all. Nothing
    /// in rendering reads this; the answer itself travels through the
    /// environment (see ``seedDiscoveredHost(_:)``), which is what keeps a
    /// single source of truth for "which terminal is this".
    ///
    /// Written once, by the app's startup (`identify(using:)`, beside its
    /// only caller in App.swift), before anything reads it.
    @MainActor package static var startupIdentity: TerminalIdentity? {
        get { _startupIdentity }
        set { _startupIdentity = newValue }
    }

    /// ``startupIdentity``'s storage: private, under the `package` accessor
    /// (CONTRIBUTING.md, "Crossing a module boundary").
    @MainActor private static var _startupIdentity: TerminalIdentity?
}
