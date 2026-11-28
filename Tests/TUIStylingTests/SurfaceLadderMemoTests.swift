//  🖥️ TUI — A Terminal UI framework for Swift
//  SurfaceLadderMemoTests.swift
//
//  `Palette.derivedFieldBackground()`, `liftedBackground` and
//  `surface(steppedFrom:separation:)` keep what they derived, keyed on everything
//  the derivation reads. What they serve must be what the derivation answers now:
//  never another palette's surface, another depth's or another terminal report's.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIStyling

/// A palette whose page and text are the terminal's own, so its field surface is
/// a function of what the terminal reported for them.
private struct TerminalPagePalette: Palette {
    let id = "terminal-page"
    let name = "Terminal page"
    let background = Color.terminalBackground
    let foreground = Color.terminalForeground
    let accent = Color.cyan
    let success = Color.green
    let warning = Color.yellow
    let error = Color.red
    let info = Color.blue
    let border = Color.gray
}

@Suite("A palette's kept field surface is the one it derives now")
struct SurfaceLadderMemoTests {

    /// The derivation, written out without the memo.
    private static func derived<P: Palette>(_ palette: P) -> Color {
        let base = palette.background.resolve(with: palette)
        let stated = palette.appHeaderBackground.resolve(with: palette)
        return P.isVisiblySeparate(stated, from: base, separation: P.wellSeparation)
            ? stated : palette.surface(steppedFrom: base, separation: P.wellSeparation)
    }

    private static func check<P: Palette>(_ palette: P, _ what: String) -> Color {
        let served = palette.derivedFieldBackground()
        #expect(served == derived(palette), "\(what)")
        return served
    }

    /// Back and forth across depths and reports, every palette twice at each, so
    /// the second is served — and a key missing the depth or the report would
    /// serve the first answer it stored where the derivation now says another.
    @Test("Across palettes, depths and terminal reports, the served surface is the derived one")
    func servedIsDerived() {
        let reported = TerminalColors(
            foreground: TerminalColors.RGB(red: 171, green: 178, blue: 191),
            background: TerminalColors.RGB(red: 40, green: 44, blue: 52))
        let depths: [ColorDepth] = [.truecolor, .palette256, .basic16, .truecolor]
        let terminals = [(false, TerminalColors.unknown), (true, reported), (false, .unknown)]
        var redByDepth: [ColorDepth: Color] = [:]
        var terminalPageByReport: [Bool: Color] = [:]
        for depth in depths {
            for (isReported, terminal) in terminals {
                TerminalColors.withCurrent(terminal) {
                    ColorDepth.withCurrent(depth) {
                        for _ in 0..<2 {
                            for preset in SystemPalette.Preset.allCases {
                                let surface = Self.check(SystemPalette(preset), "\(preset) @\(depth)")
                                if preset == .red { redByDepth[depth] = surface }
                            }
                            let page = Self.check(
                                TerminalPagePalette(), "terminal page @\(depth), reported \(isReported)")
                            if depth == .truecolor { terminalPageByReport[isReported] = page }
                        }
                    }
                }
            }
        }
        // The walk crossed inputs that change the answer — Red's field is a
        // neutral on the cube and its own hue at truecolour; a terminal page has
        // nothing to walk until the terminal reports it — so the key's depth and
        // report are both tested by it.
        #expect(redByDepth[.truecolor] != redByDepth[.palette256])
        #expect(terminalPageByReport[false] != terminalPageByReport[true])
    }

    /// The plane, written out without the memo — over the step, which the next
    /// test holds to its walk.
    private static func plane<P: Palette>(_ palette: P) -> Color {
        let base = palette.background.resolve(with: palette)
        let stated = palette.appHeaderBackground.resolve(with: palette)
        return P.isVisiblySeparate(stated, from: base, separation: P.planeSeparation)
            ? P.quietest(stated, steppedFrom: base, separation: P.planeSeparation)
            : palette.surface(steppedFrom: base, separation: P.planeSeparation)
    }

    /// Every rung a render asks of — the plane, and steps from the page, from the
    /// plane, from a step off the plane and from colours of no palette's, at a
    /// plane's and a well's separation — served twice at each depth and terminal
    /// report, against the walk with nothing kept. A key missing the base or the
    /// separation would serve one step's answer for another.
    @Test("Across rungs, bases, separations, depths and reports, the served step is the walked one")
    func servedStepIsWalked() {
        let reported = TerminalColors(
            foreground: TerminalColors.RGB(red: 171, green: 178, blue: 191),
            background: TerminalColors.RGB(red: 40, green: 44, blue: 52))
        let strangers: [Color] = [.rgb(12, 40, 18), .rgb(240, 230, 210), .rgb(128, 128, 128)]
        var answers: Set<Color> = []
        for depth in [ColorDepth.truecolor, .palette256, .basic16] {
            for terminal in [TerminalColors.unknown, reported] {
                TerminalColors.withCurrent(terminal) {
                    ColorDepth.withCurrent(depth) {
                        for _ in 0..<2 {
                            for preset in SystemPalette.Preset.allCases {
                                let palette = SystemPalette(preset)
                                let lifted = palette.liftedBackground
                                #expect(lifted == Self.plane(palette), "\(preset) plane @\(depth)")
                                let page = palette.background.resolve(with: palette)
                                let bases = [page, lifted, palette.lifted(from: lifted)] + strangers
                                for base in bases {
                                    for separation in [SystemPalette.planeSeparation, SystemPalette.wellSeparation] {
                                        let served = palette.surface(steppedFrom: base, separation: separation)
                                        let walked = palette.walkedSurface(
                                            from: base, separation: separation,
                                            page: page,
                                            text: palette.foreground.resolve(with: palette))
                                        #expect(served == walked, "\(preset) from \(base) by \(separation) @\(depth)")
                                        answers.insert(served)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        // Many different answers, so the key's base and separation were tested.
        #expect(answers.count > 40)
    }
}
