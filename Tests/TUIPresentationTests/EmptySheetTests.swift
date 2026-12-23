//  🖥️ TUI — A Terminal UI framework for Swift
//  EmptySheetTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
@testable import TUIPresentation
import TUITesting
@testable import TUITestSupport

/// A sheet whose content draws nothing is still a sheet: it is drawn, blank,
/// over the dimmed page.
///
/// The common slip is `.sheet(isPresented:) { if let item { Detail(item) } }`
/// with nothing in `item` yet. The presenter took the keyboard and the page's
/// clicks before it knew there was nothing to draw, and then drew nothing: the
/// page looked as it had, and answered to nothing but Escape.
@MainActor
@Suite("A sheet with nothing in it", .rendersEnglishUI)
struct EmptySheetTests {
    private static let width = 40
    private static let height = 16

    /// A page of filler under a sheet that has something to show only when
    /// `item` does.
    private struct Page: View {
        var item: String?
        var detent: PresentationDetent?
        var presented = true

        var body: some View {
            VStack(spacing: 0) {
                ForEach(0..<EmptySheetTests.height, id: \.self) { _ in
                    Text(String(repeating: "x", count: EmptySheetTests.width))
                }
            }
            .sheet(isPresented: .constant(presented)) { sheet }
        }

        @ViewBuilder private var sheet: some View {
            let content = Group {
                if let item { Text(item) }
            }
            if let detent {
                content.presentationDetents([detent])
            } else {
                content
            }
        }
    }

    private func harness() -> InputChainHarness {
        InputChainHarness(width: Self.width, height: Self.height) { environment in
            environment.terminalWidth = Self.width
            environment.overlayContentHeight = Self.height
        }
    }

    /// The sheet's layer after two frames of `page`, if it drew one.
    private func sheet(_ page: Page) -> OverlayLayer? {
        let harness = harness()
        harness.frame(page)
        return harness.frame(page).overlays.first { $0.level == .modal }
    }

    @Test("An empty sheet is drawn, blank, and dims the page")
    func emptySheetIsDrawn() throws {
        let layer = try #require(sheet(Page()), "nothing was drawn over the page")
        #expect(layer.dimsBackground, "the page under it is not dimmed")
        let size = "\(layer.content.width)x\(layer.content.height)"
        #expect(layer.content.width >= 8 && layer.content.height >= 2, "\(size)")
        #expect(layer.content.width <= 20 && layer.content.height <= 6, "a small sheet, not the page's size: \(size)")
        #expect(layer.content.lines.allSatisfy { $0.stripped.allSatisfy { $0 == " " } }, "it is blank")
    }

    @Test("An empty sheet with a detent is the detent's height")
    func emptySheetTakesItsDetent() throws {
        let layer = try #require(sheet(Page(detent: .height(7))), "nothing was drawn over the page")
        #expect(layer.content.height == 7, "\(layer.content.height) rows")
    }

    @Test("Content that arrives is drawn at its own size")
    func contentReplacesTheBlank() throws {
        let layer = try #require(sheet(Page(item: "ready")))
        #expect(layer.content.lines.map(\.stripped) == ["ready"])
    }

    /// At a size where a sheet is smaller than the screen. (In a terminal as
    /// small as 40 by 16 a sheet has the whole screen, empty or not.)
    @Test("In an app an empty sheet veils the page and holds the keyboard, and Escape dismisses it")
    func emptySheetInAnApp() {
        let app = TestApp(width: 120, height: 40) { AppPage() }
        let before = app.screen.text
        let ink = app.screen.style(of: "xxxx")?.foreground
        app.press(.enter)
        // The page is veiled, as under any sheet. It stood as it was, with
        // nothing to say that a sheet was up.
        #expect(app.screen.contains("xxxx"))
        #expect(app.screen.style(of: "xxxx")?.foreground != ink, "the page is not veiled")
        // The page's button is under the sheet: Return does not reach it.
        app.press(.enter)
        #expect(!app.screen.contains("pressed"))
        app.press(.escape)
        #expect(app.screen.text == before, "Escape did not put the page back")
        #expect(app.screen.style(of: "xxxx")?.foreground == ink)
    }

    /// A page whose first button opens a sheet with nothing in it.
    private struct AppPage: View {
        @State private var shown = false
        @State private var pressed = false
        private let item: String? = nil

        var body: some View {
            VStack(spacing: 0) {
                Button("Open") {
                    if shown { pressed = true }
                    shown = true
                }
                if pressed { Text("pressed") }
                ForEach(0..<12, id: \.self) { _ in
                    Text(String(repeating: "x", count: 40))
                }
            }
            .sheet(isPresented: $shown) {
                if let item { Text(item) }
            }
        }
    }
}
