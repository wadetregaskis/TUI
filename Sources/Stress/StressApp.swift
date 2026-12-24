//  🖥️ TUI — A Terminal UI framework for Swift
//  StressApp.swift
//
//  Created by LAYERED.work
//  License: MIT

import Observation
import TUI

// MARK: - Shared clock

/// A frame counter (and the autopilot flag) shared with scenarios through the
/// environment. The autopilot (or real input) bumps `tick`; scenarios that
/// animate/churn observe it. Using `@Observable` means a bump invalidates only
/// the views that actually read it.
@MainActor
@Observable
final class StressClock {
    var tick: Int = 0
    var autopilot: Bool

    init(autopilot: Bool = false) {
        self.autopilot = autopilot
    }
}

// MARK: - App

/// The interactive stress app. Reads its configuration from the environment +
/// CLI on construction (so `App.main()` needs no parameters), and hosts a menu
/// that opens one scenario at a time.
struct StressApp: App {
    let config: StressConfig

    init() {
        config = StressConfig.fromEnvironmentAndArgs(Array(CommandLine.arguments.dropFirst()))
    }

    var body: some Scene {
        WindowGroup {
            RootView(config: config)
                // The line of key hints, opted into: every bar is the app's to
                // place.
                .toolbar {
                    ToolbarItem(placement: .bottomBar) { StatusBar() }
                }
        }
    }
}

// MARK: - Root view (menu + router)

private struct RootView: View {
    let config: StressConfig

    @State private var clock: StressClock
    @State private var scale: Int
    @State private var menuIndex = 0
    /// The currently-open scenario id, or `nil` for the menu.
    @State private var activeID: String?
    /// The built scenario view, held across frames so heavy data is synthesised
    /// once (on open / scale change), not rebuilt every frame.
    @State private var activeView: AnyView?

    init(config: StressConfig) {
        self.config = config
        // Autopilot's state from the first frame, so the task below starts
        // with it rather than restarting once `onAppear` would have set it.
        _clock = State(wrappedValue: StressClock(autopilot: config.autopilot))
        _scale = State(wrappedValue: config.scale)
    }

    /// The size-and-seed config reflecting the live `scale`.
    private var liveConfig: StressConfig {
        var c = config
        c.scale = scale
        return c
    }

    var body: some View {
        content
            .environment(clock)
            .onAppear {
                if activeView == nil, let id = config.initialScenario { open(id) }
            }
            // Restarted whenever autopilot is switched (`a`), and over at once
            // while it is off: a loop left running then woke the process about
            // 30 times a second to do nothing. Reading the flag here makes the
            // root observe it, so a switch re-renders the root once; the tick,
            // which changes every frame, is still read only in the leaf
            // (`AutopilotStatus`, and the note in `content`).
            .task(id: clock.autopilot) { [clock, isOn = clock.autopilot] in
                guard isOn else { return }
                // Keep the demand-driven loop busy while autopilot is on. The
                // flag and counter both live on the (Sendable) clock; mutate on
                // the main actor so it's serialised with rendering.
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(33))
                    await MainActor.run { if clock.autopilot { clock.tick &+= 1 } }
                }
            }
            .onKeyEvent { handleKey($0) }
    }

    @ViewBuilder
    private var content: some View {
        if let view = activeView, let id = activeID {
            VStack(alignment: .leading, spacing: 0) {
                view
                Divider()
                // The clock is read in `AutopilotStatus`, a leaf, and NOT here.
                // An `@Observable` change invalidates the identity whose body
                // read it — together with everything below it, because a row
                // may have captured a value that body derived. Read at the
                // root, every tick threw away every scenario's memo, and every
                // frame under autopilot cost its cold price: `fanout` 113 ms
                // for 12.8 ms of work. Read in the footer, a tick re-renders
                // the footer.
                HStack(spacing: 0) {
                    Text(footer(for: id)).foregroundStyle(.secondary)
                    AutopilotStatus()
                    Text("   [\(L("stress.shell.footer.hint"))]").foregroundStyle(.secondary)
                }
            }
        } else {
            menu
        }
    }

    private var menu: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("stress.shell.menu.title").bold()
            HStack(spacing: 0) {
                Text("\(L("stress.shell.label.scale")) \(scale) · \(L("stress.shell.label.seed")) \(config.seed) "
                    + "· \(L("stress.shell.label.autopilot")) ")
                AutopilotStatus()
            }
            .foregroundStyle(.secondary)
            Divider()
            // As many of the scenarios as there are rows for, round the cursor:
            // drawn whole, a menu taller than the terminal kept its cursor
            // below the last row.
            GeometryReader { proxy in
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(shownScenarios(rows: proxy.size.height), id: \.self) { index in
                        menuRow(index)
                    }
                }
            }
            Divider()
            // The highlighted scenario's one-line description. Here rather than
            // per row for two reasons: the menu's height stays put as the
            // cursor moves (a row that grew when selected would shift every row
            // under it), and only one of these is ever worth reading at a time.
            //
            // It is also the only reader `blurb` has. The field and its seven
            // translations existed with nothing drawing them — the parity test
            // over the string tables required `stress.scenario.<id>.blurb` in
            // every language, so 21 scenarios' worth of prose was written,
            // checked, and never shown to anybody.
            Text(Scenarios.all.indices.contains(menuIndex)
                ? Scenarios.all[menuIndex].localizedBlurb : "")
                .foregroundStyle(.secondary)
            Text("stress.shell.menu.help")
                .foregroundStyle(.secondary)
        }
        .padding(1)
    }

    /// One scenario's row of the menu.
    private func menuRow(_ index: Int) -> some View {
        let scenario = Scenarios.all[index]
        return HStack {
            Text(index == menuIndex ? "▶ \(scenario.localizedTitle)" : "  \(scenario.localizedTitle)")
                .foregroundStyle(index == menuIndex ? .accentColor : .primary)
            Spacer()
            Text(scenario.localizedStresses).foregroundStyle(.secondary)
        }
    }

    /// The scenarios the menu shows in `rows` rows: all of them where they fit,
    /// else those round the cursor.
    private func shownScenarios(rows: Int) -> Range<Int> {
        let count = Scenarios.all.count
        let shown = min(count, max(1, rows))
        let first = min(max(0, menuIndex - shown / 2), count - shown)
        return first..<(first + shown)
    }

    private func footer(for id: String) -> String {
        let title = Scenarios.byID(id)?.localizedTitle ?? id
        return "\(title) · \(L("stress.shell.label.scale")) \(scale) "
            + "· \(L("stress.shell.label.autopilot")) "
    }

    // MARK: Navigation

    private func open(_ id: String) {
        guard let scenario = Scenarios.byID(id) else { return }
        activeID = id
        activeView = scenario.make(liveConfig)
    }

    private func rebuildActive() {
        if let id = activeID { open(id) }
    }

    private func close() {
        activeID = nil
        activeView = nil
    }

    // MARK: Input

    private func handleKey(_ event: KeyEvent) -> Bool {
        switch event.key {
        case .character("+"), .character("="):
            scale += 1
            rebuildActive()
            return true
        case .character("-"), .character("_"):
            scale = max(1, scale - 1)
            rebuildActive()
            return true
        case .character("a"):
            clock.autopilot.toggle()
            return true
        default:
            break
        }

        if activeID != nil {
            // In a scenario: esc returns to the menu; everything else (arrows,
            // page keys) falls through to the focused List/ScrollView.
            if event.key == .escape {
                close()
                return true
            }
            return false
        }

        // On the menu.
        switch event.key {
        case .up:
            menuIndex = max(0, menuIndex - 1)
            return true
        case .down:
            menuIndex = min(Scenarios.all.count - 1, menuIndex + 1)
            return true
        case .enter:
            open(Scenarios.all[menuIndex].id)
            return true
        default:
            // esc on the menu falls through to the default quit handler.
            return false
        }
    }
}

// MARK: - The one view that reads the clock

/// The autopilot status — on, with the frame number, or off.
///
/// The only body in the shell that reads `clock.tick`, and deliberately a
/// leaf: an `@Observable` change invalidates the view whose body read it and
/// everything below, so the reader decides how much of the tree a tick costs.
/// Reading `clock.tick` here while autopilot is on is **load-bearing**: it is
/// what makes the tick *observed*, so each bump schedules a frame. Without a
/// reader on screen, autopilot would increment an unobserved counter and
/// nothing would render. The frame number is also the user's signal that
/// autopilot is running.
private struct AutopilotStatus: View {
    @Environment(StressClock.self) private var clock

    var body: some View {
        Text(
            clock.autopilot
                ? "\(L("stress.shell.autopilot.on")) · \(L("stress.shell.autopilot.frame")) \(clock.tick)"
                : L("stress.shell.autopilot.off")
        )
        .foregroundStyle(.secondary)
    }
}
