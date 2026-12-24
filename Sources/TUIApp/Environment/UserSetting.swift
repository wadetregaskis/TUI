//  🖥️ TUI — A Terminal UI framework for Swift
//  UserSetting.swift
//
//  TUI's own settings as they are kept between runs: each one's key, its value
//  as saved, and one level's worth of them — the person's for this program, or
//  for every program.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation
import TUITerminalHost

// MARK: - The Display Options

/// A display option the View menu and the settings panel's View tab choose
/// among: what the app's palette, appearance and control style managers hold.
package enum DisplayOption: CaseIterable, Hashable, Sendable {
    case palette
    case borderStyle
    case controlStyle

    /// The option as a scene states it for itself.
    package var sceneOption: SceneDisplayOptions {
        switch self {
        case .palette: .palette
        case .borderStyle: .appearance
        case .controlStyle: .controlStyle
        }
    }

    /// What the View menu and the panel call it.
    package var title: LocalizationKey.Menu {
        switch self {
        case .palette: .palette
        case .borderStyle: .borderStyle
        case .controlStyle: .controlStyle
        }
    }

    /// The identifiers of the built-in options, in the order they are offered.
    package var identifiers: [String] {
        switch self {
        case .palette: PaletteRegistry.all.map(\.id)
        case .borderStyle: AppearanceRegistry.all.map(\.id)
        case .controlStyle: ControlStyle.standardStyles.map(\.id)
        }
    }

    /// TUI's default: the first option offered, which each manager starts at.
    package var defaultIdentifier: String { identifiers[0] }
}

// MARK: - The Settings

/// One of TUI's own settings, as it is kept: a display option, a check, or a
/// choice from a list.
///
/// Its ``key`` names it in the person's file of settings for all programs
/// (`defaults.json`) and, after `TUISettings.`, in a program's own store. The
/// keys are a published format: never rename one.
package enum UserSetting: Hashable, Sendable {
    case display(DisplayOption)
    case preference(ViewPreference)
    case value(ValuePreference)

    /// Every setting, in the order the panel lists them, tab by tab.
    package static let allCases: [Self] = SettingsSection.allCases.flatMap(\.settings)

    /// The setting's name where it is kept.
    package var key: String {
        switch self {
        case .display(.palette): "palette"
        case .display(.borderStyle): "borderStyle"
        case .display(.controlStyle): "controlStyle"
        case .preference(let preference): preference.key
        case .value(let preference): preference.key
        }
    }

    /// The setting `key` names, or `nil` for a key TUI does not know.
    package init?(key: String) {
        guard let setting = Self.allCases.first(where: { $0.key == key }) else { return nil }
        self = setting
    }

    /// The key it is kept under in a program's own store.
    package var programStoreKey: String { "TUISettings.\(key)" }

    /// Whether `value` is one this setting can take: a check's `Bool`, the
    /// identifier of one of a display option's built-in options, or what a
    /// choice accepts (``ValuePreference/accepts(_:)``).
    package func accepts(_ value: SettingValue) -> Bool {
        switch (self, value) {
        case (.preference, .bool): true
        case (.display(let option), .identifier(let id)): option.identifiers.contains(id)
        case (.value(let preference), _): preference.accepts(value)
        default: false
        }
    }

    /// TUI's default, where nothing else says.
    package var defaultValue: SettingValue {
        switch self {
        case .display(let option): .identifier(option.defaultIdentifier)
        case .preference(let preference): .bool(preference.defaultValue)
        case .value(let preference): preference.defaultValue
        }
    }

    /// What the setting is in `environment`: what the View menu and the
    /// panel show.
    package func value(in environment: EnvironmentValues) -> SettingValue {
        switch self {
        case .display(.palette): .identifier(environment.palette.id)
        case .display(.borderStyle): .identifier(environment.appearance.id)
        case .display(.controlStyle): .identifier(environment.controlStyle.id)
        case .preference(let preference): .bool(preference.isOn(in: environment))
        case .value(let preference): preference.value(in: environment)
        }
    }

    /// Writes `value` into `environment`: nothing for a display option, which
    /// is its manager's.
    func set(_ value: SettingValue, in environment: inout EnvironmentValues) {
        switch (self, value) {
        case (.preference(let preference), .bool(let isOn)): preference.set(isOn, in: &environment)
        case (.value(let preference), _): preference.set(value, in: &environment)
        default: break
        }
    }
}

extension ViewPreference {
    /// The preference's name where it is kept (``UserSetting/key``).
    package var key: String {
        switch self {
        case .differentiateWithoutColor: "differentiateWithoutColor"
        case .reduceMotion: "reduceMotion"
        case .reduceTransparency: "reduceTransparency"
        case .increaseContrast: "increaseContrast"
        case .focusBreathing: "focusBreathing"
        case .spelledOutKeys: "spelledOutKeys"
        case .focusFollowsPointer: "focusFollowsPointer"
        case .arrowsFollowLayout: "arrowsFollowLayout"
        case .wideScrollBars: "wideScrollBars"
        case .proportionalScrollThumb: "proportionalScrollThumb"
        case .smoothKeyScrolling: "smoothKeyScrolling"
        case .pictures: "pictures"
        case .terminalLinks: "terminalLinks"
        case .alertSound: "alertSound"
        case .desktopNotifications: "desktopNotifications"
        }
    }

    /// TUI's default, where nothing else says.
    package var defaultValue: Bool {
        switch self {
        case .focusBreathing, .proportionalScrollThumb, .pictures, .terminalLinks, .alertSound,
            .desktopNotifications:
            true
        case .differentiateWithoutColor, .reduceMotion, .reduceTransparency, .increaseContrast, .spelledOutKeys,
            .focusFollowsPointer, .arrowsFollowLayout, .wideScrollBars, .smoothKeyScrolling:
            false
        }
    }

    /// The host's accessibility setting for this preference, where it has one.
    package var accessibility: AccessibilityPreferences? {
        switch self {
        case .reduceMotion: .reduceMotion
        case .reduceTransparency: .reduceTransparency
        case .differentiateWithoutColor: .differentiateWithoutColor
        case .increaseContrast: .increaseContrast
        default: nil
        }
    }

    /// What the user's variables state, by preference, from what the app
    /// runner read of them: each accessibility preference `requested` (`1`)
    /// or `declined` (`0`), the names under `TUI_KEY_SYMBOLS=0` and the
    /// symbols under `1`, a still focus under `TUI_BREATHING=0` and a
    /// breathing one under `1`. A preference no variable states is left out.
    package static func stated(
        requestedAccessibility requested: AccessibilityPreferences,
        declinedAccessibility declined: AccessibilityPreferences, keyNotation: KeyNotation?, focusBreathes: Bool?
    ) -> [Self: Bool] {
        var stated: [Self: Bool] = [:]
        for preference in allCases {
            guard let accessibility = preference.accessibility else { continue }
            if requested.contains(accessibility) {
                stated[preference] = true
            } else if declined.contains(accessibility) {
                stated[preference] = false
            }
        }
        if let keyNotation { stated[.spelledOutKeys] = keyNotation == .spelledOut }
        if let focusBreathes { stated[.focusBreathing] = focusBreathes }
        return stated
    }
}

// MARK: - A Value

/// A setting's value as it is kept: a check's, the name of a display option
/// or of one of a choice's values, or a number.
package enum SettingValue: Hashable, Sendable {
    case bool(Bool)
    case identifier(String)
    case number(Double)

    /// A span of time as it is kept: a number of seconds.
    package static func seconds(_ duration: Duration) -> Self { .number(duration / .seconds(1)) }
}

/// So that a choice's values can be listed as they are kept.
extension SettingValue: ExpressibleByStringLiteral, ExpressibleByFloatLiteral, ExpressibleByIntegerLiteral,
    ExpressibleByBooleanLiteral
{
    package init(booleanLiteral value: Bool) { self = .bool(value) }
    package init(stringLiteral value: String) { self = .identifier(value) }
    package init(floatLiteral value: Double) { self = .number(value) }
    package init(integerLiteral value: Int) { self = .number(Double(value)) }
}

// MARK: - One Level

/// The settings one level sets — the person's for this program, or for all
/// programs — each one it sets with its value; a setting it leaves out it
/// does not set.
package struct SettingsLayer: Equatable, Sendable {
    /// What the level sets, by setting.
    package var values: [UserSetting: SettingValue] = [:]

    package init(_ values: [UserSetting: SettingValue] = [:]) {
        self.values = values
    }

    /// The value the level sets for `setting`, or `nil` where it sets none.
    package subscript(setting: UserSetting) -> SettingValue? {
        get { values[setting] }
        set { values[setting] = newValue }
    }

    /// Whether the level turns `preference` on or off, or `nil` where it
    /// says nothing.
    package func isOn(_ preference: ViewPreference) -> Bool? {
        guard case .bool(let isOn) = values[.preference(preference)] else { return nil }
        return isOn
    }

    /// The identifier the level chooses for `option`, or `nil` where it says
    /// nothing.
    package func identifier(_ option: DisplayOption) -> String? {
        guard case .identifier(let id) = values[.display(option)] else { return nil }
        return id
    }
}
