//  🖥️ TUI — A Terminal UI framework for Swift
//  IdentificationView.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUI

/// How TUI decided which terminal is painting this app, and what each signal
/// had to say.
///
/// The reason this is worth a whole screen: the signals differ enormously in
/// reach, and the one that carries almost everything locally — `TERM_PROGRAM` —
/// carries nothing across ssh. A user whose emoji are misaligned over an ssh
/// session is looking at an *identification* failure, not a rendering one, and
/// nothing else in a terminal app will tell them that.
struct IdentificationView: View {
    let client: TerminalClient

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            verdict
            signals
            deviceAttributes
            modes
            HyperlinkCheckView(client: client)
            GraphicsCheckView()
            if client.program == .unidentified { advice }
        }
    }

    // MARK: - Verdict

    private var verdict: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 1) {
                Text("Terminal:").foregroundStyle(.palette.foregroundSecondary)
                Text(describe(client.program)).bold()
                    .foregroundStyle(
                        client.program == .unidentified
                            ? .palette.warning : .palette.success)
            }
            HStack(spacing: 1) {
                Text("Named by:").foregroundStyle(.palette.foregroundSecondary)
                Text(describe(client.namedBy))
            }
            if let name = client.name, client.program == .unidentified {
                HStack(spacing: 1) {
                    Text("It calls itself:").foregroundStyle(.palette.foregroundSecondary)
                    Text(name)
                }
            }
            if client.profile.isSecondHand { secondHand }
            if isMeasuredNotModelled { measuredNotModelled }
            Text(
                client.program != .unidentified
                    ? "This terminal's measured quirks are being compensated for."
                    : client.profile.isSecondHand
                        ? "Nothing is being compensated: TUI knows this terminal only second hand, and repairs "
                            + "nothing it has not measured."
                        : isMeasuredNotModelled
                            ? "Nothing is being compensated: TUI has measured what this terminal answers, not what "
                                + "it paints, and repairs nothing it has not seen go wrong."
                            : "Nothing is being compensated. A terminal TUI cannot name is assumed to render correctly."
            )
            .foregroundStyle(.palette.foregroundSecondary)
        }
        .padding(1)
        .border(.palette.border)
    }

    /// The terminal TUI named from another project's table: never shown as
    /// identified, and always with its source, as TUI has verified nothing
    /// about it.
    private var secondHand: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 1) {
                Text("Known second hand:").foregroundStyle(.palette.foregroundSecondary)
                Text(client.profile.name).foregroundStyle(.palette.warning)
                if case .secondHand(let record) = client.profile.identification {
                    Text("(\(record.source), unverified by TUI)").foregroundStyle(.palette.foregroundTertiary)
                }
            }
            observations
        }
    }

    /// What the profile's source saw, query by query: shown, never acted on.
    private var observations: some View {
        ForEach(client.profile.observations, id: \.query) { observation in
            HStack(spacing: 1) {
                Text(pad(observation.query, 38)).foregroundStyle(.palette.foregroundTertiary)
                Text(observation.answer).foregroundStyle(.palette.foregroundSecondary)
            }
        }
    }

    /// Whether TUI named this terminal from its own probes' records but has
    /// no model of it.
    private var isMeasuredNotModelled: Bool {
        guard client.program == .unidentified, case .measured = client.profile.identification else { return false }
        return true
    }

    /// The terminal TUI named from its own probes' records: the version and
    /// date measured, and what the probes saw, none of it acted on.
    private var measuredNotModelled: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 1) {
                Text("Measured, not modelled:").foregroundStyle(.palette.foregroundSecondary)
                Text(client.profile.name)
                if case .measured(let record) = client.profile.identification {
                    Text("(\(record.terminalVersion ?? "?"), \(record.date ?? "undated"))")
                        .foregroundStyle(.palette.foregroundTertiary)
                }
            }
            observations
        }
    }

    // MARK: - Signals

    /// Every signal that can name a host, what it holds here, and how far it
    /// reaches — the "how far" column being the point.
    private var signals: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Signals").bold()
            ForEach(Self.environmentSignals, id: \.variable) { signal in
                let value = ProcessInfo.processInfo.environment[signal.variable]
                // The framework SEEDS `TUI_TERM_PROGRAM` itself when only the
                // Device Attributes reply named the host, so on that hop the
                // variable is set and was not set by anyone; the fixed caption
                // called it an explicit override.
                let seeded = signal.variable == "TUI_TERM_PROGRAM" && client.namedBy == .deviceAttributes
                HStack(spacing: 1) {
                    Text(pad(signal.variable, 22))
                        .foregroundStyle(.palette.foregroundSecondary)
                    Text(pad(value.map { $0.isEmpty ? "(empty)" : $0 } ?? "unset", 22))
                        .foregroundStyle(value == nil ? .palette.foregroundTertiary : .palette.foreground)
                    Text(seeded ? "seeded from Device Attributes (below); not set by you" : signal.reach)
                        .foregroundStyle(.palette.foregroundTertiary)
                }
            }
            HStack(spacing: 1) {
                Text(pad("Device Attributes", 22)).foregroundStyle(.palette.foregroundSecondary)
                Text(pad(client.wasAsked ? (client.answered ? "asked" : "asked — no reply") : "not asked", 22))
                    .foregroundStyle(client.answered ? .palette.foreground : .palette.foregroundTertiary)
                Text("survives any number of ssh hops").foregroundStyle(.palette.foregroundTertiary)
            }
        }
    }

    private struct EnvironmentSignal {
        let variable: String
        let reach: String
    }

    private static let environmentSignals = [
        EnvironmentSignal(variable: "TUI_TERM_PROGRAM", reach: "explicit; always wins"),
        EnvironmentSignal(variable: "TERM_PROGRAM", reach: "local only — ssh drops it"),
        EnvironmentSignal(variable: "LC_TERMINAL", reach: "iTerm2 only; ssh forwards LC_*"),
        EnvironmentSignal(variable: "TMUX", reach: "a tmux pane"),
        EnvironmentSignal(variable: "SSH_TTY", reach: "(not an identity — context)"),
        EnvironmentSignal(variable: "TERM", reach: "names a few terminals; survives ssh"),
    ]

    // MARK: - Device Attributes

    private var deviceAttributes: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("What the terminal answered").bold()
            if client.wasAsked {
                reply("DA1  (ESC[c)", client.primaryDeviceAttributes)
                reply("DA2  (ESC[>c)", client.secondaryDeviceAttributes)
                reply(
                    "XTVERSION (ESC[>0q)",
                    client.answeredVersionQuery ? (TerminalHost.startupIdentity?.version ?? "answered") : nil)
                if let inherited = TerminalHost.inheritedName(
                    environment: ProcessInfo.processInfo.environment, identity: TerminalHost.startupIdentity)
                {
                    Text(
                        "The environment names \(inherited), but the terminal's own reply says otherwise, so the "
                            + "reply wins: the name was likely inherited from the terminal this one was started in."
                    )
                    .foregroundStyle(.palette.warning)
                }
                if !client.answered {
                    Text(
                        "The DSR fence never came back: the deadline passed first. A laggy hop, "
                            + "or a host that answers no DSR — whatever is above arrived before it did."
                    )
                    .foregroundStyle(.palette.foregroundTertiary)
                }
                Text(
                    "Apple Terminal is the one measured host that answers no XTVERSION, so its "
                        + "Device Attributes are what identify it remotely."
                )
                .foregroundStyle(.palette.foregroundTertiary)
            } else {
                Text(
                    "Not asked — the environment had already named a terminal TUI has a model of, or this is a "
                        + "tmux pane or a session keeper's."
                )
                    .foregroundStyle(.palette.foregroundTertiary)
            }
        }
    }

    // MARK: - Modes

    /// What the terminal said, this session, of the DEC private modes TUI
    /// sets (DECRQM on the startup colour exchange), and what TUI took it to
    /// mean: its word, unless TUI has measured it answering wrongly.
    private var modes: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Modes it says it recognises (DECRQM)").bold()
            if TerminalClient.echoedModeQuestions {
                Text("It sent the questions back as input, so it is not asked again.")
                    .foregroundStyle(.palette.warning)
            } else if TerminalClient.answeredModes.isEmpty {
                Text(
                    "Not asked, or nothing answered: asked only of a terminal identification shows safe "
                        + "to ask, never Apple Terminal (it prints the question) nor through tmux."
                )
                .foregroundStyle(.palette.foregroundTertiary)
            } else {
                ForEach(Self.modeNames, id: \.mode) { entry in
                    HStack(spacing: 1) {
                        reply("\(entry.mode) \(entry.name)", TerminalClient.answeredModes[entry.mode].map(Self.describeMode))
                        if let verdict = TerminalClient.modeVerdicts[entry.mode] {
                            Text(Self.describe(verdict)).foregroundStyle(.palette.foregroundTertiary)
                        }
                    }
                }
                Text(
                    "Taken at its word, unless TUI has measured this terminal answering that mode wrongly."
                )
                .foregroundStyle(.palette.foregroundTertiary)
            }
        }
    }

    private struct ModeName {
        let mode: Int
        let name: String
    }

    private static let modeNames = [
        ModeName(mode: 2004, name: "paste"), ModeName(mode: 2026, name: "sync"),
        ModeName(mode: 2027, name: "graphemes"), ModeName(mode: 2031, name: "scheme"),
        ModeName(mode: 2048, name: "resize"),
    ]

    /// What TUI took an answer to mean, and on whose word.
    private static func describe(_ verdict: TerminalClient.ModeVerdict) -> String {
        let what = verdict.supported ? "works" : "does nothing"
        if case .measured(let record) = verdict.provenance {
            return "→ \(what): measured, overriding it (\(record.source), \(record.terminalVersion ?? "?"))"
        }
        return "→ \(what), on its word"
    }

    /// A DECRPM value in words; `0` and `4` both mean the mode does nothing.
    private static func describeMode(_ value: Int) -> String {
        switch value {
        case 1: "set"
        case 2: "reset"
        case 3: "permanently set"
        case 4: "permanently reset (unsupported)"
        default: "not recognised"
        }
    }

    private func reply(_ label: String, _ value: String?) -> some View {
        HStack(spacing: 1) {
            Text(pad(label, 22)).foregroundStyle(.palette.foregroundSecondary)
            Text(value.map(Self.printable) ?? "silent")
                .foregroundStyle(value == nil ? .palette.foregroundTertiary : .palette.foreground)
        }
    }

    // MARK: - Advice

    private var advice: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("If glyphs look misaligned").bold()
            Text("Name the terminal yourself and restart:")
                .foregroundStyle(.palette.foregroundSecondary)
            Text("    export TUI_TERM_PROGRAM=Apple_Terminal")
            Text("Accepted: Apple_Terminal, iTerm.app, ghostty, WarpTerminal, gnome-terminal, tmux.")
                .foregroundStyle(.palette.foregroundTertiary)
            Text("If your terminal is not one of those, the Alignment tab shows what to report.")
                .foregroundStyle(.palette.foregroundTertiary)
        }
        .padding(1)
        .border(.palette.warning)
    }

    // MARK: - Formatting

    /// An escape sequence with its ESC spelled out, so it can be read (and
    /// copied into a bug report) rather than executed.
    private static func printable(_ text: String) -> String {
        text.unicodeScalars.map { scalar in
            switch scalar.value {
            case 0x1B: "ESC"
            case 0..<0x20: "^\(scalar.value)"
            default: String(Character(scalar))
            }
        }.joined()
    }

    /// Pads to a column width in CELLS, which for ASCII labels is characters —
    /// but `terminalWidth` is the honest unit and costs nothing to use.
    private func pad(_ text: String, _ width: Int) -> String {
        text + String.spaces(max(0, width - text.strippedLength))
    }

    private func describe(_ program: TerminalClient.Program) -> String {
        switch program {
        case .appleTerminal: "Apple Terminal"
        case .iTerm2: "iTerm2"
        case .ghostty: "Ghostty"
        case .warp: "Warp"
        case .gnomeTerminal: "GNOME Terminal"
        case .xtermJS: "xterm.js"
        case .windowsTerminal: "Windows Terminal"
        case .windowsConsole: "Windows Console (conhost)"
        case .tmux: "tmux"
        case .unidentified: "unidentified"
        }
    }

    private func describe(_ signal: TerminalClient.Signal) -> String {
        switch signal {
        case .explicitOverride: "TUI_TERM_PROGRAM (explicit override)"
        case .termProgram: "TERM_PROGRAM (set locally by the terminal)"
        case .forwardedLocale: "LC_TERMINAL (forwarded across ssh)"
        case .termType: "TERM (the termtype, which ssh carries in its pty-req)"
        case .deviceAttributes: "its answer to a Device Attributes query"
        case .tmuxSession: "$TMUX — a tmux pane composites our output"
        case .none: "nothing"
        }
    }
}
