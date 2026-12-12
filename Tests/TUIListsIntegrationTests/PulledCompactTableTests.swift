//  🖥️ TUI — A Terminal UI framework for Swift
//  PulledCompactTableTests.swift
//
//  A compact table (COMPACT-TABLE-1) in a scroll view keeps SCROLL-FIT's pull:
//  it keeps the columns that fit and draws only the rows on screen, whatever
//  its row count, as a regular one does (`PulledTableTests`,
//  `PulledMultiLineTableTests`). Its columns too many for the width, it was
//  drawn whole, every row built each frame.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUITables
import TUITesting
import TUITestSupport

/// Counts cells built.
@MainActor private final class Builds {
    var count = 0
}

private struct Process: Identifiable {
    let id: Int
}

/// A title and a table of four columns in a scroll view, in the size classes
/// a 50-column terminal gives: compact across. The Name column's cells are
/// counted. Beside a name of 20 cells, Kind fits and Size does not; at their
/// minimums, the four do not.
private struct ProcessPage: View {
    let processes: [Process]
    let builds: Builds
    let lineLimit: Int

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("title")
                Table(processes) {
                    TableColumn("Name") { (process: Process) in
                        builds.count += 1
                        return Text(verbatim: "process number \(process.id)")
                    }
                    .lineLimit(lineLimit)
                    TableColumn("Kind") { (_: Process) in Text("daemon") }.width(12)
                    TableColumn("Size") { (_: Process) in Text("12 MB") }.width(10)
                    TableColumn("Date") { (_: Process) in Text("2026-12-09") }.width(20)
                }
            }
        }
    }
}

@MainActor
@Suite("A compact table in a scroll view keeps its columns that fit, and draws only the rows on screen")
struct PulledCompactTableTests {
    private static func app(_ rows: Int, builds: Builds, lineLimit: Int) -> TestApp {
        TestApp(width: 50, height: 14) {
            ProcessPage(processes: (0..<rows).map(Process.init), builds: builds, lineLimit: lineLimit)
        }
    }

    /// The Name cells built on the first frame and on each of three wheel
    /// steps, and the screen after them.
    private static func builtPerStep(rows: Int, lineLimit: Int) -> (counts: [Int], screen: String) {
        let builds = Builds()
        let app = app(rows, builds: builds, lineLimit: lineLimit)
        _ = app.screen
        var counts = [builds.count]
        for _ in 0..<3 {
            builds.count = 0
            app.scroll(.down, by: 3, at: CellPoint(x: 5, y: 5))
            counts.append(builds.count)
        }
        return (counts, "\(app.screen)")
    }

    @Test(
        "Of 3,000 rows, about a screen's are built a frame, as of 300, under the columns that fit",
        arguments: [1, 2])
    func buildsAboutAScreenOfRows(lineLimit: Int) {
        let large = Self.builtPerStep(rows: 3_000, lineLimit: lineLimit)
        #expect(large.counts.allSatisfy { $0 < 100 }, "\(large.counts)")
        #expect(large.counts == Self.builtPerStep(rows: 300, lineLimit: lineLimit).counts)
        #expect(large.screen.contains("Name") && large.screen.contains("Kind"), "\(large.screen)")
        #expect(!large.screen.contains("Size") && !large.screen.contains("Date"), "\(large.screen)")
    }
}
