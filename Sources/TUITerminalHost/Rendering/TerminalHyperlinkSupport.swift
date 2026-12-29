//  🖥️ TUI — A Terminal UI framework for Swift
//  TerminalHyperlinkSupport.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUICore

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

// MARK: - The machine a file link names

extension TerminalClient {

    /// The name of the machine this process runs on, as `gethostname` reports
    /// it, read once; `nil` where it cannot be read. A task's
    /// ``localHostNamePin`` answers instead where one is bound.
    ///
    /// What a `file:` hyperlink names as its host (see
    /// ``TerminalHyperlink/localHostName``): over ssh that is the REMOTE
    /// machine, which is the point — a terminal that sees a host other than
    /// its own does not open a same-named file on the user's machine.
    ///
    /// `gethostname` rather than `ProcessInfo.hostName`, which may wait on a
    /// DNS lookup on macOS (a hypothesis, not measured): this is read on the
    /// render path's first link, and the plain system call answers from the
    /// kernel. Read here, above the lower modules, because `TerminalHyperlink`
    /// lives in one (TUICore) that also builds where there is no POSIX.
    package static var localHostName: String? { localHostNamePin ?? processLocalHostName }

    /// A task-local answer for ``localHostName`` — for tests, whose expected
    /// output must not depend on what the machine running them is called:
    /// `TerminalHyperlink` uses a name only when it is a plain host name, so
    /// a test reading the real one passes or fails by the machine's name.
    @TaskLocal static var localHostNamePin: String?

    /// `gethostname`'s answer, read once per process.
    private static let processLocalHostName: String? = readLocalHostName()

    /// One `gethostname` call, its answer as a `String`.
    static func readLocalHostName() -> String? {
        #if canImport(Darwin) || canImport(Glibc) || canImport(Musl)
            var buffer = [CChar](repeating: 0, count: 256)
            guard unsafe gethostname(&buffer, buffer.count) == 0 else { return nil }
            // Up to the terminator, or the whole buffer: POSIX does not
            // promise a terminator when the name was truncated.
            let length = buffer.firstIndex(of: 0) ?? buffer.count
            let bytes = buffer[..<length].map { UInt8(bitPattern: $0) }
            guard let name = String(bytes: bytes, encoding: .utf8), !name.isEmpty else { return nil }
            return name
        #else
            // WebAssembly's wasip1 has no host name to ask for. Windows has one
            // (`GetComputerNameExW`), but Windows Terminal refuses a `file:`
            // link that names any host but `localhost`, its own machine's name
            // included ("This link type is not currently supported"), and
            // opens `file:///C:/…` (the terminal survey's "Paint", measured
            // 2026-11-20): so none is named there.
            return nil
        #endif
    }
}

// MARK: - Which terminals honour OSC 8

extension TerminalClient {

    // Probe: `Tools/TerminalProbes/hyperlink_probe.py` (measured 2026-09-02:
    // DSR after a known-width label wrapped in OSC 8 vs bare — all four macOS
    // hosts swallow every spelling on both screen buffers, including an
    // unimplemented OSC command number). Warp's binary bounds its only
    // hyperlink handling by `"HighlightedLink is not within the alt screen"`.
    // tmux 3.7c gives `hyperlinks` to iTerm2 alone of the four macOS hosts
    // (Ghostty is identified by XTVERSION and still gets nothing). conhost
    // build 26300 measured 2026-11-16. See `Documentation/Terminals/Terminal
    // compatibility survey.md`.
    /// Whether `program` was measured to **honour** OSC 8 hyperlinks — the
    /// terminal stores the destination against those cells, so it can show it
    /// on hover and offer to copy it.
    ///
    /// ## This is a capability, not a quirk — and the difference decides the default
    ///
    /// Everything in ``TerminalQuirks`` is a measured *defect*, so
    /// the governing rule there is "absent evidence otherwise, a terminal
    /// renders correctly": applying a workaround to a host that does not need
    /// it breaks output that was fine. A capability inverts that. Emitting a
    /// sequence a host does not implement is not a workaround applied wrongly —
    /// it is a feature that does nothing — so the question is not "is this host
    /// known to be broken" but "is this host known to be able".
    ///
    /// Hence a default of `false` for ``Program/unidentified``, which is the
    /// opposite of what the quirks table does with the same input, for the same
    /// reason: an unmeasured terminal gets the answer that cannot hurt.
    ///
    /// ## Emitting it is safe everywhere measured, which is what makes this cheap
    ///
    /// A terminal with an OSC parser consumes the whole sequence whether or not
    /// it implements the command. One WITHOUT an OSC parser prints the payload:
    /// the URI sprayed across the row, the cursor left wherever that ended, and
    /// every later write on the row in the wrong column. Every terminal TUI
    /// models swallows OSC 8 cleanly on both screen buffers, so the cost of
    /// being wrong here is a link that does nothing, not a corrupted row. That
    /// is why the table can be generous and why nothing upstream has to ask
    /// before rendering.
    ///
    /// ## The table
    ///
    /// | Host | Honours | Behaviour |
    /// |---|---|---|
    /// | iTerm2 | yes | underlines and opens OSC 8 hyperlinks ("Drawing: Underline OSC 8 hyperlinks") |
    /// | Ghostty | yes | stores links per cell and shows the destination on ⌘-shift-hover (`link-previews`) |
    /// | GNOME Terminal | yes | supports OSC 8 hyperlinks via VTE |
    /// | Windows Terminal | yes | stores OSC 8 links on cells and opens them on Ctrl-click |
    /// | tmux | yes | stores links in its grid (`capture-pane -H`) and forwards them to clients with the `hyperlinks` feature |
    /// | xterm.js | yes | keeps links on cells and delegates activation to its `linkHandler` |
    /// | Apple Terminal | no | swallows the sequence and ignores it |
    /// | Warp | no | swallows the sequence; does not highlight or open OSC 8 links on the alternate screen |
    /// | conhost | no | swallows the sequence and ignores it |
    /// | unidentified | no | an unmeasured host gets the answer that cannot hurt |
    ///
    /// **Warp is a deliberate `false` rather than an unknown.** It swallows the
    /// sequence cleanly, so emitting would be safe — but it does not highlight
    /// or open OSC 8 hyperlinks on the alternate screen, which is the only
    /// buffer a TUI app ever draws into. Claiming support TUI's own users could
    /// not reach is worse than claiming none: it is the difference between
    /// "this terminal does not do that" and "this framework is broken here".
    /// Override it with ``hyperlinkSupport`` if needed.
    ///
    /// **tmux honours it and then decides who else may see it.** It forwards a
    /// link only to clients whose `terminal-features` include `hyperlinks`
    /// (by default iTerm2, not Ghostty). So a link inside tmux inside Ghostty
    /// is stored and never shown until the user adds
    /// `set -ga terminal-features "*:hyperlinks"`. That is tmux's decision to
    /// make and not one an application can override, which is why TUI emits
    /// regardless: the link costs nothing where it is dropped and works
    /// wherever the user has told tmux it can.
    package static func honoursHyperlinks(_ program: Program) -> Bool {
        switch program {
        case .iTerm2, .ghostty, .tmux, .gnomeTerminal, .xtermJS, .windowsTerminal: true
        // conhost swallows the sequence and does nothing with it: no
        // underline, nothing on hover (build 26300, 2026-11-16).
        case .appleTerminal, .warp, .windowsConsole, .unidentified: false
        }
    }

    // Not public (owner, API-SUPPORT, 2026-12-28): what the terminal can do is the person's to say,
    // with `TUI_HYPERLINKS`, since only they can see a wrong yes.
    // An app writes `.terminalHyperlinks(false)`.
    /// Force the answer for the terminal in front of you, whatever was
    /// detected.
    ///
    /// The counterpart of `simulatedQuirks` for the capability half: TUI
    /// has models for a fixed set of measured terminals and there are a great
    /// many more, most of which do support OSC 8. `true` turns links on for a
    /// host with no measurement; `false` turns them off. An app that opens its
    /// own URL scheme, which the terminal would open over the top of its
    /// ``OpenURLAction``, writes `.terminalHyperlinks(false)` instead.
    ///
    /// `nil` (the default) means "use the measured table", unless
    /// `TUI_HYPERLINKS` is set in the environment — `1` for on, `0` for off
    /// — which is how a user turns links on for their own terminal without the
    /// application knowing anything about it.
    @MainActor package static var hyperlinkSupport: Bool? {
        didSet {
            guard hyperlinkSupport != oldValue else { return }
            applyHyperlinkSupport()
        }
    }

    /// Publishes ``hyperlinksSupported`` to
    /// `TerminalHyperlink/isSupported`, which is what the render
    /// path actually reads.
    ///
    /// The twin of ``applyWidthTraits()``, and for the same reason: the
    /// question is answered here, where the host is identified and the process
    /// environment is readable, and the answer is read from a render path that
    /// is not main-actor isolated and could not ask. Called once at startup —
    /// before anything renders — and again from the diagnostic setters, whose
    /// whole point is changing it.
    @MainActor
    package static func applyHyperlinkSupport() {
        TerminalHyperlink.isSupported = hyperlinksSupported
    }

    // Not public. Apps ask the environment's `terminalCapabilities`, which also says when the answer is not yet
    // known. Could be public if an app needs this answer outside a view.
    /// Whether the terminal painting this app's output honours OSC 8 — the
    /// override, then the environment, then the measured table.
    ///
    /// Reads through ``effective``, so ``simulated`` changes this too: a
    /// diagnostic that renders as Apple Terminal gets Apple Terminal's answer,
    /// which is the point of the setting.
    @MainActor package static var hyperlinksSupported: Bool {
        hyperlinksSupported(
            override: hyperlinkSupport, environment: ProcessInfo.processInfo.environment,
            program: effective.program)
    }

    /// The ladder behind ``hyperlinksSupported``, posed on its inputs — the
    /// shape `ColorDepth.detect(environment:)` has — so it can be asked without
    /// setting anything a whole process reads.
    ///
    /// `program` is an autoclosure, read only in the arm that needs it: the
    /// live answer passes `effective.program`, which reads the whole process
    /// environment.
    static func hyperlinksSupported(
        override: Bool?, environment: [String: String], program: @autoclosure () -> Program
    ) -> Bool {
        if let override { return override }
        switch environment["TUI_HYPERLINKS"] {
        case "1": return true
        case "0": return false
        default: return honoursHyperlinks(program())
        }
    }
}
