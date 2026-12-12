//  🖥️ TUI — A Terminal UI framework for Swift
//  Shard.swift
//
//  `--shard I/N`: one of N slices of `--selfcheck`'s or `--check-counts`'s
//  cases, so N processes can run the whole in about 1/N of the time.
//
//  Created by Wade Tregaskis
//  License: MIT

/// The `I`th of `N` slices of a run's cases, of their whole, stably ordered
/// list: every Nth case from the Ith (``members(of:)``), or, where the cases'
/// costs are known, a share of the cost (``members(of:cost:)``).
///
/// Interleaved, not cut into runs: the cases come grouped by kind (the
/// selfcheck's renders, then its sessions, which cost far more each), so runs
/// would hand one shard every session, where interleaving deals each shard
/// its share of every kind.
struct Shard: Equatable {
    /// Which slice, from 1.
    let index: Int
    /// How many slices there are.
    let count: Int

    /// `text` as `I/N`, with `1 <= I <= N`; `nil` for anything else.
    init?(_ text: String) {
        let parts = text.split(separator: "/", omittingEmptySubsequences: false)
        // Two comparisons, not `(1...count).contains(index)`: a range whose
        // upper bound is below 1 traps rather than holding nothing.
        guard parts.count == 2, let index = Int(parts[0]), let count = Int(parts[1]), index >= 1, index <= count
        else { return nil }
        self.index = index
        self.count = count
    }

    /// What a `--shard` that is not `I/N` hears.
    static let usage = "--shard takes I/N, the Ith of N slices of the cases, with 1 <= I <= N (as 2/4)"

    /// `I/N`, as it was given.
    var label: String { "\(index)/\(count)" }

    /// Whether the case at `position` in the whole list is this slice's,
    /// by ``members(of:)``.
    func contains(_ position: Int) -> Bool { position % count == index - 1 }

    /// This slice's members of `items`, every Nth from the Ith, in their
    /// order.
    func members<Item>(of items: [Item]) -> [Item] {
        items.indices.filter(contains).map { items[$0] }
    }

    /// This slice's members of `items`, which cost `cost(item)` each, in their
    /// order: dearest first (the earlier on a tie), each item goes to the
    /// slice that costs least so far (the first on a tie), the greedy
    /// "longest processing time" schedule. Every slice works the same
    /// schedule out, so the N slices hold every item once between them, as
    /// ``members(of:)``'s do; a cost that is wrong makes the slices uneven,
    /// never wrong.
    func members<Item>(of items: [Item], cost: (Item) -> Double) -> [Item] {
        let costs = items.map(cost)
        let dearestFirst = costs.indices.sorted { costs[$0] > costs[$1] || (costs[$0] == costs[$1] && $0 < $1) }
        var loads = [Double](repeating: 0, count: count)
        var mine: [Int] = []
        for position in dearestFirst {
            // The first of the least loaded: `min(by:)` keeps the first of equals.
            guard let lightest = loads.indices.min(by: { loads[$0] < loads[$1] }) else { break }
            loads[lightest] += costs[position]
            if lightest == index - 1 { mine.append(position) }
        }
        return mine.sorted().map { items[$0] }
    }
}
