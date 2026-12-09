//  🖥️ TUI — A Terminal UI framework for Swift
//  LazyTabSession.swift
//
//  `session/lazy-tab-*`: Tab between the two buttons of a `LazyVStack`, its
//  first row and its last, with 9,999 or 99,999 rows of text between them,
//  and three frames (`idle`) after each press: what Tab costs when it goes
//  on past a long run of rows with nothing to focus (`StackFocusReach.swift`),
//  and what the frames cost while the focus stays put. The frame a press
//  draws walks the run from the focused button to the other one. A stack
//  whose rows carry a data signature (a `ForEach` over a range) keeps the
//  answer, so its idle frames look no further than the reach; one whose rows
//  carry none (`-unsigned`, a `ForEach` over elements that cannot be
//  compared) walks the run again on the frame after each key, and on no
//  other. The session's closing note counts the rows the focus ring's walks
//  looked at on each kind of frame (`FocusManager.focusWalkRows`).
//
//  A session, not a scenario: a scenario is benched without a focus manager
//  (`Headless.makeContext`), so Tab there moves nothing.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUI
import TUICore

/// Which stack a ``LazyTabSession`` tabs through.
enum LazyTabStack: String, CaseIterable {
    case rows10k = "10k"
    case rows100k = "100k"
    case unsigned10k = "10k-unsigned"
    case unsigned100k = "100k-unsigned"

    /// How many rows the stack holds, its first and last a button.
    var rows: Int {
        switch self {
        case .rows10k, .unsigned10k: 10_001
        case .rows100k, .unsigned100k: 100_001
        }
    }

    /// Whether the rows carry a data signature.
    var signed: Bool { self == .rows10k || self == .rows100k }

    /// The line the registry describes it with.
    var summary: String {
        "Tab between the first and last of \(rows) rows of a lazy stack, text between them, "
            + (signed ? "the rows a range" : "the rows elements that cannot be compared")
    }
}

/// An element with an id and nothing to compare it by, so a `ForEach` of
/// them carries no data signature.
struct LazyTabItem: Identifiable {
    let id: Int
}

/// A button at the first and last of `rows`, text at the rest.
struct LazyTabRow: View {
    let index: Int
    let rows: Int

    var body: some View {
        if index == 0 || index == rows - 1 {
            Button { } label: { Text(verbatim: "button \(index)") }
        } else {
            Text(verbatim: "row \(index)")
        }
    }
}

/// A lazy stack of a ``LazyTabStack``'s rows in a scroll view.
struct LazyTabPage: View {
    let stack: LazyTabStack
    /// The `-unsigned` rows' elements, made once, as an app keeps its data.
    let items: [LazyTabItem]

    init(stack: LazyTabStack) {
        self.stack = stack
        items = stack.signed ? [] : (0..<stack.rows).map(LazyTabItem.init)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: "\(stack.rows) rows, Tab between the first and last").bold()
            // The choice outside the stack, so the stack's content is the
            // `ForEach` alone either way.
            if stack.signed {
                scroller(ForEach(0..<stack.rows, id: \.self) { LazyTabRow(index: $0, rows: stack.rows) })
            } else {
                scroller(ForEach(items) { LazyTabRow(index: $0.id, rows: stack.rows) })
            }
        }
    }

    private func scroller(_ rows: some View) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) { rows }
        }
    }
}

/// Tab, then three frames, over and over.
@MainActor
final class LazyTabSession: StressSession {
    private let stack: LazyTabStack
    let page: LazyTabPage
    /// The app the page draws in, asked how many rows the focus ring's walks
    /// have looked at.
    private weak var app: HeadlessApp?
    /// The last step's action and the rows looked at before its frame.
    private var last: (action: String, rows: Int)?
    /// The rows each frame looked at, by the action before it.
    private var looked: [String: [Int]] = [:]

    init(_ stack: LazyTabStack) {
        self.stack = stack
        page = LazyTabPage(stack: stack)
    }

    func makeApp(width: Int, height: Int) -> HeadlessApp? {
        let app = HeadlessApp(SessionHost(page: page), width: width, height: height, host: .process)
        self.app = app
        return app
    }

    func step(_ index: Int) -> SessionStep {
        let rows = app?.focusWalkRows ?? 0
        if let last { looked[last.action, default: []].append(rows - last.rows) }
        let step =
            index.isMultiple(of: 4)
            ? SessionStep(action: "tab", keys: [KeyEvent(key: .tab)]) : SessionStep(action: "idle")
        last = (step.action, rows)
        return step
    }

    /// The rows the focus ring's walks looked at in a frame after a press and
    /// after none: mean and most.
    func finish() -> String? {
        let lines = ["tab", "idle"].compactMap { action -> String? in
            guard let rows = looked[action], !rows.isEmpty else { return nil }
            let total: Int = rows.reduce(0, +)
            let most: Int = rows.max() ?? 0
            return "\(action) mean \(total / rows.count), max \(most)"
        }
        return lines.isEmpty ? nil : "rows looked at a frame: " + lines.joined(separator: "; ")
    }

    static func descriptor(_ stack: LazyTabStack) -> SessionDescriptor {
        SessionDescriptor(
            id: "lazy-tab-\(stack.rawValue)",
            summary: stack.summary,
            exercises:
                "the focus ring's continuation in an app's lazy stack past a long run of rows with nothing to "
                + "focus: walked once a press, and kept or walked again on the frames after",
            make: { _, width, height, cold in DrivenSession(LazyTabSession(stack), width: width, height: height, cold: cold) },
            size: (80, 24))
    }
}
