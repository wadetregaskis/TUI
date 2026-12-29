//  🖥️ TUI — A Terminal UI framework for Swift
//  BuiltInSetting.swift
//
//  TUI's own settings, named for an app: which of them it keeps the person
//  from changing in it (`Scene.builtInSettings(excluding:)`).
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

/// One of the settings TUI gives every app, in the settings panel (F2) and
/// the menu bar's View menu.
///
/// An app names one to exclude it, with
/// ``TUI/Scene/builtInSettings(excluding:)``. The settings, their values and
/// their defaults are listed in <doc:BuiltInSettings>.
///
/// The list grows as TUI does, so this is a struct with a constant for each
/// setting, rather than an enum to switch over.
///
/// TUI-specific: SwiftUI's apps take their settings of this kind from the
/// system's.
public struct BuiltInSetting: Hashable, Sendable {
    /// The setting it names.
    let setting: UserSetting
}

// MARK: - View

/// The View tab.
extension BuiltInSetting {
    /// The palette everything is drawn in.
    public static let palette = Self(setting: .display(.palette))

    /// How borders are drawn.
    public static let borderStyle = Self(setting: .display(.borderStyle))

    /// How buttons and other controls are drawn.
    public static let controlStyle = Self(setting: .display(.controlStyle))

    /// When tooltips show: under the pointer, on the focus too, or never.
    public static let tooltipTrigger = Self(setting: .value(.tooltipTrigger))

    /// How long the pointer rests on a control before its tooltip shows.
    public static let tooltipDelay = Self(setting: .value(.tooltipDelay))

    /// Whether tooltips show in a bubble or in the status bar.
    public static let tooltipStyle = Self(setting: .value(.tooltipStyle))

    /// Whether pictures, and the hairlines between a list's rows, are drawn in
    /// the terminal's own pixels, where it can.
    public static let highResolutionPictures = Self(setting: .preference(.pictures))

    /// Whether links are ones the terminal knows of, and can open itself.
    public static let terminalLinks = Self(setting: .preference(.terminalLinks))

    /// Whether the terminal's bell rings.
    public static let alertSound = Self(setting: .preference(.alertSound))

    /// Whether notifications are posted to the desktop.
    public static let desktopNotifications = Self(setting: .preference(.desktopNotifications))
}

// MARK: - Input

/// The Input tab.
extension BuiltInSetting {
    /// The text cursor's shape: a block, a vertical bar or an underline.
    public static let textCursorShape = Self(setting: .value(.textCursorShape))

    /// Whether the text cursor pulses, blinks or holds still.
    public static let textCursorAnimation = Self(setting: .value(.textCursorAnimation))

    /// How fast the text cursor pulses or blinks.
    public static let textCursorSpeed = Self(setting: .value(.textCursorSpeed))

    /// Whether the focused control breathes, or holds still.
    public static let focusBreathing = Self(setting: .preference(.focusBreathing))

    /// How fast the focused control breathes.
    public static let focusBreathingSpeed = Self(setting: .value(.focusBreathingSpeed))

    /// Whether keys are written as words, such as Ctrl, or as symbols.
    public static let spelledOutKeys = Self(setting: .preference(.spelledOutKeys))

    /// Whether the focus goes to the control under the pointer.
    public static let focusFollowsPointer = Self(setting: .preference(.focusFollowsPointer))

    /// Whether the arrow keys move the focus to the nearest control that way.
    public static let arrowsFollowLayout = Self(setting: .preference(.arrowsFollowLayout))

    /// How close together two clicks make a double-click.
    public static let doubleClickInterval = Self(setting: .value(.doubleClickInterval))

    /// How long a dragged item is held over a control before it opens.
    public static let springLoadingDelay = Self(setting: .value(.springLoadingDelay))
}

// MARK: - Scrolling

/// The Scrolling tab.
extension BuiltInSetting {
    /// When scroll bars show.
    public static let scrollBarsShown = Self(setting: .value(.scrollBarsShown))

    /// Whether scrolling is shown with a scroll bar or with lines of text.
    public static let scrollIndicatorStyle = Self(setting: .value(.scrollIndicatorStyle))

    /// What a click in a scroll bar does: move a page, or go to that spot.
    public static let scrollBarClick = Self(setting: .value(.scrollBarClick))

    /// Whether vertical scroll bars are two cells wide.
    public static let wideScrollBars = Self(setting: .preference(.wideScrollBars))

    /// Whether a scroll bar's thumb is as long as the part of the content shown.
    public static let proportionalScrollThumb = Self(setting: .preference(.proportionalScrollThumb))

    /// The arrow buttons at a scroll bar's ends.
    public static let scrollBarArrows = Self(setting: .value(.scrollBarArrows))

    /// How many lines a step of the mouse wheel scrolls.
    public static let wheelScrollLines = Self(setting: .value(.wheelScrollLines))

    /// Whether scrolling with the keys glides.
    public static let smoothKeyScrolling = Self(setting: .preference(.smoothKeyScrolling))
}

// MARK: - Accessibility

/// The Accessibility tab. Exclude one of these only where the app meets the need itself.
extension BuiltInSetting {
    /// Differentiate Without Colour: marks beside whatever colour alone would say.
    public static let differentiateWithoutColor = Self(setting: .preference(.differentiateWithoutColor))

    /// Reduce Motion.
    public static let reduceMotion = Self(setting: .preference(.reduceMotion))

    /// Reduce Transparency.
    public static let reduceTransparency = Self(setting: .preference(.reduceTransparency))

    /// Increase Contrast.
    public static let increaseContrast = Self(setting: .preference(.increaseContrast))

    /// Whether the terminal's own cursor follows the focus, for a screen reader or a magnifier.
    public static let textCursorFollowsFocus = Self(setting: .value(.textCursorFollowsFocus))
}

extension BuiltInSetting: CaseIterable {
    /// Every setting TUI has, in the order the settings panel lists them.
    public static var allCases: [Self] { UserSetting.allCases.map(Self.init(setting:)) }
}

// MARK: - Excluding

extension Scene {
    // The owner, 2026-12-23: "a mechanism … for app authors to selectively
    // exclude individual configuration options".
    /// Keeps the person from changing the named settings of TUI's in this
    /// app.
    ///
    /// Use it for a setting that doesn't work in the app, or that its design
    /// depends on. A game with its own colours and a map that draws its own
    /// scroll bars might say:
    ///
    /// ```swift
    /// WindowGroup { MapView() }
    ///     .builtInSettings(excluding: [.palette, .scrollBarsShown, .wideScrollBars])
    /// ```
    ///
    /// An excluded setting:
    ///
    /// - is not in the settings panel, nor in the View menu. A tab or a
    ///   submenu with nothing left in it goes too;
    /// - keeps none of what the person chose for it: not in this app, and not
    ///   for all their programs. What they saved stays saved, for their other
    ///   programs and in case the app offers the setting again.
    ///
    /// The app's own code decides the setting instead, or TUI's default where
    /// it says nothing. A `TUI_*` variable and the computer's own setting, such
    /// as Reduce Motion, still count.
    ///
    /// App-wide: a setting any scene excludes is excluded for the whole app,
    /// and each use adds to the others.
    ///
    /// > Important: Leave the accessibility settings in unless the app truly
    /// > can't honour one. Someone who turns on Increase Contrast needs it, in
    /// > every app. The same goes for wide scroll bars, the double-click
    /// > interval, and the speeds of anything that flashes.
    ///
    /// To hide or replace a whole tab without taking its settings away, use
    /// ``Scene/builtInSettingsTab(_:visibility:)``.
    ///
    /// TUI-specific.
    ///
    /// - Parameter settings: The settings to leave out.
    /// - Returns: A scene that says so.
    public func builtInSettings(excluding settings: Set<BuiltInSetting>) -> some Scene {
        let excluded = settings.map(\.setting)
        return _SettingsPanelStatement(content: self) { $0.excludedSettings.formUnion(excluded) }
    }
}
