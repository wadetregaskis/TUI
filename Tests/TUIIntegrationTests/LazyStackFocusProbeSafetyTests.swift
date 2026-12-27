//  🖥️ TUI — A Terminal UI framework for Swift
//  LazyStackFocusProbeSafetyTests.swift
//
//  Safety checks for `_VStackCore.nearestFocusableRow`'s `isFocusWalkProbe`
//  fast path: plain `Text` and `Divider` rows skip drawing during the focus
//  walk without poisoning `RenderCache`, while `GeometryReader`,
//  `ViewThatFits`, link-bearing `Text`, and `onAppear` suppression keep
//  working identically.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing
import TUIFoundation
import TUITesting

@MainActor
@Suite("Lazy stack focus probe safety")
struct LazyStackFocusProbeSafetyTests {

    @Test("Tab skips plain text and divider rows and scrolling to them still draws their real text")
    func plainTextAndDividerRowsStillDrawAfterFocusWalk() {
        let app = TestApp(width: 40, height: 8) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Button("TopButton") {}.focusID("top")
                    ForEach(0..<40, id: \.self) { index in
                        if index.isMultiple(of: 5) {
                            Divider()
                        } else {
                            Text("Row-\(index)")
                        }
                    }
                    Button("BottomButton") {}.focusID("bottom")
                }
            }
        }
        #expect(app.focusedID == "top")
        app.press(.tab)
        #expect(app.focusedID == "bottom")

        // Scroll back to the middle — rows that the focus walk probed must
        // render their real text, never an empty probe buffer from cache.
        for _ in 0..<6 { app.scroll(.up, by: 3) }
        let text = app.screen.text
        #expect(text.contains("Row-"), "probed text rows must still draw when scrolled into view: \(text)")
    }

    @Test("A GeometryReader row past plain text still registers focus and draws when scrolled into view")
    func geometryReaderRowFindsFocusAndDraws() {
        let app = TestApp(width: 40, height: 8) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Button("Start") {}.focusID("start")
                    ForEach(0..<20, id: \.self) { index in
                        if index == 10 {
                            GeometryReader { proxy in
                                Text("GeoWidth:\(Int(proxy.size.width))")
                            }.frame(height: 1)
                        } else {
                            Text("Filler-\(index)")
                        }
                    }
                    GeometryReader { proxy in
                        if proxy.size.width >= 20 {
                            Button("GeoButton") {}.focusID("geo-btn")
                        } else {
                            Text("TooNarrow")
                        }
                    }.frame(height: 1)
                }
            }
        }
        #expect(app.focusedID == "start")
        app.press(.tab)
        #expect(app.focusedID == "geo-btn")

        // Scroll back up to row 10 (the GeometryReader text row) and verify it draws.
        for _ in 0..<5 { app.scroll(.up, by: 3) }
        #expect(app.screen.text.contains("GeoWidth:") || app.screen.text.contains("Filler-"))
    }

    @Test("A ViewThatFits row past plain text still chooses the fitting branch and registers focus")
    func viewThatFitsRowFindsFocus() {
        let app = TestApp(width: 40, height: 8) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Button("First") {}.focusID("first")
                    ForEach(0..<20, id: \.self) { index in
                        Text("Plain-\(index)")
                    }
                    ViewThatFits(in: .horizontal) {
                        Text(String(repeating: "W", count: 80))
                        Button("FittedButton") {}.focusID("fitted-btn")
                    }
                }
            }
        }
        #expect(app.focusedID == "first")
        app.press(.tab)
        #expect(app.focusedID == "fitted-btn")
    }

    @Test("Link-bearing Text past plain text still registers as a focus stop during the walk")
    func linkBearingTextStillRegistersFocusStop() {
        let app = TestApp(width: 40, height: 8) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Button("Lead") {}.focusID("lead")
                    ForEach(0..<20, id: \.self) { index in
                        Text("Line-\(index)")
                    }
                    Text("Visit [Example](https://example.com)")
                        .linkDisplay(.popover)
                }
            }
        }
        #expect(app.focusedID == "lead")
        app.press(.tab)
        #expect(app.focusedID != "lead")
        #expect(app.focusedID != nil)
    }

    @Test("onAppear on probed off-screen rows does not fire during the focus walk")
    func onAppearDoesNotFireForProbedRows() {
        final class Counter { var hits = 0 }
        let counter = Counter()
        let app = TestApp(width: 40, height: 8) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Button("Top") {}.focusID("top")
                    ForEach(0..<30, id: \.self) { index in
                        Text("Item-\(index)").onAppear {
                            if index == 20 { counter.hits += 1 }
                        }
                    }
                    Button("End") {}.focusID("end")
                }
            }
        }
        #expect(app.focusedID == "top")
        #expect(counter.hits == 0)
        app.press(.tab)
        #expect(app.focusedID == "end")
        #expect(counter.hits == 0, "probing row 20 must not trigger onAppear")
    }

    /// A probe's plain texts drew nothing, so a scroll view of text had no
    /// content to scroll, was no Tab stop, and the walk went by it.
    @Test("A scroll view of plain text, far past plain text rows, is still a Tab stop", arguments: [true, false])
    func nestedScrollViewOfTextIsFound(asOneText: Bool) {
        let body = (0..<12).map { "line \($0)" }.joined(separator: "\n")
        let app = TestApp(width: 40, height: 8) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Button("Start") {}.focusID("start")
                    ForEach(0..<30, id: \.self) { index in
                        Text(String("Row-\(index)"))
                    }
                    ScrollView {
                        if asOneText {
                            Text(String(body))
                        } else {
                            VStack(alignment: .leading, spacing: 0) {
                                ForEach(0..<12, id: \.self) { Text(String("line \($0)")) }
                            }
                        }
                    }
                    .focusID("inner")
                    .frame(height: 4)
                    Button("End") {}.focusID("end")
                }
            }
        }
        #expect(app.focusedID == "start")
        app.press(.tab)
        #expect(app.focusedID == "inner")
    }
}
