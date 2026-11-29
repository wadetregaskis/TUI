//  🖥️ TUI — A Terminal UI framework for Swift
//  DismissActionMemoTests.swift
//
//  `DismissAction` is equal to itself by identity (decisions B37), so a view
//  that writes one into its content's environment from a box it keeps does
//  not turn off the memos below it — and a dismissal confirmation, which
//  wraps its content's `\.dismiss`, leaves them on.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIFoundation
import TUIPresentation
import TUITesting
@testable import TUITestSupport

/// How often the memoized view's `body` ran.
@MainActor
private final class BodyCount {
    var bodies = 0
}

/// Equal to every other, so `.equatable()` serves it whenever the memo may.
private struct Counted: View, Equatable {
    let count: BodyCount

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool { true }

    var body: some View {
        count.bodies += 1
        return Text("counted")
    }
}

/// Writes a dismiss action for its content: from a box it keeps, or, with
/// `freshEachRender`, a new one every time.
private struct Writer: View {
    let count: BodyCount
    let freshEachRender: Bool
    @State private var box = DismissAction.Box()

    var body: some View {
        let action = freshEachRender ? DismissAction {} : DismissAction(box: box)
        return Counted(count: count).equatable().environment(\.dismiss, action)
    }
}

private struct WriterApp: App {
    let count: BodyCount
    let freshEachRender: Bool

    init() { self.init(count: BodyCount(), freshEachRender: false) }

    init(count: BodyCount, freshEachRender: Bool) {
        self.count = count
        self.freshEachRender = freshEachRender
    }

    var body: some Scene {
        WindowGroup { Writer(count: count, freshEachRender: freshEachRender) }
    }
}

/// The same memoized view under a dismissal confirmation.
private struct ConfirmingApp: App {
    let count: BodyCount

    init() { self.init(count: BodyCount()) }

    init(count: BodyCount) { self.count = count }

    var body: some Scene {
        WindowGroup {
            Counted(count: count).equatable()
                .dismissalConfirmationDialog("Discard changes?", shouldPresent: true) {
                    Button("Discard", role: .destructive) {}
                }
        }
    }
}

/// A composite of the app's own, which the plain memo keys by its fields and
/// its environment's stamp, counting its bodies.
private struct PlainCounted: View {
    let count: BodyCount

    var body: some View {
        count.bodies += 1
        return Text("presented")
    }
}

/// ``PlainCounted`` as a sheet's whole content, the sheet up from the start.
private struct SheetApp: App {
    let count: BodyCount

    init() { self.init(count: BodyCount()) }

    init(count: BodyCount) { self.count = count }

    var body: some Scene {
        WindowGroup {
            Text("page").sheet(isPresented: .constant(true)) { PlainCounted(count: count) }
        }
    }
}

/// ``PlainCounted`` as a popover's whole content, the popover up from the start.
private struct PopoverApp: App {
    let count: BodyCount

    init() { self.init(count: BodyCount()) }

    init(count: BodyCount) { self.count = count }

    var body: some Scene {
        WindowGroup {
            Text("anchor").popover(isPresented: .constant(true)) { PlainCounted(count: count) }
        }
    }
}

@MainActor
@Suite("DismissAction and the memos")
struct DismissActionMemoTests {
    private static let frame: Int64 = 16_666_667

    /// How many more times the memoized view's `body` ran over three frames
    /// after the first, which draws it (a first frame may walk it twice).
    private func laterBodies(of app: some App, count: BodyCount) -> Int {
        let headless = TestApp(app, width: 30, height: 6)
        // What the `.equatable()` below decides: a memo on the composite above it
        // would serve the whole of it.
        headless.renderCache.plainMemo.isOn = false
        headless.frame(atNanos: 0)
        let first = count.bodies
        for index in 1...3 { headless.frame(atNanos: Int64(index) * Self.frame) }
        return count.bodies - first
    }

    @Test("An action is equal to itself, and to every other made from its box; two closures are not equal")
    func equality() {
        let box = DismissAction.Box()
        let fromBox = DismissAction(box: box)
        let fromBoxAgain = DismissAction(box: box)
        let topLevel = DismissAction()
        let topLevelAgain = DismissAction()
        let closure = DismissAction {}
        let otherClosure = DismissAction {}
        #expect(fromBox == fromBoxAgain)
        #expect(topLevel == topLevelAgain)
        #expect(closure != otherClosure)
        #expect(fromBox != topLevel)
    }

    @Test("An action written from a kept box leaves the memo below on; a new one each render does not")
    func aKeptBoxKeepsTheMemo() {
        let kept = BodyCount()
        #expect(laterBodies(of: WriterApp(count: kept, freshEachRender: false), count: kept) == 0)
        let fresh = BodyCount()
        #expect(laterBodies(of: WriterApp(count: fresh, freshEachRender: true), count: fresh) > 0)
    }

    @Test("A dismissal confirmation, which wraps its content's dismiss, leaves the memo below on")
    func theConfirmationKeepsTheMemo() {
        let count = BodyCount()
        #expect(laterBodies(of: ConfirmingApp(count: count), count: count) == 0)
    }

    /// A sheet puts its own `\.dismiss` into its content's environment. Made
    /// afresh on every render, it differed from last frame's on every frame,
    /// and every composite in a still sheet, keyed by its environment's stamp,
    /// ran its body again on every frame: a file panel was drawn whole on
    /// every frame it stayed up (FILEPANEL-MEMO).
    @Test("A composite in a still sheet is served: the sheet's dismiss action is the same every frame")
    func aSheetsContentIsServed() {
        let count = BodyCount()
        #expect(stillBodies(of: SheetApp(count: count), count: count) == 0)
    }

    /// A popover's `\.dismiss`, as a sheet's.
    @Test("A composite in a still popover is served: the popover's dismiss action is the same every frame")
    func aPopoversContentIsServed() {
        let count = BodyCount()
        #expect(stillBodies(of: PopoverApp(count: count), count: count) == 0)
    }

    /// How many more times a presentation's content ran its body over three
    /// still frames, after two that present it and draw it.
    private func stillBodies(of app: some App, count: BodyCount) -> Int {
        let headless = TestApp(app, width: 30, height: 8)
        headless.frame(atNanos: 0)
        headless.frame(atNanos: Self.frame)
        #expect(headless.screen.contains("presented"), "\(headless.screen)")
        let settled = count.bodies
        for index in 2...4 { headless.frame(atNanos: Int64(index) * Self.frame) }
        return count.bodies - settled
    }

    /// The modifier is made on every frame, and a `@State`'s initial value
    /// with it: a box held in a `@State` of its own was allocated each frame
    /// and dropped. It lives in the kept `PendingDismissal` instead.
    @Test("A dismissal confirmation, made afresh every frame, makes no dismiss box of its own")
    func theConfirmationMakesNoBoxPerFrame() {
        let modifier = Text("draft").dismissalConfirmationDialog("Discard?", shouldPresent: true) {
            Button("Discard", role: .destructive) {}
        }
        let held = Mirror(reflecting: modifier).children.map { type(of: $0.value) }
        #expect(!held.contains { $0 == State<DismissAction.Box>.self }, "\(held)")
    }
}
