//  🖥️ TUI — A Terminal UI framework for Swift
//  PaletteRegistry.swift
//
//  Created by LAYERED.work
//  License: MIT

// MARK: - Palette Registry

/// Registry of available palettes.
public struct PaletteRegistry {
    /// The classic-phosphor presets, built from ``SystemPalette/Preset``.
    ///
    /// Order: Green → Amber → Red → Violet → Blue → White
    public static let phosphorPresets: [any Palette] = SystemPalette.Preset.allCases.map { SystemPalette($0) }

    /// Recreations of the built-in macOS Terminal.app profiles, built from
    /// ``AppleTerminalPalette/Profile``.
    ///
    /// Order: Basic → Grass → Homebrew → Man Page → Novel → Ocean → Pro →
    /// Red Sands → Silver Aerogel → Solid Colors
    public static let appleTerminalProfiles: [any Palette] = AppleTerminalPalette.Profile.allCases.map {
        AppleTerminalPalette($0)
    }

    /// The palettes that state no colour of their own, built from
    /// ``LiveTerminalPalette``.
    ///
    /// One, today: the terminal's own page, foreground and sixteen slots. A group of
    /// its own because it answers a different question from the other two — every
    /// palette here follows the user's terminal profile, so none of its colours can be
    /// measured until the terminal reports them.
    public static let terminalPalettes: [any Palette] = [LiveTerminalPalette()]

    /// All built-in palettes in cycling order: the phosphor presets first, then
    /// the Terminal.app profiles, then the palette that follows the terminal's own
    /// colours.
    public static let all: [any Palette] = phosphorPresets + appleTerminalProfiles + terminalPalettes

    /// Finds a palette by ID.
    public static func palette(withId id: String) -> (any Palette)? {
        all.first { $0.id == id }
    }

    // Not public. Could be public if an app needs to find a built-in palette by the name shown to the user.
    /// Finds a palette by name.
    package static func palette(withName name: String) -> (any Palette)? {
        all.first { $0.name == name }
    }
}
