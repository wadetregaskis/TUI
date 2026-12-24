//  🖥️ TUI — A Terminal UI framework for Swift
//  TableColumnMenuDemoTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

// Only where the package can depend on the app (see Package.swift).
#if canImport(Example)

import Testing

@testable import Example
import TUI
import TUITesting

/// The Tables page's sortable table, without the page round it.
private struct Tracks: View {
    @State private var showsSeconds = false

    var body: some View {
        Table(Track.playlist) {
            TableColumn("Title", value: \Track.title)
            TableColumn("Time") { (track: Track) in Text(verbatim: showsSeconds ? "\(track.seconds)" : track.length) }
                .customizationID(Track.lengthColumn)
        }
        .trackLengthMenu(tracks: Track.playlist, showsSeconds: $showsSeconds)
        .environment(\.horizontalSizeClass, .regular)
    }
}

@MainActor
@Suite("The Tables page's column menu")
struct TableColumnMenuDemoTests {
    @Test("The Time title's menu shows seconds, and copies every track's length as a picture")
    func timeTitle() throws {
        let app = TestApp(width: 80, height: 20) { Tracks() }
        try app.click("Time", button: .right)
        try app.click("page.table.columnMenu.seconds")
        #expect(app.screen.contains("604") && !app.screen.contains("10:04"), "\(app.screen)")

        try app.click("Time", button: .right)
        try app.click("page.table.columnMenu.copyChart")
        let picture = try PlatformImageLoader().loadImage(from: #require(app.copiedPicture))
        #expect(picture.height == Track.lengthsChart(of: Track.playlist).height)
        #expect(app.clipboard?.split(separator: "\n").count == Track.playlist.count)
    }

    @Test("A Time cell's menu copies that track's length, and a title's cell has no menu")
    func timeCell() throws {
        let app = TestApp(width: 80, height: 20) { Tracks() }
        try app.click("Aurora", button: .right)
        #expect(!app.screen.contains("page.table.columnMenu"), "\(app.screen)")
        try app.click("3:41", button: .right)
        try app.click("page.table.columnMenu.copyChart")
        #expect(app.clipboard == "Aurora\t3:41")
    }
}

#endif
