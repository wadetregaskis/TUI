//  🖥️ TUI — A Terminal UI framework for Swift
//  TabSidebarWidestRowTests.swift
//
//  A tab view sidebar hugs its widest tab, and keeps that width against what
//  its rows draw (`_SignedListRows`) rather than reading every row at every
//  ask (SIDEBAR-GRAD): a change to a row's title, its badge, a section's
//  header or which sections there are still moves the sidebar, drawn as an
//  app with no cache draws it.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIFoundation
import TUITabs
import TUITesting
@testable import TUITestSupport
@testable import TUIView

/// What the sidebar's tabs are named and badged.
@Observable
private final class Names {
    var inbox = "Inbox"
    var badge = 0
    var folders = "Folders"
    var showsArchive = false
}

/// A sidebar tab view of two loose tabs and a section, under a header of the
/// app's own view when `customHeader`, which the sidebar cannot compare.
private struct MailTabs: View {
    let names: Names
    let customHeader: Bool

    var body: some View {
        TabView(selection: .constant(0)) {
            Tab(names.inbox, systemImage: "tray", value: 0) { Text("INBOX BODY") }
                .badge(names.badge)
            Tab("Sent", systemImage: "paperplane", value: 1) { Text("SENT BODY") }
            if customHeader {
                TabSection {
                    Tab("Work", systemImage: "folder", value: 2) { Text("WORK BODY") }
                } header: {
                    HStack(spacing: 0) { Text(verbatim: names.folders) }
                }
            } else {
                TabSection(names.folders) {
                    Tab("Work", systemImage: "folder", value: 2) { Text("WORK BODY") }
                }
            }
            if names.showsArchive {
                TabSection("Old") {
                    Tab("Archive of everything", systemImage: "archivebox", value: 3) { Text("ARCHIVE BODY") }
                }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
    }
}

@MainActor
@Suite("A tab view sidebar keeps its width against what its rows draw")
struct TabSidebarWidestRowTests {
    @MainActor
    private final class Driver {
        let warm: TestApp
        let cold: TestApp
        private var now: Int64 = 0

        init(names: Names, customHeader: Bool) {
            warm = TestApp(width: 70, height: 12) { MailTabs(names: names, customHeader: customHeader) }
            cold = TestApp(width: 70, height: 12) { MailTabs(names: names, customHeader: customHeader) }
            cold.clearsRenderCacheEachFrame = true
            frames()
        }

        func frames() {
            for _ in 0..<3 {
                now += 16_666_667
                warm.frame(atNanos: now)
                cold.frame(atNanos: now)
            }
        }

        var screen: [String] { warm.screen.styledLines.map(\.stripped) }

        func expectMatches(_ comment: Comment, sourceLocation: SourceLocation = #_sourceLocation) {
            #expect(warm.screen.styledLines == cold.screen.styledLines, comment, sourceLocation: sourceLocation)
        }
    }

    @Test("A longer title, a badge, a header and a new section each move the sidebar", arguments: [false, true])
    func changesMoveTheSidebar(customHeader: Bool) {
        let names = Names()
        let driver = Driver(names: names, customHeader: customHeader)
        driver.expectMatches("first frames")

        names.inbox = "Inbox of the whole household"
        driver.frames()
        driver.expectMatches("a longer title")
        #expect(driver.screen.contains { $0.contains("Inbox of the whole household") }, "\(driver.screen)")

        names.badge = 12_345
        driver.frames()
        driver.expectMatches("a badge")
        #expect(driver.screen.contains { $0.contains("12345") || $0.contains("12,345") }, "\(driver.screen)")

        names.inbox = "In"
        names.badge = 0
        driver.frames()
        driver.expectMatches("a shorter title")

        names.folders = "Folders of every project, old and new"
        driver.frames()
        driver.expectMatches("a longer header")

        names.showsArchive = true
        driver.frames()
        driver.expectMatches("a new section")
        #expect(driver.screen.contains { $0.contains("Archive of everything") }, "\(driver.screen)")
    }
}
