//  🖥️ TUI — A Terminal UI framework for Swift
//  SettingTitles.swift
//
//  What the settings panel and the View menu call each of TUI's own settings,
//  and each of its values, in the person's language.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIFoundation

extension UserSetting {
    /// The setting's name.
    package var title: String {
        switch self {
        case .display(let option): Self.word(option.title)
        case .preference(let preference): preference.title
        case .value(let preference): preference.title
        }
    }

    /// A line saying what the setting is for, for the few whose name is not
    /// enough; `nil` for the rest.
    package var help: String? {
        switch self {
        case .value(.textCursorFollowsFocus): Self.word(LocalizationKey.Settings.textCursorFollowsFocusHelp)
        case .value(.springLoadingDelay): Self.word(LocalizationKey.Settings.springLoadingDelayHelp)
        default: nil
        }
    }

    /// One of TUI's words, in the person's language.
    static func word(_ key: some FrameworkLocalizationKey) -> String { LocalizationService.shared.string(for: key, in: nil) }
}

extension ViewPreference {
    /// What the View menu and the settings panel call it.
    package var title: String {
        switch self {
        case .differentiateWithoutColor: UserSetting.word(LocalizationKey.Menu.differentiateWithoutColor)
        case .reduceMotion: UserSetting.word(LocalizationKey.Menu.reduceMotion)
        case .reduceTransparency: UserSetting.word(LocalizationKey.Menu.reduceTransparency)
        case .increaseContrast: UserSetting.word(LocalizationKey.Menu.increaseContrast)
        case .focusBreathing: UserSetting.word(LocalizationKey.Menu.focusBreathing)
        case .spelledOutKeys: UserSetting.word(LocalizationKey.Menu.spelledOutKeys)
        case .focusFollowsPointer: UserSetting.word(LocalizationKey.Menu.focusFollowsPointer)
        case .arrowsFollowLayout: UserSetting.word(LocalizationKey.Menu.arrowsFollowLayout)
        case .wideScrollBars: UserSetting.word(LocalizationKey.Settings.wideScrollBars)
        case .proportionalScrollThumb: UserSetting.word(LocalizationKey.Settings.proportionalScrollThumb)
        case .smoothKeyScrolling: UserSetting.word(LocalizationKey.Settings.smoothKeyScrolling)
        case .pictures: UserSetting.word(LocalizationKey.Settings.pictures)
        case .terminalLinks: UserSetting.word(LocalizationKey.Settings.terminalLinks)
        case .alertSound: UserSetting.word(LocalizationKey.Settings.alertSound)
        case .desktopNotifications: UserSetting.word(LocalizationKey.Settings.desktopNotifications)
        }
    }
}

extension ValuePreference {
    /// What the View menu and the settings panel call it.
    package var title: String {
        let key: LocalizationKey.Settings =
            switch self {
            case .textCursorShape: .textCursorShape
            case .textCursorAnimation: .textCursorAnimation
            case .textCursorSpeed: .textCursorSpeed
            case .focusBreathingSpeed: .focusBreathingSpeed
            case .doubleClickInterval: .doubleClickInterval
            case .springLoadingDelay: .springLoadingDelay
            case .scrollBarsShown: .scrollBarsShown
            case .scrollIndicatorStyle: .scrollIndicatorStyle
            case .scrollBarClick: .scrollBarClick
            case .scrollBarArrows: .scrollBarArrows
            case .wheelScrollLines: .wheelScrollLines
            case .tooltipTrigger: .tooltipTrigger
            case .tooltipDelay: .tooltipDelay
            case .tooltipStyle: .tooltipStyle
            case .textCursorFollowsFocus: .textCursorFollowsFocus
            }
        return UserSetting.word(key)
    }

    /// What one of the setting's values is called: a name's words, or the
    /// number, as `locale` writes it, with what it counts.
    package func title(of value: SettingValue, in locale: Locale) -> String {
        switch value {
        case .bool: return ""
        case .identifier(let name): return nameKey(name).map { UserSetting.word($0) } ?? name
        case .number(let number):
            let written = InterpolatedNumber((number * 100).rounded() / 100).formatted(in: locale)
            let unit: LocalizationKey.Settings
            switch self {
            case .textCursorSpeed, .focusBreathingSpeed: unit = .speed
            case .doubleClickInterval, .springLoadingDelay, .tooltipDelay: unit = .seconds
            default: return written
            }
            return UserSetting.word(unit).replacing("%@", with: written)
        }
    }

    // One row for each name: a table, however many there are.
    // swiftlint:disable cyclomatic_complexity
    /// The words for one of the setting's names.
    private func nameKey(_ name: String) -> LocalizationKey.Settings? {
        switch (self, name) {
        case (.textCursorShape, "block"): .textCursorShapeBlock
        case (.textCursorShape, "bar"): .textCursorShapeBar
        case (.textCursorShape, "underscore"): .textCursorShapeUnderscore
        case (.textCursorAnimation, "pulse"): .textCursorAnimationPulse
        case (.textCursorAnimation, "blink"): .textCursorAnimationBlink
        case (.textCursorAnimation, "none"): .textCursorAnimationNone
        case (.scrollBarsShown, "onHoverOrFocus"): .scrollBarsShownOnHoverOrFocus
        case (.scrollBarsShown, "whenNeeded"): .scrollBarsShownWhenNeeded
        case (.scrollBarsShown, "always"): .scrollBarsShownAlways
        case (.scrollBarsShown, "never"), (.tooltipTrigger, "never"): .never
        case (.scrollIndicatorStyle, "scrollbar"): .scrollIndicatorStyleBar
        case (.scrollIndicatorStyle, "text"): .scrollIndicatorStyleText
        case (.scrollBarClick, "page"): .scrollBarClickPage
        case (.scrollBarClick, "jump"): .scrollBarClickJump
        case (.scrollBarArrows, "none"): .scrollBarArrowsNone
        case (.scrollBarArrows, "single"): .scrollBarArrowsSingle
        case (.scrollBarArrows, "double"): .scrollBarArrowsDouble
        case (.tooltipTrigger, "automatic"): .tooltipTriggerAutomatic
        case (.tooltipTrigger, "onFocus"): .tooltipTriggerOnFocus
        case (.tooltipStyle, "popover"): .tooltipStylePopover
        case (.tooltipStyle, "statusBar"): .tooltipStyleStatusBar
        case (.textCursorFollowsFocus, "off"): .textCursorFollowsFocusOff
        case (.textCursorFollowsFocus, "shown"): .textCursorFollowsFocusShown
        case (.textCursorFollowsFocus, "hidden"): .textCursorFollowsFocusHidden
        default: nil
        }
    }
    // swiftlint:enable cyclomatic_complexity
}
