//  🖥️ TUI — A Terminal UI framework for Swift
//  InheritedTerminalNameTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
@testable import TUIFoundation
@testable import TUITerminalHost
@testable import TUITestSupport

/// The profile of a terminal TUI has no model of, where the environment's name
/// for it and its own XTVERSION reply disagree: the name was inherited from the
/// terminal this one was started in.
@Suite("A terminal's name inherited from another")
struct InheritedTerminalNameTests {
    private func identity(version: String) -> TerminalIdentity {
        TerminalIdentity(answeredVersion: true, version: version, sawFence: true)
    }

    @Test("A TERM_PROGRAM the reply contradicts loses to it: the terminal is the one that answered")
    func replyBeatsAnInheritedName() {
        let environment = ["TERM_PROGRAM": "WezTerm", "WEZTERM_PANE": "0", "TERM": "xterm-256color"]
        let kitty = identity(version: "kitty(0.35.2)")
        #expect(TerminalHost.detectProfile(environment: environment, identity: kitty).id == "kitty")
        #expect(TerminalHost.inheritedName(environment: environment, identity: kitty) == "WezTerm")
        // A reply that names nothing TUI knows still says it is not WezTerm.
        let unknown = identity(version: "Elsewhere 1.0")
        #expect(TerminalHost.detectProfile(environment: environment, identity: unknown).program == .unidentified)
        #expect(TerminalHost.detectProfile(environment: environment, identity: unknown).id != "wezterm")
        #expect(TerminalHost.inheritedName(environment: environment, identity: unknown) == "WezTerm")
    }

    @Test("A reply that agrees, or none, leaves the environment's name standing")
    func agreeingReply() {
        let environment = ["TERM_PROGRAM": "WezTerm"]
        let wezterm = identity(version: "WezTerm 20240203-110809-5046fc22")
        #expect(TerminalHost.detectProfile(environment: environment, identity: wezterm).id == "wezterm")
        #expect(TerminalHost.inheritedName(environment: environment, identity: wezterm) == nil)
        #expect(TerminalHost.detectProfile(environment: environment, identity: nil).id == "wezterm")
        #expect(TerminalHost.inheritedName(environment: environment, identity: nil) == nil)
    }

    @Test("A name with no reply of its own on record loses to a reply that names another terminal")
    func replyNamesAnother() {
        let environment = ["TERM_PROGRAM": "Hyper"]
        let kitty = identity(version: "kitty(0.35.2)")
        #expect(TerminalHost.detectProfile(environment: environment, identity: kitty).id == "kitty")
        #expect(TerminalHost.inheritedName(environment: environment, identity: kitty) == "Hyper")
    }

    @Test("The person's TUI_TERM_PROGRAM is not overruled by the reply")
    func personBeatsTheReply() {
        let environment = ["TUI_TERM_PROGRAM": "WezTerm"]
        let kitty = identity(version: "kitty(0.35.2)")
        #expect(TerminalHost.detectProfile(environment: environment, identity: kitty).id == "wezterm")
        #expect(TerminalHost.inheritedName(environment: environment, identity: kitty) == nil)
    }

    @Test("A modelled terminal's name that the reply takes out is told of as inherited")
    func modelledNameIsInherited() {
        let kitty = identity(version: "kitty(0.35.2)")
        #expect(TerminalHost.inheritedName(environment: ["TERM_PROGRAM": "Apple_Terminal"], identity: kitty) == "Apple_Terminal")
        let ghostty = identity(version: "ghostty 1.4.0")
        #expect(TerminalHost.inheritedName(environment: ["TMUX": "/tmp/tmux-1/default,1,0"], identity: ghostty) == "tmux")
        #expect(TerminalHost.inheritedName(environment: ["TERM_PROGRAM": "ghostty"], identity: ghostty) == nil)
    }
}
