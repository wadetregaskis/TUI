//  🖥️ TUI — A Terminal UI framework for Swift
//  SizeClassFromTerminalDrawnTests.swift
//
//  What the size classes a small terminal gives change on screen: a table
//  narrower than 80 columns shows its first column alone, and a sheet in a
//  terminal shorter than 24 rows fills it. What an app writes wins. The values
//  themselves are SizeClassFromTerminalTests's (TUIAppTests); deviation E6.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUIPresentation
import TUITables
import TUITesting
import TUITestSupport

private struct File: Identifiable {
    let id: Int
    var name: String { "file\(id)" }
}

/// A table of two columns, with the size classes as the terminal gives them
/// unless `pinned`.
private struct Files: View {
    var pinned = false

    var body: some View {
        let table = Table((1...3).map(File.init)) {
            TableColumn("Name") { (file: File) in Text(file.name) }
            TableColumn("Size") { (file: File) in Text("\(file.id) KB") }
        }
        if pinned { table.inRegularSizeClasses() } else { table }
    }
}

/// A page with a sheet up over it.
private struct SheetPage: View {
    var pinned = false

    var body: some View {
        let page = Text("PAGE BEHIND").sheet(isPresented: .constant(true)) { Text("SHEET BODY") }
        if pinned { page.inRegularSizeClasses() } else { page }
    }
}

@MainActor
@Suite("A small terminal's size classes, on screen")
struct SizeClassFromTerminalDrawnTests {
    @Test("A table shows its columns from 80 columns, and its first alone in fewer")
    func tableFollowsTheWidth() {
        let wide = TestApp(width: 80, height: 24) { Files() }
        #expect(wide.screen.contains("Size") && wide.screen.contains("1 KB"), "\(wide.screen)")
        let narrow = TestApp(width: 79, height: 24) { Files() }
        #expect(narrow.screen.contains("file1"), "\(narrow.screen)")
        #expect(!narrow.screen.contains("Size") && !narrow.screen.contains("1 KB"), "\(narrow.screen)")
    }

    @Test("Narrowed and widened, a table follows the terminal")
    func tableFollowsAResize() {
        let app = TestApp(width: 100, height: 24) { Files() }
        #expect(app.screen.contains("1 KB"))
        app.resize(width: 60, height: 24)
        #expect(!app.screen.contains("1 KB"), "\(app.screen)")
        app.resize(width: 100, height: 24)
        #expect(app.screen.contains("1 KB"), "\(app.screen)")
    }

    @Test("A sheet is a sheet from 24 rows, and fills a shorter terminal")
    func sheetFollowsTheHeight() {
        let tall = TestApp(width: 80, height: 24) { SheetPage() }
        #expect(tall.screen.contains("SHEET BODY") && tall.screen.contains("PAGE BEHIND"), "\(tall.screen)")
        let short = TestApp(width: 80, height: 23) { SheetPage() }
        #expect(short.screen.contains("SHEET BODY"), "\(short.screen)")
        #expect(!short.screen.contains("PAGE BEHIND"), "a cover hides the page: \(short.screen)")
    }

    @Test("What the app writes wins: pinned regular, a small terminal draws the full layout")
    func appWriteWins() {
        let table = TestApp(width: 60, height: 20) { Files(pinned: true) }
        #expect(table.screen.contains("Size") && table.screen.contains("1 KB"), "\(table.screen)")
        let sheet = TestApp(width: 60, height: 20) { SheetPage(pinned: true) }
        #expect(sheet.screen.contains("SHEET BODY") && sheet.screen.contains("PAGE BEHIND"), "\(sheet.screen)")
    }
}
