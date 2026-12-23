//  🖥️ TUI — A Terminal UI framework for Swift
//  main.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUI

#if canImport(Glibc)
    import Glibc
#elseif canImport(Musl)
    import Musl
#endif

// The probe is driven through a PTY and starts a child process, neither of
// which wasip1 has; it builds there only because `swift build --build-tests`
// builds every product.
#if !canImport(WASILibc)

// MARK: - Why this exists
//
// `idle_cpu.py` answers "does a static screen cost anything?", but only if the
// screen is genuinely static. Every page of `Example` that shows an `Image` also
// carries focusable controls, and a focused control pulses — so the loop is
// legitimately awake and the measurement says nothing about the image.
//
// This is the smallest app that can be asked the question: ONE view, nothing
// focusable, no spinner, no cursor, no notifications, no timers. Whatever CPU it
// burns is the subject under test and nothing else.
//
// Run each mode for the same window and compare. `text` is the control: it is
// known-static, so a non-zero reading there means the harness or the terminal is
// the source, not the view.
//
//     swift build -c release --product IdleProbe
//     BIN="$(swift build -c release --product IdleProbe --show-bin-path)/IdleProbe"
//     TUI_CONFIG_DIR=$(mktemp -d) IDLE_PROBE_MODE=text  python3 Tools/Profiling/idle_cpu.py "$BIN"
//     TUI_CONFIG_DIR=$(mktemp -d) IDLE_PROBE_MODE=image python3 Tools/Profiling/idle_cpu.py "$BIN"
//
// `Tools/Profiling/idle-image.sh` does exactly that, both modes, one command.
//
// TUI_CONFIG_DIR matters: without it a PTY probe writes to the real
// preferences directory. $HOME does not isolate it on macOS.
//
// Two modes serve `Tools/Smoke/quit_key_smoke.py` instead, which wants the
// smallest app for a different question — what the terminal driver does with
// the Control keys while TUI runs: `keys` shows each key the app hears,
// and `hang` blocks its main thread once on screen (`crash` traps there
// instead, for what the crash handlers hand back); in `keys`,
// `IDLE_PROBE_SHORTCUTS` binds Control shortcuts and `IDLE_PROBE_STALL_KEY`
// names a key that stalls the main thread for three seconds (`KeyEcho`). So does
// `IDLE_PROBE_CHILD_PIDFILE`, in any mode: a child in the app's process group
// (bottom of this file). `Tools/Smoke/no_terminal_smoke.py` wants it too, for
// what an app does with no terminal (`IDLE_PROBE_NO_TERMINAL`, on the app).
//
// One mode serves `Tools/Smoke/activation_batch_smoke.py`: `presses` puts one
// control on screen and logs what the app does to a file (`Presses`), for what
// the run loop does with presses that arrive together.
//
// And one serves `Tools/Smoke/hand_off_smoke.py`: `handoff` hands the terminal
// to a shell command and takes it back (`HandOffProbe`). And one
// `Tools/Smoke/output_capture_smoke.py`: `output` prints from a button's
// action (`OutputProbe`).

// MARK: - Mode

/// What to put on screen. Each is deliberately a single view with no
/// interactivity, so the loop has no legitimate reason to wake.
enum ProbeMode: String {
    /// The control: a plain `Text`. Known static; the baseline every other
    /// reading is compared against.
    case text
    /// The subject: an `Image`. A missing file is fine and is in fact the
    /// cheaper test — the load fails fast and settles into the failure phase,
    /// after which nothing should change. Point `IDLE_PROBE_IMAGE` at a real
    /// file to measure a decoded image instead.
    case image
    /// A spinner: the known-NOT-idle case, so a run can prove the harness
    /// notices activity at all. A reading of ~0 here means the measurement is
    /// broken, not that the app is efficient.
    case spinner
    /// Each key the app hears, one row per key (`key ctrl-c`), so a PTY can
    /// tell a key that arrived from one the driver turned into a signal. The
    /// keys go on down the input chain, so ⌃Q still quits.
    case keys
    /// A main thread that never returns once the first frame is up, as an
    /// app stuck in a loop or a blocking call: what the user's quit key, `⌃\`,
    /// has to end anyway.
    case hang
    /// A main thread that traps once the first frame is up, as an app's
    /// `fatalError` or a force-unwrapped nil does: what the crash handlers
    /// (`FatalSignalTerminalRestore`) have to hand the terminal back from.
    case crash
    /// One control, whose action disables it: what two presses read in one
    /// batch do. See ``Presses``.
    case presses
    /// One button, which hands the terminal to a shell command through
    /// `\.handOffTerminal`. See ``HandOffProbe``.
    case handoff
    /// One button, which prints a line to standard output and one to
    /// standard error: what `output_capture_smoke.py` checks never reaches the
    /// screen while the app runs. See ``OutputProbe``.
    case output

    static var current: Self {
        ProcessInfo.processInfo.environment["IDLE_PROBE_MODE"]
            .flatMap { Self(rawValue: $0) } ?? .text
    }
}

private let imagePath =
    ProcessInfo.processInfo.environment["IDLE_PROBE_IMAGE"] ?? "/idle-probe-no-such-file.png"

// MARK: - The app

struct IdleProbeApp: App {
    /// The frame-rate cap, from `IDLE_PROBE_MAX_FPS` (`Presses`).
    var maxFrameRate: Int {
        ProcessInfo.processInfo.environment["IDLE_PROBE_MAX_FPS"].flatMap(Int.init) ?? 60
    }

    var body: some Scene {
        WindowGroup {
            ProbeContent()
                .quitWarning(Self.quitWarning ?? "", isActive: Self.quitWarning != nil)
        }
        .quitConfirmation(Self.quitConfirmation)
    }

    /// What `quit_key_smoke.py` asks an app to state: `IDLE_PROBE_QUIT_WARNING`,
    /// as a warning.
    private static let quitWarning = ProcessInfo.processInfo.environment["IDLE_PROBE_QUIT_WARNING"]

    /// And `IDLE_PROBE_QUIT_CONFIRMATION`, as when quitting asks: `always` or
    /// `whenWarned`, and otherwise the default.
    private static var quitConfirmation: QuitConfirmation {
        switch ProcessInfo.processInfo.environment["IDLE_PROBE_QUIT_CONFIRMATION"] {
        case "always": .always
        case "whenWarned": .whenWarned
        default: .automatic
        }
    }

    /// With `IDLE_PROBE_NO_TERMINAL` set, what `no_terminal_smoke.py` asks of
    /// an app that has something to do without a terminal: `report` draws a view
    /// once and ends with status 7, and `tty` runs on the controlling terminal,
    /// its piped input and output reachable: the first line of stdin goes to
    /// stdout, as a tool in a pipeline's answer does. Unset, the default.
    static func runWithoutTerminal(_ situation: NoTerminal) async -> NoTerminal.Outcome {
        switch ProcessInfo.processInfo.environment["IDLE_PROBE_NO_TERMINAL"] {
        case "report":
            print("input \(situation.input), output \(situation.output)")
            renderOnce {
                VStack(alignment: .leading) {
                    Text("idle probe — report").bold().foregroundStyle(.red)
                    Text("second row")
                }
            }
            return 7
        case "tty":
            guard situation.canDrawOnControllingTerminal else {
                print("no controlling terminal")
                return 8
            }
            let line = situation.pipedInput.flatMap { String(data: $0.availableData, encoding: .utf8) } ?? ""
            situation.pipedOutput?.write(Data("from stdin: \(line)".utf8))
            return .drawOnControllingTerminal
        default:
            return situation.reportFailure()
        }
    }
}

private struct ProbeContent: View {
    var body: some View {
        switch ProbeMode.current {
        case .text:
            Text("idle probe — text")
        case .image:
            Image(.file(imagePath))
                .frame(width: 40, height: 20)
        case .spinner:
            Spinner()
        case .keys:
            KeyEcho()
        case .hang:
            Text("idle probe — hanging")
                .onAppear {
                    // After the frame is drawn, not during it.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                        while true { Thread.sleep(forTimeInterval: 1) }
                    }
                }
        case .crash:
            Text("idle probe — crashing")
                .onAppear {
                    // After the frame is drawn, and a second to see it.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                        fatalError("idle probe — crashing on cue")
                    }
                }
        case .presses:
            Presses()
        case .handoff:
            HandOffProbe()
        case .output:
            OutputProbe()
        }
    }
}

/// The `presses` mode: one control (`IDLE_PROBE_CONTROL`), written the way the
/// common SwiftUI program writes it, its action setting the state that disables
/// it, and a log of what happened, one line each, with the time, in
/// `IDLE_PROBE_LOG`: `body`, for each evaluation of this view; `ran n`, for the
/// action; `key x`, for a key nothing took first.
///
/// `IDLE_PROBE_GATED=0` leaves the `.disabled` off, so a test can tell one
/// action from a lost press. `IDLE_PROBE_TASK_WRITE=1` makes the disabling write
/// the first thing a `Task` does. `IDLE_PROBE_FRAME_MS` makes every frame take
/// that long, on the main thread, as an app's slow body would; and
/// `IDLE_PROBE_MAX_FPS` sets the frame-rate cap.
private struct Presses: View {
    @State private var isSaving = false
    @State private var runs = 0
    @State private var isOn = false
    @State private var text = ""
    @State private var selection: Int?
    @FocusState private var isNaming: Bool

    private static let environment = ProcessInfo.processInfo.environment
    private static let control = environment["IDLE_PROBE_CONTROL"] ?? "button"
    private static let gated = environment["IDLE_PROBE_GATED"] != "0"
    private static let writesInTask = environment["IDLE_PROBE_TASK_WRITE"] == "1"
    private static let frameSeconds = (Double(environment["IDLE_PROBE_FRAME_MS"] ?? "") ?? 0) / 1000
    private static let log: FileHandle? = environment["IDLE_PROBE_LOG"].flatMap { path in
        _ = FileManager.default.createFile(atPath: path, contents: nil)
        return FileHandle(forWritingAtPath: path)
    }

    private static func note(_ line: String) {
        let time = Date().timeIntervalSince1970.formatted(.fixed(3))
        log?.write(Data("\(time) \(line)\n".utf8))
    }

    private func ran() {
        runs += 1
        Self.note("ran \(runs)")
        if Self.writesInTask {
            Task { isSaving = true }
        } else {
            isSaving = true
        }
    }

    var body: some View {
        // The `return` below makes this an ordinary body, not a view
        // builder's, so these two calls are plain statements.
        Self.note("body \(text.count)")
        Thread.sleep(forTimeInterval: Self.frameSeconds)
        return VStack(alignment: .leading) {
            Text("idle probe — presses")
            subject.disabled(Self.gated && isSaving)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onKeyEvent { event in
            if event.phase == .press { Self.note("key \(event.key)") }
            return false
        }
    }

    @ViewBuilder private var subject: some View {
        switch Self.control {
        case "toggle":
            Toggle("Save", isOn: Binding(get: { isOn }, set: { isOn = $0; ran() }))
        case "tap":
            Text("Save").onTapGesture { ran() }
        case "link":
            Link("Save", destination: URL(string: "https://example.com")!)
                .environment(\.openURL, OpenURLAction { _ in
                    MainActor.assumeIsolated { ran() }
                    return .handled
                })
        case "shortcut":
            Button("Save") { ran() }.keyboardShortcut("s", modifiers: .control)
        case "default":
            Button("Save") { ran() }.keyboardShortcut(.defaultAction)
        case "menu":
            Menu("Actions") {
                Button("Save") { ran() }
            }
        case "field":
            TextField("Name", text: $text)
        case "submit":
            TextField("Name", text: $text).onSubmit { ran() }
        case "reveal":
            Button("Save") { ran() }.onKeyPress("n") {
                (isOn, isNaming) = (true, true)
                return .handled
            }
            if isOn { TextField("Name", text: $text).focused($isNaming) }
        case "list":
            List(selection: $selection) {
                ForEach(0..<200, id: \.self) { Text("row \($0)") }
            }
        default:
            Button("Save") { ran() }
        }
    }
}

/// The `keys` mode: every key the app hears, in order, from the top-left
/// corner down, so a row once drawn never moves and each new one is written
/// whole — what a PTY reading the bytes needs to find `key ctrl-y`.
///
/// With `IDLE_PROBE_SHORTCUTS` set, a Control `.keyboardShortcut` for each of
/// its space-separated keys (`\ 4` binds ⌃\ and ⌃4; `M-\` binds ⌃⌥\), each
/// adding `key ran ctrl-…` when it runs: what an app's own binding on the
/// quit key's chord does.
private struct KeyEcho: View {
    @State private var heard: [String] = []

    /// The keys `IDLE_PROBE_SHORTCUTS` binds with Control, and whether with
    /// Option too.
    private static let shortcuts: [(key: Character, option: Bool)] =
        (ProcessInfo.processInfo.environment["IDLE_PROBE_SHORTCUTS"] ?? "")
        .split(separator: " ").compactMap { word in
            let option = word.hasPrefix("M-")
            return word.dropFirst(option ? 2 : 0).first.map { ($0, option) }
        }

    var body: some View {
        VStack(alignment: .leading) {
            Text("idle probe — keys")
            ForEach(Self.shortcuts.indices, id: \.self) { index in
                let (character, option) = Self.shortcuts[index]
                let name = (option ? "ctrl-alt-" : "ctrl-") + String(character)
                Button("bound \(name)") { heard.append("ran \(name)") }
                    .keyboardShortcut(KeyEquivalent(character), modifiers: option ? [.control, .option] : .control)
            }
            ForEach(heard.indices, id: \.self) { index in
                Text("key \(heard[index])")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onKeyEvent { event in
            let name: String
            if case .character(let character) = event.key {
                name = String(character)
            } else {
                name = "\(event.key)"
            }
            heard.append((event.ctrl ? "ctrl-" : "") + name)
            // A slow frame, not a hang: the loop stops reading for three
            // seconds, then carries on (`IDLE_PROBE_STALL_KEY`).
            if event.key == .character(Self.stallKey ?? "\u{0}"), event.phase == .press {
                Thread.sleep(forTimeInterval: 3)
            }
            return false
        }
    }

    /// The key that stalls the main thread for three seconds once heard, from
    /// `IDLE_PROBE_STALL_KEY`: what the stall watchdog has to tell from a hang.
    private static let stallKey = ProcessInfo.processInfo.environment["IDLE_PROBE_STALL_KEY"]?.first
}

// MARK: - A child in the app's process group
//
// `quit_key_smoke.py` asks whether the quit key ends the app's children as the
// terminal driver's ⌃\ does: with `IDLE_PROBE_CHILD_PIDFILE` set, the probe
// starts `sleep` in its own process group, as an app starts a helper, and
// writes its own process ID and the child's to that file. POSIX's process
// groups and `posix_spawn`, so not on Windows, which has neither.
#if !os(Windows)
if let path = ProcessInfo.processInfo.environment["IDLE_PROBE_CHILD_PIDFILE"] {
    var child: pid_t = 0
    let arguments: [UnsafeMutablePointer<CChar>?] = unsafe [strdup("/bin/sleep"), strdup("120"), nil]
    let environment: [UnsafeMutablePointer<CChar>?] = unsafe [nil]
    if unsafe posix_spawn(&child, "/bin/sleep", nil, nil, arguments, environment) == 0 {
        try? "\(getpid()) \(child)".write(toFile: path, atomically: true, encoding: .utf8)
    }
    unsafe arguments.forEach { unsafe free($0) }
}
#endif

await IdleProbeApp.main()

#else

FileHandle.standardError.write(Data("IdleProbe needs a PTY and child processes, which WebAssembly has neither of.\n".utf8))

#endif

/// The `output` mode: a button, on `p` too, that prints `from stdout N` with
/// `print` and writes `from stderr N` to standard error, and a row counting
/// the presses in stars, which the smoke waits for: a star is drawn only as
/// text, where a numeral could be part of a cursor move.
private struct OutputProbe: View {
    @State private var printed = 0

    var body: some View {
        VStack(alignment: .leading) {
            Text("idle probe — output")
            Button("Print") {
                printed += 1
                print("from stdout \(printed)")
                FileHandle.standardError.write(Data("from stderr \(printed)\n".utf8))
            }
            .keyboardShortcut("p", modifiers: [])
            Text("printed " + String(repeating: "*", count: printed))
        }
    }
}
