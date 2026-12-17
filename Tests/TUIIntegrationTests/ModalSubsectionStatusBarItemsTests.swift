//  🖥️ TUI — A Terminal UI framework for Swift
//  ModalSubsectionStatusBarItemsTests.swift
//
//  Created by LAYERED.work
//  License: MIT

import Observation
import Testing

import TUIApp
import TUIChrome
import TUIFoundation
import TUIPresentation
import TUITesting

@MainActor
@Observable
private final class ModalStatusBarModel {
    var presented = true
    var refreshed = 0
    var pageHit = 0
}

private struct ModalStatusBarHostApp: App {
    let model: ModalStatusBarModel?

    init() { model = nil }

    init(model: ModalStatusBarModel) { self.model = model }

    var body: some Scene {
        WindowGroup {
            if let model {
                VStack {
                    Button("PageBtn") {}
                }
                .statusBarItems {
                    StatusBarItem(shortcut: "p", label: "page-act") { model.pageHit += 1 }
                }
                .toolbar {
                    ToolbarItem(placement: .bottomBar) { StatusBar() }
                }
                .sheet(isPresented: Binding(get: { model.presented }, set: { model.presented = $0 })) {
                    VStack(alignment: .leading, spacing: 1) {
                        Button("OuterBtn") {}
                        VStack(alignment: .leading, spacing: 1) {
                            Text(verbatim: "Sheet Body")
                            Button("InnerBtn") {}
                        }
                        .statusBarItems {
                            StatusBarItem(shortcut: "r", label: "refresh-inner") { model.refreshed += 1 }
                        }
                        .focusSection("sheet-inner")
                    }
                }
            }
        }
    }
}

@MainActor
@Suite("Modal focus sub-sections publish and trigger their status bar items")
struct ModalSubsectionStatusBarItemsTests {

    @Test("Status bar items on a focusSection inside a sheet show, fire, and keep Escape dismissal")
    func sheetFocusSubsectionStatusBarItemsWork() {
        let model = ModalStatusBarModel()
        let app = TestApp(ModalStatusBarHostApp(model: model), width: 60, height: 14)

        #expect(app.screen.contains("Sheet Body"))
        #expect(!app.screen.contains("refresh-inner"), "precondition: outer section active before Tab:\n\(app.screen)")

        app.press(.tab)
        #expect(app.screen.contains("refresh-inner"), "inner modal focusSection status bar item missing:\n\(app.screen)")
        #expect(!app.screen.contains("page-act"), "background page status bar item leaked into sheet:\n\(app.screen)")

        app.press(.character("r"))
        #expect(model.refreshed == 1, "inner modal focusSection status bar shortcut did not fire")

        app.press(.character("p"))
        #expect(model.pageHit == 0, "background page status bar shortcut fired behind modal")

        app.press(.escape)
        #expect(!model.presented, "Escape should still dismiss the sheet")
    }
}
