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

    /// The selfcheck's share for `shard`, of one list, the scenario cases in
    /// their order and then the sessions in theirs: an even share of what
    /// they cost (``selfcheckSeconds(of:)``), in that order.
    @MainActor
    static func selfcheckPlan(_ config: StressConfig, shard: Shard?) -> SelfcheckPlan {
        let cases = selfcheckCases(config)
        let sessions = Sessions.all
        let total = cases.count + sessions.count
        guard let shard else { return SelfcheckPlan(cases: cases, sessions: sessions, total: total) }
        let ids = cases.map(\.id) + sessions.map { "session/\($0.id)" }
        let mine = shard.members(of: Array(ids.indices)) { selfcheckSeconds(of: ids[$0]) }
        return SelfcheckPlan(
            cases: mine.filter { $0 < cases.count }.map { cases[$0] },
            sessions: mine.filter { $0 >= cases.count }.map { sessions[$0 - cases.count] }, total: total)
    }

    // Measured 2026-12-12 on 8077ea6d0 + this change, a debug build on the
    // development machine (14 cores), the selfcheck alone on it: 519 s in
    // all, 12 s of it the 257 renders and 507 s the 136 sessions. One
    // session, `lazy-tab-100k-unsigned`, was 103 s of it: interleaved, the
    // shard of six that held it took 181 s, the others 58–122 s; dealt by
    // these costs, the six were simulated at 74–103 s.
    /// What a selfcheck case costs, in seconds of a debug build, to deal the
    /// shards even shares: the sessions measured at 5 s or more by name,
    /// every other session 1.6 s and every render 0.05 s, their means.
    /// Only the shards' balance rests on these: a stale one costs time, never
    /// a case.
    static func selfcheckSeconds(of id: String) -> Double {
        if let seconds = measuredSelfcheckSeconds[id] { return seconds }
        return id.hasPrefix("session/") ? 1.6 : 0.05
    }

    /// The selfcheck cases measured at 5 s or more (see ``selfcheckSeconds(of:)``).
    private static let measuredSelfcheckSeconds: [String: Double] = [
        "session/lazy-tab-100k-unsigned": 103, "session/lazy-tab-scroll-100k": 10, "session/lazy-tab-scroll-100k-unsigned": 103,
        "session/scroll-tag-eager": 49,
        "session/focus-buttons-200-live": 18, "session/lazy-focus-absent": 14,
        "session/lazy-focus-search-100k": 14, "session/lazy-focus-absent-10k": 14,
        "session/scroll-tag-list": 13, "session/scroll-tag-lazy": 11, "session/bigtext-rich-find": 11,
        "session/lazy-tab-10k-unsigned": 11, "session/bigtext-replace-all": 10, "session/focus-buttons-200": 9,
        "session/bigtext-rich": 9, "session/case:menu-walk-500": 8, "session/bigtext-find-query": 7,
        "session/settings": 7, "session/lazy-tab-100k": 7, "session/case:mail-idle": 6, "session/notes": 5,
        "session/bigtext-buffer": 8, "session/bigtext-buffer-undo": 8,
    ]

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
