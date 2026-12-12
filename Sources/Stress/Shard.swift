//  🖥️ TUI — A Terminal UI framework for Swift
//  Shard.swift
//
//  `--shard I/N`: one of N slices of `--selfcheck`'s or `--check-counts`'s
//  cases, so N processes can run the whole in about 1/N of the time.
//
//  Created by Wade Tregaskis
//  License: MIT

/// The `I`th of `N` slices of a run's cases: those whose place in the whole,
/// stably ordered list, counted from 0, is `I - 1` modulo `N`.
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

    /// Whether the case at `position` in the whole list is this slice's.
    func contains(_ position: Int) -> Bool { position % count == index - 1 }

    /// This slice's members of `items`, whose first is at `first` in the
    /// whole list, in their order.
    func members<Item>(of items: [Item], startingAt first: Int = 0) -> [Item] {
        items.indices.filter { contains(first + $0) }.map { items[$0] }
    }
}
