//  🖥️ TUI — A Terminal UI framework for Swift
//  SettingsSection.swift
//
//  How TUI's own settings are laid out: which are together under a heading in
//  the settings panel, which tab each group is in, and which of them share a
//  submenu of the View menu. One list, which both are drawn from.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

/// A group of TUI's own settings: a section of a tab in the settings panel,
/// and a submenu, or part of one, in the View menu.
package enum SettingsSection: CaseIterable, Hashable, Sendable {
    case display
    case tooltips
    case terminal
    case textCursor
    case focusAndKeys
    case pointer
    case scrollBars
    case wheelAndKeys
    case accessibility

    /// The panel's tab the section is in.
    package var tab: BuiltInSettingsTab {
        switch self {
        case .display, .tooltips, .terminal: .view
        case .textCursor, .focusAndKeys, .pointer: .input
        case .scrollBars, .wheelAndKeys: .scrolling
        case .accessibility: .accessibility
        }
    }

    /// The sections of `tab`, in order.
    package static func inTab(_ tab: BuiltInSettingsTab) -> [Self] { allCases.filter { $0.tab == tab } }

    /// The section's heading in the panel; `nil` for one that starts its tab
    /// and needs none beyond the tab's own title.
    package var title: LocalizationKey.Settings? {
        switch self {
        case .display, .accessibility: nil
        case .tooltips: .tooltips
        case .terminal: .terminal
        case .textCursor: .textCursor
        case .focusAndKeys: .focusAndKeys
        case .pointer: .pointer
        case .scrollBars: .scrollBars
        case .wheelAndKeys: .wheelAndKeys
        }
    }

    /// The settings in the section, in order.
    package var settings: [UserSetting] {
        switch self {
        case .display:
            DisplayOption.allCases.map(UserSetting.display)
        case .tooltips:
            [.value(.tooltipTrigger), .value(.tooltipDelay), .value(.tooltipStyle)]
        case .terminal:
            [
                .preference(.pictures), .preference(.terminalLinks), .preference(.alertSound),
                .preference(.desktopNotifications),
            ]
        case .textCursor:
            [.value(.textCursorShape), .value(.textCursorAnimation), .value(.textCursorSpeed)]
        case .focusAndKeys:
            [
                .preference(.focusBreathing), .value(.focusBreathingSpeed), .preference(.spelledOutKeys),
                .preference(.focusFollowsPointer), .preference(.arrowsFollowLayout),
            ]
        case .pointer:
            [.value(.doubleClickInterval), .value(.springLoadingDelay)]
        case .scrollBars:
            [
                .value(.scrollBarsShown), .value(.scrollIndicatorStyle), .value(.scrollBarClick),
                .preference(.wideScrollBars), .preference(.proportionalScrollThumb), .value(.scrollBarArrows),
            ]
        case .wheelAndKeys:
            [.value(.wheelScrollLines), .preference(.smoothKeyScrolling)]
        case .accessibility:
            [
                .preference(.differentiateWithoutColor), .preference(.reduceMotion),
                .preference(.reduceTransparency), .preference(.increaseContrast), .value(.textCursorFollowsFocus),
            ]
        }
    }

    /// A submenu of the View menu: its title, and its sections, parted by a
    /// rule.
    package struct Submenu {
        package let title: LocalizationKey.Settings
        package let sections: [SettingsSection]

        /// The submenu with the sections `isKept` keeps; `nil` when it keeps
        /// none.
        package func keeping(_ isKept: (SettingsSection) -> Bool) -> Self? {
            let kept = sections.filter(isKept)
            return kept.isEmpty ? nil : Self(title: title, sections: kept)
        }
    }

    /// The View menu's submenus, between the display options and the
    /// accessibility settings, which it lists itself.
    package static var submenus: [Submenu] {
        [
            Submenu(title: .tooltips, sections: [.tooltips]),
            Submenu(title: .terminal, sections: [.terminal]),
            Submenu(title: .textCursor, sections: [.textCursor]),
            Submenu(title: .focusAndKeys, sections: [.focusAndKeys]),
            Submenu(title: .pointer, sections: [.pointer]),
            Submenu(title: .scrolling, sections: [.scrollBars, .wheelAndKeys]),
        ]
    }
}
