//  🖥️ TUI — A Terminal UI framework for Swift
//  SelfcheckShardTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

// Only where the package can depend on the harness (see Package.swift).
#if canImport(Stress)

import Testing

@testable import Stress

@MainActor
@Suite("`Stress --selfcheck --shard I/N`")
struct SelfcheckShardTests {
    /// Every case of a plan, renders and sessions, by the id its line prints.
    private func ids(of plan: Headless.SelfcheckPlan) -> [String] {
        plan.cases.map(\.id) + plan.sessions.map { "session/\($0.id)" }
    }

    @Test("N shards play every case of the whole selfcheck once, in its order", arguments: [1, 2, 3, 4, 6, 7])
    func shardsPartitionTheCases(count: Int) throws {
        let config = StressConfig()
        let whole = ids(of: Headless.selfcheckPlan(config, shard: nil))
        #expect(whole.count > 100, "the whole selfcheck: \(whole.count) cases")
        var played: [String] = []
        for index in 1...count {
            let shard = try #require(Shard("\(index)/\(count)"))
            let plan = Headless.selfcheckPlan(config, shard: shard)
            #expect(plan.total == whole.count, "shard \(shard.label) counts the whole")
            let own = ids(of: plan)
            // In the whole's order, so a shard's listing reads as the whole's does.
            #expect(own == whole.filter { own.contains($0) }, "shard \(shard.label)'s order")
            played += own
        }
        // Sorted, so a case played twice, or by no shard, differs either way.
        #expect(played.sorted() == whole.sorted())
    }

    @Test("Shared by cost, a case that costs as much as the rest has a shard to itself")
    func dearCaseAlone() throws {
        let costs: [Double] = [1, 1, 100, 1, 1, 40, 50]
        let first = try #require(Shard("1/2")).members(of: Array(costs.indices)) { costs[$0] }
        let second = try #require(Shard("2/2")).members(of: Array(costs.indices)) { costs[$0] }
        #expect(first == [2])
        #expect(second == [0, 1, 3, 4, 5, 6])
    }

    @Test("A shard is I/N with 1 <= I <= N, and nothing else")
    func parsing() {
        #expect(Shard("2/4")?.index == 2)
        #expect(Shard("2/4")?.count == 4)
        #expect(Shard("1/1") != nil)
        for text in ["0/4", "5/4", "1/0", "-1/-1", "1/-2", "2", "2/", "/4", "a/b", "1/2/3", ""] {
            #expect(Shard(text) == nil, "\(text)")
        }
    }
}

#endif
