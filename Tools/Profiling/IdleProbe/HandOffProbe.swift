//  🖥️ TUI — A Terminal UI framework for Swift
//  HandOffProbe.swift
//
//  IdleProbe's `handoff` mode, for `Tools/Smoke/hand_off_smoke.py`: a button
//  that hands the terminal to a shell command, and what it saw.
//
//  Created by Wade Tregaskis
//  License: MIT

// A PTY and child processes, neither of which wasip1 has (see main.swift).
#if !canImport(WASILibc)

import Foundation
import TUI

/// The `handoff` mode: one button, which hands the terminal to
/// `IDLE_PROBE_HANDOFF_COMMAND` (run by `/bin/sh -c`) through
/// `\.handOffTerminal`'s `running:` form, and rows saying the scene's phase,
/// how many hand-offs have ended and how the last command ended (`exit 0`,
/// `signal 2`). A row at the bottom, so a repaint at a new size shows on that
/// size's last line.
///
/// The harness's commands write their own process IDs and the app's (`$PPID
/// $$`) to `IDLE_PROBE_HANDOFF_PIDFILE`, to watch a ⌃Z stop both.
///
/// `IDLE_PROBE_HANDOFF_VIA` says how the command is run: unset, by
/// `handOffTerminal(running:arguments:)`; `process`, by a closure that starts
/// it with Foundation's `Process` and waits with `waitUntilExit()`, which runs
/// the main run loop meanwhile; `process-task`, the same from a `Task` the
/// button starts, as an action that saves first and then hands off would.
struct HandOffProbe: View {
    @Environment(\.handOffTerminal) private var handOffTerminal
    @Environment(\.scenePhase) private var scenePhase
    @State private var handOffs = 0
    @State private var outcome = "none"

    private static let environment = ProcessInfo.processInfo.environment
    private static let command = environment["IDLE_PROBE_HANDOFF_COMMAND"] ?? "true"
    private static let via = environment["IDLE_PROBE_HANDOFF_VIA"] ?? ""

    var body: some View {
        VStack(alignment: .leading) {
            Text("idle probe — handoff")
            Text("phase \(phaseName)")
            Text("handoffs \(handOffs) \(outcome)")
            Button("hand off") {
                switch Self.via {
                case "process":
                    outcome = runWithProcess(Self.command)
                    handOffs += 1
                case "process-task":
                    Task {
                        outcome = runWithProcess(Self.command)
                        handOffs += 1
                    }
                default:
                    outcome = run(Self.command)
                    handOffs += 1
                }
            }
            Spacer()
            Text("bottom row")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var phaseName: String {
        switch scenePhase {
        case .active: "active"
        case .inactive: "inactive"
        case .background: "background"
        @unknown default: "unknown"
        }
    }

    /// Runs `command` with `/bin/sh -c` through
    /// `handOffTerminal(running:arguments:)`, and says how it ended.
    private func run(_ command: String) -> String {
        do {
            switch try handOffTerminal(running: .path("/bin/sh"), arguments: ["-c", command]) {
            case .exit(let status): return "exit \(status)"
            case .uncaughtSignal(let signal): return "signal \(signal)"
            @unknown default: return "ended"
            }
        } catch {
            return "failed \(error)"
        }
    }

    /// Runs `command` with `/bin/sh -c` through Foundation's `Process` in a
    /// hand-off closure, and says how it ended. `waitUntilExit()` runs the
    /// current run loop until the command ends.
    private func runWithProcess(_ command: String) -> String {
        handOffTerminal {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = ["-c", command]
            do {
                try process.run()
            } catch {
                return "failed \(error)"
            }
            process.waitUntilExit()
            switch process.terminationReason {
            case .exit: return "exit \(process.terminationStatus)"
            case .uncaughtSignal: return "signal \(process.terminationStatus)"
            @unknown default: return "ended"
            }
        }
    }
}

#endif
