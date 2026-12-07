//  🖥️ TUI — A Terminal UI framework for Swift
//  WindowedDefaultFocusSeekTests.swift
//
//  DEFAULTFOCUS-FAR: a `.defaultFocus` naming a row a windowed column has not
//  built, in a grouped `Form` or a `GroupBox` past 256 rows in scroll content,
//  focuses the row and scrolls it into view, as the same container drawn
//  whole does, with no other control focused on the way; an app's
//  `LazyVStack` leaves the focus to the first control, as SwiftUI's lazy
//  stack does not make the row.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

@testable import TUI
@testable import TUIApp
import TUITesting

/// What a test reads back of the rows: each value the `@FocusState` took,
/// and how many times a row's label was drawn. Not observed, so writing it
/// asks for no frame.
@MainActor
private final class DefaultFocusLog {
    var values: [Int?] = []
    var labelsDrawn = 0
}

/// A row's label, which counts its drawings.
private struct CountedLabel: View {
    let index: Int
    let log: DefaultFocusLog

    var body: some View {
        log.labelsDrawn += 1
        return Text("b\(index)")
    }
}

/// 400 buttons, each bound to `focus` by its index, in `shape`, with
/// `.defaultFocus($focus, target)` on the container.
private struct DefaultRowsView: View {
    let shape: WindowedDefaultFocusSeekTests.Shape
    let target: Int
    let log: DefaultFocusLog
    @FocusState private var focus: Int?

    var body: some View {
        content
            .defaultFocus($focus, target)
            .onChange(of: focus) { _, new in log.values.append(new) }
    }

    @ViewBuilder private var content: some View {
        switch shape {
        case .formLoop:
            Form { buttons }.formStyle(.grouped)
        case .formSections:
            Form {
                ForEach(0..<40, id: \.self) { section in
                    Section("Section \(section)") {
                        ForEach((section * 10)..<(section * 10 + 10), id: \.self) { button($0) }
                    }
                }
            }
            .formStyle(.grouped)
        case .groupBox:
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("title")
                    GroupBox { buttons }
                    Text("footer")
                }
            }
        case .eagerStack:
            ScrollView { VStack(alignment: .leading, spacing: 0) { buttons } }
        case .lazyStack:
            ScrollView { LazyVStack(alignment: .leading, spacing: 0) { buttons } }
        }
    }

    private var buttons: some View {
        ForEach(0..<400, id: \.self) { button($0) }
    }

    private func button(_ index: Int) -> some View {
        Button { } label: { CountedLabel(index: index, log: log) }
            .focusID("b\(index)").focused($focus, equals: index)
    }
}

/// The rows as a whole app, for a test that draws its frames one at a time.
private struct DefaultRowsApp: App {
    let shape: WindowedDefaultFocusSeekTests.Shape
    let target: Int
    let log: DefaultFocusLog
    let whole: Bool

    init(shape: WindowedDefaultFocusSeekTests.Shape, target: Int, log: DefaultFocusLog, whole: Bool) {
        self.shape = shape
        self.target = target
        self.log = log
        self.whole = whole
    }

    init() { self.init(shape: .formLoop, target: 300, log: DefaultFocusLog(), whole: false) }

    var body: some Scene {
        WindowGroup {
            DefaultRowsView(shape: shape, target: target, log: log).environment(\.drawsContainerRowsWhole, whole)
        }
    }
}

/// Whether the sheet is up.
@Observable
@MainActor
private final class SheetModel {
    var showing = false
}

/// A page whose sheet is a long grouped form with a default far down it.
private struct SheetPage: View {
    let model: SheetModel
    let log: DefaultFocusLog

    var body: some View {
        @Bindable var model = model
        Button("Open") { model.showing = true }
            .focusID("open")
            .sheet(isPresented: $model.showing) {
                DefaultRowsView(shape: .formLoop, target: 300, log: log)
            }
    }
}

@MainActor
@Suite("Windowed default focus seek")
struct WindowedDefaultFocusSeekTests {
    enum Shape: String, CaseIterable, Sendable {
        case formLoop, formSections, groupBox, eagerStack, lazyStack

        /// Whether TUI windows this container's rows past 256, where SwiftUI
        /// draws them all.
        var isWindowed: Bool { self == .formLoop || self == .formSections || self == .groupBox }
    }

    /// Whether the button `id` names is on screen: its label followed by the
    /// button's trailing chrome, so `b3` is not found in `b30`.
    private static func shows(_ screen: TestScreen, _ id: String) -> Bool {
        screen.lines.contains { $0.contains("\(id) ") }
    }

    private static func shows(_ lines: [String], _ id: String) -> Bool {
        lines.contains { $0.stripped.contains("\(id) ") }
    }

    /// The grouped form drawn whole focuses the row its default names, and
    /// scrolls it into view; windowed, the row was never built, nothing it
    /// bound registered, and the first control took the focus. As SwiftUI's
    /// grouped form, `GroupBox` and eager stack land on the default's row off
    /// screen where its lazy stack, which has not made the row, does not
    /// (measured, `Tools/SwiftUIProbes/Default focus on rows off screen`).
    /// The focus goes straight to the row: the first control is never focused
    /// on the way.
    @Test("A default naming a row far off screen focuses it and shows it", arguments: Shape.allCases)
    func defaultRowFocused(shape: Shape) {
        for whole in [false, true] where !(whole && !shape.isWindowed) {
            let log = DefaultFocusLog()
            let app = TestApp(width: 40, height: 12) {
                DefaultRowsView(shape: shape, target: 300, log: log).environment(\.drawsContainerRowsWhole, whole)
            }
            app.advance(by: .milliseconds(30))
            _ = app.screen
            app.advance(by: .milliseconds(30))
            if shape == .lazyStack {
                #expect(app.focusedID == "b0", "\(shape): \(app.focusedID ?? "nil")")
                #expect(!Self.shows(app.screen, "b300"), "\(shape)\n\(app.screen)")
                #expect(log.values == [0], "\(shape): \(log.values)")
            } else {
                #expect(app.focusedID == "b300", "\(shape) whole \(whole): \(app.focusedID ?? "nil")")
                #expect(Self.shows(app.screen, "b300"), "\(shape) whole \(whole)\n\(app.screen)")
                #expect(log.values == [300], "\(shape) whole \(whole): \(log.values)")
            }
        }
    }

    /// The first frame written already has the focus on the default's row:
    /// no frame shows the first control focused before the default takes
    /// over, windowed or drawn whole.
    @Test("The first frame has the default's row focused, not the first control", arguments: [Shape.formLoop, .groupBox])
    func firstFrame(shape: Shape) {
        for whole in [false, true] {
            let log = DefaultFocusLog()
            let app = HeadlessApp(DefaultRowsApp(shape: shape, target: 300, log: log, whole: whole), width: 40, height: 12)
            app.frame(atNanos: 0)
            #expect(app.focusedID == "b300", "\(shape) whole \(whole): \(app.focusedID ?? "nil")")
            #expect(!log.values.contains(0), "\(shape) whole \(whole): \(log.values)")
            for frame in 1...3 { app.frame(atNanos: Int64(frame) * 16_666_667) }
            #expect(app.focusedID == "b300", "\(shape) whole \(whole): \(app.focusedID ?? "nil")")
            #expect(Self.shows(app.screen, "b300"), "\(shape) whole \(whole)\n\(app.screen.joined(separator: "\n"))")
            #expect(log.values == [300], "\(shape) whole \(whole): \(log.values)")
        }
    }

    /// A sheet that opens on a long grouped form with a default far down it
    /// focuses that row and shows it, as on a page.
    @Test("A sheet's default on a row far down its form focuses the row")
    func sheetDefault() {
        let model = SheetModel()
        let log = DefaultFocusLog()
        let app = TestApp(width: 50, height: 20) { SheetPage(model: model, log: log) }
        app.advance(by: .milliseconds(30))
        #expect(app.focusedID == "open")
        model.showing = true
        app.advance(by: .milliseconds(500))
        _ = app.screen
        app.advance(by: .milliseconds(30))
        #expect(app.focusedID == "b300", "\(app.focusedID ?? "nil")")
        #expect(Self.shows(app.screen, "b300"), "\(app.screen)")
        #expect(!log.values.contains(0), "\(log.values)")
    }

    /// A default naming a value no row binds walks the rows once, on the pass
    /// it is declared, and is spent, as a `@FocusState` value no control
    /// binds is forgotten: the first control takes the focus, and later
    /// frames draw only the rows on screen.
    @Test("A default naming no row is spent after one walk", arguments: [Shape.formLoop, .formSections, .groupBox])
    func missingRow(shape: Shape) {
        let log = DefaultFocusLog()
        let app = TestApp(width: 40, height: 12) {
            DefaultRowsView(shape: shape, target: 999, log: log)
        }
        app.advance(by: .milliseconds(30))
        #expect(app.focusedID == "b0", "\(shape): \(app.focusedID ?? "nil")")
        #expect(log.values == [0], "\(shape): \(log.values)")
        // Moving the focus redraws the rows on screen; a default left unspent
        // would walk all 400 again on each of these frames.
        log.labelsDrawn = 0
        for _ in 0..<4 { _ = app.press(.down) }
        _ = app.screen
        #expect(app.focusedID == "b4", "\(shape): \(app.focusedID ?? "nil")")
        #expect(log.labelsDrawn < 400, "\(shape): \(log.labelsDrawn) labels drawn over four frames")
    }
}
