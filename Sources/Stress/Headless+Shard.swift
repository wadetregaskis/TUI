//  🖥️ TUI — A Terminal UI framework for Swift
//  Headless+Shard.swift
//
//  What one `--selfcheck --shard I/N` plays, and the line it ends with.
//
//  Created by Wade Tregaskis
//  License: MIT

extension Headless {
    /// What one run of the selfcheck plays: its share of the scenario cases
    /// and of the sessions, which without a shard is every one.
    struct SelfcheckPlan {
        var cases: [SelfcheckCase]
        var sessions: [SessionDescriptor]
        /// How many cases the whole selfcheck has, renders and sessions.
        var total: Int
    }

    /// The selfcheck's share for `shard`, of one list: the scenario cases in
    /// their order, then the sessions in theirs.
    @MainActor
    static func selfcheckPlan(_ config: StressConfig, shard: Shard?) -> SelfcheckPlan {
        let cases = selfcheckCases(config)
        let sessions = Sessions.all
        let total = cases.count + sessions.count
        guard let shard else { return SelfcheckPlan(cases: cases, sessions: sessions, total: total) }
        return SelfcheckPlan(
            cases: shard.members(of: cases), sessions: shard.members(of: sessions, startingAt: cases.count),
            total: total)
    }

    /// The selfcheck's last line. Unsharded, the one the gate reads. A
    /// shard's, which the sharding script reads, names the
    /// shard, the whole's size and this shard's, then the verdict, and does
    /// not start `selfcheck:`, so no shard's line passes for the whole's.
    @MainActor
    static func selfcheckSummary(_ plan: SelfcheckPlan, shard: Shard?, failures: Int) -> String {
        guard let shard else {
            return failures == 0
                ? "selfcheck: all \(plan.cases.count) cases rendered (\(Scenarios.all.count) scenarios), "
                    + "and every session verified (\(plan.sessions.count))"
                : "selfcheck: \(failures) FAILED"
        }
        let played = plan.cases.count + plan.sessions.count
        return "selfcheck shard \(shard.label) of \(plan.total) cases: \(played) cases, "
            + (failures == 0 ? "all passed" : "\(failures) FAILED")
    }
}
