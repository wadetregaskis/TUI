//  🖥️ TUI — A Terminal UI framework for Swift
//  ViewPreference.swift
//
//  TUI's own settings that are a check, on or off, and where each is in the
//  frame's environment.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

/// A preference the View menu and the settings panel turn on or off for the
/// rest of the run (``ViewPreferenceOverrides``), each a `Bool` in the frame's
/// environment.
package enum ViewPreference: CaseIterable, Hashable, Sendable {
    /// ``EnvironmentValues/accessibilityDifferentiateWithoutColor``: the
    /// no-colour cues drawn over the colours.
    case differentiateWithoutColor
    /// ``EnvironmentValues/accessibilityReduceMotion``.
    case reduceMotion
    /// ``EnvironmentValues/accessibilityReduceTransparency``.
    case reduceTransparency
    /// ``EnvironmentValues/colorSchemeContrast`` at `.increased`.
    case increaseContrast
    /// ``EnvironmentValues/focusBreathes``: the focus breathes, or holds
    /// still (`TUI_BREATHING`).
    case focusBreathing
    /// ``EnvironmentValues/keyNotation`` at ``KeyNotation/spelledOut``
    /// (`TUI_KEY_SYMBOLS=0`).
    case spelledOutKeys
    /// Whether a pointer move gives the focus to the control it lands on
    /// (`TUI_FOCUS_FOLLOWS_POINTER`, `Scene.focusFollowsPointer(_:)`).
    case focusFollowsPointer
    /// ``EnvironmentValues/arrowFocus`` at ``ArrowFocus/geometric``: an arrow
    /// a control leaves unused goes to the nearest control that way, rather
    /// than the next in Tab order (`TUI_ARROW_FOCUS=geometric`). Off unless
    /// the user turns it on.
    case arrowsFollowLayout
    /// ``EnvironmentValues/hasWideScrollBars``: vertical scroll bars two cells
    /// wide, easier to see and to click.
    case wideScrollBars
    /// ``EnvironmentValues/scrollbarProportionalThumb``.
    case proportionalScrollThumb
    /// ``EnvironmentValues/scrollKeyboardAnimation``: a key's scroll glides
    /// rather than jumps.
    case smoothKeyScrolling
    /// ``EnvironmentValues/terminalGraphics``: pictures in the terminal's own
    /// pixels, where it draws them, rather than in characters, and hairlines
    /// between a list's rows.
    case pictures
    /// ``EnvironmentValues/terminalHyperlinks``: links the terminal knows of
    /// and can open itself.
    case terminalLinks
    /// ``EnvironmentValues/playsAlertSound``: the terminal's bell.
    case alertSound
    /// ``EnvironmentValues/postsDesktopNotifications``.
    case desktopNotifications

    /// Whether the preference is on in `environment`: what the View menu
    /// checks.
    package func isOn(in environment: EnvironmentValues) -> Bool {
        switch self {
        case .differentiateWithoutColor: environment.accessibilityDifferentiateWithoutColor
        case .reduceMotion: environment.accessibilityReduceMotion
        case .reduceTransparency: environment.accessibilityReduceTransparency
        case .increaseContrast: environment.colorSchemeContrast == .increased
        case .focusBreathing: environment.focusBreathes
        case .spelledOutKeys: environment.keyNotation == .spelledOut
        case .focusFollowsPointer: environment.focusFollowsPointer ?? false
        case .arrowsFollowLayout: environment.arrowFocus == .geometric
        case .wideScrollBars: environment.hasWideScrollBars
        case .proportionalScrollThumb: environment.scrollbarProportionalThumb
        case .smoothKeyScrolling: environment.scrollKeyboardAnimation != nil
        case .pictures: environment.terminalGraphics
        case .terminalLinks: environment.terminalHyperlinks
        case .alertSound: environment.playsAlertSound
        case .desktopNotifications: environment.postsDesktopNotifications
        }
    }

    /// Turns the preference on or off in `environment`.
    func set(_ isOn: Bool, in environment: inout EnvironmentValues) {
        switch self {
        case .differentiateWithoutColor: environment.accessibilityDifferentiateWithoutColor = isOn
        case .reduceMotion: environment.accessibilityReduceMotion = isOn
        case .reduceTransparency: environment.accessibilityReduceTransparency = isOn
        case .increaseContrast: environment.colorSchemeContrast = isOn ? .increased : .standard
        case .focusBreathing: environment.focusBreathes = isOn
        case .spelledOutKeys: environment.keyNotation = isOn ? .spelledOut : .symbols
        case .focusFollowsPointer: environment.focusFollowsPointer = isOn
        case .arrowsFollowLayout: environment.arrowFocus = isOn ? .geometric : .tabOrder
        case .wideScrollBars: environment.hasWideScrollBars = isOn
        case .proportionalScrollThumb: environment.scrollbarProportionalThumb = isOn
        case .smoothKeyScrolling: environment.scrollKeyboardAnimation = isOn ? .default : nil
        case .pictures: environment.terminalGraphics = isOn
        case .terminalLinks: environment.terminalHyperlinks = isOn
        case .alertSound: environment.playsAlertSound = isOn
        case .desktopNotifications: environment.postsDesktopNotifications = isOn
        }
    }
}
