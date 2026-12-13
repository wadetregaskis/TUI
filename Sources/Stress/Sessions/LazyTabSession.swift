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
//  `lazy-tab-scroll-100k` and `lazy-tab-scroll-100k-unsigned` go Tab from the
//  first button to the last and Shift-Tab back, so every press walks the run,
//  and turn the wheel a screen away from where the focus landed and back
//  after each, in place of two of the frames with nothing: what the rows
//  around where a walk stopped cost when they come into view. The closing
//  note counts the rows each kind of frame built and the rows the cache
//  served it.
//
//  `lazy-tab-buttons-10k` is 10,001 buttons, Tab a row a press, eight down
//  and eight back with Shift-Tab: what the focused row's neighbours, its
//  next stops either way, cost on the frames the focus stays put.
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
    case scroll100k = "scroll-100k"
    case scrollUnsigned100k = "scroll-100k-unsigned"
    case buttons10k = "buttons-10k"

    /// How many rows the stack holds, its first and last a button.
    var rows: Int {
        switch self {
        case .rows10k, .unsigned10k, .buttons10k: 10_001
        case .rows100k, .unsigned100k, .scroll100k, .scrollUnsigned100k: 100_001
        }
    }

    /// Whether the rows carry a data signature.
    var signed: Bool { self == .rows10k || self == .rows100k || self == .scroll100k || self == .buttons10k }

    /// Whether every row is a button, so Tab goes a row a press, eight down
    /// and eight back, and the focused row's neighbours are the next stops
    /// either way.
    var allButtons: Bool { self == .buttons10k }

    /// Whether Shift-Tab goes back from the last button, rather than Tab on
    /// out of the stack, and the wheel turns a screen away from where the
    /// focus landed and back after each press.
    var scrolls: Bool { self == .scroll100k || self == .scrollUnsigned100k }

    /// The line the registry describes it with.
    var summary: String {
        if allButtons { return "Tab down eight of a lazy stack of \(rows) buttons and Shift-Tab back, a row a press" }
        return "Tab between the first and last of \(rows) rows of a lazy stack, text between them, "
            + (signed ? "the rows a range" : "the rows elements that cannot be compared")
            + (scrolls ? ", Shift-Tab back from the last, and a screen away from where it lands and back" : "")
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
    /// Whether every row is a button, not only the first and last.
    var allButtons = false

    var body: some View {
        if allButtons || index == 0 || index == rows - 1 {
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
                scroller(ForEach(0..<stack.rows, id: \.self) { LazyTabRow(index: $0, rows: stack.rows, allButtons: stack.allButtons) })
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
    /// The rows each frame built and the rows the cache served, by the action
    /// before it, and the counts before the last step's frame.
    private var rowWork: [String: (built: Int, served: Int)] = [:]
    private var rowWorkBefore = RenderCache.RowWork()
    /// Whether the focus is at the stack's last row, seen before a step:
    /// the wheel turns up from there, and down from its first.
    private var atLastRow = false
    /// Whether the last turn away from where the focus landed was up: the
    /// turn back goes the other way, wherever the turn away left the screen.
    private var awayUp = false

    init(_ stack: LazyTabStack) {
        self.stack = stack
        page = LazyTabPage(stack: stack)
    }

    func makeApp(width: Int, height: Int) -> HeadlessApp? {
        let app = HeadlessApp(SessionHost(page: page), width: width, height: height, host: .process)
        self.app = app
        return app
    }

    var looksBeforeEachStep: Bool { stack.scrolls }

    func look(at screen: [String]) {
        atLastRow = screen.contains { $0.contains("button \(stack.rows - 1)") }
    }

    func step(_ index: Int) -> SessionStep {
        let rows = app?.focusWalkRows ?? 0
        let work = app?.renderCache.rowWork ?? RenderCache.RowWork()
        if let last {
            looked[last.action, default: []].append(rows - last.rows)
            let built = work.rendered - rowWorkBefore.rendered
            let served = work.served - rowWorkBefore.served
            rowWork[last.action, default: (0, 0)].built += built
            rowWork[last.action, default: (0, 0)].served += served
        }
        rowWorkBefore = work
        let step: SessionStep
        switch (index % 4, stack.scrolls) {
        case (0, let scrolls):
            // The buttons go eight rows down and eight back, so the focus
            // stays on screen and its neighbours in the band.
            let back = stack.allButtons ? (index / 4 / 8).isMultiple(of: 2) == false : scrolls && atLastRow
            step = SessionStep(action: "tab", keys: [KeyEvent(key: .tab, shift: back)])
        case (2, true):
            awayUp = atLastRow
            step = wheel("away", up: awayUp)
        case (3, true): step = wheel("back", up: !awayUp)
        default: step = SessionStep(action: "idle")
        }
        last = (step.action, rows)
        return step
    }

    /// A screen of the wheel, up or down, over the stack.
    private func wheel(_ action: String, up: Bool) -> SessionStep {
        // Three lines a tick: eight is a screen of the page's 23.
        let event = MouseEvent(button: up ? .scrollUp : .scrollDown, phase: .scrolled, x: 4, y: 12)
        return SessionStep(action: action, mouse: Array(repeating: event, count: 8))
    }

    /// The rows the focus ring's walks looked at in a frame after a press and
    /// after none: mean and most; and the rows each kind of frame built and
    /// the rows the cache served it.
    func finish() -> String? {
        let lines = ["tab", "idle"].compactMap { action -> String? in
            guard let rows = looked[action], !rows.isEmpty else { return nil }
            let total: Int = rows.reduce(0, +)
            let most: Int = rows.max() ?? 0
            return "\(action) mean \(total / rows.count), max \(most)"
        }
        var notes = lines.isEmpty ? [] : ["rows looked at a frame: " + lines.joined(separator: "; ")]
        notes.append(
            "rows built / served: "
                + ["tab", "idle", "away", "back"].compactMap { action in
                    rowWork[action].map { "\(action) \($0.built) / \($0.served)" }
                }.joined(separator: "; "))
        return notes.isEmpty ? nil : notes.joined(separator: "; ")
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
