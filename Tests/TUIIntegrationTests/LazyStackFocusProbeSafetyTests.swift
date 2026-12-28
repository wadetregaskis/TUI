//  🖥️ TUI — A Terminal UI framework for Swift
//  LazyStackFocusProbeSafetyTests.swift
//
//  Safety checks for `_VStackCore.nearestFocusableRow`'s `isFocusWalkProbe`
//  fast path: plain `Text` and `Divider` rows skip drawing during the focus
//  walk without poisoning `RenderCache`, while `GeometryReader`,
//  `ViewThatFits`, link-bearing `Text`, and `onAppear` suppression keep
//  working identically.
//
//  The filler rows are texts of a `String` (`plain(_:)`), never of a literal:
//  a literal is a `LocalizedStringKey`, a text of one may draw a link, and so
//  the probe always draws it. And every run of them is longer than the 16
//  steps a walk takes before its rows are probes at all.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing
import TUIFoundation
import TUITesting

/// A text the probe may skip: of a `String`, so with no localization, which a
/// text of a literal always has.
@MainActor
private func plain(_ string: String) -> Text { Text(string) }

/// The first word of each of the screen's rows that has one.
@MainActor
private func firstWords(_ app: TestApp) -> [String] {
    app.screen.lines.compactMap { $0.split(separator: " ").first.map(String.init) }
}

@MainActor
@Suite("Lazy stack focus probe safety")
struct LazyStackFocusProbeSafetyTests {

    @Test("Tab skips plain text and divider rows and scrolling to them still draws their real text")
    func plainTextAndDividerRowsStillDrawAfterFocusWalk() throws {
        let app = TestApp(width: 40, height: 8) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Button("TopButton") {}.focusID("top")
                    ForEach(0..<40, id: \.self) { index in
                        if index.isMultiple(of: 5) {
                            Divider()
                        } else {
                            plain("Row-\(index)")
                        }
                    }
                    Button("BottomButton") {}.focusID("bottom")
                }
            }
        }
        #expect(app.focusedID == "top")
        app.press(.tab)
        #expect(app.focusedID == "bottom")

        // Scroll back to the middle: every row the walk probed draws what it
        // is, in order, and none is missing or blank.
        app.scroll(.up, by: 3)
        let words = firstWords(app)
        let first = try #require(words.firstIndex { $0.hasPrefix("Row-") }, "\(app.screen.text)")
        let start = try #require(Int(words[first].dropFirst(4)))
        #expect((17..<40).contains(start), "a row past the walk's first 16, which are not probes: \(app.screen.text)")
        #expect(words.count - first >= 6, "a screenful of rows: \(app.screen.text)")
        for (offset, word) in words[first...].enumerated() where start + offset < 40 {
            let index = start + offset
            if index.isMultiple(of: 5) {
                #expect(word.allSatisfy { $0 == "─" }, "row \(index) is a divider: \(app.screen.text)")
            } else {
                #expect(word == "Row-\(index)", "\(app.screen.text)")
            }
        }
    }

    @Test("A GeometryReader row past plain text still registers focus and draws when scrolled into view")
    func geometryReaderRowFindsFocusAndDraws() {
        let app = TestApp(width: 40, height: 8) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Button("Start") {}.focusID("start")
                    ForEach(0..<40, id: \.self) { index in
                        if index == 30 {
                            GeometryReader { proxy in
                                plain("GeoWidth:\(Int(proxy.size.width))")
                            }.frame(height: 1)
                        } else {
                            plain("Filler-\(index)")
                        }
                    }
                    GeometryReader { proxy in
                        if proxy.size.width >= 20 {
                            Button("GeoButton") {}.focusID("geo-btn")
                        } else {
                            plain("TooNarrow")
                        }
                    }.frame(height: 1)
                }
            }
        }
        #expect(app.focusedID == "start")
        app.press(.tab)
        #expect(app.focusedID == "geo-btn")

        // Row 30, the reader the walk probed, is three rows above the screen
        // the button is at the bottom of: scrolled into view, it says the
        // width it was really given, between the rows it stands between.
        app.scroll(.up, by: 2)
        let words = firstWords(app)
        let reader = words.firstIndex { $0.hasPrefix("GeoWidth:") }
        #expect(reader != nil, "\(app.screen.text)")
        if let reader, reader > 0, reader + 1 < words.count {
            #expect(words[reader] == "GeoWidth:39", "the 40 cells less the scroll bar's: \(app.screen.text)")
            #expect(words[reader - 1] == "Filler-29" && words[reader + 1] == "Filler-31", "\(app.screen.text)")
        }
    }

    @Test("A ViewThatFits row past plain text still chooses the fitting branch and registers focus")
    func viewThatFitsRowFindsFocus() {
        let app = TestApp(width: 40, height: 8) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Button("First") {}.focusID("first")
                    ForEach(0..<30, id: \.self) { index in
                        plain("Plain-\(index)")
                    }
                    ViewThatFits(in: .horizontal) {
                        plain(String(repeating: "W", count: 80))
                        Button("FittedButton") {}.focusID("fitted-btn")
                    }
                }
            }
        }
        #expect(app.focusedID == "first")
        app.press(.tab)
        #expect(app.focusedID == "fitted-btn")
        #expect(app.screen.text.contains("FittedButton"), "\(app.screen.text)")
        #expect(!app.screen.text.contains("WWWW"), "the branch that does not fit is not drawn: \(app.screen.text)")
    }

    /// The text with a link is of a literal, as an app writes one, and of
    /// runs: a probe must draw it, or its link is no stop.
    @Test("Link-bearing Text past plain text still registers as a focus stop during the walk")
    func linkBearingTextStillRegistersFocusStop() {
        let app = TestApp(width: 40, height: 8) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Button("Lead") {}.focusID("lead")
                    ForEach(0..<30, id: \.self) { index in
                        plain("Line-\(index)")
                    }
                    Text("Visit [Example](https://example.com)")
                        .linkDisplay(.popover)
                    ForEach(30..<60, id: \.self) { index in
                        plain("Line-\(index)")
                    }
                    Button("Tail") {}.focusID("tail")
                }
            }
        }
        #expect(app.focusedID == "lead")
        app.press(.tab)
        let link = app.focusedID
        #expect(link != "lead" && link != "tail" && link != nil, "the link is the next stop: \(String(describing: link))")
        #expect(app.screen.text.contains("Visit Example"), "and it is drawn, scrolled to: \(app.screen.text)")
        app.press(.tab)
        #expect(app.focusedID == "tail", "the stop after it is 30 plain rows on")
        app.press(.tab, modifiers: .shift)
        #expect(app.focusedID == link, "and back, the walk the other way finds the link again")
    }

    @Test("onAppear on probed off-screen rows does not fire during the focus walk")
    func onAppearDoesNotFireForProbedRows() {
        final class Counter { var hits = 0 }
        let counter = Counter()
        let app = TestApp(width: 40, height: 8) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Button("Top") {}.focusID("top")
                    ForEach(0..<40, id: \.self) { index in
                        plain("Item-\(index)").onAppear {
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
        // And it does appear, once, when it is really drawn.
        app.scroll(.up, by: 5)
        #expect(app.screen.text.contains("Item-20"), "\(app.screen.text)")
        #expect(counter.hits == 1)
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
                        plain("Row-\(index)")
                    }
                    ScrollView {
                        if asOneText {
                            plain(body)
                        } else {
                            VStack(alignment: .leading, spacing: 0) {
                                ForEach(0..<12, id: \.self) { plain("line \($0)") }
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

    /// The inner scroll view's rows on screen: those that begin "line".
    private func innerLines(_ app: TestApp) -> [String] {
        app.screen.lines.compactMap { line in
            let words = line.split(separator: " ")
            guard words.count >= 2, words[0] == "line" else { return nil }
            return "line \(words[1])"
        }
    }

    /// A probe draws with the row's real state where the row has been on
    /// screen. A scroll view takes its content's height from what was drawn,
    /// and holds its offset within it: content drawn as nothing is content
    /// with nowhere to scroll to.
    @Test("A scroll view of plain text keeps its place when a later walk probes it", arguments: [true, false])
    func nestedScrollViewKeepsItsOffsetAcrossAProbe(asOneText: Bool) {
        let body = (0..<12).map { "line \($0)" }.joined(separator: "\n")
        let app = TestApp(width: 40, height: 8) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Button("Start") {}.focusID("start")
                    ForEach(0..<30, id: \.self) { index in
                        plain("Row-\(index)")
                    }
                    ScrollView {
                        if asOneText {
                            plain(body)
                        } else {
                            VStack(alignment: .leading, spacing: 0) {
                                ForEach(0..<12, id: \.self) { plain("line \($0)") }
                            }
                        }
                    }
                    .focusID("inner")
                    .frame(height: 4)
                    Button("End") {}.focusID("end")
                }
            }
        }
        app.press(.tab)
        #expect(app.focusedID == "inner")
        #expect(innerLines(app) == ["line 0", "line 1", "line 2", "line 3"])
        app.press(.down, times: 3)
        let scrolled = innerLines(app)
        #expect(scrolled == ["line 3", "line 4", "line 5", "line 6"])

        // Away, 30 plain rows back, and to it again: the walk forward from
        // "start" reaches the inner view as a probe.
        app.press(.tab, modifiers: .shift)
        #expect(app.focusedID == "start")
        app.press(.tab)
        #expect(app.focusedID == "inner")
        #expect(innerLines(app) == scrolled, "\(app.screen.text)")
    }
}
