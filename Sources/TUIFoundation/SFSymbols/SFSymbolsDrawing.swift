//  🖥️ TUI — A Terminal UI framework for Swift
//  SFSymbolsDrawing.swift
//
//  Whether SF Symbols are drawn at all: decided once, at launch, from the
//  user's `TUI_SF_SYMBOLS`, else from the font on this Mac where the user is
//  provably at it, and carried in the environment, where an app can say
//  otherwise for any part of itself (owner ruling O-16 (a+c), 2026-11-21).
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUICore

// MARK: - The environment value

extension EnvironmentValues {
    private struct DrawsSFSymbolsKey: EnvironmentKey {
        /// The font's word alone: a headless render or a test, which no launch
        /// decided for, draws what its host's font can, as every view did before
        /// the launch decision. The app runner writes its decision over this
        /// (``TerminalClient/drawsSFSymbolsAtLaunch(environment:fontAvailable:isLocal:)``).
        static let defaultValue = SFSymbol.isFontAvailable
    }

    // None drawn over ssh, mosh or a session keeper: owner ruling O-16,
    // 2026-11-21.
    /// Whether SF Symbols are drawn here — a TUI-specific value with no SwiftUI
    /// counterpart, SwiftUI's symbols being artwork that always draws.
    ///
    /// A terminal draws a symbol as a character of the SF Symbols font, which
    /// shows only where the font of the terminal in front of the user has it.
    /// Where this is `false`, ``Label/init(_:systemImage:)-(LocalizedStringKey,_)``
    /// shows its title alone, ``Image/init(systemName:)`` draws nothing, a tab
    /// shows its title without its symbol, and a file panel draws its other
    /// icons. Where it is `true`, every symbol the name table knows is drawn:
    /// on Apple platforms, since the table is compiled in only there.
    ///
    /// An app runs with the decision made at launch:
    ///
    /// - `TUI_SF_SYMBOLS=1` draws symbols, and `TUI_SF_SYMBOLS=0` never does:
    ///   for a terminal over ssh whose own font has them, or one locally that
    ///   draws them badly.
    /// - Unset, symbols are drawn where the SF Symbols font is installed on
    ///   this Mac and the user is provably at this Mac (the strict test the
    ///   clipboard uses). Over ssh, mosh or a session keeper the font that
    ///   counts is the one on the user's own machine, which TUI cannot see, so
    ///   none are drawn.
    ///
    /// Set it to say otherwise for a view and everything in it:
    ///
    /// ```swift
    /// ContentView()
    ///     .environment(\.drawsSFSymbols, false)   // titles, never symbols
    /// ```
    ///
    /// Outside an app's run — a headless render, a test — it is whether this
    /// Mac has the font.
    public var drawsSFSymbols: Bool {
        get { self[DrawsSFSymbolsKey.self] }
        set { self[DrawsSFSymbolsKey.self] = newValue }
    }
}

// MARK: - Asked of a name

extension SFSymbol {
    /// Whether the named symbol appears on screen where
    /// ``EnvironmentValues/drawsSFSymbols`` is `drawingSymbols`: symbols are
    /// drawn there and the name maps to a glyph. What every view that draws a
    /// symbol asks, so all of them fall back alike.
    ///
    /// ``canRender(named:)`` is the same question of this Mac's font, which
    /// the environment's value is decided from at launch.
    ///
    /// - Parameters:
    ///   - name: The SF Symbol name, e.g. `"star.fill"`.
    ///   - drawingSymbols: The environment's ``EnvironmentValues/drawsSFSymbols``.
    package static func draws(named name: String, drawingSymbols: Bool) -> Bool {
        drawingSymbols && glyph(named: name) != nil
    }
}

// MARK: - The launch decision

extension TerminalClient {
    /// What `TUI_SF_SYMBOLS` asks of `environment`: `true` for `1`, `false`
    /// for `0`, and `nil` where it is unset or anything else.
    package static func sfSymbolsRequested(environment: [String: String]) -> Bool? {
        switch environment["TUI_SF_SYMBOLS"] {
        case "1": true
        case "0": false
        default: nil
        }
    }

    /// Whether an app draws SF Symbols, decided once at launch: the user's
    /// `TUI_SF_SYMBOLS` where it says, else whether this Mac has the font
    /// and the user is provably at it (``SessionLocality/isLocal()``, asked
    /// only where the font is there to draw with). The app runner writes it
    /// into every frame's root as ``EnvironmentValues/drawsSFSymbols``.
    ///
    /// - Parameters:
    ///   - environment: The environment the app was started in.
    ///   - canHaveFont: Whether this platform can ever have the SF Symbols
    ///     font (``SFSymbol/canHaveFont``). When `false` (Linux, Windows), the
    ///     default `fontAvailable` is a cheap constant `false`, so checking it
    ///     first avoids walking the process ancestry in `isLocal()`.
    ///   - fontAvailable: Whether this Mac has the SF Symbols font. Evaluated
    ///     only when `TUI_SF_SYMBOLS` leaves the question open — and on
    ///     platforms with a real font probe outside tmux, only after
    ///     `isLocal()` confirms a local session — so remote and explicitly
    ///     configured launches skip the CoreText font search.
    ///   - isLocal: Whether the user is at this machine: inside tmux it asks
    ///     tmux for its clients, which is why it is asked once.
    package static func drawsSFSymbolsAtLaunch(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        canHaveFont: Bool = SFSymbol.canHaveFont,
        fontAvailable: @autoclosure () -> Bool = SFSymbol.isFontAvailable,
        isLocal: () -> Bool = { SessionLocality.isLocal() }
    ) -> Bool {
        if let requested = sfSymbolsRequested(environment: environment) { return requested }
        // On platforms without CoreText + AppKit (Linux, Windows) the default
        // `fontAvailable` is a constant `false`; checking it first avoids
        // walking the process ancestry in `SessionLocality.isLocal()`. Inside
        // tmux `isLocal()` spawns a subprocess, so check the font first there
        // too. On macOS outside tmux `isLocal()` reads only the process table,
        // so check locality first to skip CoreText's font search over ssh.
        if !canHaveFont || environment["TMUX"]?.isEmpty == false {
            return fontAvailable() && isLocal()
        }
        return isLocal() && fontAvailable()
    }
}
