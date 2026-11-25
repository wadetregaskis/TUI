//  🖥️ TUI — A Terminal UI framework for Swift
//  AppShapeMemoDecliners.swift
//
//  Pages of an app's own composites under something that can keep their memos
//  from serving (H-91): a sidebar tab view's content toolbar and accessories,
//  a `GlassEffectContainer`, a view resting with a `.transition`. Each page is
//  eight panels of synthesised rows, nothing in them moving, and (but for the
//  transition's pages, which hold still) one line that shows the tick, so a
//  frame draws the line and every panel the memo can serve is served.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUI

/// One of a page's panels: a heading and four rows, all from the seed, none
/// of them moving. A composite of the app's own, so the plain memo serves it
/// on a frame in which nothing it depends on changed.
private struct MemoPanel: View {
    let seed: UInt64
    let index: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: Synth.name(mix(seed, index))).bold()
            ForEach(0..<4, id: \.self) { row in
                let h = mix(seed, index &* 100 &+ row)
                HStack(spacing: 1) {
                    Text(verbatim: Synth.name(h))
                    Spacer()
                    Text(verbatim: Synth.status(h)).dim()
                }
            }
        }
    }
}

/// The line that moves: the tick.
private struct TickLine: View {
    @Environment(StressClock.self) private var clock

    var body: some View {
        Text(verbatim: "tick \(clock.tick)")
    }
}

/// Eight panels, written out rather than looped, so each is a composite the
/// plain memo keys and not a `ForEach` row (a value memo, which needs no
/// stamp).
private struct EightPanels: View {
    let seed: UInt64

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            MemoPanel(seed: seed, index: 0)
            MemoPanel(seed: seed, index: 1)
            MemoPanel(seed: seed, index: 2)
            MemoPanel(seed: seed, index: 3)
            MemoPanel(seed: seed, index: 4)
            MemoPanel(seed: seed, index: 5)
            MemoPanel(seed: seed, index: 6)
            MemoPanel(seed: seed, index: 7)
        }
    }
}

/// A `.sidebarAdaptable` tab view with a header, a footer and a content
/// toolbar, its selected tab the panels under the tick.
struct ToolbarTabsApp: View {
    let seed: UInt64
    @State private var selection = 0

    var body: some View {
        TabView(selection: $selection) {
            Tab("Inbox", value: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    TickLine()
                    EightPanels(seed: seed)
                }
            }
            Tab("Sent", value: 1) { EightPanels(seed: seed &+ 1) }
        }
        .tabViewStyle(.sidebarAdaptable)
        .tabViewSidebarHeader { Text(verbatim: "Mailboxes").bold() }
        .tabViewSidebarFooter { Text(verbatim: "2 mailboxes").dim() }
        .contentToolbar(for: .tabViewSidebar) {
            Button {} label: { Text(verbatim: "New") }
        }
    }
}

/// A `GlassEffectContainer` around a bar of glass that touches and, beside
/// it, the panels under the tick.
struct GlassPanelApp: View {
    let seed: UInt64

    var body: some View {
        GlassEffectContainer {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 0) {
                    Text(verbatim: "Back").padding(.horizontal).glassEffect()
                    Text(verbatim: "Next").padding(.horizontal).glassEffect()
                }
                TickLine()
                EightPanels(seed: seed)
            }
        }
    }
}

/// The panels over a line that, with `transition`, rests with a `.transition`
/// on: nothing on the page moves, so every frame is an idle one.
struct RestingTransitionApp: View {
    let seed: UInt64
    let transition: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            EightPanels(seed: seed)
            if transition {
                Text(verbatim: "detail").transition(.opacity)
            } else {
                Text(verbatim: "detail")
            }
        }
    }
}
