//  🖥️ TUI — A Terminal UI framework for Swift
//  AppShapes.swift
//
//  Whole applications, as scenarios — the shapes people actually build.
//
//  The catalogue measures PARTS: a list, a table, a stack, a gradient, a menu.
//  That is the right unit for isolating a cost, and it is the wrong unit for
//  finding one, because nothing in it puts a sorted table beside a filtered
//  list beside a wrapped detail pane inside a split view and asks what the
//  frame costs. Every interaction discovered this month lived in a combination:
//  a `.fit` column with churning data, a wrapped table under the estimator's
//  row limit, three passes over the same rows.
//
//  So these are applications. A file browser, a log viewer, a process monitor,
//  a mail client, a settings form, a code editor, a chat window — each built
//  the way an app is built, out of the whole API rather than the corner a
//  fixture needs, and each updating the way its real counterpart updates.
//
//      Stress --variants
//      Stress --bench --scenario app-shapes --variant process-monitor
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUI

// MARK: - The data an app has

/// A file, as a file browser has one.
struct FileEntry: Identifiable, Sendable, Equatable {
    let id: Int
    let name: String
    let kind: String
    let bytes: Int
    let modified: Date
    let isDirectory: Bool

    var size: String {
        isDirectory ? "—" : bytes.formatted(.byteCount(style: .file))
    }
    var stamp: String { modified.formatted(date: .abbreviated, time: .shortened) }

    static func sample(_ index: Int, seed: UInt64) -> Self {
        let h = mix(seed, index)
        let directory = h.isMultiple(of: 7)
        let stem = Synth.slug(h)
        let extensions = ["swift", "md", "json", "png", "log", "txt", "yaml"]
        let ext = extensions[Int((h >> 12) % UInt64(extensions.count))]
        return Self(
            id: index,
            name: directory ? stem : "\(stem).\(ext)",
            kind: directory ? "Folder" : ext.uppercased() + " document",
            bytes: Int(h % 40_000_000),
            modified: Date(timeIntervalSince1970: 1_600_000_000 + Double(h % 63_000_000)),
            isDirectory: directory)
    }
}

/// One log line. Levels are weighted the way a real log's are — mostly info,
/// occasionally an error — because a level-coloured row and a plain one do not
/// cost the same and a fixture at 1:1 would price neither.
struct LogLine: Identifiable, Sendable, Equatable {
    let id: Int
    let level: Level
    let source: String
    let message: String

    enum Level: Sendable, Equatable {
        case debug, info, warning, error

        var label: String {
            switch self {
            case .debug: "DEBUG"
            case .info: "INFO "
            case .warning: "WARN "
            case .error: "ERROR"
            }
        }
        var colour: Color {
            switch self {
            case .debug: .gray
            case .info: .cyan
            case .warning: .yellow
            case .error: .red
            }
        }
    }

    static func sample(_ sequence: Int, seed: UInt64) -> Self {
        let h = mix(seed, sequence)
        let level: Level =
            switch h % 20 {
            case 0: .error
            case 1, 2: .warning
            case 3...6: .debug
            default: .info
            }
        return Self(
            id: sequence,
            level: level,
            source: Synth.slug(h >> 8),
            message: Synth.sentence(h >> 16, words: 6 + Int(h % 14)))
    }
}

/// A process, as `top` has one: everything about it moves every tick.
struct ProcSample: Identifiable, Sendable, Equatable {
    let id: Int
    let command: String
    let user: String
    let cpu: Double
    let resident: Int
    let threads: Int
    let state: String

    var cpuText: String { cpu.formatted(.fixed(1)) }
    var memory: String { resident.formatted(.byteCount(style: .memory)) }
    var bar: String { Synth.bar(cpu / 100, width: 12) }

    static func sample(_ index: Int, tick: Int, seed: UInt64) -> Self {
        let fixed = mix(seed, index)
        // The command and the user are the process's identity and do not move;
        // the numbers do, every tick, which is what makes a sorted monitor
        // re-order under the cursor.
        let moving = mix(fixed, tick / 4 + index)
        return Self(
            id: index,
            command: "\(Synth.slug(fixed))\(fixed.isMultiple(of: 3) ? "d" : "")",
            user: Synth.firstNames[Int((fixed >> 20) % UInt64(Synth.firstNames.count))].lowercased(),
            cpu: Double(moving % 1_000) / 10,
            resident: Int(moving % 2_000_000_000),
            threads: Int(moving % 64) + 1,
            state: ["running", "sleeping", "stuck", "idle"][Int((moving >> 8) % 4)])
    }
}

/// A message in a mailbox.
struct MailMessage: Identifiable, Sendable, Equatable {
    let id: Int
    let sender: String
    let subject: String
    let preview: String
    let unread: Bool
    let received: String

    static func sample(_ index: Int, seed: UInt64) -> Self {
        let h = mix(seed, index)
        return Self(
            id: index,
            sender: Synth.name(h),
            subject: Synth.sentence(h >> 8, words: 4).capitalizedFirst,
            preview: Synth.sentence(h >> 24, words: 18),
            unread: h.isMultiple(of: 5),
            received: ["09:14", "Yesterday", "Mon", "12 Aug", "3 Jul"][Int((h >> 16) % 5)])
    }
}

/// A chat message, which is a bubble of variable height on one side or the
/// other.
struct ChatMessage: Identifiable, Sendable, Equatable {
    let id: Int
    let author: String
    let body: String
    let mine: Bool

    static func sample(_ index: Int, seed: UInt64) -> Self {
        let h = mix(seed, index)
        return Self(
            id: index,
            author: Synth.name(h),
            body: Synth.sentence(h >> 8, words: 3 + Int(h % 30)),
            mine: h.isMultiple(of: 3))
    }
}

extension String {
    /// First letter upper-cased, for a subject line. Not `capitalized`, which
    /// would upper-case every word.
    var capitalizedFirst: String {
        guard let first else { return self }
        return first.uppercased() + dropFirst()
    }
}

// MARK: - The matrix

@MainActor
enum AppShapeMatrix {
    static let scenarioID = "app-shapes"

    static let descriptor = Scenario(
        id: scenarioID,
        title: "Application Shapes",
        blurb: "Whole applications — file browser, log viewer, process monitor, mail, form, editor, chat.",
        stresses: "the full API in combination · split views · live sorted tables · wrapped detail panes · forms of controls",
        make: { config in
            ScenarioVariants.resolve(config, in: scenarioID)?.make(config)
                ?? AnyView(Text(Lf("stress.scenario.app-shapes.heading", "?", 0)))
        },
        drive: { config in ScenarioVariants.resolve(config, in: scenarioID)?.drive?(config) }
    )

    private static func variant(
        _ id: String, _ summary: String, _ make: @escaping @MainActor (StressConfig) -> AnyView
    ) -> ScenarioVariant {
        ScenarioVariant(id: id, summary: summary, axis: "app", make: make)
    }

    /// A variant whose page moves every tick (``ScenarioVariant/scrolls``).
    private static func scrolling(
        _ id: String, _ summary: String, _ make: @escaping @MainActor (StressConfig) -> AnyView
    ) -> ScenarioVariant {
        ScenarioVariant(id: id, summary: summary, axis: "app", make: make, scrolls: true)
    }

    /// A driven variant: the view over a model the bench writes between
    /// frames. `make` builds the same view with nothing moving it.
    private static func driven(
        _ id: String, _ summary: String, _ drive: @escaping @MainActor (StressConfig) -> DrivenScenario
    ) -> ScenarioVariant {
        ScenarioVariant(id: id, summary: summary, axis: "app", make: { drive($0).view }, drive: drive)
    }

    static let variants: [ScenarioVariant] = [
        variant("file-browser", "split view: folder list + sortable file table with formatted sizes and dates") {
            AnyView(FileBrowserApp(count: $0.sized(4_000), seed: $0.seed))
        },
        variant("log-viewer", "a tailing, level-coloured, filtered log with wrapped messages") {
            AnyView(LogViewerApp(window: $0.sized(2_000), seed: $0.seed))
        },
        variant("process-monitor", "top: every number moves, re-sorted every frame, multi-selected") {
            AnyView(ProcessMonitorApp(count: $0.sized(400), seed: $0.seed))
        },
        variant("mail-client", "three columns: mailboxes, multi-line message rows with badges, a wrapped reading pane") {
            AnyView(MailClientApp(count: $0.sized(2_000), seed: $0.seed))
        },
        variant("nav-hidden", "a NavigationStack of 200 note links with one note pushed and typed into every tick: the list drawn off-screen under it") {
            AnyView(NavigationHiddenApp(count: $0.sized(200), seed: $0.seed))
        },
        variant("nav-hidden-root", "the same stack with nothing pushed: the same writes reach the list on screen") {
            AnyView(NavigationHiddenApp(count: $0.sized(200), seed: $0.seed, pushed: false))
        },
        variant("nav-deep", "a NavigationStack eight screens deep, each of lines and a link with a view: the seven under the top drawn off-screen") {
            AnyView(NavigationDeepApp(depth: $0.sized(8), lists: false))
        },
        variant("nav-deep-lists", "the same stack with a List of 40 links on every screen") {
            AnyView(NavigationDeepApp(depth: $0.sized(8), lists: true))
        },
        variant("settings-form", "a form of 60 live controls — toggles, sliders, steppers, pickers, fields") {
            AnyView(SettingsFormApp(groups: $0.sized(12)))
        },
        variant("settings-form-tabbed", "the same form in a tab's body, where every field steps off the tab's surface rather than the page") {
            AnyView(TabbedSettingsFormApp(groups: $0.sized(12)))
        },
        variant("code-editor", "2,000 syntax-coloured lines, a gutter, and both scroll axes") {
            AnyView(CodeEditorApp(lines: $0.sized(2_000), seed: $0.seed))
        },
        variant("code-editor-tailing", "the same editor with a GROWING document — the shape that makes every data-keyed memo miss") {
            AnyView(CodeEditorApp(lines: $0.sized(2_000), seed: $0.seed, tailing: true))
        },
        variant("text-editor", "one TextEditor over 2,000 lines, each a tenth wider than the screen") {
            AnyView(TextEditorApp(lines: $0.sized(2_000), seed: $0.seed))
        },
        variant("text-editor-typing", "the same editor with its middle line edited every tick — the frame that lays the document out again") {
            AnyView(TextEditorApp(lines: $0.sized(2_000), seed: $0.seed, typing: true))
        },
        variant("text-editor-unwrapped", "the same editor scrolling sideways instead of wrapping — the pair that prices the wrap") {
            AnyView(TextEditorApp(lines: $0.sized(2_000), seed: $0.seed, wraps: false))
        },
        variant("text-editor-beside", "the same editor beside a gutter in an HStack — laid out at three widths a frame") {
            AnyView(TextEditorApp(lines: $0.sized(2_000), seed: $0.seed, beside: true))
        },
        variant("chat", "bottom-anchored variable-height bubbles, alternating alignment, a live composer") {
            AnyView(ChatApp(count: $0.sized(1_500), seed: $0.seed))
        },
        variant("chat-eager", "the same chat in a plain VStack — every message rendered, every frame") {
            AnyView(ChatApp(count: $0.sized(1_500), seed: $0.seed, container: .column))
        },
        variant("chat-hstack", "the chat's bubbles side by side in an eager HStack: a dozen, a new one each frame") {
            AnyView(ChatApp(count: $0.sized(12), seed: $0.seed, container: .row))
        },
        variant("chat-zstack", "the chat's bubbles layered in an eager ZStack: a dozen, a new one each frame") {
            AnyView(ChatApp(count: $0.sized(12), seed: $0.seed, container: .layers))
        },
        variant("chat-layout", "the same chat in a column an app wrote as a Layout: every message, every frame") {
            AnyView(ChatApp(count: $0.sized(1_500), seed: $0.seed, container: .layout))
        },
        variant("sidebar", "a source list: a hand-written row above 300 looped rows, each tagged with the app's enum") {
            AnyView(ProjectSidebarApp(count: $0.sized(300), seed: $0.seed, tagged: true))
        },
        variant("sidebar-untagged", "the same source list answering by the projects' ids — no row built to read a tag") {
            AnyView(ProjectSidebarApp(count: $0.sized(300), seed: $0.seed, tagged: false))
        },
        variant("sidebar-filtered", "a hugged sidebar List of 2,000 projects filtered in the body: a new array of rows every frame") {
            AnyView(FilteredSidebarApp(count: $0.sized(2_000), seed: $0.seed))
        },
        variant("columns-form-filtered", "a .columns Form of 2,000 settings in scroll content, filtered in the body: a new array of rows every frame") {
            AnyView(FilteredColumnsFormApp(count: $0.sized(2_000), seed: $0.seed))
        },
        variant("code-editor-filtered", "2,000 source lines on both scroll axes, filtered in the body: a new array of rows every frame") {
            AnyView(FilteredEditorApp(count: $0.sized(2_000), seed: $0.seed))
        },
        variant("sidebar-tabs", "a sidebar-adaptable TabView: two tabs, then a section of 60 looped folder tabs with badges") {
            AnyView(FolderTabsApp(count: $0.sized(60), seed: $0.seed))
        },
        variant("sidebar-tabs-toolbar", "a sidebar-adaptable TabView with a header, a footer and a content toolbar: eight still panels under a tick") {
            AnyView(ToolbarTabsApp(seed: $0.seed))
        },
        variant("glass-panel", "a GlassEffectContainer around two touching glasses and, beside them, eight still panels under a tick") {
            AnyView(GlassPanelApp(seed: $0.seed))
        },
        variant("resting-transition", "eight still panels over a line resting with .transition(.opacity): every frame idle") {
            AnyView(RestingTransitionApp(seed: $0.seed, transition: true))
        },
        variant("resting-plain", "the same page with no .transition on the line: every frame idle") {
            AnyView(RestingTransitionApp(seed: $0.seed, transition: false))
        },
        variant("grouped-feed", "40 sections, each a heading over its own lazy stack of ~300 one- and two-line entries; the page moves every tick") {
            AnyView(GroupedFeedApp(sections: $0.sized(40), entries: 300, seed: $0.seed, mixedHeights: true))
        },
        variant("grouped-feed-uniform", "the same feed with one-line entries — nested stacks a sixteen-row sample already prices exactly") {
            AnyView(GroupedFeedApp(sections: $0.sized(40), entries: 300, seed: $0.seed, mixedHeights: false))
        },
        variant("headed-log", "a header over a lazy stack of 2,000 one- and two-line entries in one scroll view; the page moves every tick") {
            AnyView(HeadedLogApp(entries: $0.sized(2_000), seed: $0.seed))
        },
        scrolling("titled-lazy", "a title over a lazy stack of 100,000 one- and two-line entries, scrolled three lines a tick (SCROLL-FIT pull)") {
            AnyView(PulledPageApp(shape: .titled, entries: $0.sized(100_000), seed: $0.seed))
        },
        scrolling("two-stacked-lazy", "two headed lazy stacks of 50,000 entries in one column, scrolled three lines a tick (SCROLL-FIT pull)") {
            AnyView(PulledPageApp(shape: .twoStacked, entries: $0.sized(100_000), seed: $0.seed))
        },
        scrolling("boxed-lazy", "a title over a GroupBox around a lazy stack of 100,000 entries, scrolled three lines a tick (SCROLL-FIT pull)") {
            AnyView(PulledPageApp(shape: .boxed, entries: $0.sized(100_000), seed: $0.seed))
        },
        scrolling("boxed-eager", "a title over a GroupBox directly around 10,000 one- and two-line entries, scrolled three lines a tick (SCROLL-FIT P8)") {
            AnyView(PulledPageApp(shape: .boxedEager, entries: $0.sized(10_000), seed: $0.seed))
        },
        scrolling("headed-lazy-short", "a header over 200 one- and two-line entries in one lazy stack, scrolled three lines a tick (O-14 (c))") {
            AnyView(PulledPageApp(shape: .headedLazy, entries: $0.sized(200), seed: $0.seed))
        },
        scrolling("headed-lazy-short-aligned", "the same, marked scrollTargetLayout() under .viewAligned, scrolled three lines a tick (H-71g)") {
            AnyView(AlignedHeadedPageApp(entries: $0.sized(200), seed: $0.seed))
        },
        scrolling("headed-box-short", "a header over 200 one- and two-line entries in one GroupBox, scrolled three lines a tick (O-14 (c))") {
            AnyView(PulledPageApp(shape: .headedBox, entries: $0.sized(200), seed: $0.seed))
        },
        scrolling("flow-10k", "a title over a FlowLayout of 10,000 tags, scrolled three lines a tick (SCROLL-FIT P8)") {
            AnyView(PulledPageApp(shape: .flow, entries: $0.sized(10_000), seed: $0.seed))
        },
        scrolling("layout-list", "a title over an app's own two-column Layout around a lazy stack of 10,000 entries, scrolled three lines a tick") {
            AnyView(PulledPageApp(shape: .layout, entries: $0.sized(10_000), seed: $0.seed))
        },
        scrolling("titled-list", "a title over a List of 10,000 one-line rows, scrolled three lines a tick") {
            AnyView(PulledPageApp(shape: .titledList, entries: $0.sized(10_000), seed: $0.seed))
        },
        scrolling("titled-table", "a title over a two-column Table of 10,000 rows, scrolled three lines a tick") {
            AnyView(PulledPageApp(shape: .titledTable, entries: $0.sized(10_000), seed: $0.seed))
        },
        scrolling("titled-list-variable", "a title over a List of 10,000 one- and two-line rows, scrolled three lines a tick") {
            AnyView(PulledPageApp(shape: .titledListVariable, entries: $0.sized(10_000), seed: $0.seed))
        },
        scrolling("grouped-form", "a title over a grouped Form of 40 sections of 25 rows, scrolled three lines a tick") {
            AnyView(PulledPageApp(shape: .groupedForm, entries: $0.sized(1_000), seed: $0.seed))
        },
        scrolling("fixed-size-table", "a title over a Table of 10,000 rows, both fixed vertically,, scrolled three lines a tick") {
            AnyView(PulledPageApp(shape: .fixedSizeTable, entries: $0.sized(10_000), seed: $0.seed))
        },
        scrolling("one-section", "one Section of 10,000 one- and two-line entries in a lazy stack, header pinned, scrolled three lines a tick (S8)") {
            AnyView(PulledPageApp(shape: .oneSection, entries: $0.sized(10_000), seed: $0.seed))
        },
        scrolling("section-loop", "a lazy stack of 100 sections of 100 one- and two-line entries, headers pinned, scrolled three lines a tick (S8)") {
            AnyView(PulledPageApp(shape: .sectionLoop, entries: $0.sized(10_000), seed: $0.seed))
        },
        scrolling("small-sections", "a lazy stack of 20 sections of 5 one- and two-line entries, scrolled three lines a tick (H71-SECTIONS)") {
            AnyView(PulledPageApp(shape: .smallSections(perSection: 5, pinned: false), entries: $0.sized(100), seed: $0.seed))
        },
        scrolling("small-sections-pinned", "the same 20 sections of 5 entries, headers pinned, scrolled three lines a tick (H71-SECTIONS)") {
            AnyView(PulledPageApp(shape: .smallSections(perSection: 5, pinned: true), entries: $0.sized(100), seed: $0.seed))
        },
        scrolling("many-small-sections", "a lazy stack of 50 sections of 4 one- and two-line entries, scrolled three lines a tick (H71-SECTIONS)") {
            AnyView(PulledPageApp(shape: .smallSections(perSection: 4, pinned: false), entries: $0.sized(200), seed: $0.seed))
        },
        scrolling("many-small-sections-pinned", "the same 50 sections of 4 entries, headers pinned, scrolled three lines a tick (H71-SECTIONS)") {
            AnyView(PulledPageApp(shape: .smallSections(perSection: 4, pinned: true), entries: $0.sized(200), seed: $0.seed))
        },
        scrolling("titled-editor", "a title over a TextEditor of 10,000 wrapped paragraphs, scrolled three lines a tick") {
            AnyView(PulledEditorApp(lines: $0.sized(10_000), seed: $0.seed))
        },
        driven("outline", "40 sections of 25 rows in one lazy stack, each row reading a counter of its own; one counter moves a frame") {
            OutlineApp.driven(sections: $0.sized(40), rows: 25, seed: $0.seed)
        },
        driven("scrollfollow-observable", "scrollfollow with every row reading one of 64 notes; a row appends and a note moves every frame") {
            ObservedFollowApp.driven(base: $0.sized(1_000_000), seed: $0.seed)
        },
        variant("timeline-rows", "a two-axis lazy stack of 400 rows, each with a TimelineView on the animation schedule") {
            AnyView(TimelineRowsApp(rows: $0.sized(400), seed: $0.seed))
        },
        variant("game-loop", "a game: two Canvases beside a TimelineView(.animation) stepping the rules each frame; the board moves once a second") {
            AnyView(GameLoopApp(seed: $0.seed))
        },
        variant("timeline-beside", "a launcher: an .equatable() Canvas over a 60 Hz timeline, a List and a Button of canvases, a 5 Hz timeline") {
            AnyView(TimelineBesideApp(seed: $0.seed))
        },
        variant("timeline-list", "a List of 8 three-line rows, each an animated Canvas in its own TimelineView(.animation), the first selected") {
            AnyView(TimelineListApp(rows: $0.sized(8), seed: $0.seed))
        },
        variant("timeline-tiles", "a tile launcher: two focusable bordered tiles, each a Canvas beside its own 10 or 5 Hz TimelineView") {
            AnyView(TimelineTilesApp(seed: $0.seed))
        },
        variant("canvas-labels", "a treemap: one page-filling Canvas of 40 fills and 40 short labels, its colours moved every frame") {
            AnyView(CanvasLabelsApp(labels: .afterFills, seed: $0.seed))
        },
        variant("canvas-fills", "the same treemap without its labels — the pair that prices a Canvas's text") {
            AnyView(CanvasLabelsApp(labels: .none, seed: $0.seed))
        },
        variant("canvas-interleaved", "the canvas-labels treemap drawing each tile and then its label: every fill lands over the labels before it") {
            AnyView(CanvasLabelsApp(labels: .interleaved, seed: $0.seed))
        },
        variant("canvas-cells", "a character plot: a page-filling Canvas writing every cell with setCell, its characters moved every frame") {
            AnyView(CanvasCellsApp(seed: $0.seed))
        },
        variant("pixel-swarm", "a pixel-art game: a mostly clear 104 × 36 Canvas of 45 drawPixels sprites stepping twice a second, 3 shots every frame") { _ in
            AnyView(PixelSpritesApp(sky: .swarm))
        },
        variant("pixel-sparse", "the same Canvas with ten 2 × 2 drawPixels squares along its top, one moved every frame") { _ in
            AnyView(PixelSpritesApp(sky: .sparse))
        },
        variant("pixel-images", "pixel-swarm's invaders and shots as an Image(pixels:) each, moved by an offset, not one Canvas") { _ in
            AnyView(PixelSpritesApp(sky: .images))
        },
        scrolling("pixel-timeline-scroll", "a profiler's timeline: a page-filling drawPixels Canvas of spans in 300 colours, a column along a tick") {
            AnyView(PixelTimelineApp(motion: .scrolls, seed: $0.seed))
        },
        variant("pixel-timeline-hover", "the same timeline standing still, the span under a moving pointer lightened at 0.8: one span's cells change a tick") {
            AnyView(PixelTimelineApp(motion: .hovers, seed: $0.seed))
        },
        variant(
            "picture-still",
            "a pixel-art board standing still: an opaque 96 × 36 Canvas of drawPixels squares beside a sidebar whose clock ticks at 10 Hz"
        ) { _ in
            AnyView(PictureWorldApp(motion: .still))
        },
        scrolling("picture-scroll", "the same board scrolling: the view moves a square (two cells) along a textured world every tick") { _ in
            AnyView(PictureWorldApp(motion: .scrolls))
        },
        variant("picture-sprites", "the same board standing still under six drawPixels moths, each flying a quarter of a square a tick") { _ in
            AnyView(PictureWorldApp(motion: .sprites))
        },
        variant("canvas-stroke", "a line chart: axis labels, then a 1,000-point polyline stroked over the page-filling Canvas, moved every frame") {
            AnyView(CanvasStrokeApp(points: $0.sized(1_000), seed: $0.seed))
        },
        variant("card-grid", "a card launcher: 29 bordered Buttons in a LazyVGrid in a ScrollView, each under a Canvas preview one clock moves") {
            AnyView(CardGridApp(arrangement: .grid, cards: $0.sized(29), seed: $0.seed))
        },
        variant("card-rows", "card-grid's cards in a LazyVStack of HStack rows, as fun's launcher works round the grid") {
            AnyView(CardGridApp(arrangement: .rows, cards: $0.sized(29), seed: $0.seed))
        },
        variant("timeline-tiles-tinted", "timeline-tiles with the focused tile's focus effect on: the focus tint a .focusable() draws behind its cells") {
            AnyView(TimelineTilesApp(seed: $0.seed, tinted: true))
        },
        variant("breathing-panel", "a 60 x 20 panel fading in and out for ever, beside a clock that ticks every frame") {
            AnyView(BreathingPanelApp(seed: $0.seed))
        },
        variant("styled-table", "40 rows of eight columns, every cell a styled Text or a view, drawn again every frame") {
            AnyView(StyledTableApp(seed: $0.seed))
        },
    ]
}
