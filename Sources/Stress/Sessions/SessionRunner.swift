//  🖥️ TUI — A Terminal UI framework for Swift
//  SessionRunner.swift
//
//  Plays a session and reports what each kind of step cost and whether any
//  frame came out wrong. "Wrong" has one definition here, and it needs no
//  expected pictures: a frame drawn through the render cache must be the
//  frame drawn with the cache emptied first. A second instance plays the same
//  script with its cache cleared before every frame, and the two screens are
//  compared step by step.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUI
import TUICore

enum SessionRunner {
    /// How a session is played.
    struct Options {
        /// How many steps to play.
        var steps = 400
        /// The terminal's starting size.
        var width = 120
        var height = 40
        /// Whether to play a cache-cleared twin and compare every frame.
        var verify = false
        /// Resize the terminal every this many steps; `0` never does. The sizes
        /// cycle through three, narrower and shorter then wider and taller than
        /// the start, as a window dragged about does.
        var resizeEvery = 0
        /// Print the last frame, styling stripped — what a session is doing,
        /// for the person writing one.
        var show = false
        /// Print the frame drawn after each of these steps, styling stripped —
        /// what a step did, for the person writing a session, or chasing what
        /// a check reported.
        var showSteps: ClosedRange<Int>?
        /// Print every step as it is played: its action and input, what its
        /// frame cost, and how many bytes it wrote.
        var trace = false
        /// Ask the session whether each frame shows what it should (see
        /// ``StressSession/check(_:after:)``). Outside the timed region, but
        /// off for `--bench`, which measures and nothing else.
        var checks = true
        /// Count the observation registrations the warm instance's bodies
        /// arm and fire, by kind of reader (``ObservationCensus``), and print
        /// them at each checkpoint and at the end.
        var census = false
        // Read by `Tools/Profiling/cache_growth.py`.
        /// Print every cache's entry count every this many steps (0: never),
        /// for the cache-growth tool.
        var cacheSizesEvery = 0
        // Read by `Tools/Profiling/frame_parity.py`.
        /// Print a checksum of the screen after each step (`--frame-checksums`),
        /// for the frame-parity tool to compare two builds frame by frame.
        var frameChecksums = false

        /// These options at the size `descriptor` always plays at, if it has
        /// one (``SessionDescriptor/size``): a perf case's. Applied wherever
        /// a session is run and reported, so the report says the size played.
        func sized(for descriptor: SessionDescriptor) -> Self {
            guard let size = descriptor.size else { return self }
            var sized = self
            (sized.width, sized.height) = size
            return sized
        }
    }

    /// What one kind of step cost, over every step of that kind.
    struct ActionCost {
        var count = 0
        var cpuNanos: [UInt64] = []
        var bytes = 0

        var totalNanos: UInt64 { cpuNanos.reduce(0, &+) }

        /// The `fraction` quantile, in microseconds.
        func quantileMicros(_ fraction: Double) -> Double {
            guard !cpuNanos.isEmpty else { return 0 }
            let sorted = cpuNanos.sorted()
            let index = min(sorted.count - 1, Int(clamping: (Double(sorted.count - 1) * fraction).rounded()))
            return Double(sorted[index]) / 1_000
        }
    }

    /// What a run found.
    struct Report {
        var costs: [String: ActionCost] = [:]
        var steps = 0
        var wallNanos: UInt64 = 0
        var cpuNanos: UInt64 = 0
        var bytes = 0
        /// Every step whose frame differed from the cache-cleared twin's.
        var divergentSteps: [Int] = []
        /// The first few of those, described.
        var divergences: [String] = []
        /// Whether `TUI_VERIFY_RENDER_MEMO` was set, and what it found on the
        /// warm instance: served buffers that a fresh render disagreed with.
        var memoVerified = false
        var staleServes: [String] = []
        /// The steps whose frames served them.
        var staleServeSteps: [Int] = []
        /// Whether `TUI_VERIFY_MEASURE_MEMO` was set, and what it found on
        /// the warm instance: served sizes that a fresh measure disagreed with.
        var sizesVerified = false
        var staleSizes: [String] = []
        /// The steps whose frames served them.
        var staleSizeSteps: [Int] = []
        /// What the walk audit found on the warm instance, under
        /// `TUI_AUDIT_WALK_DEPTHS` in a debug build (``WalkDepthAudit``): every
        /// view measured at a depth it is not drawn at, and every place whose
        /// `AnyView`s noted two erased types (`ERASED`). Empty otherwise.
        var walkDepths: [String] = []
        /// Every step whose frame did not show what the session said it must.
        var brokenSteps: [Int] = []
        /// The first few of those, described.
        var brokenExpectations: [String] = []
        /// The frames with a problem the session lists as known
        /// (``StressSession/knownIssues``), by its tag: how many, and the
        /// first, described.
        var knownIssues: [String: (frames: Int, first: String)] = [:]
        /// What each known issue is, by its tag.
        var knownIssueNotes: [String: String] = [:]
        /// A step whose twin chose a different action: the SCRIPT is not
        /// deterministic, and nothing it found can be trusted.
        var scriptMismatch: String?
        /// What the warm instance's render cache did over the steps, the page's
        /// opening frame left out: the value memos' hits, misses and stores, and
        /// the memoized rows composed against those served. The same script at
        /// the same instants does the same work, so, unlike the timings, two
        /// builds' counts can be compared on any machine. All but the
        /// value-memo hits: they vary by a few in a thousand between two runs
        /// of one build (see the README), so a difference that small is noise.
        var cacheStats = RenderCache.Stats()
        var rowWork = RenderCache.RowWork()
        /// How the warm instance's frames settled, its opening frame included:
        /// how many its effects made walk again before they were written.
        var effectSettling = EffectStage.Settling()
        /// How often each end-of-pass prune walked its entries over the
        /// steps, the opening frame left out: "render cache walked W of P,
        /// state walked W of P" (`PruneWitness`).
        var prunes = ""

        /// Whether the run found nothing wrong: no divergence from the twin, no
        /// frame that failed the session's own check, and a deterministic script.
        var passed: Bool {
            divergentSteps.isEmpty && brokenSteps.isEmpty && staleServes.isEmpty && staleSizes.isEmpty
                && walkDepths.isEmpty && scriptMismatch == nil
        }
        /// The last frame, when asked for (``Options/show``).
        var lastScreen: [String] = []
        /// What the run looked like at each of the session's checkpoints
        /// (``StressSession/checkpointEvery``), one line each.
        var checkpoints: [String] = []
        /// What the session did once its steps were played
        /// (``StressSession/finish()``).
        var finish: String?
        /// The census's counts: at the opening frame, after the last step,
        /// and after the session's finish, when `--census` asked for one.
        var censusAtOpen: ObservationCensus.Counts?
        var censusAtEnd: ObservationCensus.Counts?
        /// What the observation leases had done at the opening frame and
        /// after the last step, and how many reader types the cache knew.
        var leasesAtOpen = ObservationLeases.Counts()
        var leasesAtEnd = ObservationLeases.Counts()
        var readingTypes = 0
        var censusAfterFinish: ObservationCensus.Counts?
        /// What stamping the environments of stored rows counted, and the
        /// keys that made one uncomparable, after the last step.
        var stamps: EnvironmentStamps.Counts?
        var uncomparableKeys: [ObjectIdentifier: Int] = [:]
        /// How many distinct values each key had across the stamps.
        var keyVariety: [ObjectIdentifier: Int] = [:]
        /// What the soft drain and the re-check did.
        var revalidation: RevalidationState.Counts?
        var unequalEnvironmentReasons: [String: Int] = [:]
        /// Whether the render cache's reference count had moved to a side
        /// table by the end — printed when `--census` asked (`nil` when the probe
        /// cannot read this runtime).
        var renderCacheSideTable: Bool?
    }

    /// The sizes a resizing run cycles through.
    private static func resizeSizes(_ options: Options) -> [(width: Int, height: Int)] {
        [
            (max(20, options.width - 24), max(8, options.height - 10)),
            (options.width + 16, options.height + 6),
            (options.width, options.height),
        ]
    }

    /// The instant of step `index`'s frame, steps `stepNanos` apart
    /// (``SessionDescriptor/stepNanos``): the same for both instances, so what
    /// the clock animates is drawn alike.
    private static func instant(_ index: Int, _ stepNanos: Int64) -> Int64 {
        Int64(index + 1) * stepNanos
    }

    /// Plays `descriptor`'s session and reports.
    @MainActor
    static func run(
        _ descriptor: SessionDescriptor, config: StressConfig, options: Options
    ) -> Report {
        let warm = descriptor.make(config, options.width, options.height, false)
        let cold = options.verify ? descriptor.make(config, options.width, options.height, true) : nil
        var report = Report()
        let sizes = resizeSizes(options)

        if options.census { warm.installCensus() }
        #if DEBUG
        let audit = auditingWalks(of: warm)
        #endif
        // The page as it opens, drawn before the clock starts, as an app's
        // first frame is drawn before anyone touches it.
        warm.frame(0)
        cold?.frame(0)
        if options.checks { checkFrame(of: warm, after: -1, action: "open", into: &report) }

        let countsAtOpen = warm.cacheCounts()
        let prunesAtOpen = warm.pruneCounts()
        report.censusAtOpen = warm.census()
        report.leasesAtOpen = warm.leaseCounts()
        var staleSoFar = warm.staleServes().count
        var staleSizesSoFar = warm.staleSizes().count
        for index in 0..<options.steps {
            var step = warm.step(index)
            if options.resizeEvery > 0, index > 0, index.isMultiple(of: options.resizeEvery) {
                step.resize = sizes[(index / options.resizeEvery) % sizes.count]
                step.action = "resize"
            }
            let bytesBefore = warm.bytesWritten()
            let cpuStart = MonotonicClock.threadCPUNanoseconds()
            let wallStart = MonotonicClock.nowNanoseconds
            play(step, on: warm, at: index, stepNanos: descriptor.stepNanos)
            let wall = MonotonicClock.nowNanoseconds &- wallStart
            let cpu = MonotonicClock.threadCPUNanoseconds().flatMap { end in cpuStart.map { end &- $0 } } ?? wall
            let bytes = warm.bytesWritten() &- bytesBefore
            if options.trace { trace(step, index, cpu: cpu, bytes: bytes) }

            report.steps += 1
            report.wallNanos &+= wall
            report.cpuNanos &+= cpu
            report.bytes &+= bytes
            report.costs[step.action, default: ActionCost()].count += 1
            report.costs[step.action, default: ActionCost()].cpuNanos.append(cpu)
            report.costs[step.action, default: ActionCost()].bytes += bytes
            inspect(warm, after: step, index, options: options, into: &report)
            if RenderCache.verifiesRenderMemo, warm.staleServes().count > staleSoFar {
                report.staleServeSteps.append(index)
                staleSoFar = warm.staleServes().count
            }
            if RenderCache.verifiesMeasureMemo, warm.staleSizes().count > staleSizesSoFar {
                report.staleSizeSteps.append(index)
                staleSizesSoFar = warm.staleSizes().count
            }
            recordCheckpoint(of: warm, after: index + 1, into: &report)
            printCacheSizes(of: warm, after: index + 1, every: options.cacheSizesEvery)

            guard let cold else { continue }
            var twin = cold.step(index)
            if options.resizeEvery > 0, index > 0, index.isMultiple(of: options.resizeEvery) {
                twin.resize = step.resize
                twin.action = "resize"
            }
            if twin.action != step.action, report.scriptMismatch == nil {
                report.scriptMismatch =
                    "step \(index): the twin chose \(twin.action) where the session chose \(step.action)"
            }
            play(twin, on: cold, at: index, stepNanos: descriptor.stepNanos)
            let (seen, expected) = (warm.screen(), cold.screen())
            if seen != expected {
                report.divergentSteps.append(index)
                if report.divergences.count < 5 {
                    report.divergences.append(describe(index, step.action, seen: seen, expected: expected))
                }
            }
        }
        #if DEBUG
        report.walkDepths = findings(of: audit, on: warm)
        #endif
        report.censusAtEnd = warm.census()
        if options.census {
            (report.stamps, report.uncomparableKeys, report.keyVariety) = warm.stamps()
            (report.revalidation, report.unequalEnvironmentReasons) = warm.revalidation()
        }
        report.leasesAtEnd = warm.leaseCounts()
        report.readingTypes = warm.readingTypes()
        report.renderCacheSideTable = warm.renderCacheSideTable()
        finish(warm, cold, at: options.steps, stepNanos: descriptor.stepNanos, checks: options.checks, into: &report)
        if report.finish != nil { report.censusAfterFinish = warm.census() }
        if options.show { report.lastScreen = warm.screen().map(\.stripped) }
        let counts = warm.cacheCounts()
        report.cacheStats = counts.stats.delta(since: countsAtOpen.stats)
        report.rowWork = counts.rows.delta(since: countsAtOpen.rows)
        report.effectSettling = warm.effectSettling()
        let prunes = warm.pruneCounts()
        report.prunes = "render cache \(prunes.cache.delta(since: prunesAtOpen.cache)), "
            + "state \(prunes.state.delta(since: prunesAtOpen.state))"
        report.memoVerified = RenderCache.verifiesRenderMemo
        report.staleServes = warm.staleServes()
        report.sizesVerified = RenderCache.verifiesMeasureMemo
        report.staleSizes = warm.staleSizes()
        return report
    }

    #if DEBUG
    /// The walk audit listening to every walk `warm` makes from here, its
    /// opening frame's and every step's, resizes included, under
    /// `TUI_AUDIT_WALK_DEPTHS` (``Headless/auditsWalkDepths``); `nil` without it.
    @MainActor
    private static func auditingWalks(of warm: DrivenSession) -> WalkDepthAudit? {
        guard Headless.auditsWalkDepths else { return nil }
        let audit = WalkDepthAudit()
        warm.auditWalks(audit)
        return audit
    }

    /// What `audit` found on `warm`'s walks, once it stops listening: each
    /// view measured off the depth it is drawn at, and each place of two
    /// erased types (`ERASED`). Empty for no audit.
    @MainActor
    private static func findings(of audit: WalkDepthAudit?, on warm: DrivenSession) -> [String] {
        guard let audit else { return [] }
        warm.stopAuditingWalks(audit)
        return audit.disagreements + audit.mixedErasedTypes.map { "ERASED " + $0 }
    }
    #endif

    /// Prints a step as `--trace` does: its action, its keys and mouse events,
    /// what its frame cost and how many bytes it wrote.
    private static func trace(_ step: SessionStep, _ index: Int, cpu: UInt64, bytes: Int) {
        let input = step.keys.map { "\($0.key)" } + step.mouse.map { "\($0.button) \($0.phase)@\($0.x),\($0.y)" }
        let keys = input.joined(separator: " ")
        let micros = (Double(cpu) / 1_000).formatted(.fixed(1))
        let size = step.resize.map { " to \($0.width)x\($0.height)" } ?? ""
        Swift.print("  step \(index): \(step.action)\(size)\(keys.isEmpty ? "" : " [\(keys)]") — \(micros) µs, \(bytes) bytes")
    }

    /// What the runner does with the frame a step drew besides timing it:
    /// prints it, styling stripped, when `--show-steps` names the step, prints
    /// its checksum under `--frame-checksums`, and asks the session whether it
    /// shows what it should.
    @MainActor
    private static func inspect(
        _ session: DrivenSession, after step: SessionStep, _ index: Int, options: Options, into report: inout Report
    ) {
        if options.showSteps?.contains(index) == true {
            Swift.print("  frame after step \(index) (\(step.action)):")
            for line in session.screen() { Swift.print("  | " + line.stripped) }
        }
        if options.frameChecksums {
            Swift.print("frame \(index) checksum=\(Headless.contentChecksum(lines: session.screen()))")
        }
        if options.checks { checkFrame(of: session, after: index, action: step.action, into: &report) }
    }

    /// Files a checkpoint's line when `steps` is one of the session's
    /// checkpoints.
    @MainActor
    private static func recordCheckpoint(of session: DrivenSession, after steps: Int, into report: inout Report) {
        guard let every = session.checkpointEvery, steps.isMultiple(of: every) else { return }
        report.checkpoints.append(checkpoint(after: steps, census: session.census()))
    }

    /// One checkpoint's line: the steps played, the process's resident size
    /// and footprint now, and the registrations alive by kind when a census
    /// is counting.
    private static func checkpoint(after steps: Int, census: ObservationCensus.Counts?) -> String {
        // Typed in steps: as closures and one expression they exceeded the
        // type-check guard's 2,000 solver scopes.
        func mb(_ bytes: UInt64?) -> String {
            guard let bytes else { return "-" }
            let megabytes: Double = Double(bytes) / 1_048_576
            return megabytes.formatted(.fixed(1)) + "MB"
        }
        let live: String = census.map { "; live registrations: " + liveByKind($0) } ?? ""
        let rss: String = mb(ProcessMemory.currentResidentBytes())
        let footprint: String = mb(ProcessMemory.currentFootprintBytes())
        return "checkpoint after \(steps) steps: rss=\(rss) footprint=\(footprint)" + live
    }

    /// The registrations alive, by every kind that has any, and in all.
    private static func liveByKind(_ counts: ObservationCensus.Counts) -> String {
        let kinds = ObservationCensus.Kind.allCases.filter { counts.armed($0) > 0 }
        let each = kinds.map { "\($0) \(counts.live($0))" }.joined(separator: ", ")
        return (each.isEmpty ? "" : each + ", ") + "all \(counts.live)"
    }

    /// The census's lines for the report: per kind of reader, what the steps
    /// armed (and per step), what fired, what a retiring lease cancelled, what
    /// was dropped with the objects it read, and what is alive at the end;
    /// and how many were armed with no lease to cancel them.
    private static func censusLines(_ report: Report) -> [String] {
        guard let open = report.censusAtOpen, let end = report.censusAtEnd else { return [] }
        let steps = Double(max(1, report.steps))
        var lines = ["census (observation registrations over the steps, by kind of reader):"]
        for kind in ObservationCensus.Kind.allCases where end.armed(kind) > 0 {
            let armed = end.armed(kind) - open.armed(kind)
            lines.append(
                "  \(kind.description) armed \(armed) (\((Double(armed) / steps).formatted(.fixed(2)))/step), "
                    + "fired \(end.fired(kind) - open.fired(kind)), cancelled \(end.cancelled(kind) - open.cancelled(kind)), "
                    + "dropped \(end.dropped(kind) - open.dropped(kind)), alive at the end \(end.live(kind))"
                    + " (unleased \(end.unleased(kind)))")
        }
        if lines.count == 1 { lines.append("  none armed") }
        lines.append(
            "  " + observationCountsLine(
                end, leases: report.leasesAtEnd, since: report.leasesAtOpen, readingTypes: report.readingTypes,
                per: report.steps, unit: "step"))
        if let after = report.censusAfterFinish { lines.append("  after the finish: alive " + liveByKind(after)) }
        lines.append(contentsOf: stampLines(report))
        switch report.renderCacheSideTable {
        case false?: lines.append("render cache's reference count: inline (nothing ever referenced it weakly)")
        case true?: lines.append("render cache's reference count: in a side table (something referenced it weakly)")
        case nil: break
        }
        return lines
    }

    /// The stamps' lines: how the environments of stored rows compared (Option
    /// C), and which keys made one uncomparable, most often first.
    private static func stampLines(_ report: Report) -> [String] {
        guard let counts = report.stamps, counts.built > 0 else { return [] }
        var lines: [String] = []
        if let rows = report.revalidation {
            lines.append(
                "re-check (Option C): \(rows.stamped) stores recorded, \(rows.suspectsMarked) suspects marked, "
                    + "\(rows.rechecked) re-checked and served (\(rows.servedApartFromInk) sizes apart from ink), "
                    + "\(rows.unequalValues) unequal values, "
                    + "\(rows.unequalEnvironments) unequal environments, \(rows.suspectsDropped) dropped unchecked, "
                    + "\(rows.unstampedDropped) unrecorded dropped, "
                    + "\(rows.suspectsKept) kept below an entry re-checked unchanged")
            for (reason, count) in report.unequalEnvironmentReasons.sorted(by: { $0.value > $1.value }).prefix(8) {
                lines.append("  unequal environment: \(reason) ×\(count)")
            }
        }
        let walks = (Double(counts.mergeWalks) / Double(counts.built)).formatted(.fixed(2))
        lines += [
            "environment stamps: \(counts.built) built, \(counts.memoHits) from the pass's memo, "
                + "\(counts.internHits) interned to one already made, \(walks) merge walks a build, "
                + "\(counts.overflows) pushed out, \(counts.uncomparable) uncomparable"
        ]
        for (key, count) in report.uncomparableKeys.sorted(by: { $0.value > $1.value }).prefix(10) {
            lines.append("  uncomparable: \(EnvironmentStamps.debugName(of: key)) ×\(count)")
        }
        for (key, count) in report.keyVariety.sorted(by: { $0.value > $1.value }).prefix(8) where count > 4 {
            lines.append("  varies: \(EnvironmentStamps.debugName(of: key)) — \(count) distinct values")
        }
        return lines
    }

    /// Lets both instances do what their sessions do once the steps are played,
    /// then draws one more frame on each and compares and checks it as a step's.
    @MainActor
    private static func finish(
        _ warm: DrivenSession, _ cold: DrivenSession?, at index: Int, stepNanos: Int64, checks: Bool,
        into report: inout Report
    ) {
        guard let note = warm.finish() else { return }
        _ = cold?.finish()
        report.finish = note
        warm.frame(instant(index, stepNanos))
        cold?.frame(instant(index, stepNanos))
        if checks { checkFrame(of: warm, after: index, action: "finish", into: &report) }
        guard let cold, warm.screen() != cold.screen() else { return }
        report.divergentSteps.append(index)
        if report.divergences.count < 5 {
            report.divergences.append(describe(index, "finish", seen: warm.screen(), expected: cold.screen()))
        }
    }

    /// Asks `session` whether the frame drawn after step `index` shows what it
    /// should, and files what it says if not.
    @MainActor
    private static func checkFrame(
        of session: DrivenSession, after index: Int, action: String, into report: inout Report
    ) {
        guard let problem = session.check(session.screen(), index) else { return }
        if let tag = session.knownIssues.keys.first(where: { problem.hasPrefix("[\($0)]") }) {
            report.knownIssueNotes[tag] = session.knownIssues[tag]
            let seen = report.knownIssues[tag]
            report.knownIssues[tag] = ((seen?.frames ?? 0) + 1, seen?.first ?? "step \(index) (\(action)): \(problem)")
            return
        }
        report.brokenSteps.append(index)
        if report.brokenExpectations.count < 5 {
            report.brokenExpectations.append("step \(index) (\(action)): \(problem)")
        }
    }

    /// Delivers one step's input to `session` and draws its frame.
    @MainActor
    private static func play(_ step: SessionStep, on session: DrivenSession, at index: Int, stepNanos: Int64) {
        for key in step.keys { session.send(key) }
        for event in step.mouse { session.sendMouse(event) }
        if let size = step.resize { session.resize(size.width, size.height) }
        session.frame(instant(index, stepNanos))
    }

    /// Where two screens first differ, stripped of styling, with the lines
    /// either side: enough to see what went wrong without a terminal.
    private static func describe(
        _ index: Int, _ action: String, seen: [String], expected: [String]
    ) -> String {
        guard seen.count == expected.count else {
            return "step \(index) (\(action)): \(seen.count) lines drawn, \(expected.count) expected"
        }
        let line = seen.indices.first { seen[$0] != expected[$0] } ?? 0
        let drawn = seen[line].stripped
        let wanted = expected[line].stripped
        var differs = drawn == wanted ? "  (the same text, styled differently)" : ""
        // Where the paint differs, and how: the first cell whose ink or field
        // is not the twin's.
        let (mine, theirs) = (ScreenCells([seen[line]]).rows[0], ScreenCells([expected[line]]).rows[0])
        if drawn == wanted, let column = mine.indices.first(where: { $0 < theirs.count && mine[$0] != theirs[$0] }) {
            let paint = { (cell: ScreenCell) in
                "\(ScreenCell.name(cell.foreground)) on \(ScreenCell.name(cell.background))"
                    + (cell.isBold ? " bold" : "") + (cell.isDim ? " dim" : "")
            }
            differs += " from column \(column): \(paint(mine[column])), the twin's \(paint(theirs[column]))"
        }
        return """
            step \(index) (\(action)): line \(line) differs\(differs)
                drawn:    \(drawn)
                expected: \(wanted)
            """
    }

    /// One verifier's verdict, when it was armed: a line saying it found
    /// nothing, or what it found and the steps whose frames served it.
    private static func printVerdict(
        armed: Bool, findings: [String], steps: [Int], clean: String, failure: String
    ) {
        guard armed else { return }
        guard !findings.isEmpty else {
            Swift.print("  " + clean)
            return
        }
        Swift.print(
            "  FAIL: \(findings.count) \(failure), "
                + "on steps \(steps.prefix(8).map(String.init).joined(separator: ", "))")
        for finding in findings.prefix(5) { Swift.print("    " + finding) }
    }

    /// Prints `report` in the shape `--bench` prints a scenario's, so
    /// `ab_bench.py` reads a session as it reads a scenario: `per-frame=` is
    /// the wall clock per step and `cpu-per-frame=` the thread's CPU per step,
    /// each covering the step's input and its frame.
    static func print(_ report: Report, id: String, options: Options, config: StressConfig) {
        let steps = Double(max(1, report.steps))
        Swift.print(
            "bench session=\(id) scale=\(config.scale) size=\(options.width)x\(options.height) "
                + "steps=\(report.steps) resize-every=\(options.resizeEvery) verify=\(options.verify)")
        Swift.print(
            "  per-frame=\((Double(report.wallNanos) / 1_000 / steps).formatted(.fixed(1)))µs  "
                + "cpu-per-frame=\((Double(report.cpuNanos) / 1_000 / steps).formatted(.fixed(1)))µs  "
                + "bytes/frame=\((Double(report.bytes) / steps).formatted(.fixed(0)))")
        if let peak = ProcessMemory.peakResidentBytes() {
            Swift.print("  rss-peak=\((Double(peak) / 1_048_576).formatted(.fixed(1)))MB")
        }
        Swift.print("  action          steps     mean µs      p50      p95      max   bytes/step")
        for (action, cost) in report.costs.sorted(by: { $0.value.totalNanos > $1.value.totalNanos }) {
            let mean = Double(cost.totalNanos) / 1_000 / Double(max(1, cost.count))
            // `%10.1f` and its kin: the number, right-aligned in its column.
            func column(_ value: Double, _ width: Int, _ digits: Int) -> String {
                let text = value.formatted(.fixed(digits))
                return String(repeating: " ", count: max(0, width - text.count)) + text
            }
            Swift.print(
                "  \(action.padding(toLength: max(14, action.count), withPad: " ", startingAt: 0)) "
                    + "\(cost.count.digits(width: 6, padding: " "))  \(column(mean, 10, 1)) "
                    + "\(column(cost.quantileMicros(0.5), 8, 1)) \(column(cost.quantileMicros(0.95), 8, 1)) "
                    + "\(column(cost.quantileMicros(1), 8, 1)) "
                    + column(Double(cost.bytes) / Double(max(1, cost.count)), 12, 0))
        }
        let rows = report.rowWork
        let stats = report.cacheStats
        Swift.print(
            "  memoized rows: \(rows.rendered) composed, \(rows.served) served "
                + "(\((Double(rows.rendered) / steps).formatted(.fixed(1)))/step, "
                + "\((Double(rows.served) / steps).formatted(.fixed(1)))/step); "
                + "bodies: \(rows.bodies) (\((Double(rows.bodies) / steps).formatted(.fixed(1)))/step); "
                + "value memos: \(stats.hits) hits, \(stats.misses) misses, \(stats.stores) stores; "
                + "subtree clears: \(stats.subtreeClears) (\(stats.clearVisits) entries visited)")
        Swift.print("  effects: \(report.effectSettling)")
        Swift.print("  prune walks: \(report.prunes)")
        // The audit's findings beside the checkpoints: a loop of their own
        // tipped this function over the complexity lint.
        for line in report.checkpoints + report.walkDepths.map({ "DEPTH: " + $0 }) { Swift.print("  " + line) }
        for line in censusLines(report) { Swift.print("  " + line) }
        if let finish = report.finish { Swift.print("  finish: " + finish) }
        if !report.lastScreen.isEmpty {
            Swift.print("  last frame:")
            for line in report.lastScreen { Swift.print("  | " + line) }
        }
        if let mismatch = report.scriptMismatch {
            Swift.print("  FAIL: the script is not deterministic — \(mismatch)")
        }
        printVerdict(
            armed: report.memoVerified, findings: report.staleServes, steps: report.staleServeSteps,
            clean: "memo-verified: every served buffer matched a fresh render of it",
            failure: "served buffers differed from a fresh render")
        printVerdict(
            armed: report.sizesVerified, findings: report.staleSizes, steps: report.staleSizeSteps,
            clean: "sizes-verified: every served size matched a fresh measure",
            failure: "served sizes differed from a fresh measure")
        for (tag, seen) in report.knownIssues.sorted(by: { $0.key < $1.key }) {
            Swift.print("  known issue [\(tag)] on \(seen.frames) frames — \(report.knownIssueNotes[tag] ?? "")")
            Swift.print("    first: " + seen.first)
        }
        if options.checks {
            if report.brokenSteps.isEmpty {
                Swift.print("  checked: every frame showed what the session expected")
            } else {
                Swift.print(
                    "  FAIL: \(report.brokenSteps.count) frames did not show what the session expected "
                        + "(first after step \(report.brokenSteps[0]))")
                for problem in report.brokenExpectations { Swift.print("    " + problem) }
            }
        }
        if options.verify {
            if report.divergentSteps.isEmpty {
                Swift.print("  verified: every frame matched a frame drawn with the render cache emptied")
            } else {
                Swift.print(
                    "  FAIL: \(report.divergentSteps.count) of \(report.steps) frames differed from the "
                        + "cache-cleared twin's (first at step \(report.divergentSteps[0]))")
                for divergence in report.divergences { Swift.print("    " + divergence) }
            }
        }
    }
}
