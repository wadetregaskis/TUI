//  🖥️ TUI — A Terminal UI framework for Swift
//  WindowedFocusStateSeekTests.swift
//
//  WINDOWED-FIX (4): a `@FocusState` binding set to a row a windowed column
//  has not built, in a grouped `Form` or a `GroupBox` past 256 rows in scroll
//  content, focuses the row and scrolls it into view, as the same container
//  drawn whole does and SwiftUI's grouped form does; an app's `LazyVStack`
//  leaves the focus where it was, as SwiftUI's does.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

@testable import TUI
import TUITesting

/// The row a test asks a `@FocusState` binding for.
@Observable
@MainActor
private final class BoundRow {
    var target: Int?
}

/// 400 buttons, each bound to `focus` by its index, in `shape`; the binding
/// set to `model.target` when that changes.
private struct BoundRowsView: View {
    let shape: WindowedFocusStateSeekTests.BoundShape
    let model: BoundRow
    @FocusState private var focus: Int?

    var body: some View {
        content.onChange(of: model.target) { _, new in focus = new }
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
        case .formFlanked:
            Form {
                Section("F") {
                    Text("first")
                    buttons
                    Text("last")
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
        case .lazyStack:
            ScrollView { LazyVStack(alignment: .leading, spacing: 0) { buttons } }
        }
    }

    private var buttons: some View {
        ForEach(0..<400, id: \.self) { button($0) }
    }

    private func button(_ index: Int) -> some View {
        Button("b\(index)") {}.focusID("b\(index)").focused($focus, equals: index)
    }
}

@MainActor
@Suite("Windowed focus state seek")
struct WindowedFocusStateSeekTests {
    enum BoundShape: String, CaseIterable, Sendable {
        case formLoop, formSections, formFlanked, groupBox, lazyStack
    }

    private static func boundApp(_ shape: BoundShape, model: BoundRow, whole: Bool) -> TestApp {
        let app = TestApp(width: 40, height: 12) {
            BoundRowsView(shape: shape, model: model).environment(\.drawsContainerRowsWhole, whole)
        }
        app.advance(by: .milliseconds(30))
        return app
    }

    /// Whether the button `id` names is on screen: its label followed by the
    /// button's trailing chrome, so `b3` is not found in `b30`.
    private static func shows(_ app: TestApp, _ id: String) -> Bool {
        app.screen.lines.contains { $0.contains("\(id) ") }
    }

    /// SwiftUI's grouped form, of 400 rows, focuses the row its `@FocusState`
    /// binding is set to and scrolls it into view (measured, the probe
    /// `Tools/SwiftUIProbes/Focus state on rows off screen`), as TUI's drawn
    /// whole does. Windowed, the row was never built, so nothing it bound
    /// registered, and the focus stayed where it was. A `GroupBox`, which
    /// SwiftUI draws whole, does as its rows drawn whole do. A lazy stack
    /// keeps the focus where it was, as SwiftUI's does (the same probe): its
    /// row is not made.
    @Test("A @FocusState binding set to a row far off screen focuses it and shows it", arguments: BoundShape.allCases)
    func boundRowFocused(shape: BoundShape) {
        for whole in [false, true] where !(shape == .lazyStack && whole) {
            let model = BoundRow()
            let app = Self.boundApp(shape, model: model, whole: whole)
            let before = app.focusedID
            model.target = 300
            app.advance(by: .milliseconds(30))
            _ = app.screen
            app.advance(by: .milliseconds(30))
            if shape == .lazyStack {
                #expect(app.focusedID == before, "\(shape): \(app.focusedID ?? "nil")")
                #expect(!Self.shows(app, "b300"), "\(shape)\n\(app.screen)")
            } else {
                #expect(app.focusedID == "b300", "\(shape) whole \(whole): \(app.focusedID ?? "nil")")
                #expect(Self.shows(app, "b300"), "\(shape) whole \(whole)\n\(app.screen)")
            }
        }
    }
}
