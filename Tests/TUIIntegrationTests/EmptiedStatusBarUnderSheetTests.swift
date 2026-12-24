//  🖥️ TUI — A Terminal UI framework for Swift
//  EmptiedStatusBarUnderSheetTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

import TUIApp
import TUIChrome
import TUIFoundation
import TUIPresentation
import TUITesting

/// A page with an empty status bar, and a sheet over it.
private struct EmptiedBarPage: View {
    /// Whether all of TUI's items are hidden, or only the Escape entry.
    let hidesAll: Bool
    let sheetShows: Binding<Bool>
    @Environment(\.statusBar) private var statusBar

    var body: some View {
        Text(verbatim: "page")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .statusBarItems {
                StatusBarItem(shortcut: "p", label: "unseen", displayInStatusBar: false) {}
            }
            .onAppear {
                if hidesAll { statusBar?.showSystemItems = false } else { statusBar?.showEscapeItem = false }
            }
            .toolbar { ToolbarItem(placement: .bottomBar) { StatusBar() } }
            .sheet(isPresented: sheetShows) { Text(verbatim: "in the sheet") }
    }
}

@MainActor
@Suite("A status bar the app has emptied, with a sheet up")
struct EmptiedStatusBarUnderSheetTests {
    @Test("The sheet's Escape item isn't drawn, and Escape still closes it", arguments: [true, false])
    func sheetKeepsTheBarEmpty(hidesAll: Bool) {
        let shows = Shows()
        let app = TestApp(width: 60, height: 12) {
            EmptiedBarPage(hidesAll: hidesAll, sheetShows: Binding(get: { shows.value }, set: { shows.value = $0 }))
        }
        // The page empties the bar as it appears, before the sheet is up: under one, a page has a bar of its own.
        #expect(app.screen.contains("page"), "\(app.screen)")
        shows.value = true
        #expect(app.screen.contains("in the sheet"), "\(app.screen)")
        #expect(!app.screen.contains("dismiss"), "\(app.screen)")

        app.press(.escape)
        #expect(!app.screen.contains("in the sheet"), "\(app.screen)")
    }

    @Test("Where the app shows TUI's items, the sheet's Escape item is drawn")
    func sheetNamesEscape() {
        let app = TestApp(width: 60, height: 12) {
            Text(verbatim: "page")
                .toolbar { ToolbarItem(placement: .bottomBar) { StatusBar() } }
                .sheet(isPresented: .constant(true)) { Text(verbatim: "in the sheet") }
        }
        #expect(app.screen.contains("dismiss"), "\(app.screen)")
    }

    @Test("Items that are never displayed don't make a bar")
    func undisplayedItemsTakeNoLine() {
        let state = StatusBarState(appState: AppState())
        state.showSystemItems = false
        state.setItems([StatusBarItem(shortcut: "p", label: "unseen", displayInStatusBar: false) {}])
        #expect(!state.hasItems)
        state.setItems([StatusBarItem(shortcut: "p", label: "seen") {}])
        #expect(state.hasItems)
    }
}

@MainActor
@Observable
private final class Shows {
    var value = false
}
