//  🖥️ TUI — A Terminal UI framework for Swift
//  TerminalIdentityQueryTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIFoundation
@testable import TUITestSupport

/// Identifying the host from what it answers, rather than from an environment
/// variable ssh does not forward.
///
/// The stakes are asymmetric and the tests are written accordingly: failing to
/// identify Apple Terminal leaves rows shifted, but identifying the WRONG
/// terminal applies a compensation to a host that does not need it and breaks
/// rows that were fine. So every terminal below gets a "must not be named" test.
@Suite("Terminal identity query")
struct TerminalIdentityQueryTests {

    private static let fence = "\u{1B}[0n"

    private static func parse(_ stream: String) -> TerminalIdentity {
        TerminalIdentityQuery.parse(Array(stream.utf8))
    }

    private static func name(_ stream: String) -> String? {
        TerminalHost.nameFromDeviceAttributes(parse(stream))
    }

    // MARK: - The one host this names

    /// Measured 2026-08-26 with `Tools/TerminalProbes/identity_probe.py`,
    /// Terminal.app 455.1 on macOS 15.7, through an ssh hop.
    private static let appleTerminal = "\u{1B}[?1;2c" + "\u{1B}[>1;95;0c" + fence

    @Test("Apple Terminal's measured replies name it")
    func namesAppleTerminal() {
        let identity = Self.parse(Self.appleTerminal)
        #expect(identity.primaryAttributes == "\u{1B}[?1;2c")
        #expect(identity.secondaryAttributes == "\u{1B}[>1;95;0c")
        #expect(!identity.answeredVersion)
        #expect(identity.sawFence)
        #expect(TerminalHost.nameFromDeviceAttributes(identity) == "Apple_Terminal")
    }

    @Test("A firmware bump does not silently switch the compensation off")
    func firmwareFieldIsNotPinned() {
        // DA2's middle field is a version number by definition. Pinning it to
        // the measured 95 would mean a macOS update quietly returning every
        // emoji row to its shifted state — the exact failure this path exists
        // to end.
        #expect(Self.name("\u{1B}[?1;2c\u{1B}[>1;96;0c" + Self.fence) == "Apple_Terminal")
        #expect(Self.name("\u{1B}[?1;2c\u{1B}[>1;1000;0c" + Self.fence) == "Apple_Terminal")
    }

    // MARK: - GNOME Terminal / VTE

    /// Measured 2026-10-23 with `Tools/TerminalProbes/identity_probe.py`,
    /// GNOME Terminal 3.56.2 / VTE 0.80.1 on Linux aarch64.
    private static let gnomeTerminal =
        "\u{1B}P>|VTE(8001)\u{1B}\\\u{1B}[?61;1;21;22;28c\u{1B}[>61;8001;1c" + fence

    @Test("GNOME Terminal's measured replies name it")
    func namesGnomeTerminal() {
        let identity = Self.parse(Self.gnomeTerminal)
        #expect(identity.primaryAttributes == "\u{1B}[?61;1;21;22;28c")
        #expect(identity.secondaryAttributes == "\u{1B}[>61;8001;1c")
        #expect(identity.answeredVersion)
        #expect(identity.version == "VTE(8001)", "the text after `>|`, without ST")
        #expect(identity.sawFence)
        #expect(TerminalHost.nameFromDeviceAttributes(identity) == "gnome-terminal")
    }

    @Test("VTE version bumps preserve GNOME Terminal identification")
    func vteVersionFieldIsNotPinned() {
        #expect(Self.name("\u{1B}P>|VTE(8002)\u{1B}\\\u{1B}[?61;1;21;22;28c\u{1B}[>61;8002;1c" + Self.fence) == "gnome-terminal")
        #expect(Self.name("\u{1B}P>|VTE(9000)\u{1B}\\\u{1B}[?61;1;21;22;28c\u{1B}[>61;9000;1c" + Self.fence) == "gnome-terminal")
    }

    // MARK: - The hosts that say who they are

    @Test(
        "A terminal whose XTVERSION answer is its own name is named by it",
        arguments: [
            // Ghostty 1.3.1 — DA strings read from the shipped binary; answers
            // XTVERSION (Documentation/Terminals/Terminal compatibility survey.md).
            ("ghostty", "\u{1B}P>|ghostty 1.3.1\u{1B}\\\u{1B}[?62;22c\u{1B}[>1;10;0c"),
            // Warp — DA1 read from the shipped binary; answers XTVERSION.
            ("WarpTerminal", "\u{1B}P>|Warp(v0.2026.07)\u{1B}\\\u{1B}[?62c\u{1B}[>0;95;0c"),
            // iTerm2 3.6.11 — answers XTVERSION; DA2 uses the `>%d;%d;0c`
            // format found in its binary.
            ("iTerm.app", "\u{1B}P>|iTerm2 3.6.11\u{1B}\\\u{1B}[?62;4c\u{1B}[>0;95;0c"),
        ])
    func namedByItsVersion(host: String, replies: String) {
        #expect(Self.name(replies + Self.fence) == host)
    }

    // MARK: - The hosts it must not name

    @Test(
        "No other terminal is mistaken for one TUI has measured",
        arguments: [
            // Names of their own, which are none of those.
            ("tmux", "\u{1B}P>|tmux 3.7c\u{1B}\\\u{1B}[?1;2;4c\u{1B}[>84;0;0c"),
            ("kitty", "\u{1B}P>|kitty(0.43.1)\u{1B}\\\u{1B}[?62;52;c\u{1B}[>1;4000;43c"),
            // GNU screen: the real collision risk for the DA1 clause — it also
            // reports VT100+AVO — but identifies as terminal type 83 ('S').
            // Compensating inside a multiplexer would corrupt its grid.
            ("screen", "\u{1B}[?1;2c\u{1B}[>83;40802;0c"),
            // xterm: terminal type 41, and a VT420-class DA1.
            ("xterm", "\u{1B}[?63;1;2;4;6;9;15;22;29c\u{1B}[>41;376;0c"),
            // A terminal that answers only the fence — the honest unknown.
            ("silent", ""),
        ])
    func namesNoOneElse(host: String, replies: String) {
        #expect(Self.name(replies + Self.fence) == nil, "\(host) must not be named")
    }

    @Test("Each clause of the fingerprint is load-bearing")
    func everyClauseMatters() {
        // Drop one clause at a time from the real Apple Terminal answer; each
        // omission alone must be enough to withhold the name.
        #expect(Self.name("\u{1B}[?1;2c\u{1B}[>1;95;0c" + Self.fence) == "Apple_Terminal")
        // …but answering XTVERSION rules it out,
        #expect(
            Self.name("\u{1B}P>|Something 1.0\u{1B}\\\u{1B}[?1;2c\u{1B}[>1;95;0c" + Self.fence)
                == nil)
        // …as does any other DA1,
        #expect(Self.name("\u{1B}[?62;22c\u{1B}[>1;95;0c" + Self.fence) == nil)
        // …as does a missing DA1,
        #expect(Self.name("\u{1B}[>1;95;0c" + Self.fence) == nil)
        // …as does a missing or differently-shaped DA2.
        #expect(Self.name("\u{1B}[?1;2c" + Self.fence) == nil)
        #expect(Self.name("\u{1B}[?1;2c\u{1B}[>1;95;1c" + Self.fence) == nil)
    }

    // MARK: - Not eating the user's keystrokes

    @Test("Keystrokes that land during the exchange are handed back")
    func keystrokesArePreserved() {
        // Someone typing "q" and pressing Down while the app starts. Both are
        // bytes the input parser owns; the identity walk must not swallow them.
        let stream = "\u{1B}[?1;2c" + "q" + "\u{1B}[>1;95;0c" + "\u{1B}[B" + Self.fence
        let identity = Self.parse(stream)
        #expect(TerminalHost.nameFromDeviceAttributes(identity) == "Apple_Terminal")
        #expect(identity.unconsumed == Array("q\u{1B}[B".utf8))
    }

    @Test("Option-[ typed ahead of the replies is handed back, and they are read")
    func cutShortSequenceDuringExchange() {
        let identity = Self.parse("\u{1B}[" + "\u{1B}[?1;2c" + "\u{1B}[>1;95;0c" + Self.fence)
        #expect(identity.sawFence)
        #expect(TerminalHost.nameFromDeviceAttributes(identity) == "Apple_Terminal")
        #expect(identity.unconsumed == Array("\u{1B}[".utf8))
    }

    /// A terminal can send a focus report (`ESC[O`, `ESC[I`) the moment focus
    /// reporting is enabled, which is before this exchange runs. The walk is
    /// not the place to read it: it hands it back, like any CSI it did not ask
    /// for, so the input parser sees it.
    @Test("A focus report during the exchange is handed back, and the fence still ends it")
    func focusReportIsHandedBack() {
        let stream = "\u{1B}[?1;2c" + "\u{1B}[O" + "\u{1B}[>1;95;0c" + Self.fence
        let identity = Self.parse(stream)
        #expect(identity.sawFence)
        #expect(TerminalHost.nameFromDeviceAttributes(identity) == "Apple_Terminal")
        #expect(identity.unconsumed == Array("\u{1B}[O".utf8))
    }

    /// xterm spells a modified F3 `CSI 1;m R` — Shift-F3 is `CSI 1;2 R` — the
    /// shape of a cursor-position report. While the exchange was fenced by
    /// `CSI 6 n`, a Shift-F3 pressed during it ended the read before DA2
    /// arrived: Apple Terminal went unidentified, so uncompensated, and the
    /// key was lost. The fence is `CSI 0 n` now, which no key sends.
    @Test(
        "A modified F3 during the exchange is a key, and the read goes on to the fence",
        arguments: ["\u{1B}[1;2R", "\u{1B}[1;5R", "\u{1B}[24;1R"])
    func modifiedF3IsNotTheFence(key: String) {
        let beforeDA2 = Self.parse("\u{1B}[?1;2c" + key)
        #expect(!beforeDA2.sawFence, "a cursor report's shape does not end the exchange")

        let identity = Self.parse("\u{1B}[?1;2c" + key + "\u{1B}[>1;95;0c" + Self.fence)
        #expect(identity.sawFence)
        #expect(TerminalHost.nameFromDeviceAttributes(identity) == "Apple_Terminal")
        #expect(identity.unconsumed == Array(key.utf8), "the key is handed back")
    }

    @Test("The request ends with the status fence, and asks for no cursor report")
    func requestIsFencedByStatus() {
        #expect(TerminalIdentityQuery.request.hasSuffix("\u{1B}[5n"))
        #expect(!TerminalIdentityQuery.request.contains("\u{1B}[6n"))
    }

    @Test("Everything after the fence belongs to the input parser")
    func bytesAfterTheFenceAreNotOurs() {
        let identity = Self.parse(Self.appleTerminal + "hello")
        #expect(identity.unconsumed == Array("hello".utf8))
    }

    @Test(
        "A truncated reply is handed back rather than guessed at",
        arguments: [
            "\u{1B}",  // a bare ESC — a split sequence's first byte
            "\u{1B}[",  // CSI with nothing after it
            "\u{1B}[>1;95",  // a DA2 cut mid-parameters
            "\u{1B}P>|ghostty",  // a DCS with no terminator
        ])
    func truncatedRepliesAreReturned(partial: String) {
        let identity = Self.parse(partial)
        #expect(!identity.sawFence)
        #expect(identity.unconsumed == Array(partial.utf8))
        #expect(TerminalHost.nameFromDeviceAttributes(identity) == nil)
    }

    @Test("A DCS terminated by BEL is still an answer")
    func belTerminatedDCS() {
        // Not every terminal closes a DCS with ST; treating a BEL-terminated
        // one as unterminated would strand the rest of the buffer.
        let identity = Self.parse("\u{1B}P>|kitty 0.4\u{07}\u{1B}[?1;2c" + Self.fence)
        #expect(identity.answeredVersion)
        #expect(identity.version == "kitty 0.4", "the text after `>|`, without BEL")
        #expect(TerminalHost.nameFromDeviceAttributes(identity) == nil)
    }

    // MARK: - Through to the bytes

    @Test("An identified Apple Terminal compensates the row it was shifting")
    @MainActor
    func identificationReachesTheWire() {
        let discovered = Self.name(Self.appleTerminal)
        #expect(discovered == "Apple_Terminal")
        // The seed goes into the environment, so spell out what the detectors
        // then see rather than mutating this process's own.
        let environment = ["TUI_TERM_PROGRAM": discovered ?? ""]
        let writer = FrameDiffWriter(program: TerminalHost.detectProgram(environment: environment))
        let line = writer.buildOutputLines(
            buffer: FrameBuffer(text: "🖥️X"), terminalWidth: 8, terminalHeight: 1,
            bgCode: "", reset: "")[0]
        #expect(line.contains("\u{1B}[1C"))
    }

    #if !os(WASI)  // Exit tests need a child process, which WASI cannot start.
        /// `seedDiscoveredHost` puts the discovered name in the process
        /// environment so the existing `TerminalHost` detectors find it. That rests
        /// on ProcessInfo not serving a cached snapshot. A scratch key, not the
        /// real one, because the detectors are `static let` and whichever reads the
        /// real one first freezes it — and in an exit test, because even a scratch
        /// `setenv` writes the one environment every thread reads, and may move the
        /// array a concurrent reader is walking. See `ProcessWideState`.
        @Test("setenv is visible through ProcessInfo, which the seed depends on")
        func seedingMechanismWorks() async {
            await #expect(processExitsWith: .success) {
                let key = "TUI_SEED_MECHANISM_PROBE"
                #expect(ProcessInfo.processInfo.environment[key] == nil, "the fixture: a key nothing sets")
                ProcessWideState.setEnvironment(key, to: "Apple_Terminal")
                #expect(ProcessInfo.processInfo.environment[key] == "Apple_Terminal")
            }
        }
    #endif

    /// `wasAsked` used to be the fence flag, so a host that was asked and never
    /// answered read as "not asked" — and the explorer then hid the replies it
    /// was holding behind that. Asked is whether the exchange ran; answered
    /// is whether the fence came back.
    @MainActor
    @Test("Asked is not answered")
    func askedIsNotAnswered() {
        let saved = TerminalHost.startupIdentity
        defer { TerminalHost.startupIdentity = saved }

        TerminalHost.startupIdentity = nil
        #expect(!TerminalClient.current.wasAsked)
        #expect(!TerminalClient.current.answered)

        // Asked, and the deadline passed with DA1 in hand but no fence.
        TerminalHost.startupIdentity = Self.parse("\u{1B}[?1;2c")
        #expect(TerminalClient.current.wasAsked)
        #expect(!TerminalClient.current.answered)
        #expect(TerminalClient.current.primaryDeviceAttributes == "\u{1B}[?1;2c")

        // Asked and answered.
        TerminalHost.startupIdentity = Self.parse("\u{1B}[?1;2c" + Self.fence)
        #expect(TerminalClient.current.wasAsked)
        #expect(TerminalClient.current.answered)
    }

    /// Apple Terminal's CSI parser leaks a sequence's final byte onto the
    /// screen when the sequence carries BOTH a `?` private-parameter marker
    /// and an ECMA-48 intermediate byte (0x20…0x2F) — measured 2026-08-26 on
    /// 455.1 across all sixteen intermediates, with either half alone
    /// consumed correctly. See `Documentation/Terminals/Terminal compatibility survey.md`.
    ///
    /// The startup query runs before anything is on screen and its whole
    /// point is to be harmless to a terminal that answers none of it, so a
    /// leak here is a stray glyph in the user's shell. `CSI ? Ps $ p` —
    /// DECRQM, the way modes 2026 and 2027 are negotiated — is exactly the
    /// forbidden shape, which is the addition this guards against.
    @Test("No query carries both a private marker and an intermediate byte")
    func requestAvoidsAppleTerminalsCSILeak() {
        let offending = csiSequencesAppleTerminalLeaks(in: TerminalIdentityQuery.request)
        #expect(offending.isEmpty,
                "these leak their final byte on Apple Terminal: \(offending)")
    }
}

@Suite("Terminal mode query")
struct TerminalModeQueryTests {

    @Test("A DECRPM reply is read back as its state")
    func parsesEveryReplyValue() {
        for (value, expected) in [
            (0, TerminalModeQuery.State.notRecognised), (1, .set), (2, .reset),
            (3, .permanentlySet), (4, .permanentlyReset),
        ] {
            let reply = Array("\u{1B}[?2027;\(value)$y".utf8)
            #expect(TerminalModeQuery.parse(reply, mode: 2027) == expected)
        }
    }

    @Test("Silence is nil, not a state")
    func silenceIsNotAnAnswer() {
        // A terminal with no DECRQM answers the fence and nothing else, and
        // that must read as "it did not say" rather than as any mode value —
        // the difference between leaving the terminal alone and reconfiguring
        // it on no evidence.
        #expect(TerminalModeQuery.parse(Array("\u{1B}[0n".utf8), mode: 2027) == nil)
        #expect(TerminalModeQuery.parse([], mode: 2027) == nil)
    }

    @Test("A reply about a different mode is not mistaken for this one")
    func otherModesAreIgnored() {
        let reply = Array("\u{1B}[?2026;1$y\u{1B}[0n".utf8)
        #expect(TerminalModeQuery.parse(reply, mode: 2027) == nil)
        #expect(TerminalModeQuery.parse(reply, mode: 2026) == .set)
    }

    @Test("Only a supported-and-off mode is worth setting")
    func onlyResetNeedsSetting() {
        #expect(TerminalModeQuery.State.reset.needsSetting)
        #expect(!TerminalModeQuery.State.set.needsSetting)
        #expect(!TerminalModeQuery.State.permanentlySet.needsSetting)
        // The two that mean "asking will achieve nothing".
        #expect(!TerminalModeQuery.State.notRecognised.isSupported)
        #expect(!TerminalModeQuery.State.permanentlyReset.isSupported)
        #expect(!TerminalModeQuery.State.notRecognised.needsSetting)
        #expect(!TerminalModeQuery.State.permanentlyReset.needsSetting)
    }

    @Test("The query is fenced, and carries no shape Apple Terminal would print")
    func requestIsFencedAndShaped() {
        let request = TerminalModeQuery.request(mode: 2027)
        #expect(request.hasSuffix("\u{1B}[5n"), "must be fenced by the DSR status request")
        #expect(request.hasPrefix("\u{1B}[?2027$p"))
        // It DOES carry the unsafe shape — private marker plus intermediate —
        // which is exactly why `pinGraphemeClusteringIfNeeded()` sends it only
        // to a host measured to consume it. Pinned here so the hazard stays
        // visible next to the thing that has it.
        #expect(request.contains("$"), "DECRQM's intermediate byte")
        #expect(request.contains("?"), "DECRQM's private marker")
    }

    /// The mode exchange's read ends on the status fence, and a modified F3 —
    /// a cursor report's shape — is not it. That matters more here than at
    /// startup: the query runs again on resume, with the user at the keys.
    @Test("The fence is recognised, and a modified F3 is not one")
    func fenceDetection() {
        #expect(TerminalQueryReplies.sawStatusFence(Array("\u{1B}[0n".utf8)))
        #expect(!TerminalQueryReplies.sawStatusFence(Array("\u{1B}[?2027;1$y".utf8)))
        #expect(TerminalQueryReplies.sawStatusFence(Array("\u{1B}[?2027;1$y\u{1B}[0n".utf8)))
        #expect(!TerminalQueryReplies.sawStatusFence([]))
        #expect(!TerminalQueryReplies.sawStatusFence(Array("\u{1B}[?2027;1$y\u{1B}[1;2R".utf8)))
        #expect(!TerminalQueryReplies.sawStatusFence(Array("\u{1B}[24;80R".utf8)))
        #expect(TerminalQueryReplies.sawStatusFence(Array("\u{1B}[1;2R\u{1B}[?2027;1$y\u{1B}[0n".utf8)))
        // …and the reply is still read past the key.
        let stream = Array("\u{1B}[1;2R\u{1B}[?2027;2$y\u{1B}[0n".utf8)
        #expect(TerminalModeQuery.parse(stream, mode: 2027) == .reset)
    }
}
