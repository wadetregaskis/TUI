//  🖥️ TUI — A Terminal UI framework for Swift
//  TerminalClient.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUICore

// The measured disagreements: `Documentation/Terminals/Terminal compatibility survey.md`.
/// Which terminal is painting this app's output, how that was determined, and
/// what has to be done differently because of it.
///
/// Terminals disagree about how far the cursor moves over a grapheme cluster.
/// The disagreements are measured and catalogued, and TUI compensates for them
/// automatically — this type is the public view of that machinery, for apps
/// that want to show the user what was decided, or to compensate a string they
/// are writing to the terminal themselves.
///
/// ## The governing rule
///
/// **Absent explicit evidence otherwise, a terminal is assumed to render
/// correctly.** Every compensation here works around a measured *defect*, so
/// applying one to a terminal that has no such defect would break output that
/// was fine. An unidentified client therefore gets ``Program/unidentified`` and
/// none of its output is repaired — which is a deliberate answer, not a
/// failure. So does a terminal TUI knows only second hand, from another
/// project's table (``profile``, ``Profile/isSecondHand``): naming a
/// terminal never switches a repair on by itself.
///
/// The one thing still emitted for an unidentified host is the chrome-overhang
/// push (`ChromeOverhang.swift`), and it is not an exception to that rule: it
/// repairs no defect of the terminal's, it pays for a claim TUI widened
/// above what every host advances. Omitting it would shear rows on the hosts
/// that can never be measured.
///
/// ```swift
/// let client = TerminalClient.current
/// if client.program == .unidentified {
///     print("Set TUI_TERM_PROGRAM if emoji look misaligned.")
/// }
/// ```
public struct TerminalClient: Sendable, Equatable {

    // An enum, not a struct of constants (the owner's ruling API-PROGRAM,
    // 2026-12-27): the docs say it may grow instead.
    /// A terminal TUI has measured and can compensate for: the closed set of
    /// TUI's models, which grows only when TUI measures another terminal.
    /// One known only second hand is ``unidentified`` here and named by
    /// ``TerminalClient/profile`` instead.
    ///
    /// > Important: This enum may gain cases in any release, and a terminal
    /// > that is ``unidentified`` today may get a case of its own. Give a
    /// > `switch` over it a `default:` wherever one answer suits every terminal
    /// > you don't name. Leave `default:` out only where you want the compiler
    /// > to stop at each new terminal, and expect to add its case when you
    /// > update TUI.
    ///
    /// ```swift
    /// let hint = switch TerminalClient.current.program {
    /// case .tmux: "Press ⌃B, then D, to detach"
    /// default: "Close the window to leave"
    /// }
    /// ```
    ///
    /// To ask what a terminal can do, read
    /// ``EnvironmentValues/terminalCapabilities`` rather than its name.
    public enum Program: String, Sendable, Equatable, CaseIterable {
        /// macOS Terminal.app.
        case appleTerminal
        /// iTerm2.
        case iTerm2
        /// Ghostty.
        case ghostty
        /// Warp.
        case warp
        /// GNOME Terminal (VTE).
        case gnomeTerminal
        // The browser demo lives in `Tools/Web/`.
        /// xterm.js, with its Unicode graphemes addon, as the browser demo
        /// runs it. A page embedding it may load other addons or
        /// none, and nothing here can see which.
        case xtermJS
        /// Windows Terminal. Named by `WT_SESSION`, which it sets in every tab,
        /// or by its Device Attributes.
        case windowsTerminal
        /// The classic Windows console, conhost: the window a console program
        /// opens where Windows Terminal is not the default. Named by its
        /// Device Attributes alone, as it sets nothing in the environment.
        case windowsConsole
        /// A tmux pane. tmux is a compositor, not a passthrough — it parses our
        /// output into its own grid with its own width tables — so it, and not
        /// the terminal attached to it, is the host whose model applies.
        case tmux
        /// Nothing identified the terminal, so it is assumed to render
        /// correctly and its output is left alone.
        case unidentified

        /// The `TERM_PROGRAM`-style name this program is spelled with, or `nil`
        /// for ``unidentified``.
        public var termProgramName: String? {
            switch self {
            case .appleTerminal: "Apple_Terminal"
            case .iTerm2: "iTerm.app"
            case .ghostty: "ghostty"
            case .warp: "WarpTerminal"
            case .gnomeTerminal: "gnome-terminal"
            case .xtermJS: "xterm.js"
            case .windowsTerminal: "WindowsTerminal"
            case .windowsConsole: "conhost"
            case .tmux: "tmux"
            case .unidentified: nil
            }
        }

        /// Resolves a program from a `TERM_PROGRAM`-style name.
        public init(termProgramName: String?) {
            switch termProgramName {
            case "Apple_Terminal": self = .appleTerminal
            case "iTerm.app", "iTerm2": self = .iTerm2
            case "ghostty": self = .ghostty
            case "WarpTerminal": self = .warp
            case "gnome-terminal", "GNOME_Terminal", "vte": self = .gnomeTerminal
            case "xterm.js": self = .xtermJS
            case "WindowsTerminal": self = .windowsTerminal
            case "conhost": self = .windowsConsole
            case "tmux": self = .tmux
            default: self = .unidentified
            }
        }
    }

    // Not public. The record of how the terminal was identified, which changes whenever the detection does.
    // Could be public if an app needs a diagnostic of its own; `TerminalClientQuirks` is the tool for that
    // today.
    /// What named the terminal — the diagnostic half of this type, because the
    /// signals differ sharply in how far they reach.
    package enum Signal: String, Sendable, Equatable {
        /// `TUI_TERM_PROGRAM`, set by the user. The only signal that can
        /// name a host none of the others reach.
        case explicitOverride
        /// `TERM_PROGRAM`, set by the terminal. Authoritative, but **does not
        /// survive an ssh hop**: it is not an `LC_*` variable, and OpenSSH
        /// forwards only `LANG` and `LC_*`.
        case termProgram
        /// `LC_TERMINAL`, set by iTerm2. Does survive an ssh hop, because
        /// `LC_*` is forwarded.
        case forwardedLocale
        /// `TERM` named the terminal. Survives ssh — the termtype travels in
        /// the `pty-req` (RFC 4254 §6.2) — but only a few terminals set a
        /// value that names exactly one of them; most report a generic
        /// `xterm-256color` that names nothing.
        case termType
        /// The terminal said so itself when the app started and asked it (its
        /// version, or its Device Attributes), where the environment named
        /// another or none. Survives any number of hops — the question goes to
        /// the terminal itself.
        case deviceAttributes
        /// `$TMUX`, or tmux naming itself in `TERM_PROGRAM`.
        case tmuxSession
        /// Nothing named it.
        case none
    }

    /// The terminal painting this app's output — or the one being simulated,
    /// where `TUI_TERM_PROGRAM` names one.
    public internal(set) var program: Program

    /// Which terminal TUI named, and how it knows it: the measured
    /// ``program``'s profile, or, where that is ``Program/unidentified``, a
    /// terminal known only second hand (``Profile/isSecondHand``, unverified
    /// by TUI), or no terminal at all.
    public internal(set) var profile: Profile

    /// What named it.
    package let namedBy: Signal

    /// The raw `TERM_PROGRAM`-style name found, whether or not it is one TUI
    /// recognises. A name here with ``program`` still ``Program/unidentified``
    /// means the terminal said who it was and TUI has no measurements for
    /// it — the one case where a diagnostic is genuinely worth showing a user.
    public let name: String?

    /// The terminal's Primary Device Attributes reply (`ESC[?…c`), if it was
    /// asked and answered.
    package let primaryDeviceAttributes: String?

    /// The terminal's Secondary Device Attributes reply (`ESC[>…c`), if asked
    /// and answered.
    package let secondaryDeviceAttributes: String?

    /// Whether the terminal answered XTVERSION when asked. Apple Terminal
    /// answers none, which is one of the three clauses that identifies it.
    package let answeredVersionQuery: Bool

    /// Whether the terminal was asked at all. `false` when `TUI_TERM_PROGRAM`
    /// named it, or when there is no terminal.
    ///
    /// Asked is not answered — see ``answered``.
    package let wasAsked: Bool

    /// Whether the exchange completed: the DSR fence, sent last, came back.
    /// `true` means every earlier query either answered or declined to;
    /// `false` with ``wasAsked`` means the deadline passed first — a laggy
    /// hop, or a host that answers no DSR — and any device-attribute reply
    /// held here arrived before it did.
    package let answered: Bool

    /// The terminal hosting this process.
    @MainActor
    public static var current: Self {
        detected(environment: ProcessInfo.processInfo.environment, identity: TerminalHost.startupIdentity)
    }

    /// The terminal `environment` and its own answers name, posed on its
    /// inputs: ``current`` for a test to ask.
    static func detected(environment raw: [String: String], identity: TerminalIdentity?) -> Self {
        let environment = TerminalHost.environment(raw, answeredBy: identity)
        let program: Program = TerminalHost.detectProgram(environment: environment)
        // Only where the answer decided: one that agrees with the environment
        // leaves the name to the variable that gave it.
        let answered = program != .unidentified && program != TerminalHost.detectProgram(environment: raw)
        // Inside GNU screen or zellij the environment's names are the outer
        // terminal's, which the resolver does not take (`hostProgram`), so
        // they are not shown as this host's either.
        let forced = environment["TUI_TERM_PROGRAM"]?.isEmpty == false
        let keeperHidesNames = !forced && TerminalHost.isInsideSessionKeeper(environment: environment)
        let signal: Signal =
            if answered {
                .deviceAttributes
            } else if program == .tmux {
                .tmuxSession
            } else if forced {
                .explicitOverride
            } else if keeperHidesNames {
                .none
            } else if environment["TERM_PROGRAM"]?.isEmpty == false {
                .termProgram
            } else if let forwarded = environment["LC_TERMINAL"], !forwarded.isEmpty,
                TerminalHost.hostProgram(environment: ["LC_TERMINAL": forwarded]) != nil
            {
                // Recognised only: an LC_TERMINAL naming a terminal with no
                // model here did not name THIS host, and the resolver falls
                // through past it to TERM, so this must too.
                .forwardedLocale
            } else if program != .unidentified, environment["TERM"]?.isEmpty == false {
                .termType
            } else {
                .none
            }

        return Self(
            program: program,
            profile: TerminalHost.detectProfile(environment: environment, identity: identity),
            namedBy: signal,
            name: program.termProgramName ?? (keeperHidesNames ? nil : environment["TERM_PROGRAM"])
                ?? environment["TUI_TERM_PROGRAM"],
            primaryDeviceAttributes: identity?.primaryAttributes,
            secondaryDeviceAttributes: identity?.secondaryAttributes,
            answeredVersionQuery: identity?.answeredVersion ?? false,
            wasAsked: identity != nil,
            answered: identity?.sawFence ?? false)
    }

    // MARK: - Rendering as another client

    // Not public. Drawing as another terminal is a diagnostic, and `TUI_TERM_PROGRAM` does it without code.
    // Could be public if an app needs a "draw as" setting of its own.
    /// Render as though the host were this program, whatever was detected.
    ///
    /// For diagnostics and demonstration — `TerminalClientQuirks` is built
    /// around it — not for production use: setting it makes TUI compensate
    /// for defects the terminal in front of you may not have, which is exactly
    /// what the detection exists to avoid. `nil` (the default) means "use what
    /// was detected", and is the only setting an app should ship with.
    ///
    /// It applies process-wide and takes effect on the next frame, triggering a
    /// full repaint so rows whose text has not changed still pick up the new
    /// terminal model's compensation.
    ///
    /// ```swift
    /// TerminalClient.simulated = .appleTerminal   // see Apple Terminal's workarounds
    /// TerminalClient.simulated = nil              // back to what was detected
    /// ```
    @MainActor package static var simulated: Program? {
        didSet {
            // The claim follows the host, so simulating a different one changes
            // how wide clusters measure — and every memoized measurement taken
            // under the old claim is now wrong. Republishing the traits and
            // dropping those memos is what makes the picker honest rather than
            // half-applied.
            guard simulated != oldValue else { return }
            applyWidthTraits()
            // Hyperlinks follow the host too — simulating a terminal that does
            // not honour them has to stop them being emitted, or the picker is
            // half-applied in the other direction.
            applyHyperlinkSupport()
        }
    }

    /// Render with this hand-built set of workarounds, whatever was detected.
    ///
    /// Outranks ``simulated``, and exists for the case that type cannot serve:
    /// a terminal TUI has no model for. Toggling the switches in
    /// ``TerminalQuirks`` and watching the screen is how a new
    /// terminal's model gets discovered in the first place — see the Custom
    /// screen of the `TerminalClientQuirks` app, which does exactly that and
    /// exports the result.
    ///
    /// Like ``simulated``, this is a diagnostic. `nil` is the only value a
    /// shipping app should have.
    @MainActor package static var simulatedQuirks: TerminalQuirks? {
        didSet {
            // Two of the switches change what a cluster CLAIMS, not just how
            // it is emitted (software ZWJ decomposition, skin-tone
            // separation), so the traits must follow the switches exactly as
            // they follow a simulated program.
            guard simulatedQuirks != oldValue else { return }
            applyWidthTraits()
        }
    }

    /// Whether the terminal draws bold visibly, as a heavier weight or a
    /// brighter ink: what a cursor row breathes with where there is no colour
    /// to breathe (`RowBackground`).
    ///
    /// Every program TUI has measured does (`bold_bright_card.py`: iTerm2
    /// brightens, Apple Terminal, Ghostty and Warp thicken, and tmux passes it
    /// through to whichever of them it is drawn in). An unidentified terminal
    /// may be anything down to one that ignores SGR 1, so it is not assumed to.
    @MainActor package static var drawsBold: Bool {
        drawsBoldPin ?? (effective.program != .unidentified)
    }

    /// A task-local answer for ``drawsBold`` — for tests, which must not write
    /// the process-wide ``simulated`` program while other suites run.
    @TaskLocal package static var drawsBoldPin: Bool?

    /// The program whose model is actually being applied: ``simulated`` when
    /// one is set, and the detected client otherwise.
    @MainActor package static var effective: Self {
        guard let simulated else { return current }
        var client = current
        client.program = simulated
        client.profile = .measured(simulated)
        return client
    }

    // MARK: - Width traits

    // Measured on the alternate screen 2026-08-26; the chrome overhang card-read
    // 2026-09-04.
    /// How wide this program draws the clusters TUI used to substitute away.
    ///
    /// The claim follows the host so that the layout can allocate what a
    /// cluster really occupies, instead of the cluster being cut down to fit a
    /// claim — see ``TerminalWidthTraits`` for why that trade was
    /// worth reversing.
    ///
    /// Measured on the alternate screen. The two cluster classes
    /// are self-consistent host behaviours, meaning paint equals advance, so a
    /// matching claim needs no compensation at all: the CUF machinery simply
    /// stops firing for those classes.
    ///
    /// ``TerminalWidthTraits/chromeOverhang`` is the opposite kind of entry and
    /// the reason that sentence is no longer about all of them: it names the
    /// glyphs where paint and advance DIVERGE on this host (ink two cells,
    /// cursor one, read off a test card), so the claim it publishes is
    /// deliberately wider than the advance and the ECH+CUF walk fires for
    /// exactly those glyphs.
    package static func widthTraits(of program: Program) -> TerminalWidthTraits {
        switch program {
        case .appleTerminal:
            // The claims for the two classes whose emission the walk REWRITES,
            // because for them the claim must match the rewritten form, not
            // the composed cluster:
            //
            // - Skin tones are emitted as base + ZWNJ + modifier (the ZWNJ
            //   occupying its own column), so 🤙🏽 claims 5. A
            //   text-presentation base (☝🏻 ⛹🏾) is promoted with VS-16 first
            //   and claims 5 too — the bare rewrite measured misaligned, and
            //   the pull-back it shipped with re-rendered the cluster as the
            //   bare narrow glyph with a blank cell beside it (2026-08-28).
            // - Emoji ZWJ sequences are emitted as their segments with the
            //   joiners removed, so 👨‍👩‍👧‍👦 claims 8 and ❤️‍🔥 claims 4.
            //
            // Both reverse the earlier "not widened" decision, which kept the
            // composed cluster and repaired the cursor with CUB: measured on
            // the treatment cards (2026-08-27), every cursor-move repair
            // either re-rendered the cluster stripped (CUB, DCH), displaced
            // later absolute positioning on the row by the cluster's
            // stored-width surplus, or wrapped a full-width row. The rewrites
            // are the treatments with nothing measurably wrong — at the cost
            // of component glyphs instead of composed ones, and one blank
            // column inside a separated skin tone.
            // Its chrome, in contrast, is contained: the overhang card read
            // 2026-09-04 marked no flank on any of the 29 rows.
            //
            // Text clusters advance per code point (स्त्र 3, स्त्री 4; DSR on
            // the primary screen 2026-09-04 and both screens 2026-10-19), so
            // they claim the scalars' sum — see `TerminalWidthTraits.TextClusters`.
            TerminalWidthTraits(
                zwjSequences: .decomposedDroppingJoiners,
                skinTone: .separated,
                textClusters: .perCodePoint)
        case .iTerm2:
            // Chrome contained here too — same card, same date. Text clusters
            // per code point, as on Apple Terminal (3.6.11, 3.7.4 and 3.7.6
            // all advance स्त्र 3; 3.7.6 measured on both screens 2026-10-19).
            TerminalWidthTraits(
                zwjSequences: .composed, skinTone: .detachedOnBMPBases,
                textClusters: .perCodePoint)
        case .ghostty:
            // The one host that composes every cluster — and the one whose ↵
            // (U+21B5) paints over its right-hand neighbour, which is a
            // separate question from composition and the only row the overhang
            // card marked here (2026-09-04). Warp smears seven OTHER glyphs
            // and not this one, which is why the set follows the host.
            //
            // Text clusters stay clustered: with DEC mode 2027 set — which
            // startup sets here when it is off (`TerminalModeQuery`) — Ghostty
            // advances स्त्र 2 on both screens (2026-10-19). With the mode
            // left reset — startup sets it whenever Ghostty reports it can —
            // these rows are unmeasured.
            TerminalWidthTraits(chromeOverhang: .returnArrow)
        case .warp:
            // Dropping rather than keeping the joiners (changed 2026-08-28):
            // Warp never composes a ZWJ sequence — it draws the components
            // with each kept joiner occupying a blank column between them —
            // so removing the joiners removes the gaps and nothing else.
            // Card-measured: every dropped form renders the same components
            // adjacent, nets exactly the segment sum (👨‍👩‍👧‍👦 8, 👩🏽‍🚀 6,
            // ❤️‍🔥 4, 🏳️‍🌈 4), and lands sequential AND absolute followers
            // true. The user judged the dropped forms strictly superior.
            //
            // Its chrome smears in the other direction from Ghostty's: ⎋ ⏎ ⌫
            // ⌦ ␣ ⌥ ⌘ paint onto the flank, ↵ does not (card-read 2026-09-04).
            //
            // Text clusters per code point, as on Apple Terminal (v0.2026.09.02
            // primary, v0.2026.09.30 both screens: स्त्र 3, स्त्री 4).
            TerminalWidthTraits(
                zwjSequences: .decomposedDroppingJoiners,
                skinTone: .detached,
                chromeOverhang: .keyboardSymbols,
                textClusters: .perCodePoint)
        case .gnomeTerminal:
            // Measured on GNOME Terminal 3.56.2 (VTE 0.80.1), 2026-10-23:
            // - ZWJ sequences decompose into their segments (joiners take 0 columns).
            // - Skin tones detach into base + swatch for all bases (claimed detached).
            // - Chrome ink is contained inside the single cell it advances.
            // - Text clusters advance per code point (स्त्र 3, स्त्री 4).
            TerminalWidthTraits(
                zwjSequences: .decomposedDroppingJoiners,
                skinTone: .detached,
                textClusters: .perCodePoint)
        case .xtermJS:
            // With the graphemes addon it composes ZWJ sequences and merges
            // skin tones (`xtermjs-6.0.0-graphemes-advance.json`). Its chrome's
            // ink is unread, so it takes `.contained` with the other unread
            // hosts. Text clusters are neither of TUI's prices: it advances
            // स्त्र and स्त्री both 3 and कि 1, so the first over-advances by
            // one and the second is squared by a CUF.
            .composing
        case .windowsTerminal:
            // Measured on 1.24.12741.0, both screens, 2026-11-16: it clusters
            // graphemes (DEC mode 2027, permanently set), composes ZWJ
            // sequences, merges skin tones and advances स्त्र 2 — every class
            // as the composing traits price it. Its chrome's ink is unread, so
            // `.contained` with the other unread hosts.
            .composing
        case .windowsConsole:
            // Measured on build 26300, both screens, 2026-11-16: it clusters
            // nothing, and every code point takes a cell (two when wide). A ZWJ
            // sequence's joiners each take one, so the walk drops them and the
            // segments are priced as drawn; a skin tone is its base and a
            // two-cell swatch; and a text cluster advances by its code points,
            // स्त्र 5 against the 3 of TUI's per-code-point price, which gives
            // a virama no cell. That last gap, and every combining mark's, is
            // an over-advance no CUF repairs: see the survey.
            TerminalWidthTraits(
                zwjSequences: .decomposedDroppingJoiners,
                skinTone: .detached,
                textClusters: .perCodePoint)
        case .tmux:
            // NOT widened, deliberately. Measured 2026-08-26, tmux 3.7b does
            // not split by base plane the way iTerm2 does: 👍🏽 🙏🏽 👋🏽 merge
            // to 2 while 🤙🏽 🤚🏽 — also SMP — detach to 4, and ☝🏽 is 4 where
            // a base-plus-two rule predicts 3. The whole modifier-base set
            // was then swept on 2026-08-28 (`Character.tmuxMergedToneBases`:
            // 70 of 134 merge, 64 detach — per codepoint, with no clean rule;
            // the "where tmux's Unicode data has a modifier base" hypothesis
            // recorded here at the time was ALSO wrong, since Unicode-6.0
            // Santa detaches while the Unicode-10.0 🧍…🧝 run merges). The
            // strip now follows that measured set (`.keepingTmuxMerged` when
            // every attached client renders kept tones), and this enum stays
            // narrow: a widened claim would have to be wrong in one direction
            // or the other for half the set, and stripping aligns rows.
            //
            // Its chrome ink is unread — the overhang card was run on the four
            // native hosts, not inside a compositor — so it takes `.contained`
            // with every other unmeasured host.
            //
            // Text clusters stay clustered although tmux advances per code
            // point (DSR, 3.7c, both screens, 2026-10-19): its own table gives
            // a SPACING vowel sign no cell, so कि is 1 and स्त्री 3 there, and
            // `.perCodePoint` — TUI's per-scalar widths — would be wrong
            // for those in the other direction. A tmux pricing of its own is
            // the open half (decisions B-WIDTHS-2).
            .composing
        case .unidentified:
            // A terminal with no measurements is assumed to compose, for the
            // same reason it is assumed to render correctly — and its chrome
            // is assumed CONTAINED, which is the same reasoning pointed at the
            // one class where TUI's claim is deliberately wider than the
            // advance. Widening here would scatter a blank cell after every
            // shortcut glyph on a host where nobody has seen the defect, and
            // the two hosts that do have it disagree about which glyphs.
            .composing
        }
    }

    /// Publishes the effective width traits process-wide: the hand-built
    /// quirk set's implied claims when one is being explored, the identified
    /// (or simulated) host's otherwise.
    ///
    /// Called once at startup, before the first frame, so every layout pass and
    /// emitted row reads the active host's width claims — and again by the
    /// diagnostic setters, whose whole point is changing them.
    @MainActor
    package static func applyWidthTraits() {
        TerminalWidthTraits.current =
            simulatedQuirks?.widthTraits ?? widthTraits(of: effective.program)
    }

    // MARK: - The models

    // The gap is the subject of `Documentation/Terminals/Terminal compatibility survey.md`.
    // Not public. The per-terminal cursor model, which changes with every measurement. Could be public, without
    // the terminal as a parameter, if an app that writes to the terminal itself needs its text compensated.
    /// How many cells `cluster` actually moves the cursor on `program`, which
    /// is not always the ``Character/terminalWidth`` it is
    /// laid out as.
    ///
    /// The gap between the two matters because a glyph painted two cells
    /// wide that advances the cursor one drags everything after it on the row a
    /// cell to the left.
    ///
    /// ``Program/unidentified`` answers ``Character/terminalWidth``,
    /// because a terminal we have no measurements for is assumed to advance the
    /// way it paints.
    package static func cursorAdvance(of cluster: Character, on program: Program) -> Int {
        switch program {
        case .appleTerminal: cluster.terminalAppCursorAdvance
        case .iTerm2: cluster.iTerm2CursorAdvance
        case .ghostty: cluster.ghosttyCursorAdvance
        case .warp: cluster.warpCursorAdvance
        case .gnomeTerminal: cluster.gnomeTerminalCursorAdvance
        case .xtermJS: cluster.xtermJSCursorAdvance
        case .windowsTerminal: cluster.windowsTerminalCursorAdvance
        case .windowsConsole: cluster.windowsConsoleCursorAdvance
        case .tmux: cluster.tmuxCursorAdvance
        case .unidentified: cluster.unidentifiedHostCursorAdvance
        }
    }

    /// Strips Fitzpatrick modifiers only when the layout's claim cannot hold
    /// them.
    ///
    /// The strip exists because a detached modifier over-advances past a 2-cell
    /// claim and drags the rest of the row left. Once
    /// ``TerminalWidthTraits`` gives the cluster the cells it really
    /// occupies, there is nothing to over-advance past and the modifier can
    /// stay — which matters, because stripping it is not a rendering compromise
    /// but a change to what the user wrote.
    ///
    /// So the question is about the CLAIM in force, not about the program: a
    /// caller who reaches ``compensating(_:for:tmuxSkinTones:)``
    /// without startup having published the host's traits still gets the old,
    /// safe behaviour.
    private static func strippingSkinTonesIfUnclaimed(
        _ text: String, scope: String.SkinToneFallbackScope = .all
    ) -> String {
        TerminalWidthTraits.current.skinTone == .merged
            ? text.withSkinToneFallback(scope: scope) : text
    }

    /// `text` with `program`'s cursor-advance divergences compensated for.
    ///
    /// The single place the per-host model is chosen — the renderer builds
    /// every row through this same function rather than a copy of it, so the
    /// public entry point and live output stay in sync.
    ///
    /// - Parameters:
    ///   - text: a whole row, or a fragment of one.
    ///   - program: the terminal that will paint it.
    ///   - tmuxSkinTones: which skin-tone bases to strip under tmux. tmux
    ///     merges 70 of the 134 modifier bases into exactly the two cells we
    ///     claim and detaches the rest (a per-codepoint fact — see
    ///     `Character.tmuxMergedToneBases`), so whether the
    ///     merged ones can be KEPT depends on which clients are attached.
    package static func compensating(
        _ text: String,
        for program: Program,
        tmuxSkinTones: String.SkinToneFallbackScope = .all
    ) -> String {
        compensating(text, for: program, tmuxSkinTones: tmuxSkinTones, tmuxWidensVariationSelectors: true)
    }

    /// ``compensating(_:for:tmuxSkinTones:)``, for either setting of tmux's
    /// server option `variation-selector-always-wide`: whether tmux widens a
    /// one-cell cluster carrying U+FE0F to two cells (on, tmux's default), or
    /// joins the selector without widening it (off). The run loop passes what
    /// tmux answers (``TerminalHost/tmuxWidensVariationSelectors()``); off
    /// tmux it changes nothing.
    package static func compensating(
        _ text: String,
        for program: Program,
        tmuxSkinTones: String.SkinToneFallbackScope,
        tmuxWidensVariationSelectors: Bool
    ) -> String {
        switch program {
        case .tmux:
            // FIRST, because tmux is a compositor: ITS grid is what our output
            // lands in, so the outer terminal's quirks apply to tmux's output,
            // not ours.
            return strippingSkinTonesIfUnclaimed(text, scope: tmuxSkinTones)
                .withTmuxCursorCompensation(widensVariationSelectors: tmuxWidensVariationSelectors)
        case .appleTerminal:
            return text.withTerminalAppCursorCompensation()
        case .iTerm2:
            return strippingSkinTonesIfUnclaimed(text).withITerm2CursorCompensation()
        case .ghostty:
            // Ghostty needs no skin-tone strip — it is the only measured
            // terminal that merges Fitzpatrick clusters into the two cells the
            // layout claims — but under-advances its VS-15 chrome glyphs and SF
            // Symbols.
            return text.withGhosttyCursorCompensation()
        case .warp:
            // Warp draws skin tones as base + swatch exactly like iTerm2, then
            // needs a CUF for its lone-regional-indicator under-advance.
            return strippingSkinTonesIfUnclaimed(text).withWarpCursorCompensation()
        case .gnomeTerminal:
            return strippingSkinTonesIfUnclaimed(text).withGnomeTerminalCursorCompensation()
        case .xtermJS:
            return text.withXtermJSCursorCompensation()
        case .windowsTerminal:
            return text.withWindowsTerminalCursorCompensation()
        case .windowsConsole:
            return strippingSkinTonesIfUnclaimed(text).withWindowsConsoleCursorCompensation()
        case .unidentified:
            // Not "no compensation" any more, but "no HOST compensation". An
            // unidentified terminal is still assumed to have no defects of its
            // own; the chrome-overhang class is not one of its defects but the
            // price of a claim TUI widened, so it is owed wherever that
            // claim is in force — see
            // ``String/withChromeOverhangCompensation()``. Under this host's
            // own traits nothing is widened, so this returns `text` unchanged;
            // it does the work when a diagnostic pinned another host's claims.
            return text.withChromeOverhangCompensation()
        }
    }
}
