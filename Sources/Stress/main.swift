//  🖥️ TUI — A Terminal UI framework for Swift
//  main.swift
//
//  Created by LAYERED.work
//  License: MIT
//
//  A performance stress harness for TUI, shaped like an app. Its PRIMARY
//  purpose is to be a reproducible instrument for profiling and optimisation:
//  large, deep, wide view hierarchies over pseudo-randomly synthesised data
//  (seeded, so nothing is stored on disk and runs are comparable). It can also
//  be run interactively to show off complex TUIs — but that is secondary.
//
//  Modes:
//    (no flags)     interactive — a menu of scenarios (needs a terminal)
//    --selfcheck    render every scenario once headlessly; non-zero exit on empty
//                   [--full-length] play every session 150 steps resized every 37 (perf cases, bigtext-open)
//                   [--shard I/N]   only the Ith of N interleaved slices of the cases (Shard.swift)
//    --bench        timed render loop of one scenario (no PTY; for xctrace --launch)
//    --state-access what one @State read and write costs, on and off the main actor
//    --text-buffer  what a TextBuffer's edits and lookups cost at 1, 16, 100 and 512 MB [--sizes a,b]
//
//  Common options (env var | flag):
//    TUI_STRESS_SCENARIO | --scenario <id>   pick a scenario
//    TUI_STRESS_VARIANT  | --variant <id>     pick a variant of a matrix scenario
//    --variants                                  list every matrix scenario's variants
//    TUI_STRESS_SCALE    | --scale <n>        size multiplier (1 is already heavy)
//    TUI_STRESS_SEED     | --seed <n>         synthetic-data seed
//    TUI_STRESS_AUTOPILOT| --autopilot        self-drive continuous re-renders
//    --bench options: --iterations <n> --cols <c> --rows <r> --cold --frame-checksums --cache-sizes <n>
//    TUI_STRESS_STRIPES  | --stripes <b>      --bench under .alternatingRowBackgrounds(<b>): automatic, enabled, disabled
//                                                (a scenario only: any other run, or another value, stops)
//    TUI_HAIRLINES=1                          --bench as if the terminal drew hairline list separators
//
//  Sessions (interaction scripts played over time — see Sessions/Session.swift):
//    --sessions                                  list them
//    --session <id> [--steps N] [--verify] [--resize-every N] [--cols C] [--rows R] [--show] [--show-steps A-B] [--trace] [--census] [--cache-sizes N]
//    --bench --scenario session/<id> ...         a session as a benchmark
//
//  Perf cases (one line each in Cases/Tables/ — see Cases/CaseTable.swift):
//    --check-counts [--case a,b] [--counts-file F] [--show] [--shard I/N]  play every case, compare its counts with
//                                                     Cases/RecordedCounts.txt; TUI_RECORD_PERF_COUNTS=1 re-records
//    --cases [--timed] [--tags a,b]              list them (all, the timed sweep's, or those with any of the tags)
//    --session case:<id>                         a case's script, looped (Cases/CaseSession.swift)
//    --bench --scenario cases --variant <id>     a case's page at rest (Cases/CaseMatrix.swift)

import Foundation
import TUI

// Register the harness's own localized strings with the shared
// LocalizationService before any UI renders, so `L(_:)` resolves them. Harmless
// in the headless `--bench` / `--selfcheck` modes (they never read the result).
// `--check-counts` pins the language, the locale and the `TUI_` variables
// before anything reads them: the localization service, made by the line
// after, reads the language once (`CountCheck.pinEnvironment()`).
if CommandLine.arguments.contains("--check-counts") { CountCheck.pinEnvironment() }
registerStressLocalizations()

let rawArgs = Array(CommandLine.arguments.dropFirst())
let config = StressConfig.fromEnvironmentAndArgs(rawArgs)

/// Value following a `--flag`, if present.
func flagValue(_ name: String) -> String? {
    guard let i = rawArgs.firstIndex(of: name), i + 1 < rawArgs.count else { return nil }
    return rawArgs[i + 1]
}

/// Stops a run that states `--stripes` (or `TUI_STRESS_STRIPES`) in a mode
/// that would draw nothing under it — `mode` draws pages of its own — rather
/// than let an A/B meant to price the stripe time the striped build under a
/// setting that says otherwise. Only `--bench` of a scenario draws under it
/// (`Headless.benchView`); a session builds its own app around its own page.
func refuseStripes(in mode: String) {
    guard config.stripes != nil else { return }
    print("\(mode): --stripes / TUI_STRESS_STRIPES applies to --bench of a scenario only, and this run would ignore it")
    exit(1)
}

// From the registry, not a literal: the literal listed twelve of twenty ids
// and said the interactive menu shows the rest, which shows titles only.
let scenarioIDs = await MainActor.run { Scenarios.all.map(\.id).joined(separator: ", ") }
let usageText = """
    Stress — a performance stress harness for TUI.

    Interactive:  Stress
    Self-check:   Stress --selfcheck [--scale N] [--full-length] [--shard I/N]
                  (--full-length: every session 150 steps resized every 37, the perf cases and bigtext-open too)
                  (--shard I/N: only the Ith of N slices of the cases; Tools/Stress/selfcheck-sharded.sh runs all N)
    Benchmark:    Stress --bench --scenario <id> [--variant V] [--iterations N] [--cols C] [--rows R] [--cold] [--stripes automatic|enabled|disabled]
                  [--frame-checksums]  (each frame's checksum, for Tools/Profiling/frame_parity.py)
                  [--cache-sizes N]  (every cache's entry count, every N frames)
    State access: Stress --state-access  (one @State read and write, on and off the main actor, in ns)
    Text buffer:  Stress --text-buffer [--sizes 1,16,100,512]  (a TextBuffer's keys, lines, build and memory, in MB)
    Variants:     Stress --variants
    Sessions:     Stress --sessions
    Session:      Stress --session <id> [--steps N] [--verify] [--resize-every N] [--cols C] [--rows R] [--show]
                                [--show-steps A-B] [--trace] [--census] [--cache-sizes N]
                  (and Stress --bench --scenario session/<id>, which ab_bench.py can A/B)
    Counts:       Stress --check-counts [--case a,b] [--counts-file F] [--show] [--shard I/N]
                  (TUI_RECORD_PERF_COUNTS=1 writes the counts instead of comparing them)
    Cases:        Stress --cases [--timed] [--tags a,b]
                  (a case's script is the session case:<id>; its page at rest, --scenario cases --variant <id>)

    Scenario ids (the interactive menu shows titles, not ids):
    \(scenarioIDs)
    """

// A stripes value that names no behaviour stops every run, as an unknown
// scenario stops a bench: `--stripes disable` must not time the default stripe.
if let name = config.unknownStripes {
    print("stripes: '\(name)' names no behaviour; give automatic, enabled or disabled")
    exit(1)
}

// `--shard I/N` slices the selfcheck's and check-counts' cases (Shard.swift).
// Given as anything but I/N, or to any other mode, it stops the run, as a
// stripes value does, rather than be ignored: a shard that ran everything
// would pass the sharded script's totals check N times over.
let shard: Shard?
if rawArgs.contains("--shard") {
    guard let text = flagValue("--shard"), let parsed = Shard(text) else {
        print("shard: \(Shard.usage)")
        exit(1)
    }
    guard rawArgs.contains("--selfcheck") || rawArgs.contains("--check-counts") else {
        print("shard: --shard slices --selfcheck or --check-counts, and this run is neither")
        exit(1)
    }
    shard = parsed
} else {
    shard = nil
}

if rawArgs.contains("--help") || rawArgs.contains("-h") {
    print(usageText)
} else if rawArgs.contains("--variants") {
    // A matrix scenario is one id covering many shapes of one API; this is the
    // only listing of what those shapes are. Grouped by the axis each varies,
    // because reading them in axis order is how you notice the one that is
    // missing.
    await MainActor.run {
        for scenario in Scenarios.all {
            let variants = ScenarioVariants.variants(of: scenario.id)
            guard !variants.isEmpty else { continue }
            print("\(scenario.id) — \(scenario.title), \(variants.count) variants")
            var axis = ""
            // Padded to the WIDEST id, never to a constant: `padding(toLength:)`
            // truncates as readily as it pads, and this listing is machine-read
            // — `Tools/Profiling/sweep.py` takes the first word of each line as
            // the id to hand back with `--variant`. A constant 18 silently cut
            // `code-editor-tailing` to `code-editor-tailin`, which the sweep
            // then asked for and did not get.
            let column = variants.map(\.id.count).max() ?? 0
            for variant in variants {
                if variant.axis != axis {
                    axis = variant.axis
                    print("  [\(axis)]")
                }
                let pad = String(repeating: " ", count: max(0, column - variant.id.count))
                print("    \(variant.id)\(pad) \(variant.summary)")
            }
        }
    }
} else if rawArgs.contains("--sessions") {
    await MainActor.run {
        let column = Sessions.all.map(\.id.count).max() ?? 0
        for session in Sessions.all {
            let pad = String(repeating: " ", count: max(0, column - session.id.count))
            print("\(session.id)\(pad)  \(session.summary)")
            print("\(String(repeating: " ", count: column))  exercises: \(session.exercises)")
        }
    }
} else if let id = flagValue("--session") {
    refuseStripes(in: "session")
    var options = SessionRunner.Options()
    options.steps = flagValue("--steps").flatMap(Int.init) ?? options.steps
    options.width = flagValue("--cols").flatMap(Int.init) ?? options.width
    options.height = flagValue("--rows").flatMap(Int.init) ?? options.height
    options.verify = rawArgs.contains("--verify")
    options.resizeEvery = flagValue("--resize-every").flatMap(Int.init) ?? 0
    options.show = rawArgs.contains("--show")
    if let steps = flagValue("--show-steps")?.split(separator: "-").compactMap({ Int($0) }), let first = steps.first {
        options.showSteps = first...max(first, steps.last ?? first)
    }
    options.trace = rawArgs.contains("--trace")
    options.census = rawArgs.contains("--census")
    options.cacheSizesEvery = flagValue("--cache-sizes").flatMap(Int.init) ?? 0
    let code = await MainActor.run { () -> Int32 in
        guard let descriptor = Sessions.byID(id) else {
            print("session: unknown session '\(id)'. Known: \(Sessions.all.map(\.id).joined(separator: ", "))")
            return 1
        }
        let sized = options.sized(for: descriptor)
        let report = SessionRunner.run(descriptor, config: config, options: sized)
        SessionRunner.print(report, id: id, options: sized, config: config)
        return report.passed ? 0 : 1
    }
    exit(code)
} else if rawArgs.contains("--cases") {
    let tags = Set(flagValue("--tags")?.split(separator: ",").map(String.init) ?? [])
    let timedOnly = rawArgs.contains("--timed")
    exit(CaseTables.list(timedOnly: timedOnly, tags: tags))
} else if rawArgs.contains("--check-counts") {
    refuseStripes(in: "check-counts")
    var options = CountCheck.Options()
    options.only = Set(flagValue("--case")?.split(separator: ",").map(String.init) ?? [])
    options.path = flagValue("--counts-file") ?? options.path
    options.records = ProcessInfo.processInfo.environment[CountCheck.recordVariable] == "1"
    options.shows = rawArgs.contains("--show")
    options.shard = shard
    let code = await MainActor.run { CountCheck.run(options) }
    exit(code)
} else if rawArgs.contains("--state-access") {
    // What one `@State` read and write costs, on the main actor and off it
    // (StateAccessBench.swift).
    exit(await StateAccessBench.run())
} else if rawArgs.contains("--text-buffer") {
    // What a TextBuffer's edits and lookups cost at each size, in MB
    // (TextBufferBench.swift).
    let sizes = flagValue("--sizes")?.split(separator: ",").compactMap { Int($0) } ?? [1, 16, 100, 512]
    exit(TextBufferBench.run(sizes: sizes))
} else if rawArgs.contains("--selfcheck") {
    refuseStripes(in: "selfcheck")
    let fullLength = rawArgs.contains("--full-length")
    let failures = await MainActor.run { Headless.selfcheck(config, fullLength: fullLength, shard: shard) }
    exit(failures == 0 ? 0 : 1)
} else if rawArgs.contains("--bench") {
    // A bench draws no terminal, so nothing answers whether it draws hairlines:
    // `TUI_HAIRLINES=1` says yes, to price what a list's `.hairline`
    // separators cost the render on a host that draws them (the marks; the
    // writer and the placements are the run loop's, which a bench does not run).
    if ProcessInfo.processInfo.environment["TUI_HAIRLINES"] == "1" {
        await MainActor.run { KittyGraphics.isHairlineSupported = true }
    }
    let iterations = flagValue("--iterations").flatMap(Int.init) ?? 2_000
    let cols = flagValue("--cols").flatMap(Int.init) ?? 120
    let rows = flagValue("--rows").flatMap(Int.init) ?? 40
    let cold = rawArgs.contains("--cold")
    let code = await MainActor.run { () -> Int in
        let id = config.initialScenario ?? Scenarios.all.first?.id ?? "megalist"
        // A session where a scenario is expected — `session/<id>` — so the
        // tools built around `--bench --scenario` play sessions unchanged. One
        // step per iteration; `--cold` has no meaning for a session, whose
        // oracle is `--verify`.
        if id.hasPrefix(Sessions.scenarioPrefix) {
            refuseStripes(in: "bench")
            let sessionID = String(id.dropFirst(Sessions.scenarioPrefix.count))
            guard let descriptor = Sessions.byID(sessionID) else {
                print("bench: unknown session '\(sessionID)'. Known: \(Sessions.all.map(\.id).joined(separator: ", "))")
                return 1
            }
            var options = SessionRunner.Options()
            options.steps = iterations
            options.width = cols
            options.height = rows
            options.checks = false
            options.frameChecksums = rawArgs.contains("--frame-checksums")
            options = options.sized(for: descriptor)
            let report = SessionRunner.run(descriptor, config: config, options: options)
            SessionRunner.print(report, id: sessionID, options: options, config: config)
            return 0
        }
        return Headless.bench(
            id, config: config, iterations: iterations, cols: cols, rows: rows, cold: cold,
            census: rawArgs.contains("--census"), frameChecksums: rawArgs.contains("--frame-checksums"),
            cacheSizesEvery: flagValue("--cache-sizes").flatMap(Int.init) ?? 0)
    }
    exit(Int32(code))
} else {
    refuseStripes(in: "interactive")
    await StressApp.main()
}
