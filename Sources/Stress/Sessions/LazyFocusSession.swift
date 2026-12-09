//  🖥️ TUI — A Terminal UI framework for Swift
//  LazyFocusSession.swift
//
//  `session/lazy-focus-*`: a `@FocusState` written to a row of a `LazyVStack`
//  of 100,001 buttons that the stack has not built, and each write followed
//  by frames (`search`) until the app asks for no more, which is when the
//  stack has found the row or looked at every row: what looking for the row
//  the value binds costs a lazy stack (`StackBoundFocusSeek.swift`), and what
//  the frames drawn while it looks cost. Then the next write, back to the
//  first row or on to a new value.
//
//  A row found by its data id at 300, 10,000 and 100,000 rows down, built
//  alone; the row at 100,000 bound by a value that is no row's id
//  (`search-100k`, every row's value the reverse of its index), so the stack
//  looks at every row out from the window to reach it, and back again for
//  the first; and a value no row binds, in 100,001 rows and in 10,001, a new
//  one each write, so each looks at every row and then stops.
//
//  The stack looks at 256 rows a frame here, as in a test, so two builds and
//  a session's cache-cleared twin find the row on the same frame. `--variant
//  timed` gives the search an app's few milliseconds a frame instead, for
//  `--bench`: what a search costs on this machine, frame by frame and write
//  to found. Its frames are not the same from run to run, so `--verify`, the
//  self-check and `frame_parity.py` play the counted one.
//
//  A session, not a scenario: a scenario is benched without a focus manager
//  (`Headless.makeContext`), so a `@FocusState` write there moves nothing and
//  seeks nothing.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import TUI
import TUICore

/// Which row a ``LazyFocusSession`` writes the focus to.
enum LazyFocusTarget: String, CaseIterable {
    case row300 = "300"
    case row10k = "10k"
    case row100k = "100k"
    case search100k = "search-100k"
    case absent
    case absent10k = "absent-10k"

    /// The value the `write`th write writes: the target on even writes, the
    /// first row's on odd ones, and a new value no row has on every write for
    /// the absent targets.
    func value(write: Int) -> Int {
        switch self {
        case .absent, .absent10k: return -1 - write
        default: break
        }
        let row = write.isMultiple(of: 2) ? targetRow : 0
        return reversed ? rows - 1 - row : row
    }

    /// The row the target's value binds.
    private var targetRow: Int {
        switch self {
        case .row300: 300
        case .row10k: 10_000
        case .row100k, .search100k: 100_000
        case .absent, .absent10k: -1
        }
    }

    /// Whether each row binds the reverse of its index, which is no row's id
    /// but the far end's.
    var reversed: Bool { self == .search100k }

    /// How many rows the stack holds.
    var rows: Int { self == .absent10k ? 10_001 : 100_001 }

    /// The line the registry describes it with.
    var summary: String {
        switch self {
        case .row300, .row10k, .row100k:
            "a @FocusState written to row \(targetRow) of a 100,001-row lazy stack by its data id, and back"
        case .search100k:
            "a @FocusState written to row 100,000 of a 100,001-row lazy stack by a value no row has as its id, and back"
        case .absent, .absent10k:
            "a @FocusState written to a new value no row of a \(rows)-row lazy stack binds"
        }
    }
}

/// The value the session writes the focus to, observed by the page.
@Observable
@MainActor
final class LazyFocusModel {
    /// None until the first write, so the first write is a change whatever
    /// it names: the row at 100,000 of `search-100k` binds 0.
    var value: Int?
}

/// A lazy stack of `rows` buttons in a scroll view, each bound to a
/// `@FocusState` by its index (or the reverse of it), the binding set to
/// `model.value` when it changes.
struct LazyFocusPage: View {
    let rows: Int
    let reversed: Bool
    let model: LazyFocusModel
    @FocusState private var focus: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: "\(rows) rows, focus written to \(model.value.map(String.init) ?? "nothing")").bold()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(0..<rows, id: \.self) { index in
                        Button { } label: { Text(verbatim: "row \(index)") }
                            .focused($focus, equals: reversed ? rows - 1 - index : index)
                    }
                }
            }
        }
        .onChange(of: model.value) { _, value in focus = value }
    }
}

/// A write, then frames until the app asks for no more, then the next write.
@MainActor
final class LazyFocusSession: StressSession {
    private let target: LazyFocusTarget
    private let timed: Bool
    private let model = LazyFocusModel()
    /// The app the page draws in, asked after each frame whether it wants
    /// another: a search going on asks for the next pass.
    private weak var app: HeadlessApp?
    private var writes = 0
    /// When the write being searched for was made, and how many frames it
    /// has drawn.
    private var searchStart: UInt64 = 0
    private var searchFrames = 0
    /// Each search's frames and wall time, write to settled.
    private var searches: [(frames: Int, nanos: UInt64)] = []

    init(_ target: LazyFocusTarget, timed: Bool) {
        self.target = target
        self.timed = timed
    }

    var page: LazyFocusPage { LazyFocusPage(rows: target.rows, reversed: target.reversed, model: model) }

    func makeApp(width: Int, height: Int) -> HeadlessApp? {
        let app = HeadlessApp(SessionHost(page: page), width: width, height: height, host: .process)
        if timed { app.lazySearchSlice = .time(.milliseconds(4)) }
        self.app = app
        return app
    }

    func step(_ index: Int) -> SessionStep {
        // The opening frame asked for nothing the session waits on.
        let searching = index > 0 && app?.takeFrameRequest() == true
        if searching {
            searchFrames += 1
            return SessionStep(action: "search")
        }
        if index > 0 {
            searches.append((searchFrames, MonotonicClock.nowNanoseconds &- searchStart))
        }
        model.value = target.value(write: writes)
        writes += 1
        searchStart = MonotonicClock.nowNanoseconds
        searchFrames = 0
        return SessionStep(action: "write")
    }

    /// The searches' frames and time, write to settled, the first two (the
    /// target and back) and the mean of the rest.
    func finish() -> String? {
        guard !searches.isEmpty else { return nil }
        func line(_ search: (frames: Int, nanos: UInt64)) -> String {
            "\(search.frames) frames, \((Double(search.nanos) / 1e6).formatted(.fixed(1))) ms"
        }
        var note = "\(searches.count) writes settled; first: \(line(searches[0]))"
        if searches.count > 1 { note += "; second: \(line(searches[1]))" }
        let totalFrames: Int = searches.reduce(0) { $0 + $1.frames }
        let totalNanos: UInt64 = searches.reduce(0) { $0 + $1.nanos }
        let frames = totalFrames / searches.count
        let nanos = totalNanos / UInt64(searches.count)
        return note + "; mean: \(line((frames, nanos)))"
    }

    static func descriptor(_ target: LazyFocusTarget) -> SessionDescriptor {
        SessionDescriptor(
            id: "lazy-focus-\(target.rawValue)",
            summary: target.summary,
            exercises:
                "the bound focus seek of an app's lazy stack: the row a ForEach id names built alone, and the "
                + "search a frame at a time for a value no row's id is, to the row or the last row",
            make: { config, width, height, cold in
                DrivenSession(
                    LazyFocusSession(target, timed: config.variant == "timed"), width: width, height: height,
                    cold: cold)
            },
            size: (80, 24))
    }
}
