//  🖥️ TUI — A Terminal UI framework for Swift
//  DemoProgressClock.swift
//
//  The pace of the demos' determinate progress bars.
//
//  Created by LAYERED.work
//  License: MIT

import Observation

/// The demo's determinate pace: **1% every half-second**, so 0 to 1 over 50 s.
///
/// The update rate is the DATA's rate, not a frame rate, and that is the whole
/// point of the number. A bar sixty cells wide advances one cell every 0.83 s at
/// this pace, so ticking ten times a second would draw nine identical screens
/// out of every ten — and each of those is a full render of the page. A
/// determinate bar should be advanced when its value changes, and no more often.
enum DemoProgress {
    static let interval: Duration = .milliseconds(500)

    /// How many steps make a full sweep.
    ///
    /// A COUNT rather than a `Double` step, because 0.01 is not exact in binary
    /// and a hundred additions of it come to 1.0000000000000007 — past the wrap
    /// test, so the demo reset one step early and never once showed 100%. The
    /// fraction is `Double(step) / Double(steps)` instead, which hits both ends
    /// exactly.
    static let steps = 100
}

/// Holds the determinate demo's step count in its own observable model so only
/// the determinate and gauge child sections observe 500 ms ticks — leaving
/// `ProgressViewPage.body` and the ten indeterminate bars untouched.
@MainActor
@Observable
final class DemoProgressClock {
    var step = 0
    var fraction: Double { Double(step) / Double(DemoProgress.steps) }

    func advance() {
        step = (step + 1) % (DemoProgress.steps + 1)
    }
}
