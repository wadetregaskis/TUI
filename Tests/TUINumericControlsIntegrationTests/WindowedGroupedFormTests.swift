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

import TUIForms
import TUINumericControls
import TUITesting

/// Counts row bodies built.
@MainActor private final class FormBuilds {
    var count = 0
}

/// The height, or the width, a form came out at.
@MainActor private final class FormHeight {
    var value: Int?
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

/// `shape.rows` labelled rows, the form's content a loop of them, no section
/// among them (`shape.sections` is 0).
private struct LabelledRowsForm: View {
    let shape: FormShape
    let builds: FormBuilds

    var body: some View {
        Form {
            ForEach(0..<shape.rows, id: \.self) { row in
                builds.count += 1
                return LabeledContent("k\(row)", value: row == shape.rows - 3 ? String(repeating: "w", count: 24) : "v")
            }
        }
        .formStyle(.grouped)
    }
}

/// One section of a row, `shape.rows` labelled rows and a row: a loop among
/// other views in the section's content (`shape.sections` is -1).
private struct FlankedLoopForm: View {
    let shape: FormShape
    let builds: FormBuilds

    var body: some View {
        Form {
            Section("Flanked") {
                LabeledContent("first", value: "above the loop")
                ForEach(0..<shape.rows, id: \.self) { row in
                    builds.count += 1
                    return LabeledContent("k\(row)", value: row == shape.rows - 3 ? String(repeating: "w", count: 24) : "v")
                }
                LabeledContent("last", value: "below it")
            }
        }
        .formStyle(.grouped)
    }
}

/// A short section of a control above a section of `shape.rows` labelled
/// rows (`shape.sections` is -2): the long section is not the form's first.
private struct ControlsAboveRowsForm: View {
    let shape: FormShape
    let builds: FormBuilds

    var body: some View {
        Form {
            Section("Values") {
                Stepper("Amount", value: .constant(3), in: 0...10)
            }
            Section("Rows") {
                ForEach(0..<shape.rows, id: \.self) { row in
                    builds.count += 1
                    return LabeledContent("k\(row)", value: row == shape.rows - 3 ? String(repeating: "w", count: 24) : "v")
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// The form of `shape`: sections of rows; at no sections, a loop of rows;
/// at -1, one section of a loop between two rows; at -2, a short section
/// of a control above a long one.
@MainActor @ViewBuilder
private func shapedForm(_ shape: FormShape, builds: FormBuilds) -> some View {
    if shape.sections == 0 {
        LabelledRowsForm(shape: shape, builds: builds)
    } else if shape.sections == -1 {
        FlankedLoopForm(shape: shape, builds: builds)
    } else if shape.sections < 0 {
        ControlsAboveRowsForm(shape: shape, builds: builds)
    } else {
        LabelledForm(shape: shape, builds: builds)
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
                        shapedForm(shape, builds: builds)
                        Text("footer")
                    }
                }
                .environment(\.drawsContainerRowsWhole, whole)
            } else {
                shapedForm(shape, builds: builds)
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
        arguments: [true, false], [30, 1, 0, -1])
    func drawsWhatTheWholeFormDraws(pulled: Bool, sections: Int) {
        // Thirty sections of twelve rows, one of 400, 400 rows in no section,
        // or one section of 400 between two rows. (Not the long section below
        // a short one of a control: that control holds the focus and takes
        // End, and the reveal that follows shows its section's header in the
        // windowed form and only its row in the form drawn whole, a known
        // difference of the windowed form's sections, pulled or not.)
        let rows = sections == 30 ? 12 : 400
        let lazy = Self.app(FormShape(sections: sections, rows: rows), pulled: pulled)
        let whole = Self.app(FormShape(sections: sections, rows: rows), pulled: pulled, whole: true)
        func check(_ step: String) {
            #expect(Self.content(lazy) == Self.content(whole), "\(step):\n\(lazy.screen)\n---\n\(whole.screen)")
        }
        check("top")
        for page in 1..<4 {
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

    /// The rows composed or served from a memo (`RowWork`), and the rows
    /// built, on each of five wheel steps, in a form of `sections` sections
    /// (one, or none: a loop of rows) of `rows`.
    private static func workPerStep(sections: Int, rows: Int, pulled: Bool) -> (drawn: [Int], built: [Int]) {
        let builds = FormBuilds()
        let app = app(FormShape(sections: sections, rows: rows), builds: builds, pulled: pulled)
        _ = app.screen
        var drawn: [Int] = []
        var built: [Int] = []
        for _ in 0..<5 {
            builds.count = 0
            let before = app.headless.renderCache.rowWork
            app.scroll(.down, by: 4, at: CellPoint(x: 5, y: 5))
            let after = app.headless.renderCache.rowWork
            drawn.append(after.rendered - before.rendered + after.served - before.served)
            built.append(builds.count)
        }
        return (drawn, built)
    }

    /// A section on screen draws only its rows on screen: its rows' stack is
    /// pulled through its box (FORM-WINDOW-2). Before, it was handed no
    /// request there and drew down to the space it had, every row of the
    /// section each step: as its own scroll view every row built on the
    /// first step and served from its memo on each after it, in a page's
    /// every row built each step.
    ///
    /// So does a form whose content is a loop of rows in no section, and a
    /// section whose loop stands between other rows, each read whole before,
    /// every row three times a step; and a long section below a short one,
    /// whose rows were all drawn on screen while the form's first section
    /// alone was asked whether it held a pulled view.
    @Test(
        "A form of one long section, a loop of rows, or a loop among rows draws the same few rows a wheel step",
        arguments: [true, false], [1, 0, -1, -2])
    func longLoopDrawsOnlyItsRowsOnScreen(pulled: Bool, sections: Int) {
        let tenThousand = Self.workPerStep(sections: sections, rows: 10_000, pulled: pulled)
        let twoThousand = Self.workPerStep(sections: sections, rows: 2_000, pulled: pulled)
        #expect(tenThousand.drawn.allSatisfy { $0 < 150 }, "\(tenThousand)")
        #expect(tenThousand.built.allSatisfy { $0 < 60 }, "\(tenThousand)")
        #expect(tenThousand.drawn == twoThousand.drawn, "\(twoThousand) \(tenThousand)")
        // In a page's scroll view the lazy stack samples a little more of a
        // longer loop to price the rows it has not built.
        if !pulled { #expect(tenThousand.built == twoThousand.built, "\(twoThousand) \(tenThousand)") }
    }

    /// The first frame reads every row once at each width the form is laid
    /// out at, for its label column and box width; a wheel step builds the
    /// rows of the sections it shows, however many rows the form has. Drawn
    /// whole, every row was built several times a frame.
    @Test("At 2,000 and 10,000 rows, a wheel step builds the same few rows", arguments: [true, false])
    func builtRowsIndependentOfRowCount(pulled: Bool) {
        let tenThousand = Self.builtPerStep(sections: 500, pulled: pulled)
        let twoThousand = Self.builtPerStep(sections: 100, pulled: pulled)
        // The rows of the sections on screen (`_FormSectionLoop.groupedRowsView`): as its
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

    /// Under `.fixedSize`, outside a scroll view, a grouped form is a scroll
    /// view of its own at its ideal height, and the column around it pulls
    /// nothing through it (HUNT-FIXEDSIZE). It was handed a request all the
    /// same, the lazy stack in it filed as pulled, which the scroll view never
    /// passed on: so it was drawn on the canvas a pulled row is drawn on,
    /// taller than the form, and took a line more than it measured (300 rows
    /// came out 600 lines, drawn whole 599).
    @Test("Under .fixedSize a long form comes out at the height of the form drawn whole", arguments: [0, -1, 1])
    func fixedSizeFormIsTheWholeFormsHeight(sections: Int) {
        func height(whole: Bool) -> Int? {
            let height = FormHeight()
            let app = TestApp(width: 40, height: 12) {
                AnyView(
                    VStack {
                        Text("title")
                        AnyView(shapedForm(FormShape(sections: sections, rows: 300), builds: FormBuilds()))
                            .onGeometryChange(for: Int.self, of: { $0.size.height }, action: { height.value = $0 })
                    }
                    .fixedSize(horizontal: false, vertical: true)
                )
                .environment(\.drawsContainerRowsWhole, whole)
            }
            _ = app.screen
            return height.value
        }
        let whole = height(whole: true)
        #expect(whole.map { $0 > 300 } == true, "\(String(describing: whole))")
        #expect(height(whole: false) == whole)
    }

    /// Under `.fixedSize()` or a horizontal `.fixedSize`, a long form is as
    /// wide as the form drawn whole, its widest row far down it (FS-WIDTH). A
    /// form whose content is a loop of rows in no section was as wide as the
    /// lazy stack's sample of its rows, 5 cells where the form drawn whole is
    /// 30: its rows were not framed to the width the form reads from every
    /// row, as a section's are. (Two sections of 300, the wide row in the
    /// first, a loop among rows, and a long section below a short one.)
    @Test(
        "Under .fixedSize a long form comes out at the width of the form drawn whole",
        arguments: [true, false], [0, -1, 2, -2])
    func fixedSizeFormIsTheWholeFormsWidth(bothAxes: Bool, sections: Int) {
        func drawn(whole: Bool) -> (width: Int?, screen: [String]) {
            let width = FormHeight()
            let app = TestApp(width: 40, height: 12) {
                AnyView(
                    AnyView(shapedForm(FormShape(sections: sections, rows: 300), builds: FormBuilds()))
                        .fixedSize(horizontal: true, vertical: bothAxes)
                        .onGeometryChange(for: Int.self, of: { $0.size.width }, action: { width.value = $0 })
                )
                .environment(\.drawsContainerRowsWhole, whole)
            }
            let screen = Self.content(app)
            return (width.value, screen)
        }
        let whole = drawn(whole: true)
        let lazy = drawn(whole: false)
        #expect(whole.width.map { $0 > 24 } == true, "\(String(describing: whole.width))")
        #expect(lazy.width == whole.width)
        #expect(lazy.screen == whole.screen, "\(lazy.screen.joined(separator: "\n"))\n---\n\(whole.screen.joined(separator: "\n"))")
    }

    /// A form of `sections` sections of `rows` buttons, each its own Tab stop.
    private static func buttonsApp(sections: Int, rows: Int = 10, whole: Bool = false) -> TestApp {
        let app = TestApp(width: 40, height: 12) {
            Form {
                ForEach(0..<sections, id: \.self) { section in
                    Section("Section \(section)") {
                        ForEach(0..<rows, id: \.self) { row in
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

    /// Thirty sections of ten, or one section of 300, whose rows on screen
    /// alone are drawn (FORM-WINDOW-2).
    @Test(
        "Tab walks every row in order, into sections never drawn, each scrolled into view; Shift-Tab walks back",
        arguments: [30, 1])
    func tabWalksEveryRow(sections: Int) {
        let rows = sections == 1 ? 300 : 10
        let lazy = Self.buttonsApp(sections: sections, rows: rows)
        let whole = Self.buttonsApp(sections: sections, rows: rows, whole: true)
        for step in 0..<45 {
            lazy.press(.tab)
            whole.press(.tab)
            #expect(lazy.focusedID == whole.focusedID, "tab \(step)")
            if let id = lazy.focusedID {
                #expect(lazy.screen.contains(id), "tab \(step): \(id) not on screen:\n\(lazy.screen)")
            }
        }
        #expect(lazy.focusedID == (sections == 1 ? "b0-45" : "b4-5"), "\(String(describing: lazy.focusedID))")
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
