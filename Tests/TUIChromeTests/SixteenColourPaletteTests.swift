//  🖥️ TUI — A Terminal UI framework for Swift
//  SixteenColourPaletteTests.swift
//
//  A palette on a terminal of sixteen colours. Each of its inks is rounded by
//  itself as it is drawn, and a dim one could round to the page's own slot:
//  Homebrew's borders were black on black, and Silver Aerogel's accent and
//  its fainter text the grey of its page.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUIStyling
@testable import TUITestSupport

@MainActor
@Suite("A palette's inks show on its page at sixteen colours")
struct SixteenColourPaletteTests {
    private static let roles: [(name: String, colour: (any Palette) -> Color)] = [
        ("foreground", { $0.foreground }), ("secondary", { $0.foregroundSecondary }),
        ("tertiary", { $0.foregroundTertiary }), ("quaternary", { $0.foregroundQuaternary }),
        ("accent", { $0.accent }), ("success", { $0.success }), ("warning", { $0.warning }),
        ("error", { $0.error }), ("info", { $0.info }), ("border", { $0.border }), ("cursor", { $0.cursorColor }),
    ]

    private func inEnvironment(_ palette: any Palette) -> any Palette {
        var environment = EnvironmentValues()
        environment.palette = palette
        return environment.palette
    }

    @Test("No shipped palette draws an ink in its page's slot")
    func shipped() {
        TerminalColors.withCurrent(.unknown) {
            ColorDepth.withCurrent(.basic16) {
                for palette in PaletteRegistry.all {
                    let drawn = inEnvironment(palette)
                    let page = drawn.background.downsampledToANSI16()
                    for role in Self.roles {
                        #expect(role.colour(drawn).downsampledToANSI16() != page, "\(palette.name)'s \(role.name)")
                    }
                }
            }
        }
    }

    @Test("The slot taken is the nearest that shows, and an ink that shows keeps its colour")
    func nearest() {
        TerminalColors.withCurrent(.unknown) {
            ColorDepth.withCurrent(.basic16) {
                let page = Color.rgb(0, 0, 0)
                #expect(Color.rgb(16, 102, 8).downsampledToANSI16() == .ansi(.black), "precondition")
                #expect(Color.rgb(16, 102, 8).told16(from: page).downsampledToANSI16() == .ansi(.green))
                #expect(Color.rgb(0, 180, 0).told16(from: page) == .rgb(0, 180, 0))
                #expect(page.told16(from: page) == page, "one stated as the page is meant to be")
                #expect(Color.ansi(.black).told16(from: page) == .ansi(.black))
            }
        }
    }

    @Test("Where there are more colours a palette is kept as it is", arguments: [ColorDepth.palette256, .truecolor])
    func deeper(depth: ColorDepth) {
        ColorDepth.withCurrent(depth) {
            let palette = AppleTerminalPalette(.homebrew)
            #expect(inEnvironment(palette).border == palette.border)
        }
    }
}
