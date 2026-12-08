//  🖥️ TUI — A Terminal UI framework for Swift
//  AppShapePulled.swift
//
//  The application shapes SCROLL-FIT's pull reaches (design P2): lazy stacks
//  that are not their scroll view's direct content — under a title, two
//  stacked, inside a `GroupBox`, inside an app's own `Layout` — and the
//  containers SCROLL-FIT P8 windows with no lazy stack in them (a `GroupBox`
//  directly around its rows, a `FlowLayout` of tags), scrolled a few lines
//  every tick, so each frame walks the scroll position through the
//  containers that hold them and draws only the rows on screen.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUI

/// Where a pulled page puts its lazy stacks.
enum PulledShape: Sendable {
    /// `VStack { title; LazyVStack }`.
    case titled
    /// `VStack { heading; LazyVStack; heading; LazyVStack }`.
    case twoStacked
    /// `VStack { title; GroupBox { LazyVStack } }`.
    case boxed
    // SCROLL-FIT design B-SCROLLFIT-13.
    /// `VStack { title; TwoColumns { gutter; heading; LazyVStack; tail } }`,
    /// an app's own two-column `Layout`.
    case layout
    // SCROLL-FIT design P3.
    /// `VStack { title; List }` and `VStack { title; Table }` of one-line
    /// rows, pulled.
    case titledList, titledTable
    // SCROLL-FIT design P8.
    /// `VStack { title; GroupBox { ForEach } }`: a box with no lazy stack in
    /// it, which builds only the rows on screen past 256.
    case boxedEager
    // SCROLL-FIT design P8, A-SCROLLFIT-5.
    /// `VStack { title; FlowLayout { ForEach } }`: a flow of tags, drawn as
    /// a lazy stack of its lines past 256.
    case flow
    // SCROLL-FIT design P4.
    /// `VStack { title; List }` of one- and two-line rows, and `VStack {
    /// title; Form }` of a grouped form, pulled.
    case titledListVariable, groupedForm
    // SCROLL-FIT design P5.
    /// `VStack { title; Table }.fixedSize(horizontal: false, vertical: true)`
    /// of one-line rows: `.fixedSize` in scroll
    /// content, measured up the ladder.
    case fixedSizeTable
    // The SCROLL-FIT design's sections' follow-ups, S8.
    /// `LazyVStack(pinnedViews: .sectionHeaders) { Section { ForEach } }`:
    /// one long section, its header pinned.
    case oneSection
    // S8.
    /// `LazyVStack(pinnedViews: .sectionHeaders) { ForEach(groups) { Section
    /// { ForEach } } }` of sections of 100 entries: fewer sections than the
    /// lazy stack's threshold, and fewer rows in each, their rows together
    /// past it.
    case sectionLoop
    // The owner's O-14 (c), H-71.
    /// `LazyVStack { header; ForEach }` and `GroupBox { header; ForEach }` of
    /// fewer entries than the lazy stack's threshold: a loop beside another
    /// view, drawn under the column's identity step whatever its count,
    /// which a loop this short did not take.
    case headedLazy, headedBox
    // The owner's H71-SECTIONS (b) prices this.
    /// `LazyVStack { ForEach(groups) { Section { ForEach } } }` of a few
    /// short sections, their rows together within the lazy stack's threshold
    /// — `perSection` entries each, headers pinned or not: a small sectioned
    /// list.
    case smallSections(perSection: Int, pinned: Bool)
}

/// A page of lazy stacks of one- and two-line entries in one scroll view, the
/// page moved three lines down each tick, back to the top before the end: the
/// frames a reader moving through a long document pays.
struct PulledPageApp: View {
    let shape: PulledShape
    let entries: Int
    let seed: UInt64
    @Environment(StressClock.self) private var clock

    var body: some View {
        // Wrapped well before the end, so every frame is a scroll and none a
        // clamp: three lines a tick through about half of the first stack.
        let line = (clock.tick * 3) % max(1, entries / 2)
        VStack(alignment: .leading, spacing: 0) {
            Text(Lf("stress.scenario.app-shapes.heading", "pulled", entries)).bold()
            ScrollView {
                content
            }
            .scrollPosition(.constant(ScrollPosition(y: line)))
        }
    }

    // The two shapes were P3's; the numbers: SCROLL-FIT design, "P8 leftovers
    // as built".
    /// The page's content, erased: every shape at one depth. Not a view
    /// builder's `switch`, which nests its cases' conditionals deeper as
    /// cases are added and so lengthens the identity chain of every row of
    /// every page: two added shapes made the lazy pages 1.2 to 2.5%
    /// slower with nothing on their path changed, and erasing the eleven
    /// made them 2.5 to 3.6% faster.
    private var content: AnyView {
        switch shape {
        case .titled:
            AnyView(
                VStack(alignment: .leading, spacing: 0) {
                    Text(Synth.sentence(seed, words: 8)).bold()
                    PulledEntries(entries: entries, seed: seed, section: 0)
                }
            )
        case .twoStacked:
            AnyView(
                VStack(alignment: .leading, spacing: 0) {
                    Text(Synth.sentence(seed, words: 6)).bold()
                    PulledEntries(entries: entries / 2, seed: seed, section: 0)
                    Text(Synth.sentence(seed >> 3, words: 6)).bold()
                    PulledEntries(entries: entries / 2, seed: seed, section: 1)
                }
            )
        case .boxed:
            AnyView(
                VStack(alignment: .leading, spacing: 0) {
                    Text(Synth.sentence(seed, words: 8)).bold()
                    GroupBox { PulledEntries(entries: entries, seed: seed, section: 0) }
                }
            )
        case .boxedEager:
            AnyView(
                VStack(alignment: .leading, spacing: 0) {
                    Text(Synth.sentence(seed, words: 8)).bold()
                    GroupBox {
                        ForEach(0..<entries, id: \.self) { entry in
                            PulledEntry(seed: seed, section: 0, entry: entry)
                        }
                    }
                }
            )
        case .headedLazy:
            AnyView(
                LazyVStack(alignment: .leading, spacing: 0) {
                    Text(Synth.sentence(seed, words: 8)).bold()
                    ForEach(0..<entries, id: \.self) { entry in
                        PulledEntry(seed: seed, section: 0, entry: entry)
                    }
                }
            )
        case .headedBox:
            AnyView(
                GroupBox {
                    Text(Synth.sentence(seed, words: 8)).bold()
                    ForEach(0..<entries, id: \.self) { entry in
                        PulledEntry(seed: seed, section: 0, entry: entry)
                    }
                }
            )
        case .flow:
            AnyView(
                VStack(alignment: .leading, spacing: 0) {
                    Text(Synth.sentence(seed, words: 8)).bold()
                    FlowLayout(spacing: 1) {
                        ForEach(0..<entries, id: \.self) { entry in
                            PulledTag(seed: seed, entry: entry)
                        }
                    }
                }
            )
        case .layout:
            AnyView(
                VStack(alignment: .leading, spacing: 0) {
                    Text(Synth.sentence(seed, words: 8)).bold()
                    TwoColumns {
                        Text(verbatim: "│\n│\n│").dim()
                        Text(Synth.sentence(seed >> 3, words: 6)).bold()
                        PulledEntries(entries: entries, seed: seed, section: 0)
                        Text(Synth.sentence(seed >> 5, words: 4)).dim()
                    }
                }
            )
        case .titledList:
            AnyView(
                VStack(alignment: .leading, spacing: 0) {
                    Text(Synth.sentence(seed, words: 8)).bold()
                    List {
                        ForEach(0..<entries, id: \.self) { entry in
                            Text(verbatim: Synth.sentence(mix(seed, entry), words: 5))
                        }
                    }
                }
            )
        case .titledTable:
            AnyView(
                VStack(alignment: .leading, spacing: 0) {
                    Text(Synth.sentence(seed, words: 8)).bold()
                    Table((0..<entries).map(PulledRow.init)) {
                        TableColumn("#") { (row: PulledRow) in Text(verbatim: "\(row.id)") }
                        TableColumn("Entry") { (row: PulledRow) in
                            Text(verbatim: Synth.sentence(mix(seed, row.id), words: 4))
                        }
                    }
                }
            )
        case .titledListVariable:
            AnyView(
                VStack(alignment: .leading, spacing: 0) {
                    Text(Synth.sentence(seed, words: 8)).bold()
                    List {
                        ForEach(0..<entries, id: \.self) { entry in
                            PulledEntry(seed: seed, section: 0, entry: entry)
                        }
                    }
                }
            )
        case .groupedForm:
            AnyView(
                VStack(alignment: .leading, spacing: 0) {
                    Text(Synth.sentence(seed, words: 8)).bold()
                    Form {
                        ForEach(0..<max(1, entries / 25), id: \.self) { section in
                            Section(Synth.sentence(mix(seed, section), words: 3)) {
                                ForEach(0..<25, id: \.self) { row in
                                    LabeledContent(
                                        Synth.slug(mix(seed, section &* 31 &+ row)),
                                        value: Synth.status(mix(seed, row)))
                                }
                            }
                        }
                    }
                    .formStyle(.grouped)
                }
            )
        case .fixedSizeTable:
            AnyView(
                VStack(alignment: .leading, spacing: 0) {
                    Text(Synth.sentence(seed, words: 8)).bold()
                    Table((0..<entries).map(PulledRow.init)) {
                        TableColumn("#") { (row: PulledRow) in Text(verbatim: "\(row.id)") }
                        TableColumn("Entry") { (row: PulledRow) in
                            Text(verbatim: Synth.sentence(mix(seed, row.id), words: 4))
                        }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            )
        case .oneSection:
            AnyView(
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                    Section {
                        ForEach(0..<entries, id: \.self) { entry in
                            PulledEntry(seed: seed, section: 0, entry: entry)
                        }
                    } header: {
                        Text(Synth.sentence(seed, words: 8)).bold()
                    }
                }
            )
        case .sectionLoop:
            AnyView(
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                    ForEach(0..<max(1, entries / 100), id: \.self) { section in
                        Section {
                            ForEach(0..<100, id: \.self) { entry in
                                PulledEntry(seed: seed, section: section, entry: entry)
                            }
                        } header: {
                            Text(Synth.sentence(mix(seed, section), words: 3)).bold()
                        }
                    }
                }
            )
        case .smallSections(let perSection, let pinned):
            AnyView(
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: pinned ? .sectionHeaders : []) {
                    ForEach(0..<max(1, entries / perSection), id: \.self) { section in
                        Section {
                            ForEach(0..<perSection, id: \.self) { entry in
                                PulledEntry(seed: seed, section: section, entry: entry)
                            }
                        } header: {
                            Text(Synth.sentence(mix(seed, section), words: 3)).bold()
                        }
                    }
                }
            )
        }
    }
}

/// An app's own `Layout`: the first subview in a gutter at its own width, the
/// others top to bottom in the column a cell to its right, as a textbook
/// conformance writes it (each subview measured in both passes).
private struct TwoColumns: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> ViewSize {
        let width = proposal.width ?? 0
        let (gutter, frames) = frames(width: width, subviews: subviews)
        return ViewSize(width: width, height: max(gutter.height, frames.last.map { $0.y + $0.height } ?? 0))
    }

    func placeSubviews(in bounds: CellRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let first = subviews.first else { return }
        let (gutter, frames) = frames(width: bounds.width, subviews: subviews)
        first.place(
            at: CellPoint(x: bounds.x, y: bounds.y), proposal: ProposedViewSize(width: gutter.width, height: gutter.height))
        let x = gutter.width + 1
        for (subview, frame) in zip(subviews.dropFirst(), frames) {
            subview.place(
                at: CellPoint(x: bounds.x + x, y: bounds.y + frame.y),
                proposal: ProposedViewSize(width: max(0, bounds.width - x), height: frame.height))
        }
    }

    private func frames(width: Int, subviews: Subviews) -> (gutter: ViewSize, [(y: Int, height: Int)]) {
        guard let first = subviews.first else { return (ViewSize(width: 0, height: 0), []) }
        let gutter = first.sizeThatFits(.unspecified)
        let column = max(0, width - gutter.width - 1)
        var frames: [(y: Int, height: Int)] = []
        var y = 0
        for subview in subviews.dropFirst() {
            let height = subview.sizeThatFits(ProposedViewSize(width: column, height: nil)).height
            frames.append((y, height))
            y += height
        }
        return (gutter, frames)
    }
}

/// A row of the pulled table: its number.
private struct PulledRow: Identifiable {
    let id: Int
}

/// `headed-lazy-short` marked `scrollTargetLayout()` under `.viewAligned`:
/// a header over the same entries in one lazy stack, the page moved three
/// lines a tick, its scroll view asking the stack for its rows every frame
/// for the behaviour to land a user's steps on (H-71g). A page of its own
/// rather than a ``PulledShape``, so the other pages' scroll view, and the
/// identities of their rows, are as they were.
struct AlignedHeadedPageApp: View {
    let entries: Int
    let seed: UInt64
    @Environment(StressClock.self) private var clock

    var body: some View {
        let line = (clock.tick * 3) % max(1, entries / 2)
        VStack(alignment: .leading, spacing: 0) {
            Text(Lf("stress.scenario.app-shapes.heading", "pulled", entries)).bold()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Text(Synth.sentence(seed, words: 8)).bold()
                    ForEach(0..<entries, id: \.self) { entry in
                        PulledEntry(seed: seed, section: 0, entry: entry)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(.constant(ScrollPosition(y: line)))
        }
    }
}

/// A lazy stack of entries, about a third of them two lines.
private struct PulledEntries: View {
    let entries: Int
    let seed: UInt64
    let section: Int

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(0..<entries, id: \.self) { entry in
                PulledEntry(seed: seed, section: section, entry: entry)
            }
        }
    }
}

/// One entry (`Equatable` so unchanged entries value-memoize, as an app's rows would).
private struct PulledEntry: View, Equatable {
    let seed: UInt64
    let section: Int
    let entry: Int

    var body: some View {
        let h = mix(seed, section &* 100_003 &+ entry)
        VStack(alignment: .leading, spacing: 0) {
            Text("\(entry) \(Synth.slug(h)) \(Synth.status(h))")
            if h.isMultiple(of: 3) {
                Text(Synth.sentence(h >> 8, words: 4)).dim()
            }
        }
    }
}

/// One tag of a flow: a word and its number (`Equatable` so an unchanged tag
/// keeps its measure from frame to frame, as an app's would).
private struct PulledTag: View, Equatable {
    let seed: UInt64
    let entry: Int

    var body: some View {
        Text("\(Synth.slug(mix(seed, entry)))·\(entry)")
    }
}

// SCROLL-FIT design P4.
/// A title over a `TextEditor` of `lines` wrapped paragraphs, pulled, the
/// page moved three lines a tick: an editor as tall as
/// its text, of which only the rows on screen are drawn.
struct PulledEditorApp: View {
    let lines: Int
    let seed: UInt64
    @State private var text: String
    @Environment(StressClock.self) private var clock

    init(lines: Int, seed: UInt64) {
        self.lines = lines
        self.seed = seed
        _text = State(initialValue: (0..<lines).map { Synth.sentence(mix(seed, $0), words: 14) }.joined(separator: "\n"))
    }

    var body: some View {
        let line = (clock.tick * 3) % max(1, lines / 2)
        VStack(alignment: .leading, spacing: 0) {
            Text(Lf("stress.scenario.app-shapes.heading", "pulled", lines)).bold()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(Synth.sentence(seed, words: 8)).bold()
                    TextEditor(text: $text)
                }
            }
            .scrollPosition(.constant(ScrollPosition(y: line)))
        }
    }
}
