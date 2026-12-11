//  🖥️ TUI — A Terminal UI framework for Swift
//  SubtreeLocaleControlsTests.swift
//
//  TUI's built-in chrome inside a view subtree — empty lists and tables, a
//  table's Copy and column menus, a text editor's find bar, a navigation
//  stack's Back button and a dismissal confirmation's implicit Cancel —
//  follows `.environment(\.locale, _)`.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

import TUI
@testable import TUIAppTestSupport
@testable import TUITesting
@testable import TUITestSupport

@MainActor
@Suite("Built-in control chrome follows a subtree's locale", .rendersEnglishUI)
struct SubtreeLocaleControlsTests {
    private func frame(_ app: TestApp, _ now: inout Int64) {
        now += 16_666_667
        app.frame(atNanos: now)
    }

    private struct DismissalDialogPage: View {
        @State private var showingSheet = true

        var body: some View {
            Text("Base")
                .sheet(isPresented: $showingSheet) {
                    Text("Edited")
                        .dismissalConfirmationDialog("Discard?", shouldPresent: true) {
                            Button("Discard", role: .destructive) {}
                        }
                        .environment(\.locale, Locale(identifier: "de"))
                }
        }
    }

    private struct DismissalDialogApp: App {
        var body: some Scene {
            WindowGroup { DismissalDialogPage() }
        }
    }

    @Test("A dismissalConfirmationDialog's implicit Cancel follows the subtree's locale")
    func dismissalConfirmationImplicitCancel() {
        var now: Int64 = 0
        let app = TestApp(DismissalDialogApp(), width: 50, height: 14)
        frame(app, &now)
        frame(app, &now)
        app.send(KeyEvent(key: .escape))
        frame(app, &now)
        let screen = app.screen.lines.joined(separator: "\n")
        #expect(screen.contains("Abbrechen"), "\(screen)")
        #expect(!screen.contains("Cancel"), "\(screen)")
    }
}
