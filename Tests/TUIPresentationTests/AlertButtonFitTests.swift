//  🖥️ TUI — A Terminal UI framework for Swift
//  AlertButtonFitTests.swift
//
//  An alert whose buttons do not fit its box on one row stacks them, so every
//  button is drawn and every stop in the Tab ring is a button on screen.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
@testable import TUIPresentation
@testable import TUITestSupport

@MainActor
@Suite("An alert's buttons that do not fit a row", .rendersEnglishUI)
struct AlertButtonFitTests {
    private final class Log { var runs: [String] = [] }

    nonisolated private static let five = ["Save All", "Save", "Review Changes…", "Don't Save", "Cancel"]
    nonisolated private static let three = ["Cancel", "Don't Save", "Save Changes"]

    /// A page under an alert of `titles`' buttons: the five of
    /// ``five``, the three of ``three``, or Cancel and OK.
    @ViewBuilder private func page(_ titles: [String], log: Log) -> some View {
        let base = Text("PAGE")
        let message = Text("Save the changes before closing?")
        switch titles {
        case Self.five:
            base.alert("Unsaved changes", isPresented: .constant(true)) {
                Button("Save All") { log.runs.append("Save All") }
                Button("Save") { log.runs.append("Save") }
                Button("Review Changes…") { log.runs.append("Review Changes…") }
                Button("Don't Save", role: .destructive) { log.runs.append("Don't Save") }
                Button("Cancel", role: .cancel) { log.runs.append("Cancel") }
            } message: {
                message
            }
        case Self.three:
            base.alert("Unsaved changes", isPresented: .constant(true)) {
                Button("Cancel", role: .cancel) { log.runs.append("Cancel") }
                Button("Don't Save", role: .destructive) { log.runs.append("Don't Save") }
                Button("Save Changes") { log.runs.append("Save Changes") }
            } message: {
                message
            }
        default:
            base.alert("Unsaved changes", isPresented: .constant(true)) {
                Button("Cancel", role: .cancel) { log.runs.append("Cancel") }
                Button("OK") { log.runs.append("OK") }
            } message: {
                message
            }
        }
    }

    private func harness(width: Int, height: Int) -> InputChainHarness {
        InputChainHarness(width: width, height: height) { environment in
            environment.terminalWidth = width
            environment.overlayContentHeight = height
        }
    }

    /// The alert's rows, as drawn, after two frames.
    private func rows(_ titles: [String], width: Int, height: Int) throws -> [String] {
        let harness = harness(width: width, height: height)
        let log = Log()
        harness.frame(page(titles, log: log))
        let layer = try #require(harness.frame(page(titles, log: log)).overlays.first { $0.level == .alert })
        #expect(layer.content.width <= width)
        return layer.content.lines.map(\.stripped)
    }

    @Test(
        "Every button's title is drawn",
        arguments: [(five, 80, 24), (three, 40, 24)] as [([String], Int, Int)])
    func everyTitleDrawn(titles: [String], width: Int, height: Int) throws {
        let rows = try rows(titles, width: width, height: height)
        for title in titles {
            #expect(rows.contains { $0.contains(title) }, "\(title) is not drawn at \(width) wide: \(rows)")
        }
    }

    @Test("Buttons that fit stay on one row")
    func fittingRowStays() throws {
        let rows = try rows(["Cancel", "OK"], width: 80, height: 24)
        #expect(rows.contains { $0.contains("Cancel") && $0.contains("OK") }, "\(rows)")
    }

    @Test(
        "Every stop in the Tab ring runs a button that is drawn",
        arguments: [(five, 80, 24), (three, 40, 24)] as [([String], Int, Int)])
    func everyStopDrawn(titles: [String], width: Int, height: Int) throws {
        let drawn = try rows(titles, width: width, height: height)
        var reached: Set<String> = []
        for presses in 0..<titles.count {
            let harness = harness(width: width, height: height)
            let log = Log()
            harness.frame(page(titles, log: log))
            harness.frame(page(titles, log: log))
            for _ in 0..<presses {
                harness.press(KeyEvent(key: .tab))
                harness.frame(page(titles, log: log))
            }
            harness.press(KeyEvent(key: .enter))
            let ran = try #require(log.runs.first, "Return ran nothing after \(presses) Tabs")
            reached.insert(ran)
            // Its default button: the first that is not Cancel, unless that
            // is destructive (``three``'s Don't Save), when it opens on Cancel.
            let opening = titles == Self.five ? "Save All" : "Cancel"
            if presses == 0 { #expect(ran == opening, "stacked, the alert still opens on \(opening), as its row does") }
            #expect(drawn.contains { $0.contains(ran) }, "Tab reached \(ran), which is not drawn: \(drawn)")
        }
        #expect(reached == Set(titles), "the ring reaches every button")
    }
}
