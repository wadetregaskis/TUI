//  🖥️ TUI — A Terminal UI framework for Swift
//  CoveredWindowModalFocusTests.swift
//
//  Dismissing a window's sheet while another window covers it restores focus to
//  the pane that presented the sheet once the covered window returns to the front.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIFoundation
import TUITesting

@Observable
@MainActor
private final class CoveredModalModel {
    var sheetOpen = false
    var mountPresenter = true
    var otherClicks = 0
    var siblingClicks = 0
}

private struct PrimaryWindowPage: View {
    let model: CoveredModalModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        HStack(spacing: 4) {
            VStack {
                Button("Other") { model.otherClicks += 1 }
                Button("Cover") { openWindow(id: "cover") }
            }
            .focusSection()

            VStack {
                Button("Sibling") { model.siblingClicks += 1 }
                if model.mountPresenter {
                    Button("Presenter") { model.sheetOpen = true }
                        .sheet(
                            isPresented: Binding(get: { model.sheetOpen }, set: { model.sheetOpen = $0 })
                        ) {
                            VStack {
                                Button("InsideSheet") {}
                            }
                            .focusSection()
                        }
                }
            }
            .focusSection()
        }
    }
}

private struct CoverWindowPage: View {
    var body: some View {
        Button("CloseCover") {}
    }
}

private struct CoveredModalApp: App {
    let model: CoveredModalModel?

    init() { self.model = nil }
    init(model: CoveredModalModel) { self.model = model }

    var body: some Scene {
        WindowGroup {
            if let model { PrimaryWindowPage(model: model) }
        }
        Window("Cover", id: "cover") {
            CoverWindowPage()
        }
    }
}

@MainActor
@Suite("Covered window restores focus to its dismissed modal's presenting section")
struct CoveredWindowModalFocusTests {
    @Test(
        "Dismissing a sheet while its window is covered returns focus to the presenting section, not section 0",
        arguments: [true, false])
    func coveredSheetDismissalRestoresPresentingSection(keepsPresenterMounted: Bool) throws {
        let model = CoveredModalModel()
        let app = TestApp(CoveredModalApp(model: model), width: 60, height: 14)
        var now: Int64 = 0
        func step(_ ticks: Int = 2) {
            for _ in 0..<ticks {
                now += 16_666_667
                app.frame(atNanos: now)
            }
        }

        step()
        // Move focus into the right section first without triggering NR-CLICKFOCUS from the left
        // section to "Presenter", then move to "Presenter" and open its sheet.
        try app.click("Sibling")
        model.siblingClicks = 0
        app.send(KeyEvent(key: .tab))
        step()
        app.send(KeyEvent(key: .enter))
        step(2)
        #expect(model.sheetOpen, "Return on Presenter should open the sheet:\n\(app.screen)")
        #expect(app.screen.contains("InsideSheet"), "sheet should be visible:\n\(app.screen)")

        // Open the covering window in front of Window 1.
        app.scenes.open(WindowTarget(id: "cover"))
        step(2)
        #expect(app.scenes.windows.count == 2)
        #expect(app.screen.contains("CloseCover"), "covering window should be in front:\n\(app.screen)")

        // Dismiss the behind-window's sheet (and optionally unmount the presenter) while covered.
        model.sheetOpen = false
        model.mountPresenter = keepsPresenterMounted
        step(2)

        // Close the covering window -> Window 1 returns to front.
        app.send(KeyEvent(key: .escape))
        step(3)
        #expect(app.scenes.windows.count == 1)

        // Pressing Return must stay in the right section rather than jumping to "Other" in the left section.
        app.send(KeyEvent(key: .enter))
        step(2)
        if !keepsPresenterMounted {
            #expect(model.siblingClicks == 1, "expected focus on Sibling in right section, got otherClicks=\(model.otherClicks)\n\(app.screen)")
            #expect(model.otherClicks == 0)
        } else {
            #expect(model.sheetOpen, "expected focus back on Presenter in right section, got otherClicks=\(model.otherClicks)\n\(app.screen)")
            #expect(model.otherClicks == 0)
        }
    }
}
