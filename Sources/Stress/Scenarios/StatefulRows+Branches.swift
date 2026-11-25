//  🖥️ TUI — A Terminal UI framework for Swift
//  StatefulRows+Branches.swift
//
//  Two `stateful` variants for what the state store does at a pass's edges
//  rather than in a body: `flip`, rows whose `if`/`else` all change arm on
//  every frame, so one frame drops the state of hundreds of branches; and
//  `onchange-root`, memoised rows under a page carrying one `.onChange` whose
//  value never changes, so whether the end-of-pass prune skips its walk
//  (`PruneWitness`) reads off the bench's prune line (hunt 11-20, H-90).
//
//  Created by Wade Tregaskis
//  License: MIT

import TUI

/// A row holding a `@State`: what a branch drops when it is left.
private struct BranchRow: View {
    let label: String
    let index: Int
    let tick: Int
    @State private var taps = 0

    var body: some View {
        HStack {
            Text(verbatim: "#\(index)").foregroundStyle(.secondary)
            Text(verbatim: label)
            Spacer()
            Text(verbatim: "\(tick) \(taps)")
        }
    }
}

/// `config.sized(500)` rows, each an `if`/`else` of two rows holding a
/// `@State`, every one of which takes the other arm on every frame: as many
/// branch flips in one frame as there are rows, each leaving a branch whose
/// state goes.
struct FlippingRowsView: View {
    let config: StressConfig
    @Environment(StressClock.self) private var clock

    var body: some View {
        let count = config.sized(500)
        let tick = clock.tick
        let even = tick.isMultiple(of: 2)
        return VStack(alignment: .leading, spacing: 0) {
            Text(Lf("stress.scenario.stateful.heading", "flip", count)).bold()
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                ForEach(0..<count, id: \.self) { index in
                    if even {
                        BranchRow(label: "even", index: index, tick: tick)
                    } else {
                        BranchRow(label: "odd", index: index, tick: tick)
                    }
                }
            }
        }
    }
}

/// A row holding two `@State`s, so a page of them keeps more state than a
/// frame marks views: where it marks as many, the prune walks by design, the
/// cheaper ask (`PruneWitness.isUnchanged`), and whether its skip holds
/// cannot be read.
private struct StillRow: View {
    let index: Int
    @State private var taps = 0
    @State private var isOn = false

    var body: some View {
        Text(verbatim: "#\(index) still \(taps) \(isOn)")
    }
}

/// `config.sized(50)` rows held still, so the row memo serves them, under a
/// page carrying one `.onChange` of a value that never changes. Nothing on
/// the page moves, so a frame draws only what the `.onChange` makes it draw:
/// it renders on every pass, since it declares a side effect.
struct OnChangeRootView: View {
    let config: StressConfig

    var body: some View {
        let count = config.sized(50)
        return VStack(alignment: .leading, spacing: 0) {
            Text(Lf("stress.scenario.stateful.heading", "onchange-root", count)).bold()
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                ForEach(0..<count, id: \.self) { index in
                    StillRow(index: index)
                }
            }
        }
        .onChange(of: count) {}
    }
}
