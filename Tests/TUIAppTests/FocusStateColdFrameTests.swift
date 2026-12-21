//  🖥️ TUI — A Terminal UI framework for Swift
//  FocusStateColdFrameTests.swift
//
//  A body reading its `@FocusState` reads the focus, in a frame drawn with
//  the render cache emptied first as in one it serves. A lazy stack draws
//  rows the frame does not show, against a scratch focus manager, to learn
//  where the focus ring goes on past its window. A `.focused(_:equals:)` in
//  such a row handed the scratch manager to the `@FocusState` it binds, which
//  then read the scratch's focus, none, until a live row handed the live one
//  back. With nothing cached, the next frame's body read the scratch's, and
//  saw nothing focused, while the frame drawn through the cache served the
//  rows that read it and showed the focus.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
import TUICore
import TUIFoundation
import TUITesting

/// A line naming the chosen card, over a scroll view of a lazy stack of rows
/// of three cards, each a button bound to the chosen card.
private struct ChosenCards: View {
    @FocusState private var focus: Int?
    @State private var lastAction = "none"

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: "chosen \(focus.map(String.init) ?? "none"), pressed \(lastAction)")
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(0..<10, id: \.self) { row in
                        HStack(spacing: 1) {
                            ForEach(row * 3..<row * 3 + 3, id: \.self) { card in
                                Button {
                                    // Moves the focus on by one, as an app's
                                    // action may: a write through the state.
                                    focus = card + 1
                                    lastAction = "\(card)"
                                } label: {
                                    // Read as the row is built: after the
                                    // stack has looked at the next row.
                                    Text(verbatim: focus == card ? "card \(card)*" : "card \(card) ")
                                }
                                .focused($focus, equals: card)
                            }
                        }
                    }
                }
            }
            .frame(height: 4)
        }
        .defaultFocus($focus, 0)
    }
}

@MainActor
@Suite("A @FocusState read in a frame drawn with nothing cached")
struct FocusStateColdFrameTests {
    /// The chosen-card line of `app`'s screen.
    private func chosenLine(_ app: TestApp) -> String {
        app.screen.text.split(separator: "\n").first.map(String.init) ?? ""
    }

    @Test("A body reads the default focus in every frame drawn with the cache emptied")
    func defaultFocusReadInColdFrames() {
        let app = TestApp(width: 40, height: 8) { ChosenCards() }
        app.clearsRenderCacheEachFrame = true
        for tick in 1...6 {
            app.frame(atNanos: AnimationClock.nanoseconds(atTick: Int64(tick)))
            guard tick > 1 else { continue }
            #expect(chosenLine(app).hasPrefix("chosen 0"), "frame \(tick): \(chosenLine(app))")
            #expect(app.screen.text.contains("card 0*"), "frame \(tick):\n\(app.screen.text)")
        }
    }

    @Test("A body reads a focus a key moved, and an action's write moves it, with the cache emptied")
    func movedFocusReadInColdFrames() {
        let app = TestApp(width: 40, height: 8) { ChosenCards() }
        app.clearsRenderCacheEachFrame = true
        var tick: Int64 = 0
        func frames(_ count: Int) {
            for _ in 0..<count {
                tick += 1
                app.frame(atNanos: AnimationClock.nanoseconds(atTick: tick))
            }
        }
        frames(2)
        app.send(KeyEvent(key: .tab))
        frames(3)
        #expect(chosenLine(app).hasPrefix("chosen 1"), "after Tab: \(chosenLine(app))")
        #expect(app.screen.text.contains("card 1*"), "after Tab:\n\(app.screen.text)")
        // Back to the first card: the first the stack draws after it has
        // looked at the next row, so the one whose read saw the scratch.
        app.send(KeyEvent(key: .tab, shift: true))
        frames(3)
        #expect(chosenLine(app).hasPrefix("chosen 0"), "after Shift-Tab: \(chosenLine(app))")
        #expect(app.screen.text.contains("card 0*"), "after Shift-Tab:\n\(app.screen.text)")
        // Return presses card 0, whose action sets the state to card 1.
        app.send(KeyEvent(key: .enter))
        frames(3)
        #expect(chosenLine(app) == "chosen 1, pressed 0", "after Return: \(chosenLine(app))")
        #expect(app.screen.text.contains("card 1*"), "after Return:\n\(app.screen.text)")
        #expect(app.focusedID?.hasPrefix("focused-") == true, "the focus left the cards: \(app.focusedID ?? "nil")")
    }
}
