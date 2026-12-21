//  🖥️ TUI — A Terminal UI framework for Swift
//  AppShapeCardGrid.swift
//
//  A card launcher's shape, as fun's launcher is written: 29 cards in a
//  scroll view, three across, each a `Button` whose label leaves room for a
//  preview over its name, a score, a genre and a blurb, drawn bordered by a
//  `ButtonStyle` of its own and kept by `.equatable()`, with the preview, a
//  `Canvas`, over it in an `.overlay`. One clock moves every preview on, an
//  `@Observable` run by a `TimelineView` beside the page, not behind it; a
//  preview reads it only while it is scrolled into view, so only the six
//  cards on screen at 120 × 40 play, the focused one ten frames a second and
//  the others five. What changes at an entry is the playing previews'
//  pictures; the buttons under them, their borders and their words are what
//  stood still.
//
//  Two arrangements of the same cards: `card-grid` a `LazyVGrid`, the way an
//  app writes it first, and `card-rows` a `LazyVStack` of `HStack` rows, the
//  way fun wrote it once the grid drew every card at every frame.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Observation
import TUI

/// The clock every preview plays by: ticks of 1/60 s, on the frames' lattice.
@MainActor
@Observable
final class CardGridClock {
    /// Sixtieths of a second between two frames of a focused card's preview.
    static let frameTicks = 6

    private(set) var tick = 0
    @ObservationIgnored private var start: Date?

    /// Moves the clock on to the frame drawn at `date`, a whole frame at a time.
    func advance(to date: Date) {
        guard let start else {
            start = date
            return
        }
        let ticks = Int(clamping: (date.timeIntervalSince(start) * 60).rounded(.down))
        let frames = ticks / Self.frameTicks * Self.frameTicks
        if frames != tick { tick = frames }
    }
}

/// The launcher: a title, the cards in a scroll view, a line of keys.
struct CardGridApp: View {
    enum Arrangement { case grid, rows }

    let arrangement: Arrangement
    let cards: Int
    let seed: UInt64
    @FocusState private var focus: Int?
    @State private var clock = CardGridClock()

    static let columns = 3
    static let previewWidth = 34
    static let previewHeight = 8
    /// A card's columns: its preview's, a column of padding each side and the border.
    static var cardWidth: Int { previewWidth + 4 }

    var body: some View {
        ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: "CARDS").bold()
                Text(verbatim: " ")
                ScrollView(.vertical) {
                    arranged.frame(maxWidth: .infinity)
                }
                .frame(height: 34, alignment: .top)
                Text(verbatim: " ")
                Text(verbatim: "← → ↑ ↓  choose    Return  play").foregroundStyle(.secondary)
            }
            .padding(1)
            .environment(clock)
            TimelineView(.animation(minimumInterval: Double(CardGridClock.frameTicks) / 60)) { timeline in
                Color.clear
                    .frame(width: 0, height: 0)
                    .onChange(of: timeline.date, initial: true) { _, date in clock.advance(to: date) }
            }
        }
        .buttonStyle(CardGridStyle())
        .defaultFocus($focus, 0)
    }

    @ViewBuilder private var arranged: some View {
        switch arrangement {
        case .grid: grid
        case .rows: rows
        }
    }

    private var grid: some View {
        LazyVGrid(
            columns: Array(repeating: GridItem(.fixed(Self.cardWidth), spacing: 1), count: Self.columns),
            alignment: .leading, spacing: 0
        ) {
            ForEach(0..<cards, id: \.self) { card($0) }
        }
    }

    private var rows: some View {
        let rowCount: Int = (cards + Self.columns - 1) / Self.columns
        return LazyVStack(spacing: 0) {
            ForEach(0..<rowCount, id: \.self) { index in row(index) }
        }
    }

    private func row(_ row: Int) -> some View {
        let first: Int = row * Self.columns
        let end: Int = min(cards, first + Self.columns)
        let width: Int = Self.columns * Self.cardWidth + Self.columns - 1
        return HStack(alignment: .top, spacing: 1) {
            ForEach(first..<end, id: \.self) { card($0) }
        }
        .frame(width: width, alignment: .leading)
    }

    private func card(_ index: Int) -> some View {
        CardGridButton(index: index, seed: seed, focus: $focus)
            .equatable()
            .overlay(alignment: .topLeading) {
                CardGridPreview(index: index, seed: seed, isChosen: focus == index)
                    .offset(x: 2, y: 1)
                    .allowsHitTesting(false)
            }
    }
}

/// A card's button: room for the preview, then the card's words.
private struct CardGridButton: View, Equatable {
    let index: Int
    let seed: UInt64
    let focus: FocusState<Int?>.Binding

    var body: some View {
        Button {} label: {
            VStack(alignment: .leading, spacing: 0) {
                Color.clear.frame(width: CardGridApp.previewWidth, height: CardGridApp.previewHeight)
                Text(verbatim: " ")
                HStack(spacing: 1) {
                    Text(verbatim: "Game \(index + 1)").bold()
                    Spacer(minLength: 1)
                    Text(verbatim: "Best \(100 * (index + 1))")
                }
                .lineLimit(1)
                Text(verbatim: Synth.sentence(mix(seed, index), words: 2)).foregroundStyle(.secondary).lineLimit(1)
                Text(verbatim: Synth.sentence(mix(seed ^ 0xB1, index), words: 14)).foregroundStyle(.secondary)
                    .frame(width: CardGridApp.previewWidth, height: 4, alignment: .topLeading)
            }
            .frame(width: CardGridApp.previewWidth, alignment: .leading)
        }
        .focused(focus, equals: index)
    }

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.index == rhs.index && lhs.seed == rhs.seed
    }
}

/// The cards' look: a column of padding each side and a border, heavy on the focused card.
private struct CardGridStyle: ButtonStyle, Equatable {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 1)
            .border(configuration.isFocused ? Color.white : Color.gray, style: configuration.isFocused ? .heavy : nil)
    }
}

/// A card's preview: a board moved on a row each frame it shows, which it reads
/// from the clock only while it is on the screen, as fun's `AttractPreview` does:
/// drawn, and scrolled into view.
private struct CardGridPreview: View {
    let index: Int
    let seed: UInt64
    let isChosen: Bool
    @State private var isOnScreen = false
    @State private var isScrolledIntoView = true
    @Environment(CardGridClock.self) private var clock: CardGridClock?

    var body: some View {
        let ticks = isChosen ? CardGridClock.frameTicks : 2 * CardGridClock.frameTicks
        let tick = isOnScreen && isScrolledIntoView ? (clock?.tick ?? 0) : 0
        CardGridBoard(seed: mix(seed, index), frame: tick / ticks)
            .equatable()
            .frame(width: CardGridApp.previewWidth, height: CardGridApp.previewHeight)
            .onAppear { isOnScreen = true }
            .onDisappear { isOnScreen = false }
            .onScrollVisibilityChange(threshold: 0.05) { isScrolledIntoView = $0 }
    }
}

/// A board of squares two cells wide, filling the canvas, a row on at each frame.
private struct CardGridBoard: View, Equatable {
    let seed: UInt64
    let frame: Int

    var body: some View {
        Canvas { context, size in
            let columns = CardGridApp.previewWidth / 2
            for row in 0..<Int(size.height) {
                for column in 0..<columns {
                    let cell = mix(seed, (frame + row) * columns + column) % 4
                    let rect = CGRect(x: column * 2, y: row, width: 2, height: 1)
                    context.fill(Path(rect), with: .color(Self.colours[Int(cell)]))
                }
            }
        }
    }

    private static let colours: [Color] = [.black, .red, .blue, .yellow]
}
