//  🖥️ TUI — A Terminal UI framework for Swift
//  LazyFocusSession.swift
//
//  `session/lazy-focus-*`: a `@FocusState` written on every other step to a
//  row of a `LazyVStack` of 100,001 buttons that the stack has not built, and
//  back to the first on the steps between: what looking for the row the value
//  binds costs a lazy stack (`StackBoundFocusSeek.swift`). A row found by its
//  data id at 300, 10,000 and 100,000 rows down; and a value no row has, in
//  100,001 rows and in 10,001, a new one each time, so every write walks a
//  pass's budget of rows (the same value written again would walk once). A
//  session, not a scenario: a scenario is benched without a focus manager
//  (`Headless.makeContext`), so a `@FocusState` write there moves nothing and
//  seeks nothing.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import TUI

/// Which row a ``LazyFocusSession`` writes the focus to.
enum LazyFocusTarget: String, CaseIterable {
    case row300 = "300"
    case row10k = "10k"
    case row100k = "100k"
    case absent
    case absent10k = "absent-10k"

    /// The value the `write`th write writes: a row's index, its data id, or
    /// one no row has, a new one each time.
    func row(write: Int) -> Int {
        switch self {
        case .row300: 300
        case .row10k: 10_000
        case .row100k: 100_000
        case .absent, .absent10k: -1 - write
        }
    }

    /// How many rows the stack holds.
    var rows: Int { self == .absent10k ? 10_001 : 100_001 }
}

/// The row the session writes the focus to, observed by the page.
@Observable
@MainActor
final class LazyFocusModel {
    var row = 0
}

/// A lazy stack of `rows` buttons in a scroll view, each bound to a
/// `@FocusState` by its index, the binding set to `model.row` when it moves.
struct LazyFocusPage: View {
    let rows: Int
    let model: LazyFocusModel
    @FocusState private var focus: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: "\(rows) rows, focus written to \(model.row)").bold()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(0..<rows, id: \.self) { index in
                        Button { } label: { Text(verbatim: "row \(index)") }.focused($focus, equals: index)
                    }
                }
            }
        }
        .onChange(of: model.row) { _, row in focus = row }
    }
}

/// The focus written to the target row on even steps and to the first row on
/// odd ones, so every step writes.
@MainActor
final class LazyFocusSession: StressSession {
    private let target: LazyFocusTarget
    private let model = LazyFocusModel()

    init(_ target: LazyFocusTarget) { self.target = target }

    var page: LazyFocusPage { LazyFocusPage(rows: target.rows, model: model) }

    func step(_ index: Int) -> SessionStep {
        let writes = index.isMultiple(of: 2)
        model.row = writes ? target.row(write: index / 2) : 0
        return SessionStep(action: writes ? "write" : "back")
    }

    static func descriptor(_ target: LazyFocusTarget) -> SessionDescriptor {
        SessionDescriptor(
            id: "lazy-focus-\(target.rawValue)",
            summary: target.row(write: 0) < 0
                ? "a @FocusState written every other step to a new value no row of a \(target.rows)-row lazy stack binds"
                : "a @FocusState written every other step to row \(target.row(write: 0)) of a 100,001-row lazy stack",
            exercises:
                "the bound focus seek of an app's lazy stack: the row a ForEach id names built alone, and the "
                + "budgeted walk for a value no row binds",
            make: { _, width, height, cold in
                DrivenSession(LazyFocusSession(target), width: width, height: height, cold: cold)
            },
            size: (80, 24))
    }
}
