//  🖥️ TUI — A Terminal UI framework for Swift
//  Translucent.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUI

// MARK: - Translucent

/// A faded panel over a busy, changing destination — the worst case for
/// composite-time opacity, and the one nothing else here measures.
///
/// `.opacity(_:)` marks its subtree and the compositor resolves each of its
/// cells against the cell beneath, which means decomposing BOTH sides into
/// cells, blending, and re-emitting. The cost is a function of the faded
/// layer's AREA and of how often what is behind it changes: a pre-baked fade
/// over a still page pays once, while a fade over something that redraws every
/// frame pays every frame.
///
/// So this scenario makes both parts as unhelpful as possible: the destination
/// is a grid of coloured cells that changes with the harness's frame counter,
/// and the faded layers cover a large fraction of it. Half the rows also carry
/// a nested fade, because nesting multiplies at the stamp and the resolution
/// then takes the innermost region per cell — a lookup per cell that a single
/// flat region would not need.
enum TranslucentScenario {
    @MainActor
    static let descriptor = Scenario(
        // A literal: StressLocalizationParityTests reads the id from the source.
        id: "translucent",
        title: "Translucent",
        blurb: "A large faded panel over a destination that redraws every frame.",
        stresses: "cell decomposition of both sides · per-cell region lookup · SGR re-emission",
        make: { config in
            ScenarioVariants.resolve(config, in: scenarioID)?.make(config)
                ?? AnyView(TranslucentView(config: config))
        }
    )

    /// The registry's key: the descriptor's own id, so the two cannot drift.
    @MainActor
    static var scenarioID: String { descriptor.id }

    // Frosting: owner ruling O5-FROSTED (b).
    /// The faded labels (the default), and the same rows with each label on a
    /// material over text that redraws every frame: a material frosts what is
    /// behind it, so this prices the frost — the
    /// dropped glyphs and each cell's 5 × 3 average, a thin material's box —
    /// where nothing else does.
    @MainActor
    static let variants: [ScenarioVariant] = [
        ScenarioVariant(
            id: "faded", summary: "faded labels over shaded rows that redraw every frame", axis: "layer",
            make: { config in AnyView(TranslucentView(config: config)) }),
        ScenarioVariant(
            id: "material", summary: "each label on a thin material over a row of text that redraws every frame",
            axis: "layer", make: { config in AnyView(MaterialRowsView(config: config)) }),
        ScenarioVariant(
            id: "words-plain", summary: "a page of words that change every frame, with nothing behind it",
            axis: "behind", make: { config in AnyView(WordsView(config: config, behind: .nothing)) }),
        ScenarioVariant(
            id: "words-clear", summary: "the same words over a reader's Color.clear, as an app measures a view",
            axis: "behind", make: { config in AnyView(WordsView(config: config, behind: .clear)) }),
        ScenarioVariant(
            id: "words-tint", summary: "the same words over a faded colour in a .background { }",
            axis: "behind", make: { config in AnyView(WordsView(config: config, behind: .tint)) }),
        ScenarioVariant(
            id: "faded-one-row", summary: "a 30-row faded panel over a 40-row page where only 1 row changes",
            axis: "layer", make: { config in AnyView(FadedOneRowView(config: config)) }),
    ]
}

/// A page of words that all change every frame, laid as one layer over what is
/// behind it: the words are laid where they draw, and the gaps between them
/// show what is there. The three differ only in that, so either of the others
/// less `words-plain` is the price of laying words over a claim.
private struct WordsView: View {
    enum Behind { case nothing, clear, tint }

    let config: StressConfig
    let behind: Behind

    @Environment(StressClock.self) private var clock

    var body: some View {
        let rows = config.sized(120)
        let tick = clock.tick
        let words = VStack(alignment: .leading, spacing: 0) {
            ForEach(0..<rows, id: \.self) { index in
                Text(Self.words(seed: config.seed, row: index, tick: tick))
            }
        }
        return ScrollView {
            switch behind {
            case .nothing: words
            case .clear: words.background { GeometryReader { _ in Color.clear } }
            case .tint: words.background { Color.rgb(60, 60, 120).opacity(0.3) }
            }
        }
    }

    /// Eight words, all of them another row's by the next tick.
    private static func words(seed: UInt64, row: Int, tick: Int) -> String {
        (0..<8).map { "word\(mix(seed, row &* 8 &+ $0 &+ tick) % 90 + 10)" }.joined(separator: " ")
    }
}

/// Rows of text that change every frame, each with a label on a thin material
/// laid over its middle.
private struct MaterialRowsView: View {
    let config: StressConfig

    @Environment(StressClock.self) private var clock

    var body: some View {
        let rows = config.sized(120)
        let tick = clock.tick
        return VStack(alignment: .leading, spacing: 0) {
            Text(Lf("stress.scenario.translucent.heading", rows)).bold()
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(0..<rows, id: \.self) { index in
                        ZStack(alignment: .leading) {
                            Text(Synth.slug(mix(config.seed, index &+ tick)) + " " + Synth.slug(mix(config.seed, index)))
                                .foregroundStyle(.rgb(200, 220, 255))
                            Text(Synth.slug(mix(config.seed, index &+ 7)))
                                .padding(.horizontal, 2)
                                .background(.thinMaterial)
                                .padding(.leading, 6)
                        }
                    }
                }
            }
        }
    }
}

private struct TranslucentView: View {
    let config: StressConfig

    /// The harness's frame counter. Driving the DESTINATION from it is the
    /// point: a faded layer over a still page can be composited once and
    /// replayed, so a benchmark whose destination never moved would measure the
    /// cheap case and report it as the expensive one.
    @Environment(StressClock.self) private var clock

    var body: some View {
        let rows = config.sized(120)
        let tick = clock.tick
        return VStack(alignment: .leading, spacing: 0) {
            Text(Lf("stress.scenario.translucent.heading", rows)).bold()
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(0..<rows, id: \.self) { index in
                        row(index, tick: tick)
                    }
                }
            }
        }
    }

    /// One busy row with a faded label laid over it.
    ///
    /// The `ZStack` is what makes this a composite rather than a root
    /// resolution: the label's region is resolved against the band's cells, so
    /// both sides are decomposed. A faded view over the bare page would take
    /// the much cheaper path where the destination is a colour rather than a
    /// buffer.
    @ViewBuilder
    private func row(_ index: Int, tick: Int) -> some View {
        let shade = Int(mix(config.seed, index &+ tick) % 6)
        let alpha = 0.35 + Double(mix(config.seed, index) % 60) / 100.0
        ZStack(alignment: .leading) {
            Text(String(repeating: " ", count: 60))
                .background(Self.shades[shade])
            label(index, alpha: alpha, nested: index.isMultiple(of: 2))
        }
    }

    @ViewBuilder
    private func label(_ index: Int, alpha: Double, nested: Bool) -> some View {
        let text = Text(Synth.slug(mix(config.seed, index)))
            .foregroundStyle(.rgb(255, 240, 180))
        if nested {
            // Nesting multiplies at the stamp, so the cell is covered by two
            // regions and the resolution has to pick the innermost.
            text.opacity(alpha).padding(.leading, 2).opacity(0.8)
        } else {
            text.opacity(alpha).padding(.leading, 2)
        }
    }

    /// Six backgrounds far enough apart that a blend toward any of them lands
    /// somewhere different — a destination of one colour would let the SGR
    /// re-emission collapse to nothing.
    private static let shades: [Color] = [
        .rgb(30, 30, 60), .rgb(60, 30, 30), .rgb(30, 60, 30),
        .rgb(60, 60, 30), .rgb(30, 60, 60), .rgb(60, 30, 60),
    ]
}

/// A 30-row translucent panel overlaid on a 40-row page where only one row
/// changes each tick, exercising per-row reuse over a non-empty destination.
private struct FadedOneRowView: View {
    let config: StressConfig

    @Environment(StressClock.self) private var clock

    var body: some View {
        let tick = clock.tick
        let bg = VStack(alignment: .leading, spacing: 0) {
            ForEach(0..<40, id: \.self) { row in
                let label =
                    row == 10
                    ? "live row \(tick % 1000)                                        "
                    : "static background row \(row)                                "
                Text(label)
                    .background(row.isMultiple(of: 2) ? Color.rgb(30, 40, 70) : Color.rgb(50, 30, 50))
            }
        }
        let panel = VStack(alignment: .leading, spacing: 0) {
            ForEach(0..<30, id: \.self) { row in
                Text("translucent overlay row \(row)            ")
                    .foregroundStyle(.rgb(255, 240, 180))
                    .background(.rgb(20, 60, 80))
            }
        }
        .opacity(0.6)
        return bg.overlay(alignment: .center) { panel }
    }
}
