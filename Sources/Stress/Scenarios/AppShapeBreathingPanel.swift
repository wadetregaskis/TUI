//  🖥️ TUI — A Terminal UI framework for Swift
//  AppShapeBreathingPanel.swift
//
//  A panel that fades in and out for as long as it's up, as one that waits for
//  something does, beside a clock that ticks every frame. Nothing of the panel
//  changes but its fade, which the run loop replays as finished frames: so a
//  frame drawn for the clock should not make those frames again. The panel is
//  on the bare page, where the screen's own resolution blends it.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUI

/// The page: a 60 × 20 panel of text that breathes, and the clock.
struct BreathingPanelApp: View {
    let seed: UInt64
    @State private var isDim = false

    var body: some View {
        HStack(alignment: .top, spacing: 1) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(0..<20, id: \.self) { row in
                    Text(verbatim: String(Synth.sentence(mix(seed, row), words: 12).prefix(60)))
                }
            }
            .opacity(isDim ? 0.3 : 1)
            .onAppear {
                withAnimation(.easeInOut(duration: 1).repeatForever(autoreverses: true)) { isDim = true }
            }
            TimelineView(.animation) { timeline in
                Text(verbatim: String(Int(timeline.date.timeIntervalSinceReferenceDate * 1000) % 100_000))
            }
        }
    }
}
