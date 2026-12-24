//  🖥️ TUI — A Terminal UI framework for Swift
//  LocalizationKeys+Settings.swift
//
//  The words of TUI's own settings, in the settings panel and the View menu:
//  internal to the package, as the file panel's are.
//
//  Created by Wade Tregaskis
//  License: MIT

extension LocalizationKey {
    /// The words of TUI's own settings, beyond the ones ``Menu`` has had since
    /// they were the View menu's alone: the tabs' and the sections' titles,
    /// each setting's name, its values, and a line of help for the few whose
    /// name is not enough. Named as macOS names its own, where it has one.
    /// Internal to the package.
    package enum Settings: String, CaseIterable {
        // The tabs.
        case input = "settings.input"
        case scrolling = "settings.scrolling"

        // The sections.
        case tooltips = "settings.tooltips"
        case terminal = "settings.terminal"
        case textCursor = "settings.textCursor"
        case focusAndKeys = "settings.focusAndKeys"
        case pointer = "settings.pointer"
        case scrollBars = "settings.scrollBars"
        case wheelAndKeys = "settings.wheelAndKeys"

        // Tooltips.
        case tooltipTrigger = "settings.tooltipTrigger"
        case tooltipTriggerAutomatic = "settings.tooltipTrigger.automatic"
        case tooltipTriggerOnFocus = "settings.tooltipTrigger.onFocus"
        case tooltipDelay = "settings.tooltipDelay"
        case tooltipStyle = "settings.tooltipStyle"
        case tooltipStylePopover = "settings.tooltipStyle.popover"
        case tooltipStyleStatusBar = "settings.tooltipStyle.statusBar"

        // The terminal.
        case pictures = "settings.pictures"
        case terminalLinks = "settings.terminalLinks"
        case alertSound = "settings.alertSound"
        case desktopNotifications = "settings.desktopNotifications"

        // The text cursor.
        case textCursorShape = "settings.textCursorShape"
        case textCursorShapeBlock = "settings.textCursorShape.block"
        case textCursorShapeBar = "settings.textCursorShape.bar"
        case textCursorShapeUnderscore = "settings.textCursorShape.underscore"
        case textCursorAnimation = "settings.textCursorAnimation"
        case textCursorAnimationPulse = "settings.textCursorAnimation.pulse"
        case textCursorAnimationBlink = "settings.textCursorAnimation.blink"
        case textCursorAnimationNone = "settings.textCursorAnimation.none"
        case textCursorSpeed = "settings.textCursorSpeed"
        case textCursorFollowsFocus = "settings.textCursorFollowsFocus"
        case textCursorFollowsFocusHelp = "settings.textCursorFollowsFocus.help"
        case textCursorFollowsFocusOff = "settings.textCursorFollowsFocus.off"
        case textCursorFollowsFocusShown = "settings.textCursorFollowsFocus.shown"
        case textCursorFollowsFocusHidden = "settings.textCursorFollowsFocus.hidden"

        // The focus, and the pointer.
        case focusBreathingSpeed = "settings.focusBreathingSpeed"
        case doubleClickInterval = "settings.doubleClickInterval"
        case springLoadingDelay = "settings.springLoadingDelay"
        case springLoadingDelayHelp = "settings.springLoadingDelay.help"

        // Scrolling.
        case scrollBarsShown = "settings.scrollBarsShown"
        case scrollBarsShownOnHoverOrFocus = "settings.scrollBarsShown.onHoverOrFocus"
        case scrollBarsShownWhenNeeded = "settings.scrollBarsShown.whenNeeded"
        case scrollBarsShownAlways = "settings.scrollBarsShown.always"
        case scrollIndicatorStyle = "settings.scrollIndicatorStyle"
        case scrollIndicatorStyleBar = "settings.scrollIndicatorStyle.scrollbar"
        case scrollIndicatorStyleText = "settings.scrollIndicatorStyle.text"
        case scrollBarClick = "settings.scrollBarClick"
        case scrollBarClickPage = "settings.scrollBarClick.page"
        case scrollBarClickJump = "settings.scrollBarClick.jump"
        case wideScrollBars = "settings.wideScrollBars"
        case proportionalScrollThumb = "settings.proportionalScrollThumb"
        case scrollBarArrows = "settings.scrollBarArrows"
        case scrollBarArrowsNone = "settings.scrollBarArrows.none"
        case scrollBarArrowsSingle = "settings.scrollBarArrows.single"
        case scrollBarArrowsDouble = "settings.scrollBarArrows.double"
        case wheelScrollLines = "settings.wheelScrollLines"
        case smoothKeyScrolling = "settings.smoothKeyScrolling"

        // Shared by several.
        case never = "settings.never"
        /// A multiple of the usual speed, the number as `%@`.
        case speed = "settings.speed"
        /// A number of seconds, as `%@`.
        case seconds = "settings.seconds"
        case restoreDefaults = "settings.restoreDefaults"
    }
}

extension LocalizationKey.Settings: FrameworkLocalizationKey {}

extension LocalizationService {
    /// Returns a localized string for one of the words of TUI's own settings.
    package func string(for key: LocalizationKey.Settings) -> String {
        frameworkString(for: key.rawValue)
    }
}
