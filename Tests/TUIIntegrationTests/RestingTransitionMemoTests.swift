//  🖥️ TUI — A Terminal UI framework for Swift
//  RestingTransitionMemoTests.swift
//
//  A view resting with a `.transition` inside a memoized composite still
//  leaves by its transition when an animated change takes it out, after any
//  number of frames the memo served it: what H91-TRANSITION's cheaper
//  departure contract must keep. Each frame is held against an app that
//  clears its render cache every frame, through removals, a return mid-way,
//  a return just after a removal, and an unanimated removal.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
import TUIEffects
@testable import TUIFoundation
import TUITesting
@testable import TUITestSupport

/// Where the view resting with a transition stands inside the memoized
/// composite.
enum RestingTransitionShape: String, CaseIterable, Sendable {
    /// `if show { Text.transition(t) }` beside a sibling.
    case optional
    /// `if show { AnyView(Text.transition(t)) }`: the eraser vouches for the
    /// picture (`DepartureStore.noteDrawnUnchanged`).
    case erased
    /// `if show { Detail() }`, `Detail`'s body the transition: the body's
    /// wrapper leaves the picture at its own address too
    /// (`DepartureStore.noteDrawnWhole`), and `Detail` is a memo of its own.
    case ownBody
    /// `if show { Text.transition(t) } else { Text }`: a branch's removal.
    case branch
    /// `ForEach` rows each with a transition, one of them removed.
    case forEachRows
    /// An `.equatable()` view whose body holds the `if`.
    case equatable
}

/// Which transition the view rests with.
enum RestingTransitionKind: String, CaseIterable, Sendable {
    case opacity
    case move

    var transition: AnyTransition {
        switch self {
        case .opacity: .opacity
        case .move: .move(edge: .trailing)
        }
    }
}

/// How many times each tagged body ran.
@MainActor
private enum BodyRuns {
    static var counts: [String: Int] = [:]
    static func note(_ tag: String) { counts[tag, default: 0] += 1 }
    static func take(_ tag: String) -> Int {
        defer { counts[tag] = 0 }
        return counts[tag] ?? 0
    }
}

/// A composite whose body is the transition, a memo of its own.
private struct Detail: View {
    let kind: RestingTransitionKind
    var body: some View {
        Text("DETAIL").transition(kind.transition)
    }
}

/// An `.equatable()` card whose body holds the `if`.
private struct Card: View, @MainActor Equatable {
    let show: Bool
    let kind: RestingTransitionKind

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("card")
            if show { Text("DETAIL").transition(kind.transition) }
        }
    }
}

/// The memoized composite the transition rests in: an app composite, so the
/// plain memo keys it by `show`, `shape` and `kind`, and serves it on every
/// frame in which none of them changed.
private struct Holder: View {
    let show: Bool
    let shape: RestingTransitionShape
    let kind: RestingTransitionKind

    var body: some View {
        BodyRuns.note("holder")
        return VStack(alignment: .leading, spacing: 0) {
            Text("head")
            switch shape {
            case .optional:
                if show { Text("DETAIL").transition(kind.transition) }
            case .erased:
                if show { AnyView(Text("DETAIL").transition(kind.transition)) }
            case .ownBody:
                if show { Detail(kind: kind) }
            case .branch:
                if show { Text("DETAIL").transition(kind.transition) } else { Text("other") }
            case .forEachRows:
                ForEach(show ? [0, 1] : [0], id: \.self) { row in
                    Text("DETAIL \(row)").transition(kind.transition)
                }
            case .equatable:
                Card(show: show, kind: kind).equatable()
            }
            Text("tail")
        }
    }
}

private struct Page: View {
    let shape: RestingTransitionShape
    let kind: RestingTransitionKind
    @State private var show = true

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button("hold the focus") {}
            Holder(show: show, shape: shape, kind: kind)
            Text("below")
        }
        .onKeyPress("a") {
            withAnimation(.linear(duration: 0.5)) { show.toggle() }
            return .handled
        }
        .onKeyPress("u") {
            show.toggle()
            return .handled
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct PageApp: App {
    let shape: RestingTransitionShape
    let kind: RestingTransitionKind

    init() { self.init(shape: .optional, kind: .opacity) }

    init(shape: RestingTransitionShape, kind: RestingTransitionKind) {
        self.shape = shape
        self.kind = kind
    }

    var body: some Scene {
        WindowGroup { Page(shape: shape, kind: kind) }
    }
}

@MainActor
@Suite("A view resting with a transition in a memoized composite still leaves by it", .serialized)
struct RestingTransitionMemoTests {

    /// Twelve idle frames, then: hidden under a half-second animation and
    /// shown again half-way; hidden to the end and shown again at once, inside
    /// the second in which a served record would still be kept; hidden with no
    /// animation; shown again. Every frame is compared with an app that clears
    /// its render cache each frame.
    @Test(
        "Each frame, served at rest or not, is the frame an uncached app draws",
        arguments: RestingTransitionShape.allCases, RestingTransitionKind.allCases)
    func everyFrameMatchesUncached(shape: RestingTransitionShape, kind: RestingTransitionKind) {
        let warm = TestApp(PageApp(shape: shape, kind: kind), width: 30, height: 12)
        let cold = TestApp(PageApp(shape: shape, kind: kind), width: 30, height: 12)
        cold.clearsRenderCacheEachFrame = true
        var tick: Int64 = 0
        var differing: [Int64] = []
        var leaving = 0
        func frame(pressing key: Character? = nil) {
            if let key {
                for app in [warm, cold] {
                    #expect(app.send(KeyEvent(key: .character(key))), "precondition: the page took '\(key)'")
                }
            }
            let now = AnimationClock.nanoseconds(atTick: tick)
            for app in [warm, cold] { app.frame(atNanos: now) }
            if warm.screen.styledLines != cold.screen.styledLines { differing.append(tick) }
            if warm.services.stateStorage.departures.hasDepartures(at: now) { leaving += 1 }
            tick += 1
        }
        func frames(_ count: Int, after key: Character? = nil) {
            for step in 0..<count { frame(pressing: step == 0 ? key : nil) }
        }

        frames(12)
        #expect(warm.screen.contains("DETAIL"), "precondition: the detail is shown")
        #expect(warm.renderCache.rowWork.served > 0, "nothing was served at rest, so this proved nothing")
        frames(15, after: "a")  // hidden, half-way
        frames(45, after: "a")  // back mid-removal, then at rest
        frames(33, after: "a")  // hidden to the end
        frames(40, after: "a")  // back at once
        frames(6, after: "u")  // hidden with no animation
        frames(40, after: "a")  // back

        #expect(
            differing.isEmpty,
            "the cached app drew something else at ticks \(differing):\n\(warm.screen.lines)")
        #expect(warm.screen.contains("DETAIL"), "the detail did not come back")
        #expect(warm.departureCount == cold.departureCount, "a finished removal is still tracked")
        #expect(leaving > 0, "nothing ever left by a transition, so this proved nothing")
    }

    /// The composite holding the resting view is served on an idle frame, as
    /// the same composite without the transition is: until H91-TRANSITION its
    /// body ran on every frame (20 of 20 here), since the transition declined
    /// every memo above it.
    @Test("An idle frame runs no body above a view resting with a transition", arguments: RestingTransitionShape.allCases)
    func idleFramesRunNoBody(shape: RestingTransitionShape) {
        let app = TestApp(PageApp(shape: shape, kind: .opacity), width: 30, height: 12)
        var tick: Int64 = 0
        func frames(_ count: Int) {
            for _ in 0..<count {
                app.frame(atNanos: AnimationClock.nanoseconds(atTick: tick))
                tick += 1
            }
        }
        frames(3)
        #expect(app.screen.contains("DETAIL"), "precondition: the detail is shown")
        _ = BodyRuns.take("holder")
        frames(20)
        #expect(BodyRuns.take("holder") == 0, "the composite above the resting view was drawn afresh")
    }
}
