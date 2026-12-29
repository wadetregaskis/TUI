//  🖥️ TUI — A Terminal UI framework for Swift
//  TestAppNotificationTests.swift
//
//  A `TestApp`'s toasts: its own queue, on its own clock, so a toast lives on
//  the test's time alone and no two apps draw each other's (overdu's
//  feedback, Milestone 1 items 1 and 2).
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing
import TUITesting

/// Six full rows and a button, and a toast posted through the window's
/// service as they appear: `duration` seconds long, and with a button where `action` names one.
private struct Page: View {
    let message: String
    let duration: Double
    let action: String?
    @Environment(\.notificationService) private var notifications

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(0..<6, id: \.self) { row in
                Text(verbatim: "row \(row) " + String(repeating: "x", count: 60))
            }
            // Somewhere for the focus to go back to when F6 leaves the toasts.
            Button("Page") {}
        }
        .onAppear {
            notifications?.post(
                message, duration: duration, actions: action.map { [NotificationAction($0) {}] } ?? [])
        }
    }
}

private struct PageApp: App {
    let message: String
    let duration: Double
    let action: String?

    init() { (message, duration, action) = ("", 3, nil) }
    init(_ message: String, duration: Double = 3, action: String? = nil) {
        (self.message, self.duration, self.action) = (message, duration, action)
    }

    var body: some Scene {
        WindowGroup { Page(message: message, duration: duration, action: action) }
    }
}

/// Whether the cover over a toast is up: put up and taken down by the test
/// itself, as a timer or a network reply would, with no key and no move of
/// the pointer.
@Observable
@MainActor
private final class Cover {
    var isShown = false
}

/// Six rows, a toast posted as they appear, and over them a sheet, or an
/// alert where `alert` says so, while `cover` says it is shown.
private struct CoveredPage: View {
    let cover: Cover
    let alert: Bool
    @Environment(\.notificationService) private var notifications

    var body: some View {
        let rows = VStack(alignment: .leading, spacing: 0) {
            ForEach(0..<6, id: \.self) { row in
                Text(verbatim: "row \(row) " + String(repeating: "x", count: 60))
            }
        }
        .onAppear { notifications?.post("Held under a sheet", duration: 4) }
        if alert {
            rows.alert("Over the toast", isPresented: Bindable(cover).isShown) {}
        } else {
            rows.sheet(isPresented: Bindable(cover).isShown) { Text(verbatim: "Over the toast") }
        }
    }
}

@MainActor
@Suite("A TestApp's toasts")
struct TestAppNotificationTests {
    /// Whether every row shows all its cells: no toast, and no box where one was.
    private static func rowsWhole(_ screen: TestScreen) -> Bool {
        (0..<6).allSatisfy { screen.contains("row \($0) " + String(repeating: "x", count: 60)) }
    }

    @Test("A toast lives on the test's clock: shown once faded in, gone after its time with nothing left behind")
    func testClock() {
        let app = TestApp(PageApp("Hello from a toast"), width: 80, height: 12)
        _ = app.screen
        app.advance(by: .milliseconds(500))
        #expect(app.screen.contains("Hello from a toast"), "\(app.screen)")
        app.advance(by: .seconds(10))
        #expect(!app.screen.contains("Hello from a toast"))
        #expect(Self.rowsWhole(app.screen), "the rows, whole again: \(app.screen)")
    }

    /// The frame it is posted on, a toast is at the first instant of its
    /// fade-in: transparent, so the window shows through it unchanged. It was
    /// drawn as a box of blank cells over the rows until it had faded in.
    @Test("The frame a toast is posted on, the window shows through it unchanged")
    func postedFrameShowsTheWindow() {
        let app = TestApp(PageApp("Hello from a toast"), width: 80, height: 12)
        #expect(Self.rowsWhole(app.screen), "the rows, whole under a toast at opacity 0: \(app.screen)")
        #expect(!app.screen.contains("Hello from a toast"))
    }

    /// A wait moves the clock on as a running app's would, so a toast fades in
    /// while it waits. It stood still, and the toast stayed at the first
    /// instant of its fade-in until the wait timed out (am's feedback, item 7).
    ///
    /// One word, and the default timeout: on a main actor the whole suite
    /// shares, a turn can take minutes, and the clock moves a tenth of a second
    /// a turn at most, so the wait may end part way through the fade-in, while
    /// the rows under the toast still show through the spaces between its words.
    @Test("wait(for:) finds a toast posted through the environment")
    func waitFindsAToast() async throws {
        let app = TestApp(PageApp("Saved"), width: 80, height: 12)
        try await app.wait(for: "Saved")
        #expect(app.elapsed > .zero, "the clock stood still")
        #expect(app.elapsed <= .seconds(60), "the clock went past the timeout")
    }

    @Test("Two apps in one test each draw only their own toasts")
    func ownQueue() {
        let first = TestApp(PageApp("From the first app"), width: 80, height: 12)
        let second = TestApp(PageApp("From the second app"), width: 80, height: 12)
        _ = first.screen
        _ = second.screen
        first.advance(by: .milliseconds(500))
        second.advance(by: .milliseconds(500))
        #expect(first.screen.contains("From the first app"), "\(first.screen)")
        #expect(!first.screen.contains("From the second app"), "\(first.screen)")
        #expect(second.screen.contains("From the second app"), "\(second.screen)")
        #expect(!second.screen.contains("From the first app"), "\(second.screen)")
    }

    // The toasts below are four seconds long, posted at 0 and faded in by 0.2:
    // each is taken at 0.5, with 0.3 of its time gone and 3.7 to go, and its
    // fade-out takes 0.3 more.

    /// Where the pointer rests off every toast.
    private static let offToasts = CellPoint(x: 1, y: 10)

    @Test("Hovering a toast holds it, and its clock runs on from where it stopped once the pointer leaves")
    func hoverHoldsAndResumes() throws {
        let app = TestApp(PageApp("Hover holds me", duration: 4), width: 80, height: 12)
        _ = app.screen
        app.advance(by: .milliseconds(500))
        try app.hover(over: "Hover holds me")
        app.advance(by: .seconds(20))
        #expect(app.screen.contains("Hover holds me"), "gone under the pointer:\n\(app.screen)")
        app.hover(at: Self.offToasts)
        app.advance(by: .milliseconds(3500))
        #expect(app.screen.contains("Hover holds me"), "its time was not kept:\n\(app.screen)")
        app.advance(by: .milliseconds(600))
        #expect(!app.screen.contains("Hover holds me"), "stayed after its time:\n\(app.screen)")
    }

    @Test("F6 reaches a toast with no buttons, holds it while it has the focus, and its time runs on after")
    func focusHoldsAndResumes() {
        let app = TestApp(PageApp("Focus holds me", duration: 4), width: 80, height: 12)
        _ = app.screen
        app.advance(by: .milliseconds(500))
        app.press(.f6)
        app.advance(by: .seconds(20))
        #expect(app.screen.contains("Focus holds me"), "gone with the focus on it:\n\(app.screen)")
        app.press(.f6)
        app.advance(by: .milliseconds(3500))
        #expect(app.screen.contains("Focus holds me"), "its time was not kept:\n\(app.screen)")
        app.advance(by: .milliseconds(600))
        #expect(!app.screen.contains("Focus holds me"), "stayed after its time:\n\(app.screen)")
    }

    @Test("Escape dismisses a toast with no buttons that has the focus")
    func escapeDismissesAToastWithNoButtons() {
        let app = TestApp(PageApp("Escape takes me", duration: 30), width: 80, height: 12)
        _ = app.screen
        app.advance(by: .milliseconds(500))
        app.press(.f6)
        app.press(.escape)
        app.advance(by: .seconds(1))
        #expect(!app.screen.contains("Escape takes me"), "\(app.screen)")
    }

    @Test("A toast held by the pointer and the focus at once runs on only once both have left")
    func hoverAndFocusTogether() throws {
        let app = TestApp(PageApp("Held twice", duration: 4, action: "Open"), width: 80, height: 12)
        _ = app.screen
        app.advance(by: .milliseconds(500))
        app.press(.f6)
        try app.hover(over: "Held twice")
        app.hover(at: Self.offToasts)
        app.advance(by: .seconds(20))
        #expect(app.screen.contains("Held twice"), "the focus let go with the pointer:\n\(app.screen)")
        try app.hover(over: "Held twice")
        app.press(.f6)
        app.advance(by: .seconds(20))
        #expect(app.screen.contains("Held twice"), "the pointer let go with the focus:\n\(app.screen)")
        app.hover(at: Self.offToasts)
        app.advance(by: .milliseconds(3500))
        #expect(app.screen.contains("Held twice"), "its time was not kept:\n\(app.screen)")
        app.advance(by: .milliseconds(600))
        #expect(!app.screen.contains("Held twice"), "stayed after its time:\n\(app.screen)")
    }

    @Test(
        "A sheet or an alert over a toast the pointer holds keeps the hold, while the pointer stays where it was",
        arguments: [false, true])
    func coverKeepsThePointersHold(alert: Bool) throws {
        let cover = Cover()
        let app = TestApp(width: 80, height: 12) { CoveredPage(cover: cover, alert: alert) }
        _ = app.screen
        app.advance(by: .milliseconds(500))
        try app.hover(over: "Held under a sheet")
        cover.isShown = true
        app.advance(by: .seconds(1))
        #expect(app.screen.contains("Over the toast"), "\(app.screen)")
        cover.isShown = false
        app.advance(by: .seconds(20))
        #expect(app.screen.contains("Held under a sheet"), "gone under the pointer once uncovered:\n\(app.screen)")
        app.hover(at: Self.offToasts)
        app.advance(by: .milliseconds(3500))
        #expect(app.screen.contains("Held under a sheet"), "its time was not kept:\n\(app.screen)")
        app.advance(by: .milliseconds(600))
        #expect(!app.screen.contains("Held under a sheet"), "stayed after its time:\n\(app.screen)")
    }

    @Test("A pointer that leaves a toast while a sheet covers it holds it no more once the sheet goes")
    func pointerLeavingUnderACover() throws {
        let cover = Cover()
        let app = TestApp(width: 80, height: 12) { CoveredPage(cover: cover, alert: false) }
        _ = app.screen
        app.advance(by: .milliseconds(500))
        try app.hover(over: "Held under a sheet")
        cover.isShown = true
        app.advance(by: .seconds(1))
        app.hover(at: Self.offToasts)
        cover.isShown = false
        app.advance(by: .milliseconds(3500))
        #expect(app.screen.contains("Held under a sheet"), "its time was not kept:\n\(app.screen)")
        app.advance(by: .milliseconds(600))
        #expect(!app.screen.contains("Held under a sheet"), "held by a pointer that left it:\n\(app.screen)")
    }
}
