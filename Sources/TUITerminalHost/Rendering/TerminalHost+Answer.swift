//  🖥️ TUI — A Terminal UI framework for Swift
//  TerminalHost+Answer.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Synchronization

// The owner's ruling TERM-ASK (a), 2026-12-24: always ask, and believe a
// recognised answer over the environment. The evidence is in
// `Documentation/Terminals/Terminal compatibility survey.md`, "Identifying the
// host terminal".

// MARK: - The answer, kept

extension TerminalHost {

    /// What the startup exchange asked and was told, or `nil` where it never
    /// ran: the person named the terminal (`TUI_TERM_PROGRAM`), or there is no
    /// terminal to ask.
    ///
    /// Kept in the process, never written to its environment, which every
    /// program the app starts inherits: a multiplexer started from an app would
    /// otherwise be drawn for as the terminal outside it. Written once, by the
    /// app's startup (`identify(using:)`, in the app layer), and folded into
    /// what every question about the host is posed on by ``environment``.
    package static var startupIdentity: TerminalIdentity? {
        get { _startupIdentity.withLock { $0 } }
        set { _startupIdentity.withLock { $0 = newValue } }
    }

    /// ``startupIdentity``'s storage: private, under the `package` accessor
    /// (CONTRIBUTING.md, "Crossing a module boundary"). Behind a lock, not on
    /// the main actor, because the tmux probes read the host off it.
    private static let _startupIdentity = Mutex<TerminalIdentity?>(nil)

    /// The process's environment as the terminal's own answer corrects it:
    /// what every question about the host is posed on.
    ///
    /// Not what a child process should be given, nor evidence of where the
    /// user is (`SessionLocality`): those read the process's own.
    package static var environment: [String: String] {
        environment(ProcessInfo.processInfo.environment, answeredBy: startupIdentity)
    }

    /// Whether the startup asks the terminal who it is: always, inside tmux
    /// too, unless the person has said (`TUI_TERM_PROGRAM`).
    package static func asksIdentity(environment: [String: String]) -> Bool {
        !isNamedByThePerson(environment)
    }

    /// Whether `TUI_TERM_PROGRAM` names the terminal, which nothing overrules.
    private static func isNamedByThePerson(_ environment: [String: String]) -> Bool {
        environment["TUI_TERM_PROGRAM"]?.isEmpty == false
    }
}

// MARK: - The verdict

extension TerminalHost {

    /// What a terminal's answers say of which terminal it is.
    package enum Verdict: Equatable {
        /// One TUI has a model of.
        case modelled(TerminalClient.Program)
        /// GNU screen or zellij, which draws its panes itself and which TUI
        /// has no model of: its own variable may be believed, and no
        /// terminal's.
        case sessionKeeper
        /// Another terminal, which TUI has no model of.
        case another
        /// It answered, and TUI does not know whose answers those are.
        case unrecognised
        /// It said nothing of itself before the deadline, or was not asked.
        case silent
    }

    // GNU screen 4.00.03 and tmux 3.7c were measured (2026-12-24); mosh,
    // Alacritty, JetBrains and zellij were read from their sources.
    /// The verdict on `identity`.
    ///
    /// An XTVERSION answer names its terminal, so a name TUI has no model of
    /// is ``Verdict/another``. Without one, the Device Attributes are, and only
    /// as a pair: mosh's DA2 is Ghostty's, and its DA1 is Warp's.
    ///
    /// Answers that match nothing are ``Verdict/unrecognised``, never "not
    /// Apple Terminal": it has been measured in one version, and a later one
    /// may answer differently.
    package static func verdict(on identity: TerminalIdentity?) -> Verdict {
        guard let identity else { return .silent }
        if let name = nameFromDeviceAttributes(identity) {
            return .modelled(TerminalClient.Program(termProgramName: name))
        }
        if let version = identity.version, !version.isEmpty {
            return version.lowercased().hasPrefix("zellij") ? .sessionKeeper : .another
        }
        let (primary, secondary) = (identity.primaryAttributes, identity.secondaryAttributes)
        if !identity.answeredVersion, let secondary {
            // Terminal type 83 is `S`.
            if secondary.hasPrefix("\u{1B}[>83;") { return .sessionKeeper }
            switch primary {
            // mosh.
            case "\u{1B}[?62c" where secondary == "\u{1B}[>1;10;0c": return .another
            // JetBrains' terminal, and Alacritty, whose middle field is its version.
            case "\u{1B}[?6c" where secondary == "\u{1B}[>0;10;0c": return .another
            case "\u{1B}[?6c" where secondary.hasPrefix("\u{1B}[>0;") && secondary.hasSuffix(";1c"): return .another
            default: break
            }
        }
        // Cut short by the deadline, a reply is no evidence of what the rest
        // would have said.
        let answered = primary != nil || secondary != nil || identity.answeredVersion
        return answered && identity.sawFence ? .unrecognised : .silent
    }
}

// MARK: - The answer, against the environment

extension TerminalHost {

    // Windows: nobody has measured what a pseudo console (ConPTY) answers for
    // the terminals that run over one. Its host is the classic console's code,
    // so it may answer as that console, in the terminal's place.
    /// `environment` as `identity`, the terminal's own answers, corrects it:
    /// the names it contradicts taken out, and its own put in. The detectors
    /// (``detectProgram(environment:)``) then read what is left as they read
    /// any environment.
    ///
    /// A terminal that sets no `TERM_PROGRAM` (kitty, Alacritty) passes on the
    /// one it was started in, and almost every terminal passes on `TMUX`, so a
    /// variable may be another terminal's. The terminal's answer cannot be.
    ///
    /// - The person's `TUI_TERM_PROGRAM` beats any answer.
    /// - A recognised answer (``Verdict/modelled(_:)``, ``Verdict/another``,
    ///   ``Verdict/sessionKeeper``) beats every variable. One agreeing with
    ///   them changes nothing, so the version beside the name is kept.
    /// - An unrecognised one leaves a name the variables agree on
    ///   (``namesAgree(in:)``), and takes out the modelled ones where they do
    ///   not.
    /// - No answer changes nothing.
    ///
    /// The exception is a Windows console's answer, which does not beat a
    /// `TERM_PROGRAM` naming another terminal: it may be the pseudo console's
    /// between that terminal and the app, so it is taken for unrecognised.
    package static func environment(
        _ environment: [String: String], answeredBy identity: TerminalIdentity?,
        among profiles: [TerminalClient.Profile] = TerminalClient.Profile.probed + TerminalClient.Profile.secondHand
    ) -> [String: String] {
        guard !isNamedByThePerson(environment) else { return environment }
        let verdict = verdict(on: identity)
        var corrected = environment
        switch verdict {
        case .silent:
            return environment
        case .modelled(let program):
            if detectProgram(environment: environment) == program { return environment }
            if mayBeAPseudoConsole(program, environment: environment) {
                return namesAgree(in: environment) ? environment : withoutModelledNames(environment)
            }
            corrected.removeValues(of: anyTerminalsVariables)
            // tmux is found before a keeper is, and a copy asks whether screen
            // runs in its pane.
            if program != .tmux { corrected.removeValues(of: SessionLocality.sessionKeeperVariables) }
            if TerminalClient.Program(termProgramName: corrected["TERM_PROGRAM"]) != program {
                corrected["TERM_PROGRAM"] = program.termProgramName
                corrected["TERM_PROGRAM_VERSION"] = nil
            }
        case .another, .sessionKeeper:
            corrected = withoutModelledNames(environment)
            if verdict == .another { corrected.removeValues(of: SessionLocality.sessionKeeperVariables) }
            // Those told by their Device Attributes set no `TERM_PROGRAM`, so
            // any is inherited. One told by its XTVERSION may have set its own.
            if identity?.version == nil
                || inheritedName(environment: corrected, identity: identity, among: profiles) != nil
            {
                corrected.removeValues(of: ["TERM_PROGRAM", "TERM_PROGRAM_VERSION"])
            }
        case .unrecognised:
            if !namesAgree(in: environment) { corrected = withoutModelledNames(environment) }
        }
        return corrected
    }

    /// Whether an answer naming `program` may be a pseudo console's, given in
    /// the place of the terminal `TERM_PROGRAM` names.
    private static func mayBeAPseudoConsole(
        _ program: TerminalClient.Program, environment: [String: String]
    ) -> Bool {
        guard program == .windowsConsole || program == .windowsTerminal else { return false }
        return environment["TERM_PROGRAM"]?.isEmpty == false
    }

    /// The variables that tie a process to a tmux pane, which every terminal
    /// but a few passes on to its own children.
    private static let tmuxVariables = ["TMUX", "TMUX_PANE"]

    /// The variables besides `TERM_PROGRAM` and `TERM` that say a terminal TUI
    /// has a model of is this one.
    private static let modelledTerminalsVariables =
        tmuxVariables + [
            "LC_TERMINAL", "LC_TERMINAL_VERSION", "VTE_VERSION", "GNOME_TERMINAL_SCREEN", "GNOME_TERMINAL_SERVICE",
            "WT_SESSION",
        ]

    /// Those, and the ones terminals TUI has no model of set, by which a
    /// window is told from another (`TerminalSession`).
    private static let anyTerminalsVariables =
        modelledTerminalsVariables + foreignTerminalVariables.keys + ["KONSOLE_DBUS_SESSION"]

    /// `environment` without what names a terminal TUI has a model of. What
    /// names any other stays, for ``detectProfile(environment:identity:among:)``
    /// to weigh.
    private static func withoutModelledNames(_ environment: [String: String]) -> [String: String] {
        var rest = environment
        rest.removeValues(of: modelledTerminalsVariables)
        if TerminalClient.Program(termProgramName: rest["TERM_PROGRAM"]) != .unidentified {
            rest.removeValues(of: ["TERM_PROGRAM", "TERM_PROGRAM_VERSION"])
        }
        if let termtype = rest["TERM"], termtypeTerminalNames[termtype] != nil { rest["TERM"] = nil }
        return rest
    }

    /// Whether every variable that names a terminal names the same one.
    ///
    /// In a tmux pane that says so in its `TERM` too, always: tmux passes the
    /// variables of whatever started its server on to every pane, so those
    /// are no sign that this is not one.
    static func namesAgree(in environment: [String: String]) -> Bool {
        let termtype = environment["TERM"] ?? ""
        if detectTmux(environment: environment), isMultiplexerTermtype(termtype) { return true }

        func name(_ value: String) -> String {
            TerminalClient.Program(termProgramName: value).termProgramName ?? value.lowercased()
        }
        func isSet(_ variable: String) -> Bool { environment[variable]?.isEmpty == false }

        var names: Set<String> = []
        for variable in ["TERM_PROGRAM", "LC_TERMINAL", "TERMINAL_EMULATOR"] {
            if let value = environment[variable], !value.isEmpty { names.insert(name(value)) }
        }
        if isSet("TMUX") { names.insert("tmux") }
        if ["VTE_VERSION", "GNOME_TERMINAL_SCREEN", "GNOME_TERMINAL_SERVICE"].contains(where: isSet) {
            names.insert("gnome-terminal")
        }
        if isSet("WT_SESSION") { names.insert("WindowsTerminal") }
        for (variable, terminal) in foreignTerminalVariables where isSet(variable) { names.insert(terminal) }
        if isMultiplexerTermtype(termtype) {
            names.insert("a multiplexer")
        } else if let named = termtypeTerminalNames[termtype] ?? foreignTermtypeName(termtype) {
            names.insert(named)
        }
        return names.count <= 1
    }
}

extension [String: String] {
    /// Takes `variables` out.
    fileprivate mutating func removeValues(of variables: [String]) {
        for variable in variables { self[variable] = nil }
    }
}
