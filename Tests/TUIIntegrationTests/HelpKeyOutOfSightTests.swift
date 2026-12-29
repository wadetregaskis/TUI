//  🖥️ TUI — A Terminal UI framework for Swift
//  HelpKeyOutOfSightTests.swift
//
//  The help key, for a focused control that has been scrolled out of sight.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUIApp
import TUIChrome
import TUIForms
import TUIFoundation
import TUITesting

@MainActor
@Suite("The help key brings back a focused control that is out of sight")
struct HelpKeyOutOfSightTests {
    enum Stack: CaseIterable { case eager, lazy }

    /// Forty buttons in a page of nine lines, each with help but where `helped` is false.
    private func app(_ stack: Stack, helped: Bool = true) -> TestApp {
        TestApp(width: 40, height: 12) {
            ScrollView {
                switch stack {
                case .eager: VStack { rows(helped) }
                case .lazy: LazyVStack { rows(helped) }
                }
            }
            .frame(height: 9)
        }
    }

    private func rows(_ helped: Bool) -> some View {
        ForEach(0..<40, id: \.self) { row in
            if helped {
                Button("Row \(row)") {}.help("Help for it: \(row)")
            } else {
                Button("Row \(row)") {}
            }
        }
    }

    @Test("It is scrolled back and its tooltip shows, and the key then hides that", arguments: Stack.allCases)
    func bringsItBack(_ stack: Stack) {
        let app = app(stack)
        app.press(.tab)
        app.scroll(.down, by: 10)
        #expect(!app.screen.contains("Row 1 "), "\(app.screen)")
        app.press(.character("?"))
        #expect(app.screen.contains("Row 1 ") && app.screen.contains("Help for it: 1"), "\(app.screen)")
        app.press(.character("?"))
        #expect(app.screen.contains("Row 1 ") && !app.screen.contains("Help for it"), "\(app.screen)")
    }

    @Test("Scrolled away with its tooltip showing, it comes back with the tooltip", arguments: Stack.allCases)
    func comesBackWithItsTooltip(_ stack: Stack) {
        let app = app(stack)
        app.press(.tab)
        app.press(.character("?"))
        #expect(app.screen.contains("Help for it: 1"), "\(app.screen)")
        app.scroll(.down, by: 10)
        #expect(!app.screen.contains("Row 1 "), "\(app.screen)")
        app.press(.character("?"))
        #expect(app.screen.contains("Row 1 ") && app.screen.contains("Help for it: 1"), "\(app.screen)")
    }

    @Test("Brought back and scrolled away again, it is brought back again", arguments: Stack.allCases)
    func bringsItBackAgain(_ stack: Stack) {
        let app = app(stack)
        app.press(.tab)
        for _ in 0..<3 {
            app.scroll(.down, by: 10)
            #expect(!app.screen.contains("Row 1 "), "\(app.screen)")
            app.press(.character("?"))
            #expect(app.screen.contains("Row 1 ") && app.screen.contains("Help for it: 1"), "\(app.screen)")
        }
    }

    @Test("One with no help is scrolled back, and shows nothing", arguments: Stack.allCases)
    func noHelp(_ stack: Stack) {
        let app = app(stack, helped: false)
        app.press(.tab)
        app.scroll(.down, by: 10)
        app.press(.character("?"))
        #expect(app.screen.contains("Row 1 ") && !app.screen.contains("Help"), "\(app.screen)")
        let before = app.screen.text
        app.press(.character("?"))
        #expect(app.screen.text == before)
    }

    @Test("A view that takes the focus and no click shows its help and hides it", arguments: [FocusInteractions.activate, .edit])
    func viewWithNoClick(_ interactions: FocusInteractions) {
        let app = TestApp(width: 40, height: 12) {
            Text("Reading").focusable(interactions: interactions).help("Help for it")
        }
        app.press(.character("?"))
        #expect(app.screen.contains("Help for it"), "\(app.screen)")
        app.press(.character("?"))
        #expect(!app.screen.contains("Help for it"), "\(app.screen)")
    }
}
