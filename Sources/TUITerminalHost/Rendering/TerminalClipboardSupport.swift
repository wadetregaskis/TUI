//  🖥️ TUI — A Terminal UI framework for Swift
//  TerminalClipboardSupport.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUICore

// MARK: - Which terminals put an OSC 52 write on the clipboard

extension TerminalClient {

    // Not public. Apps ask the environment's `terminalCapabilities`, which also says when the answer is not yet
    // known. Could be public if an app needs this answer outside a view.
    /// How far a terminal can be trusted to put an OSC 52 write on the
    /// clipboard of the machine the user is at.
    ///
    /// OSC 52 (`ESC ] 52 ; c ; <base64> ESC \`) is how a program asks the
    /// terminal to set the clipboard. It is the one route to the user's
    /// clipboard that works over ssh, because the terminal acting on it runs
    /// on the user's machine. No terminal acknowledges the write, though, so
    /// whether it happened is known only from what the terminal is documented
    /// or measured to do.
    package enum ClipboardWriteSupport: Sendable, Equatable {
        // Probe: `Tools/TerminalProbes/clipboard_probe.py`; recorded in
        // `Documentation/Terminals/Terminal compatibility survey.md`.
        /// The terminal writes it by default, as documented or measured.
        case honoured

        /// The terminal may write it: a setting decides, as iTerm2's
        /// "Applications in terminal may access clipboard" does; or the
        /// terminal says it can in its Device Attributes; or tmux, told to
        /// with `set-clipboard on`, or GNU screen or tmux, through their
        /// passthroughs, pass it on to whatever terminal they are drawn in.
        case unconfirmed

        /// The terminal is not known to write it.
        case unsupported
    }

    // Owner's ruling D4X-LOCALITY (2026-10-23): wrap OSC 52 for a session keeper's
    // passthrough. Probe: `Tools/TerminalProbes/keeper_passthrough_probe.py`.
    /// How an OSC 52 write is wrapped to reach the terminal past a session
    /// keeper that would otherwise drop it. Measured with
    /// `keeper_passthrough_probe.py` against GNU screen 4.00.03 and tmux 3.7c, each driven on a scripted
    /// terminal (the survey's "OSC 52 through screen and tmux").
    package enum ClipboardPassthrough: Sendable, Equatable {
        /// As it is: no keeper stands in the way, or tmux passes the bare
        /// write on itself (`set-clipboard on`).
        case none

        /// GNU screen's DCS passthrough: the write, BEL-terminated, cut into
        /// `ESC P … ESC \` strings of at most 256 bytes each. screen passes
        /// each string's contents on as they are, drops a bare write, and
        /// drops a DCS of more than 256 bytes whole (measured: 256 passes, 260
        /// does not; a 64 KiB write in 256-byte strings arrives whole).
        case screen

        /// tmux's passthrough, `ESC P tmux; … ESC \` with every ESC inside
        /// doubled, which tmux passes on only under `allow-passthrough` (`on`
        /// or `all`; `off` by default since 3.3). Measured: dropped under
        /// `off`, passed on under `on`, 64 KiB arriving whole.
        case tmux
    }

    /// What the ladder says about a copy sent by OSC 52: how far the terminal
    /// can be trusted with it, and how to wrap it to get there.
    package struct ClipboardDelivery: Sendable, Equatable {
        /// How far the terminal can be trusted with the write.
        package var support: ClipboardWriteSupport

        /// How the write is wrapped on its way.
        package var passthrough: ClipboardPassthrough

        /// The most bytes one OSC 52 write may take, its `ESC ] 52 ; c ;` and
        /// `ESC \` included, for the terminal to put it on the clipboard: a
        /// larger one it drops, leaving the clipboard as it was
        /// (``largestClipboardWrite(of:)``). `nil` where no limit is measured.
        package var largestWrite: Int?

        package init(
            _ support: ClipboardWriteSupport, passthrough: ClipboardPassthrough = .none, largestWrite: Int? = nil
        ) {
            self.support = support
            self.passthrough = passthrough
            self.largestWrite = largestWrite
        }
    }

    /// The most bytes one OSC 52 write to `program` may take for the
    /// clipboard to get it (``ClipboardDelivery/largestWrite``), or `nil`
    /// where none is measured.
    ///
    /// Windows Terminal and conhost drop a larger write whole and say nothing,
    /// so a copy over it would be one the user believes they made. Measured
    /// with `clipboard_probe.py` (`PROBE_CEILING_KIB`); see the survey's
    /// "Windows Terminal and the classic console".
    static func largestClipboardWrite(of program: Program) -> Int? {
        switch program {
        case .windowsTerminal, .windowsConsole: windowsClipboardWriteBytes
        default: nil
        }
    }

    // Measured 2026-11-17.
    /// ``largestClipboardWrite(of:)`` for Windows Terminal and conhost:
    /// `ESC ] 52 ; c ;`, 32,756 bytes of base64 (24,567 of text) and `ESC \`.
    /// Measured to the byte (Windows Terminal 1.25.3131.0 and
    /// conhost build 26300, the same in both): that write arrives whole, and
    /// the next base64 can be, 32,760 bytes, leaves the clipboard as it was.
    static let windowsClipboardWriteBytes = 7 + 32_756 + 2

    // Probes: `Tools/TerminalProbes/clipboard_probe.py` (host rows and tmux)
    // and `Tools/TerminalProbes/keeper_passthrough_probe.py` (GNU screen and
    // tmux passthroughs — measures what keepers pass on, not what a terminal
    // then does). Measured versions: Ghostty 1.3.1 (2026-10-19), Windows
    // Terminal 1.24.12741.0 / 1.25.3131.0 (2026-11-16, size limit 2026-11-17),
    // conhost build 26300 (2026-11-16 and 2026-11-17), iTerm2 3.7.6
    // (2026-10-19), tmux 3.7c, GNU screen 4.00.03, Apple Terminal 455.1
    // (2026-10-19), Warp v0.2026.09.30 (2026-10-19; DA1 `ESC[?62c` lists no
    // `52`). The record: `Documentation/Terminals/Terminal compatibility
    // survey.md`, "OSC 52 clipboard writes" and "OSC 52 through screen and
    // tmux".
    /// Whether `program` is known to put an OSC 52 write on the clipboard by
    /// default.
    ///
    /// ## A capability, so the default is "no"
    ///
    /// The same reasoning as ``honoursHyperlinks(_:)``: an unmeasured terminal
    /// gets the answer that cannot hurt. For a copy that answer matters more
    /// than for a link, because a copy sent where it is dropped is a copy the
    /// user believes they made. TUI therefore sends OSC 52 on this table's
    /// word, says "Sent to the terminal's clipboard" rather than "Copied"
    /// where the word is only a maybe, and copies nothing — and says so —
    /// where neither this table nor the local clipboard reaches the user.
    ///
    /// ## The table
    ///
    /// | Host | Writes | Behaviour |
    /// |---|---|---|
    /// | Ghostty | yes | `clipboard-write = allow` is its default |
    /// | Windows Terminal | yes, up to ~24 KiB of text | accepts ST, BEL and an empty selector; drops writes over 32,756 bytes of base64 |
    /// | conhost | yes, up to ~24 KiB of text | same OSC 52 behaviour and size limit as Windows Terminal |
    /// | iTerm2 | only with a setting | requires "Applications in terminal may access clipboard" (off by default) |
    /// | tmux | only with `set-clipboard on`, or through its passthrough | `external` (the default) ignores an application's write; `on` keeps it as a buffer and passes it on; under `allow-passthrough` TUI wraps the write and tmux passes it on |
    /// | GNU screen | through its passthrough | drops a bare OSC 52 and passes one on inside its DCS passthrough, which TUI sends (recognised by `STY`, whatever terminal is named) |
    /// | Apple Terminal | no | does not implement OSC 52 |
    /// | Warp | no | ignores OSC 52 writes and does not advertise `52` in DA1 |
    /// | unidentified | no | unless its Device Attributes list `52` (see ``clipboardWrites``) |
    ///
    /// Three terminals TUI has no ``Program`` for are recognised by their
    /// own variables instead, and all three write by default: kitty
    /// (`TERM=xterm-kitty`, `KITTY_WINDOW_ID`), WezTerm (`TERM_PROGRAM=WezTerm`,
    /// `TERM=wezterm`) and foot (`TERM=foot`, `foot-extra`).
    package static func honoursClipboardWrites(_ program: Program) -> Bool {
        support(of: program) == .honoured
    }

    /// The table behind ``honoursClipboardWrites(_:)``, with its middle rung.
    static func support(of program: Program) -> ClipboardWriteSupport {
        switch program {
        // Both write it (measured 2026-11-16, 1.24.12741.0 and build 26300):
        // ST, BEL and an empty selector alike, up to a size
        // (`largestClipboardWrite(of:)`).
        case .ghostty, .windowsTerminal, .windowsConsole: .honoured
        // Whether tmux passes the write on is its `set-clipboard` option, which
        // the ladder asks tmux for; this is the answer for "on".
        case .iTerm2, .tmux: .unconfirmed
        // xterm.js writes it only with a clipboard addon, which nothing here can see.
        case .appleTerminal, .warp, .gnomeTerminal, .xtermJS, .unidentified: .unsupported
        }
    }

    // Not public (owner, API-SUPPORT, 2026-12-28): what the terminal can do is the person's to say,
    // with `TUI_OSC52`, since only they can see a wrong yes.
    /// Force the answer for the terminal in front of you, whatever was
    /// detected: `true` sends every copy by OSC 52 as one the terminal
    /// honours, `false` never sends OSC 52.
    ///
    /// `nil` (the default) means "use the measured table", unless
    /// `TUI_OSC52` is set in the environment — `1` for on, `0` for off —
    /// which is how a user turns copying on for a terminal TUI does not
    /// know, without the application knowing anything about it.
    @MainActor package static var clipboardWriteSupport: Bool?

    /// How far the terminal painting this app's output can be trusted with an
    /// OSC 52 write.
    ///
    /// In order: ``clipboardWriteSupport``; then `TUI_OSC52`; then, in a
    /// tmux pane, tmux's `set-clipboard` (`on` is
    /// ``ClipboardWriteSupport/unconfirmed``), or else its `allow-passthrough`
    /// (`on` or `all` is unconfirmed too, the write wrapped for tmux), anything
    /// else unsupported, and unsupported where GNU screen is known to stand
    /// between tmux and the terminal; then, inside GNU screen (`STY`),
    /// unconfirmed, the write wrapped for screen, which drops it bare; then the table at
    /// ``honoursClipboardWrites(_:)``, with kitty, WezTerm and foot recognised
    /// by their variables. Last, a terminal the environment did not name is
    /// asked its Device Attributes at startup, and a reply listing `52` raises
    /// an unsupported answer to unconfirmed — it never lowers one, because a
    /// terminal that writes by default need not say so.
    ///
    /// Asks tmux for its `set-clipboard` option when running in a tmux pane,
    /// and where it is not `on`, for the pane's `allow-passthrough`; where
    /// either lets a write through, for its clients, then walks their parents (and
    /// this process's, where screen is named too): bounded subprocesses and
    /// kernel reads, made when a copy is made, not per frame.
    ///
    /// Reads the DETECTED program, never ``simulated``, unlike
    /// ``hyperlinksSupported``. Simulating a terminal changes how the app is
    /// drawn, which is the diagnostic's point; a copy is the user's text, and
    /// it has to go where the terminal actually in front of them takes it.
    /// Read through the simulation, rendering as Ghostty inside Apple Terminal
    /// sent every copy by OSC 52 to a terminal that drops it, and called it
    /// copied.
    @MainActor package static var clipboardWrites: ClipboardWriteSupport {
        clipboardDelivery.support
    }

    /// ``clipboardWrites``, with how the write is wrapped to get there
    /// (``ClipboardPassthrough``): what a copy asks, once per copy.
    ///
    /// Under tmux, `allow-passthrough` is asked only where `set-clipboard` is
    /// not `on`: tmux then passes the bare write on itself, and a wrapped one
    /// as well would be a second copy.
    @MainActor package static var clipboardDelivery: ClipboardDelivery {
        let environment = TerminalHost.environment
        let program = current.program
        if let override = clipboardWriteSupport {
            let passthrough = screenPassthrough(environment: environment, program: program)
            return override
                ? ClipboardDelivery(
                    .honoured, passthrough: passthrough,
                    largestWrite: passthrough == .none ? largestClipboardWrite(of: program) : nil)
                : ClipboardDelivery(.unsupported)
        }
        let setClipboard = program == .tmux ? TerminalHost.tmuxOption("set-clipboard") : nil
        let allowPassthrough =
            program == .tmux && setClipboard != "on"
            ? TerminalHost.tmuxPaneOption("allow-passthrough", pane: environment["TMUX_PANE"]) : nil
        // Whom tmux would pass a write on to matters only where it would.
        let passesOn = setClipboard == "on" || allowsPassthrough(allowPassthrough)
        let screenNamed = environment["STY"]?.isEmpty == false
        return clipboardDelivery(
            environment: environment, program: program,
            primaryDeviceAttributes: TerminalHost.startupIdentity?.primaryAttributes,
            tmuxSetClipboard: setClipboard, tmuxAllowPassthrough: allowPassthrough,
            ownChain: passesOn && screenNamed ? ProcessAncestry.ownCommandNames() : nil,
            tmuxClients: passesOn ? SessionLocality.tmuxClients() : nil)
    }

    /// Whether tmux's `allow-passthrough` lets a wrapped write through:
    /// `on` (while the pane is visible) or `all`.
    static func allowsPassthrough(_ value: String?) -> Bool {
        value == "on" || value == "all"
    }

    /// GNU screen's passthrough where screen is the keeper nearest the app
    /// (`STY` set, and not inside a tmux pane, whose own rung decides), and
    /// none elsewhere.
    static func screenPassthrough(environment: [String: String], program: Program) -> ClipboardPassthrough {
        program != .tmux && environment["STY"]?.isEmpty == false ? .screen : .none
    }

    // Ghostty's DA1 measured 2026-10-19.
    /// The ladder behind ``clipboardWrites``, posed on its inputs so it can be
    /// asked without a terminal.
    ///
    /// 1. `TUI_OSC52`: `1` honoured — wrapped for GNU screen inside one,
    ///    which drops it bare — `0` unsupported.
    /// 2. tmux: `set-clipboard on` is ``ClipboardWriteSupport/unconfirmed`` —
    ///    tmux keeps the write as a buffer and passes it on only to a client
    ///    that can take it — and anything else, the default `external`
    ///    included, is unsupported, because tmux then ignores an application's
    ///    write. Under `on`, unsupported where GNU screen is known to stand
    ///    between tmux and the terminal
    ///    (``screenStandsBeforeTheTerminal(environment:ownChain:tmuxClients:)``):
    ///    a screen run in this tmux pane, or a tmux every one of whose clients
    ///    showing this pane runs in a screen window. Where that cannot be told — a
    ///    chain unread, tmux not answering — the answer stays unconfirmed,
    ///    which the status bar reports as sent, not as copied. Otherwise, under
    ///    `allow-passthrough` (`tmuxAllowPassthrough` `on` or `all`), the write
    ///    is wrapped in tmux's passthrough (``ClipboardPassthrough/tmux``),
    ///    which tmux passes on to the terminals showing the pane whatever
    ///    `set-clipboard` says: unconfirmed, and unsupported where screen
    ///    stands before the terminal, as under `on`. `set-clipboard on` comes
    ///    first, so a copy is never sent twice. tmux's own variables are checked
    ///    before the ones below, which inside a pane may be stale leftovers of
    ///    whichever terminal, or screen, started the server.
    /// 3. GNU screen (`STY` set, the session is somewhere inside one):
    ///    unconfirmed, wrapped in screen's DCS passthrough
    ///    (``ClipboardPassthrough/screen``), which screen passes on to the
    ///    terminal it is drawn in — whose name, inherited from wherever screen
    ///    was started and stale once it is attached from elsewhere, says
    ///    nothing, so the copy is "Sent", never "Copied" (and never this
    ///    machine's clipboard: a keeper is never local, ``SessionLocality``).
    ///    A bare write screen drops (measured, 4.00.03; screen 5
    ///    unmeasured).
    /// 4. The table, and the three terminals recognised by their variables.
    /// 5. A Primary Device Attributes reply carrying `52` raises an
    ///    unsupported answer to unconfirmed. It can only ADD a terminal: a
    ///    terminal that writes by default need not say so, and DA1 does not
    ///    follow iTerm2's setting (3.7.6 lists `52` with it off), so the
    ///    table, not DA1, is the main rung. (Ghostty 1.3.1 does list it:
    ///    `ESC[?62;22;52c`, measured.)
    ///    It is the rung that reaches an unknown terminal over ssh.
    static func clipboardWrites(
        environment: [String: String], program: Program, primaryDeviceAttributes: String?,
        tmuxSetClipboard: String?, tmuxAllowPassthrough: String? = nil, ownChain: [String]? = nil,
        tmuxClients: [SessionLocality.AttachedClient]? = nil
    ) -> ClipboardWriteSupport {
        clipboardDelivery(
            environment: environment, program: program, primaryDeviceAttributes: primaryDeviceAttributes,
            tmuxSetClipboard: tmuxSetClipboard, tmuxAllowPassthrough: tmuxAllowPassthrough, ownChain: ownChain,
            tmuxClients: tmuxClients
        ).support
    }

    /// The ladder with the wrapping it decides on (``clipboardDelivery``),
    /// posed on its inputs: ``clipboardWrites(environment:program:primaryDeviceAttributes:tmuxSetClipboard:tmuxAllowPassthrough:ownChain:tmuxClients:)``
    /// reads its `support`.
    static func clipboardDelivery(
        environment: [String: String], program: Program, primaryDeviceAttributes: String?,
        tmuxSetClipboard: String?, tmuxAllowPassthrough: String? = nil, ownChain: [String]? = nil,
        tmuxClients: [SessionLocality.AttachedClient]? = nil
    ) -> ClipboardDelivery {
        let screen = screenPassthrough(environment: environment, program: program)
        switch environment["TUI_OSC52"] {
        case "1":
            return ClipboardDelivery(
                .honoured, passthrough: screen, largestWrite: screen == .none ? largestClipboardWrite(of: program) : nil)
        case "0": return ClipboardDelivery(.unsupported)
        default: break
        }
        if program == .tmux {
            let passthrough: ClipboardPassthrough
            if tmuxSetClipboard == "on" {
                passthrough = .none
            } else if allowsPassthrough(tmuxAllowPassthrough) {
                passthrough = .tmux
            } else {
                return ClipboardDelivery(.unsupported)
            }
            let screenStands = screenStandsBeforeTheTerminal(
                environment: environment, ownChain: ownChain, tmuxClients: tmuxClients)
            return screenStands ? ClipboardDelivery(.unsupported) : ClipboardDelivery(.unconfirmed, passthrough: passthrough)
        }
        if screen == .screen { return ClipboardDelivery(.unconfirmed, passthrough: .screen) }
        var support = support(of: program)
        if program == .unidentified, namesClipboardWritingTerminal(environment) {
            support = .honoured
        }
        if support == .unsupported, let reply = primaryDeviceAttributes,
            deviceAttributesAdvertiseClipboard(reply)
        {
            support = .unconfirmed
        }
        return ClipboardDelivery(support, largestWrite: largestClipboardWrite(of: program))
    }

    /// Whether GNU screen is known to stand between this tmux pane and the
    /// terminal, so that an OSC 52 write tmux passes on reaches no terminal.
    ///
    /// - A screen run in this pane: `STY` is set, and screen is nearer than
    ///   tmux in `ownChain`, this process's command names from itself up.
    /// - A tmux attached from inside screen: every client in `tmuxClients`
    ///   that the write goes to (``writeRecipients(of:pane:)``) runs in a
    ///   screen window — screen holds its terminal
    ///   (``ProcessAncestry/terminalHolder(of:)``), not merely stands
    ///   somewhere above it: a GUI terminal started from a shell inside
    ///   screen draws the clients run in it itself. The pane's own chain
    ///   cannot say so — tmux's server daemonizes and is reparented to
    ///   launchd or init, so a pane's chain is the same however its session
    ///   is attached — and `STY` cannot either: a server started inside
    ///   screen keeps screen's `STY` whoever attaches, and one attached from
    ///   inside screen later has none. Such a client's terminal type is
    ///   screen's, which tmux's default `terminal-features` give no
    ///   clipboard, and screen drops a bare OSC 52 anyway (as tmux's and
    ///   screen's sources read; unmeasured on a host).
    ///
    /// `false` where it cannot be told: no client showing the pane, a
    /// client's chain or this process's unread, a client attached to no
    /// terminal, tmux not answering. The write is then sent as the maybe it
    /// is.
    static func screenStandsBeforeTheTerminal(
        environment: [String: String], ownChain: [String]?, tmuxClients: [SessionLocality.AttachedClient]?
    ) -> Bool {
        if environment["STY"]?.isEmpty == false, let ownChain,
            let screen = ownChain.firstIndex(where: SessionLocality.isGNUScreen),
            ownChain.firstIndex(where: SessionLocality.isTmux).map({ screen < $0 }) ?? true
        {
            return true
        }
        guard let clients = tmuxClients else { return false }
        let recipients = writeRecipients(of: clients, pane: environment["TMUX_PANE"])
        guard !recipients.isEmpty else { return false }
        // What holds the client's terminal is what it draws in.
        return recipients.allSatisfy { client in
            guard let holder = client.chain.flatMap(ProcessAncestry.terminalHolder(of:)) else { return false }
            return SessionLocality.isGNUScreen(holder.name)
        }
    }

    /// The clients tmux passes an OSC 52 write from `pane` (`TMUX_PANE`, as
    /// `%3`) on to: those whose session holds the pane's window (tmux's
    /// `session_has`), which are those whose session's panes include it. A
    /// client attached to another session does not see the write, so it
    /// cannot make up for one that sees it from inside screen.
    ///
    /// A client whose panes tmux did not list, or every client where the
    /// pane is unknown, may be one, and is kept.
    static func writeRecipients(
        of clients: [SessionLocality.AttachedClient], pane: String?
    ) -> [SessionLocality.AttachedClient] {
        guard let pane, !pane.isEmpty else { return clients }
        return clients.filter { client in client.sessionPanes?.contains(pane) ?? true }
    }

    /// Whether the environment names kitty, WezTerm or foot — terminals that
    /// write OSC 52 by default and that TUI otherwise leaves unidentified.
    ///
    /// `TERM` is the variable that crosses ssh (it travels in the pty request),
    /// which is where OSC 52 matters most; kitty and foot set one that names
    /// them. The others are set only on the machine the terminal runs on.
    ///
    /// Every program started from kitty's shell inherits `KITTY_WINDOW_ID`,
    /// another terminal among them, so it counts only where nothing names one:
    /// taken for kitty, an xterm that ignores OSC 52 was said to have copied
    /// what it had not.
    package static func namesClipboardWritingTerminal(_ environment: [String: String]) -> Bool {
        let term = environment["TERM"] ?? ""
        if term == "xterm-kitty" || term == "wezterm" || term == "foot" || term.hasPrefix("foot-") {
            return true
        }
        if environment["TERM_PROGRAM"] == "WezTerm" { return true }
        guard environment["KITTY_WINDOW_ID"]?.isEmpty == false else { return false }
        let others = ["TERM_PROGRAM", "XTERM_VERSION", "KONSOLE_VERSION", "ALACRITTY_WINDOW_ID", "VTE_VERSION"]
        return !term.hasPrefix("alacritty") && others.allSatisfy { environment[$0]?.isEmpty ?? true }
    }

    /// Whether a Primary Device Attributes reply (`ESC[?…c`) lists `52`, the
    /// extension a number of terminals use to say they take OSC 52 writes.
    static func deviceAttributesAdvertiseClipboard(_ reply: String) -> Bool {
        guard reply.hasPrefix("\u{1B}[?"), reply.hasSuffix("c") else { return false }
        let parameters = reply.dropFirst(3).dropLast()
        return parameters.split(separator: ";").contains("52")
    }
}
