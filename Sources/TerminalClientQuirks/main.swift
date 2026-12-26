//  🖥️ TUI — A Terminal UI framework for Swift
//  main.swift
//
//  Created by Wade Tregaskis
//  License: MIT
//
//  A combined diagnostic and demonstration of terminal-client determination and
//  the workarounds for the clients that need them.

import TUI

/// Terminal Client Quirks — what TUI thinks your terminal is, why, and what
/// it is doing differently as a result.
///
/// Five screens, in the order the questions arise:
///
/// 1. **Identity** — which terminal, and which signal named it. Over ssh this
///    is usually the whole story: `TERM_PROGRAM` does not survive the hop, so a
///    terminal that is perfectly well known locally arrives anonymous, and an
///    anonymous terminal is (correctly) left alone.
/// 2. **Render as** — pick a known client and see the app as it would be
///    drawn for that terminal, whatever this one is.
/// 3. **Quirks** — the measured advance model for that terminal, cluster class
///    by cluster class, and the workaround applied to each divergence.
/// 4. **Alignment** — the check that does not take any of the above on trust.
/// 5. **Custom** — a quirks record edited by hand, with the Swift literal that
///    would ship it.
struct TerminalClientQuirksApp: App {
    var body: some Scene {
        WindowGroup {
            QuirksContentView()
        }
    }
}

/// The tab host. `TerminalClient.effective` and `TerminalClient.current` are
/// read once per frame here and passed to every tab so the five screens cannot
/// disagree about which client they are describing when "Render as" changes
/// the simulated client or a new tmux client attaches.
struct QuirksContentView: View {
    @State private var tab = 0

    /// The client being simulated, or `nil` to use the one detected. Mirrors
    /// ``TUI/TerminalClient/simulated``, which is what the renderer reads —
    /// this is the control's copy of it.
    @State private var simulated: TerminalClient.Program?
    /// Whether the Custom tab's hand-built quirks set is driving the renderer.
    @State private var customEnabled = false

    var body: some View {
        // Read per frame, not once: the "Render as" screen changes it, and every
        // other screen has to describe what is actually being applied.
        let client = TerminalClient.effective
        let detected = TerminalClient.current.program
        TabView(selection: $tab) {
            Tab("Identity", value: 0) {
                ScrollView {
                    IdentificationView(client: client)
                }
            }
            Tab("Render as", value: 1) {
                ScrollView {
                    ClientPickerView(selection: $simulated, customEnabled: $customEnabled, detected: detected)
                }
            }
            Tab("Quirks", value: 2) {
                ScrollView {
                    QuirkTableView(client: client)
                }
            }
            Tab("Alignment", value: 3) {
                ScrollView {
                    AlignmentCheckView(client: client)
                }
            }
            Tab("Custom", value: 4) {
                ScrollView {
                    CustomClientView(client: client, enabled: $customEnabled)
                }
            }
        }
        .padding(.horizontal, 1)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Terminal Client Quirks").bold()
                    Text("what TUI thinks your terminal is, why, and what it does about it")
                        .foregroundStyle(.palette.foregroundSecondary)
                }
            }
            ToolbarItem(placement: .bottomBar) { StatusBar() }
        }
        .statusBarItems {
            StatusBarItem(shortcut: "q", label: "quit")
        }
    }
}

await TerminalClientQuirksApp.main()
