//  🖥️ TUI — A Terminal UI framework for Swift
//  TabViewPageStyleTests.swift
//
//  `.tabViewStyle(.page)`: one page at a time, a row of dots beneath, and ←/→
//  turning the page while the dots have the focus.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

@testable import TUIFoundation
import TUITabs
import TUITesting

/// The page the tab view shows, read and written by the tests.
@Observable
private final class Pages: @unchecked Sendable {
    var page = 0
}

/// Three pages, the second with a button on it, in the paging style.
private struct Pager: View {
    let pages: Pages
    var indexDisplayMode = PageTabViewStyle.IndexDisplayMode.automatic
    var count = 3
    var secondDisabled = false

    var body: some View {
        @Bindable var pages = pages
        TabView(selection: $pages.page) {
            ForEach(0..<count, id: \.self) { index in
                Tab("Title\(index)", value: index) {
                    VStack {
                        Text("PAGE \(index)")
                        if index == 1 { Button("Go") {} }
                    }
                }
                .disabled(secondDisabled && index == 1)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: indexDisplayMode))
    }
}

@MainActor
@Suite("A tab view in the page style shows one page at a time and turns it with the arrows")
struct TabViewPageStyleTests {
    private func app(_ pager: Pager, width: Int = 40, height: Int = 8) -> TestApp {
        TestApp(width: width, height: height) { pager }
    }

    @Test("One page, no strip of titles, and a dot for each page beneath it")
    func drawsOnePage() {
        let app = app(Pager(pages: Pages()))
        let text = app.screen.text
        #expect(text.contains("PAGE 0") && !text.contains("PAGE 1") && !text.contains("PAGE 2"), "\(text)")
        #expect(!text.contains("Title"), "a paging tab view drew its strip:\n\(text)")
        #expect(text.contains("● ○ ○"), "\(text)")
    }

    @Test("Tab reaches the dots, and → and ← turn the page, stopping at the ends")
    func arrowsTurnThePage() {
        let pages = Pages()
        let app = app(Pager(pages: pages))
        app.press(.tab)
        #expect(app.focusedID != nil)
        app.press(.right)
        #expect(pages.page == 1)
        #expect(app.screen.contains("PAGE 1") && app.screen.contains("○ ● ○"), "\(app.screen.text)")
        app.press(.right, times: 3)
        #expect(pages.page == 2, "the last page turned past the end")
        app.press(.left)
        #expect(pages.page == 1)
        #expect(app.screen.contains("PAGE 1"), "\(app.screen.text)")
    }

    @Test("The arrows step over a disabled page")
    func disabledPageIsSteppedOver() {
        let pages = Pages()
        let app = app(Pager(pages: pages, secondDisabled: true))
        app.press(.tab)
        app.press(.right)
        #expect(pages.page == 2)
    }

    @Test("The selection binding turns the page, and the dots follow it")
    func bindingTurnsThePage() {
        let pages = Pages()
        let app = app(Pager(pages: pages))
        pages.page = 2
        #expect(app.screen.contains("PAGE 2") && app.screen.contains("○ ○ ●"), "\(app.screen.text)")
    }

    @Test("Automatic shows the dots only for more than one page; always shows them for one; never hides them")
    func indexDisplayModes() {
        let one = app(Pager(pages: Pages(), count: 1))
        #expect(!one.screen.contains("●"), "\(one.screen.text)")
        let always = app(Pager(pages: Pages(), indexDisplayMode: .always, count: 1))
        #expect(always.screen.contains("●"), "\(always.screen.text)")
        // Beside a button, which takes the focus first: the tab view, a stop
        // while its page holds nothing to focus, does not take it by itself.
        let never = TestApp(width: 40, height: 10) {
            VStack {
                Button("Elsewhere") {}
                Pager(pages: Pages(), indexDisplayMode: .never)
            }
        }
        #expect(!never.screen.contains("●") && !never.screen.contains("○"), "\(never.screen.text)")
        #expect(never.screen.contains("PAGE 0"), "\(never.screen.text)")
    }

    @Test("With the dots hidden, a page with nothing to focus makes the tab view the Tab stop, its dots over the page")
    func hiddenIndexOverAnEmptyPage() {
        let pages = Pages()
        let app = app(Pager(pages: pages, indexDisplayMode: .never))
        app.press(.tab)
        #expect(app.focusedID != nil, "a keyboard could not reach the pages")
        // The focus shows as the dots, over the page's bottom row.
        #expect(app.screen.contains("● ○ ○"), "\(app.screen.text)")
        app.press(.right)
        #expect(pages.page == 1)
        // The second page has a button, which takes the focus off the tab
        // view: the dots go, and the arrows turn the page from the button.
        app.press(.tab)
        #expect(!app.screen.contains("●") && !app.screen.contains("○"), "\(app.screen.text)")
        app.press(.right)
        #expect(pages.page == 2)
        // And the third, with nothing to focus, gives the focus back to the tab view.
        #expect(app.screen.contains("○ ○ ●"), "\(app.screen.text)")
        app.press(.left, times: 2)
        #expect(pages.page == 0)
    }

    @Test("A disabled paging tab view is no Tab stop, and the arrows turn nothing")
    func disabledTabView() {
        let pages = Pages()
        let app = TestApp(width: 40, height: 8) { Pager(pages: pages).disabled(true) }
        app.press(.tab)
        #expect(app.focusedID == nil, "focused \(String(describing: app.focusedID))")
        app.press(.right)
        #expect(pages.page == 0)
    }

    @Test("A foreground style on the tab view reaches the page")
    func foregroundStyleReachesThePage() {
        let app = TestApp(width: 40, height: 8) { Pager(pages: Pages()).foregroundStyle(Color.rgb(200, 10, 10)) }
        #expect(app.screen.style(of: "PAGE 0")?.foreground == .rgb(red: 200, green: 10, blue: 10))
    }

    @Test("The focus stays on the dots as the pages turn under it")
    func focusStaysOnTheDots() {
        let app = app(Pager(pages: Pages()))
        app.press(.tab)
        let dots = app.focusedID
        app.press(.right)
        #expect(app.focusedID == dots)
        app.press(.right)
        #expect(app.focusedID == dots)
    }

    @Test("A control on a page that turns away gives the focus up to the dots")
    func focusRecoversWhenThePageTurnsAway() {
        let pages = Pages()
        let app = app(Pager(pages: pages))
        app.press(.tab)
        let dots = app.focusedID
        #expect(dots != nil)
        // The second page has a button: the next Tab stop.
        pages.page = 1
        #expect(app.screen.contains("PAGE 1"))
        app.press(.tab)
        let button = app.focusedID
        #expect(button != nil && button != dots)
        pages.page = 0
        #expect(app.screen.contains("PAGE 0"))
        #expect(app.focusedID == dots, "focused \(String(describing: app.focusedID))")
        // And the keys still turn the page from where it landed.
        app.press(.right)
        #expect(pages.page == 1)
    }

    @Test("Pages narrower than their dots row still size wide enough in an HStack to show every dot")
    func narrowPagesInHStackKeepAllDots() {
        let app = TestApp(width: 40, height: 6) {
            HStack(spacing: 1) {
                TabView(selection: .constant(0)) {
                    Tab("One", value: 0) { Text("A") }
                    Tab("Two", value: 1) { Text("B") }
                    Tab("Three", value: 2) { Text("C") }
                }
                .tabViewStyle(.page)
                Text("|")
            }
        }
        #expect(app.screen.contains("● ○ ○"), "\(app.screen.text)")
        #expect(app.screen.contains("|"), "\(app.screen.text)")
    }

    @Test("A focused tab view's dots over a narrow page stay within its width, and the width keeps them")
    func focusDotsOverANarrowPageStayWithinTheTabView() {
        let app = TestApp(width: 40, height: 6) {
            HStack(spacing: 0) {
                TabView(selection: .constant(0)) {
                    Tab("One", value: 0) { Text("A") }
                    Tab("Two", value: 1) { Text("B") }
                    Tab("Three", value: 2) { Text("C") }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                Text("XYZ")
            }
        }
        app.press(.tab)
        #expect(app.focusedID != nil, "a keyboard could not reach the pages")
        // The pages are one cell wide, yet the tab view keeps the cells its
        // dots take when the focus shows them, so they are drawn whole and
        // over nothing beside it.
        #expect(app.screen.contains("● ○ ○"), "\(app.screen.text)")
        #expect(app.screen.contains("XYZ"), "\(app.screen.text)")
    }

    @Test("A narrow frame with many pages keeps the selected dot on screen")
    func manyPagesInNarrowFrameKeepSelectedDotOnScreen() {
        let pages = Pages()
        pages.page = 10
        let app = TestApp(width: 13, height: 6) {
            Pager(pages: pages, count: 12)
        }
        #expect(app.screen.contains("●"), "selected dot clipped off screen:\n\(app.screen.text)")
    }

    @Test("Unfilled page dots contrast against the enclosing surface rather than the root page")
    func unfilledDotsContrastAgainstEnclosingSurface() throws {
        @MainActor func makePager() -> some View {
            TabView(selection: .constant(0)) {
                Tab("One", value: 0) { Text("PAGE 0") }
                Tab("Two", value: 1) { Text("PAGE 1") }
            }
            .tabViewStyle(.page)
            .indexViewStyle(.page(backgroundDisplayMode: .never))
        }
        let rootApp = TestApp(width: 30, height: 6) { makePager() }
        let lightApp = TestApp(width: 30, height: 6) {
            makePager().environment(\.surfaceBackground, .rgb(245, 245, 245))
        }
        let rootFg = try #require(rootApp.screen.style(of: "●")?.foreground)
        let lightFg = try #require(lightApp.screen.style(of: "●")?.foreground)
        #expect(lightFg != rootFg, "dot ignored enclosingSurface: \(lightFg)")
        if case .rgb(let r, let g, let b) = lightFg {
            #expect(max(r, max(g, b)) < 180, "expected dark dot on light surface, got \(lightFg)")
        }
    }

    @Test("Clicking a page dot selects its page and focuses the tab view, while disabled pages ignore the selection")
    func clickingDotsTurnsThePage() throws {
        let pages = Pages()
        let app = app(Pager(pages: pages))
        let dotsRow = try #require(app.screen.lines.firstIndex { $0.contains("● ○ ○") })
        let line = app.screen.lines[dotsRow]
        let thirdCol = line.distance(
            from: line.startIndex, to: try #require(line.range(of: "○", options: .backwards)).lowerBound)
        app.click(at: CellPoint(x: thirdCol, y: dotsRow))
        #expect(pages.page == 2, "clicking third dot did not select page 2:\n\(app.screen)")
        #expect(app.focusedID != nil, "clicking a dot should focus the page tab view")

        let firstCol = app.screen.lines[dotsRow].distance(
            from: app.screen.lines[dotsRow].startIndex,
            to: try #require(app.screen.lines[dotsRow].range(of: "○")).lowerBound)
        app.click(at: CellPoint(x: firstCol, y: dotsRow))
        #expect(pages.page == 0, "clicking first dot did not select page 0:\n\(app.screen)")
    }

    @Test("Focusing a page tab view shows breathing ◀ ▶ arrows around the dots so focus is unmistakable in 256-colour Green")
    func focusedPageDotsShowArrows() {
        let pages = Pages()
        let app = TestApp(width: 40, height: 10) {
            VStack {
                Button("Before") {}
                Pager(pages: pages)
            }
        }
        #expect(!app.screen.contains("◀") && !app.screen.contains("▶"), "unfocused page dots should not draw arrows")
        app.press(.tab)
        #expect(
            app.screen.contains("◀ ● ○ ○ ▶"),
            "focused page dots must frame the dots with ◀ ▶ arrows:\n\(app.screen)")
    }
}
