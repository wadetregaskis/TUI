//  🖥️ TUI — A Terminal UI framework for Swift
//  WindowedGroupedFormTests.swift
//
//  GROUPED-FORM: a grouped `Form` in scroll content — its own scroll view or
//  a page's — whose sections' loops pass the lazy stack's threshold builds
//  only the sections on screen, its label column and box width
//  read once from every row and kept while the data is the same. It draws
//  what the same form drawn whole draws, Tab walks every row of it, and a
//  row's state outlives its scrolling away.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

@testable import TUI
import TUITesting

/// Counts row bodies built.
@MainActor private final class FormBuilds {
    var count = 0
}

/// A form's shape, changed by a test.
@Observable
@MainActor
private final class FormShape {
    var sections: Int
    var rows: Int

    init(sections: Int, rows: Int) {
        self.sections = sections
        self.rows = rows
    }
}

/// A grouped form of `shape.sections` sections of `shape.rows` labelled rows
/// each, one row far down the form wider than the others.
private struct LabelledForm: View {
    let shape: FormShape
    let builds: FormBuilds

    var body: some View {
        Form {
            ForEach(0..<shape.sections, id: \.self) { section in
                Section("Section \(section)") {
                    ForEach(0..<shape.rows, id: \.self) { row in
                        builds.count += 1
                        return LabeledContent("k\(section)-\(row)", value: Self.value(section, row, shape))
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private static func value(_ section: Int, _ row: Int, _ shape: FormShape) -> String {
        section == shape.sections - 2 && row == 1 ? String(repeating: "w", count: 24) : "v\(row)"
    }
}

/// A row of the app's own with state of its own, read through its body by
/// the form.
private struct CounterRow: View {
    let id: String
    @State private var taps = 0

    var body: some View {
        Button("\(id) taps \(taps)") { taps += 1 }.focusID(id)
    }
}

@MainActor
@Suite("GROUPED-FORM: a long grouped Form builds only the rows on screen")
struct WindowedGroupedFormTests {
    /// The form under a title and over a footer in a scroll view (`pulled`),
    /// or the form alone, its own scroll view; drawn `whole`, every row
    /// built each frame, as before.
    private static func app(
        _ shape: FormShape, builds: FormBuilds = FormBuilds(), pulled: Bool, whole: Bool = false
    ) -> TestApp {
        TestApp(width: 40, height: 12) {
            if pulled {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("title")
                        LabelledForm(shape: shape, builds: builds)
                        Text("footer")
                    }
                }
                .environment(\.drawsContainerRowsWhole, whole)
            } else {
                LabelledForm(shape: shape, builds: builds)
                    .environment(\.drawsContainerRowsWhole, whole)
            }
        }
    }

    /// The screen but its scrollbar's column: the thumb reads the windowed
    /// form's estimated height, the whole one's exact one.
    private static func content(_ app: TestApp) -> [String] {
        app.screen.lines.map { String(($0 + String(repeating: " ", count: 40)).prefix(39)) }
    }

    @Test(
        "A windowed grouped form draws what the form drawn whole draws, at the top, paged, wheeled and at the end",
        arguments: [true, false])
    func drawsWhatTheWholeFormDraws(pulled: Bool) {
        let lazy = Self.app(FormShape(sections: 30, rows: 12), pulled: pulled)
        let whole = Self.app(FormShape(sections: 30, rows: 12), pulled: pulled, whole: true)
        func check(_ step: String) {
            #expect(Self.content(lazy) == Self.content(whole), "\(step):\n\(lazy.screen)\n---\n\(whole.screen)")
        }
        check("top")
        // Page Down with nothing focused stops moving a form that is its own
        // scroll view after a page (drawn whole) or two (windowed), which is
        // no question of this test's: paged only in a page's scroll view.
        for page in 1..<(pulled ? 4 : 1) {
            _ = lazy.press(.pageDown)
            _ = whole.press(.pageDown)
            check("page \(page)")
        }
        for tick in 1...4 {
            lazy.scroll(.down, by: 2, at: CellPoint(x: 5, y: 5))
            whole.scroll(.down, by: 2, at: CellPoint(x: 5, y: 5))
            check("wheel \(tick)")
        }
        _ = lazy.press(.end)
        _ = whole.press(.end)
        check("end")
        lazy.scroll(.up, by: 7, at: CellPoint(x: 5, y: 5))
        whole.scroll(.up, by: 7, at: CellPoint(x: 5, y: 5))
        check("wheeled up from the end")
        _ = lazy.press(.home)
        _ = whole.press(.home)
        check("home")
    }

    /// The rows built on the first frame and on each of five wheel steps.
    private static func builtPerStep(sections: Int, pulled: Bool) -> [Int] {
        let builds = FormBuilds()
        let app = app(FormShape(sections: sections, rows: 20), builds: builds, pulled: pulled)
        _ = app.screen
        var counts = [builds.count]
        for _ in 0..<5 {
            builds.count = 0
            app.scroll(.down, by: 4, at: CellPoint(x: 5, y: 5))
            counts.append(builds.count)
        }
        return counts
    }

    /// The first frame reads every row once at each width the form is laid
    /// out at, for its label column and box width; a wheel step builds the
    /// rows of the sections it shows, however many rows the form has. Drawn
    /// whole, every row was built several times a frame.
    @Test("At 2,000 and 10,000 rows, a wheel step builds the same few rows", arguments: [true, false])
    func builtRowsIndependentOfRowCount(pulled: Bool) {
        let tenThousand = Self.builtPerStep(sections: 500, pulled: pulled)
        let twoThousand = Self.builtPerStep(sections: 100, pulled: pulled)
        // The rows of the sections on screen (`groupedLoopRowsView`): as its
        // own scroll view the same however many rows the form has; in a
        // page's, as few, the sections' stacks sampling a little more past
        // 256 sections.
        let bound = pulled ? 60 : 200
        #expect(tenThousand.dropFirst().allSatisfy { $0 < bound }, "\(tenThousand)")
        #expect(twoThousand.dropFirst().allSatisfy { $0 < bound }, "\(twoThousand)")
        if !pulled { #expect(tenThousand.dropFirst() == twoThousand.dropFirst(), "\(twoThousand) \(tenThousand)") }
        #expect(tenThousand[0] < 3 * 10_000, "\(tenThousand)")
    }

    /// The kept widths are the data's: a change of a loop's data draws as the
    /// changed form drawn whole does, its widest row read again.
    @Test("A change of a loop's data reads the box width again")
    func changedDataReadsTheWidthsAgain() {
        let shape = FormShape(sections: 30, rows: 12)
        let lazy = Self.app(shape, pulled: true)
        let whole = Self.app(shape, pulled: true, whole: true)
        #expect(Self.content(lazy) == Self.content(whole), "\(lazy.screen)\n---\n\(whole.screen)")
        // Past the threshold still, the wide row gone with the section that
        // held it.
        shape.sections = 25
        #expect(Self.content(lazy) == Self.content(whole), "\(lazy.screen)\n---\n\(whole.screen)")
        shape.rows = 11
        #expect(Self.content(lazy) == Self.content(whole), "\(lazy.screen)\n---\n\(whole.screen)")
    }

    /// Asked its ideal width, a form's boxes hug its widest row, which only
    /// every row read can say: the windowed form keeps it from its first read.
    @Test("A form asked its ideal width frames every box to the widest row, far down the form")
    func idealWidthIsEveryRowsWidest() {
        func app(whole: Bool) -> TestApp {
            TestApp(width: 40, height: 12) {
                ScrollView {
                    Form {
                        ForEach(0..<30, id: \.self) { section in
                            Section("S\(section)") {
                                ForEach(0..<12, id: \.self) { row in
                                    LabeledContent("k\(row)", value: section == 27 && row == 5 ? "a wider value" : "v")
                                }
                            }
                        }
                    }
                    .formStyle(.grouped)
                    .fixedSize(horizontal: true, vertical: false)
                }
                .environment(\.drawsContainerRowsWhole, whole)
            }
        }
        let lazy = app(whole: false)
        let whole = app(whole: true)
        #expect(Self.content(lazy) == Self.content(whole), "top:\n\(lazy.screen)\n---\n\(whole.screen)")
        #expect(lazy.screen.lines.contains { $0.hasPrefix("╭") && $0.count > 20 }, "\(lazy.screen)")
        _ = lazy.press(.end)
        _ = whole.press(.end)
        #expect(Self.content(lazy) == Self.content(whole), "end:\n\(lazy.screen)\n---\n\(whole.screen)")
    }

    /// A form of `sections` sections of ten buttons, each its own Tab stop.
    private static func buttonsApp(sections: Int, whole: Bool = false) -> TestApp {
        let app = TestApp(width: 40, height: 12) {
            Form {
                ForEach(0..<sections, id: \.self) { section in
                    Section("Section \(section)") {
                        ForEach(0..<10, id: \.self) { row in
                            Button("b\(section)-\(row)") {}.focusID("b\(section)-\(row)")
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .environment(\.drawsContainerRowsWhole, whole)
        }
        app.advance(by: .milliseconds(20))
        return app
    }

    @Test("Tab walks every row in order, into sections never drawn, each scrolled into view; Shift-Tab walks back")
    func tabWalksEveryRow() {
        let lazy = Self.buttonsApp(sections: 30)
        let whole = Self.buttonsApp(sections: 30, whole: true)
        for step in 0..<45 {
            lazy.press(.tab)
            whole.press(.tab)
            #expect(lazy.focusedID == whole.focusedID, "tab \(step)")
            if let id = lazy.focusedID {
                #expect(lazy.screen.contains(id), "tab \(step): \(id) not on screen:\n\(lazy.screen)")
            }
        }
        #expect(lazy.focusedID?.hasPrefix("b4-") == true, "\(String(describing: lazy.focusedID))")
        for step in 0..<20 {
            lazy.press(.tab, modifiers: .shift)
            whole.press(.tab, modifiers: .shift)
            #expect(lazy.focusedID == whole.focusedID, "shift-tab \(step)")
            if let id = lazy.focusedID {
                #expect(lazy.screen.contains(id), "shift-tab \(step): \(id) not on screen:\n\(lazy.screen)")
            }
        }
    }

    @Test("A row's state outlives its scrolling out of the form and back")
    func rowStateKept() {
        let app = TestApp(width: 40, height: 12) {
            Form {
                ForEach(0..<30, id: \.self) { section in
                    Section("Section \(section)") {
                        ForEach(0..<10, id: \.self) { row in
                            CounterRow(id: "c\(section)-\(row)")
                        }
                    }
                }
            }
            .formStyle(.grouped)
        }
        app.advance(by: .milliseconds(20))
        app.press(.tab)
        let first = app.focusedID ?? ""
        app.press(.space)
        app.press(.space)
        #expect(app.screen.contains("\(first) taps 2"), "\(app.screen)")
        // The focus moved on: a focused row is drawn off the band, so the
        // tapped row must not hold it while it is scrolled away.
        app.press(.tab)
        #expect(app.focusedID != first)
        for _ in 0..<20 { app.scroll(.down, by: 10, at: CellPoint(x: 5, y: 5)) }
        #expect(!app.screen.contains("\(first) taps"), "\(app.screen)")
        for _ in 0..<20 { app.scroll(.up, by: 10, at: CellPoint(x: 5, y: 5)) }
        #expect(app.screen.contains("\(first) taps 2"), "\(app.screen)")
    }
}
