//  🖥️ TUI — A Terminal UI framework for Swift
//  AppShapeNavigationDeep.swift
//
//  A navigation stack eight screens deep: what the screens under the one on
//  top cost a frame.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import TUI

// NAV-HIDDEN.
/// What the root alone reads, and the button on the top screen writes.
@Observable
final class NavigationDeepModel {
    var writes = 0
}

/// A stack with `depth` screens pushed, each over the one that links to it:
/// a title, some lines, a link with a view and, with `lists`, a list of
/// links. The screen on top has a button that writes to a model only the
/// root reads.
///
/// The stack draws its root and every covered screen off-screen when what they
/// read changes (`NavigationCoordinator.renderCovered`), so what they declare
/// stays current. At rest, and with a write a frame to what the root reads,
/// this is what that costs: the covered pushed screens' inputs do not change in
/// either, so none of them should be drawn.
struct NavigationDeepApp: View {
    let depth: Int
    let lists: Bool

    @State private var model = NavigationDeepModel()

    var body: some View {
        let depth = depth
        let lists = lists
        let model = model
        return NavigationStack(path: .constant(Array(1...max(1, depth)))) {
            NavigationDeepRoot(model: model)
                .navigationDestination(for: Int.self) { level in
                    NavigationDeepScreen(level: level, isTop: level == depth, lists: lists, model: model)
                }
        }
    }
}

/// The root: the count of writes over some lines.
private struct NavigationDeepRoot: View {
    let model: NavigationDeepModel

    var body: some View {
        // A string, not a literal: a literal is a localization key.
        let title = "Root"
        return VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: "writes \(model.writes)")
            ForEach(0..<12, id: \.self) { line in
                Text(verbatim: "root line \(line)")
            }
        }
        .navigationTitle(title)
    }
}

/// A pushed screen: its level, lines, a link with a view, a list of links
/// when asked, and on top the button that writes.
private struct NavigationDeepScreen: View {
    let level: Int
    let isTop: Bool
    let lists: Bool
    let model: NavigationDeepModel

    var body: some View {
        let model = model
        let title = "Level \(level)"
        return VStack(alignment: .leading, spacing: 0) {
            if isTop {
                Button {
                    model.writes += 1
                } label: {
                    Text(verbatim: "Write")
                }
            }
            Text(verbatim: "screen \(level)").bold()
            ForEach(0..<8, id: \.self) { line in
                NavigationDeepLine(level: level, line: line)
            }
            NavigationLink {
                Text(verbatim: "details of \(level)")
            } label: {
                Text(verbatim: "Details")
            }
            if lists {
                List(0..<40, id: \.self) { row in
                    NavigationLink(value: row + 100) { Text(verbatim: "screen \(level) row \(row)") }
                }
            }
        }
        .navigationTitle(title)
    }
}

/// A line of a screen, a composite so that its body is counted.
private struct NavigationDeepLine: View {
    let level: Int
    let line: Int

    var body: some View {
        HStack(spacing: 1) {
            Text(verbatim: "line \(line)")
            Spacer()
            Text(verbatim: "#\(level)").foregroundStyle(Color.gray)
        }
    }
}
