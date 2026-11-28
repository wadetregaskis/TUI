//  🖥️ TUI — A Terminal UI framework for Swift
//  StripeFillMemoTests.swift
//
//  `Palette.stripeFill(over:at:)` is chosen once per ground, palette colours,
//  depth and terminal report, and served before anything is derived: a list asks
//  for every striped row it draws (hunt H-93, STYLE-8).
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIStyling

@Suite("A stripe is chosen once, then served")
struct StripeFillMemoTests {
    /// The stripes a body chose, as `StripeInputs.choiceReporter` is told of them.
    final class Choices: @unchecked Sendable {
        var count = 0
    }

    /// The stripes `body` chose rather than was served.
    static func choices(_ body: () -> Void) -> Int {
        let choices = Choices()
        StripeInputs.$choiceReporter.withValue(TaskLocalReporter { choices.count += 1 }) { body() }
        return choices.count
    }

    /// A striped list's rows on the page and in a tab's body, as one render asks.
    static func render<P: Palette>(_ palette: P) {
        let tab = palette.liftedBackground
        for _ in 0..<10 {
            _ = palette.stripeFill(over: palette.background)
            _ = palette.stripeFill(over: tab)
        }
    }

    @Test(
        "A second render of striped rows chooses no stripe",
        arguments: [ColorDepth.truecolor, .palette256, .basic16])
    func secondRenderChoosesNothing(depth: ColorDepth) {
        ColorDepth.withCurrent(depth) {
            for preset in SystemPalette.Preset.allCases {
                let palette = SystemPalette(preset)
                _ = Self.choices { Self.render(palette) }
                let again = Self.choices { Self.render(palette) }
                #expect(again == 0, "\(preset) @\(depth): \(again) stripes chosen on a render that chose them all")
            }
        }
    }

    /// A palette that states its own wash and whose page and text are the
    /// terminal's: the roles the snapshot keeps as stated, not resolved.
    private struct StatedWashPalette: Palette {
        let id = "stated-wash"
        let name = "Stated wash"
        let background = Color.terminalBackground
        let foreground = Color.terminalForeground
        let accent = Color.cyan
        let success = Color.green
        let warning = Color.yellow
        let error = Color.red
        let info = Color.blue
        let border = Color.gray
        var focusBackground: Color { .rgb(40, 60, 90) }
    }

    /// Back and forth across depths and reports, every palette and ground twice,
    /// so the second is served — and a key missing the ground, the depth, the
    /// report or a role would serve the first answer where the choice now says
    /// another.
    @Test("Across palettes, grounds, depths and terminal reports, the served stripe is the chosen one")
    func servedIsChosen() {
        let reported = TerminalColors(
            foreground: TerminalColors.RGB(red: 171, green: 178, blue: 191),
            background: TerminalColors.RGB(red: 40, green: 44, blue: 52))
        var answers: Set<Color?> = []
        func check<P: Palette>(_ palette: P, _ what: String, depth: ColorDepth) {
            let grounds = [palette.background, palette.liftedBackground, palette.fieldBackground]
            for ground in grounds {
                let served = palette.stripeFill(over: ground, at: depth)
                #expect(served == palette.chosenStripe(over: ground, at: depth), "\(what) over \(ground) @\(depth)")
                answers.insert(served)
            }
        }
        for depth in [ColorDepth.truecolor, .palette256, .basic16, .truecolor] {
            for terminal in [TerminalColors.unknown, reported] {
                TerminalColors.withCurrent(terminal) {
                    ColorDepth.withCurrent(depth) {
                        for _ in 0..<2 {
                            for preset in SystemPalette.Preset.allCases {
                                check(SystemPalette(preset), "\(preset)", depth: depth)
                            }
                            check(StatedWashPalette(), "stated wash", depth: depth)
                        }
                    }
                }
            }
        }
        #expect(answers.count > 20)
    }
}
