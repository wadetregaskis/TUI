//  🖥️ TUI — A Terminal UI framework for Swift
//  MenuBarBesideAnimationTests.swift
//
//  The menu bar holds still while the page animates. A `PhaseAnimator`'s each
//  step is a `withAnimation`, and the pass that shows it carries that
//  animation in its transaction — the whole pass, the menu bar's walk
//  included. The bar drew every title at ONE identity, so a stack's glide
//  (`ChildGlide`) kept there was every title's: each title animated from the
//  one drawn before it, and the last title's trailing cell, five columns in,
//  drew a blank over the fifth column of each title for the frames the glide
//  ran (the owner, 2026-10-28, #38: the `E` of "TUI Example" and the `o` of
//  "Window" on the Example's Animation page).
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
import TUICommands
@testable import TUICore
import TUIEffects
import TUIMenus
import TUITesting

/// A dot cycling between three places for as long as it is drawn — each step
/// a `withAnimation` of its own — under a menu bar whose titles each have a
/// letter in their fifth column: "Example" and "Windows" after the last
/// title's `" Help "`, whose trailing cell is there.
private struct CyclingUnderMenuBar: App {
    init() {}
    var body: some Scene {
        WindowGroup {
            VStack(alignment: .leading) {
                PhaseAnimator([0, 8, 16, 8]) { position in
                    Text("●").offset(x: position)
                } animation: { _ in
                    .easeInOut(duration: 0.4)
                }
                .frame(width: 18, alignment: .leading)

                Menu("Actions") {
                    Button("Run Now") {}
                }
            }
        }
        .commandsRemoved()
        .commands {
            CommandMenu("Example") { Button("One") {} }
            CommandMenu("Windows") { Button("Two") {} }
            CommandMenu("Help") { Button("Three") {} }
        }
    }
}

@MainActor
@Suite("The menu bar beside an animation", .serialized)
struct MenuBarBesideAnimationTests {
    @Test("A page's repeating animation never changes a cell of the menu bar's titles")
    func titlesHoldStill() throws {
        let app = TestApp(CyclingUnderMenuBar(), width: 60, height: 8)
        app.frame(atNanos: 0)
        let first = app.screen.styledLines[0].stripped
        #expect(first.contains(" Example  Windows  Help "), "\(first)")
        // Two seconds of 60 Hz frames: four steps and more of the cycle, each
        // a pass carrying its animation.
        var rows: [String] = [first]
        for step in 1...120 {
            app.frame(atNanos: Int64(step) * 16_666_667)
            let row = app.screen.styledLines[0].stripped
            if row != rows.last { rows.append(row) }
        }
        #expect(rows.count == 1, "the titles changed: \(rows)")
    }

    @Test("An open menu bar menu and a page pop-up Menu hold their exact width across PhaseAnimator steps")
    func openMenuWidthHoldsStill() throws {
        let app = TestApp(CyclingUnderMenuBar(), width: 60, height: 12)
        app.frame(atNanos: 0)
        try app.click(" Example ")
        app.frame(atNanos: 16_666_667)

        func openMenuWidth() -> Int? {
            for line in app.screen.lines.dropFirst() {
                if let left = line.firstIndex(of: "╰"),
                    let right = line[left...].firstIndex(of: "╯")
                {
                    return line.distance(from: left, to: right) + 1
                }
            }
            return nil
        }

        let initialWidth = try #require(openMenuWidth(), "expected open menu border in:\n\(app.screen.text)")
        var observedWidths: Set<Int> = [initialWidth]
        for step in 2...120 {
            app.frame(atNanos: Int64(step) * 16_666_667)
            if let width = openMenuWidth() {
                observedWidths.insert(width)
            }
        }
        #expect(
            observedWidths == [initialWidth],
            "open menu bar menu width jittered across PhaseAnimator steps: \(observedWidths.sorted())")

        app.press(.escape)
        app.frame(atNanos: 121 * 16_666_667)
        try app.click("Actions")
        app.frame(atNanos: 122 * 16_666_667)
        let initialPopupWidth = try #require(openMenuWidth(), "expected open pop-up Menu border in:\n\(app.screen.text)")
        var observedPopupWidths: Set<Int> = [initialPopupWidth]
        for step in 123...240 {
            app.frame(atNanos: Int64(step) * 16_666_667)
            if let width = openMenuWidth() {
                observedPopupWidths.insert(width)
            }
        }
        #expect(
            observedPopupWidths == [initialPopupWidth],
            "open pop-up Menu width jittered across PhaseAnimator steps: \(observedPopupWidths.sorted())")
    }
}
