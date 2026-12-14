//  🖥️ TUI — A Terminal UI framework for Swift
//  NotificationsDemoTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

// Only where the package can depend on the app (see Package.swift).
#if canImport(Example)

import Foundation
import Testing

@testable import Example
import TUI
import TUIApp
@testable import TUIChrome
import TUITesting

@MainActor
@Suite("The Overlays page's notifications section", .serialized)
struct NotificationsDemoTests {
    /// Empties `service` at once and puts an empty one in its place as the
    /// shared service, so no toast of this suite's — not even one fading out —
    /// is drawn over another suite's app in this process.
    private static func release(_ service: NotificationService) {
        service.clear()
        NotificationService.current = NotificationService()
    }

    /// The app's own queue of toasts, made the process's too for the test, as
    /// the page posts most of its toasts through `NotificationService.current`
    /// (belonging to no window, they go above a sheet), which a `TestApp` does
    /// not draw.
    private static func sharedQueue(of app: TestApp) -> NotificationService {
        let service = app.headless.notificationService
        NotificationService.current = service
        return service
    }

    @Test("Under a sheet posts the window's toast, below the sheet; Over a sheet posts one above it")
    func presentations() throws {
        let app = TestApp(width: 100, height: 30) { NotificationsDemo() }
        let service = Self.sharedQueue(of: app)
        defer { Self.release(service) }
        #expect(
            app.screen.contains("page.overlays.notifications.desktopNote"),
            "clients without known desktop notification support show a warning note")
        try app.click("page.overlays.notifications.underSheet")
        #expect(service.activeEntries().map(\.layer) == [.belowPresentations] as [NotificationLayer])
        #expect(app.screen.contains("page.overlays.notifications.sheetExplain"))
        app.advance(by: .milliseconds(300))
        // The toast's own words: "…under" alone matched the page's
        // "…underSheet" button, toast or none. The toast wraps them at its
        // own width, after "…under", so the row below goes on "Message".
        let rows = app.screen.lines
        let drawn = rows.indices.dropLast().contains { row in
            rows[row].contains("page.overlays.notifications.under ") && rows[row + 1].contains("Message")
        }
        #expect(
            drawn || app.screen.contains("page.overlays.notifications.underMessage"),
            "under-sheet toast is drawn beneath the sheet:\n\(app.screen)")
        // And faded in, its clock stopped only then: its age at the end of
        // time is where the clock stopped, which was the post, at no opacity,
        // when a toast posted as a sheet opened froze unseen. Its words are
        // on the screen at any opacity, so the screen cannot tell.
        let toast = try #require(service.activeEntries().first)
        #expect(toast.age(atNanos: .max) == NotificationTiming.fadeInDuration)
        _ = app.press(.escape)
        #expect(!app.screen.contains("page.overlays.notifications.sheetExplain"))
        try app.click("page.overlays.notifications.overSheet")
        #expect(service.activeEntries().last?.layer == .abovePresentations)
        #expect(app.screen.contains("page.overlays.notifications.overSheetExplain"))
    }

    @Test("The Undo toast's button is reached with F6 and chosen with Return, with no host in the app")
    func undoFromTheKeyboard() throws {
        let app = TestApp(width: 100, height: 30) { NotificationsDemo() }
        let service = Self.sharedQueue(of: app)
        defer { Self.release(service) }
        try app.click("page.overlays.notifications.undo")
        let posted = service.activeEntries()
        #expect(posted.map(\.message) == ["page.overlays.notifications.undoMessage"] as [String])
        #expect(posted.first?.actions.count == 1)
        app.advance(by: .milliseconds(500))
        _ = app.press(.f6)
        _ = app.press(.enter)
        #expect(service.activeEntries().map(\.message).last == "page.overlays.notifications.restored")
    }
}

#endif
