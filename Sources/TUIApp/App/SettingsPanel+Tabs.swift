//  🖥️ TUI — A Terminal UI framework for Swift
//  SettingsPanel+Tabs.swift
//
//  TUI's own tabs in the settings panel, at either level of the person's
//  settings — this program's, or all programs' — each setting with a box
//  saying whether that level sets it, and a button to a tab that gives them
//  all back.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIForms
import TUIFoundation

// MARK: - The Level

/// Which of the person's settings TUI's tabs show and change.
enum SettingsLevel {
    /// This program's, as the panel opens: the values in force, a ticked box
    /// for each setting this program keeps.
    case thisProgram
    /// The person's settings for all programs (Settings for All Programs…).
    case allPrograms
}

// MARK: - TUI's Tabs

/// One of TUI's tabs: its sections (``SettingsSection``), each under its
/// heading, less what the app excludes, then Restore Defaults. As the View
/// menu offers them, from one model, so the two agree.
struct _SettingsTab: View {
    let tab: BuiltInSettingsTab
    let environment: EnvironmentValues
    let level: SettingsLevel

    var body: some View {
        let overrides = environment.viewPreferenceOverrides
        let environment = environment
        let level = level
        let sections = SettingsSection.inTab(tab).compactMap { section -> (SettingsSection, [UserSetting])? in
            let settings = overrides?.offered(section.settings) ?? section.settings
            return settings.isEmpty ? nil : (section, settings)
        }
        Form {
            _SettingsLevelHint(level: level)
            ForEach(sections, id: \.0) { section, settings in
                let rows = ForEach(settings, id: \.self) { setting in
                    _SettingRow(setting: setting, environment: environment, level: level)
                }
                if let title = section.title {
                    Section(content: { rows }, header: { Text(verbatim: UserSetting.word(title)) })
                } else {
                    rows
                }
            }
            _RestoreDefaultsRow(settings: sections.flatMap(\.1), overrides: overrides, level: level)
        }
    }
}

/// The line at the top of a tab saying what a ticked box means at `level`.
private struct _SettingsLevelHint: View {
    let level: SettingsLevel

    var body: some View {
        let key: LocalizationKey.Menu =
            switch level {
            case .thisProgram: .keptForThisProgramHint
            case .allPrograms: .setForAllProgramsHint
            }
        Text(verbatim: LocalizationService.shared.string(for: key)).foregroundStyle(.secondary)
    }
}

/// Restore Defaults: gives back, at the level shown, every setting in the tab
/// that it sets. For this program, that leaves what the person set for all
/// programs; for all programs, the computer's settings and TUI's own. Disabled
/// where there is nothing to give back.
private struct _RestoreDefaultsRow: View {
    let settings: [UserSetting]
    let overrides: ViewPreferenceOverrides?
    let level: SettingsLevel

    var body: some View {
        let overrides = overrides
        let level = level
        let set = settings.filter { level.sets($0, in: overrides) }
        Button(UserSetting.word(LocalizationKey.Settings.restoreDefaults)) {
            for setting in set {
                switch level {
                case .thisProgram: overrides?.giveBack(setting)
                case .allPrograms: overrides?.setForAllPrograms(setting, nil)
                }
            }
        }
        .focusID("tui.settings.restoreDefaults")
        .disabled(set.isEmpty)
    }
}

// MARK: - The Rows

@MainActor
extension SettingsLevel {
    /// Whether this level sets `setting`.
    func sets(_ setting: UserSetting, in overrides: ViewPreferenceOverrides?) -> Bool {
        switch self {
        case .thisProgram: overrides?.isSetForProgram(setting) ?? false
        case .allPrograms: overrides?.allPrograms[setting] != nil
        }
    }

    /// Sets `setting` to `value` at this level, which ticks its box.
    func set(_ setting: UserSetting, to value: SettingValue, in environment: EnvironmentValues) {
        switch self {
        case .thisProgram: environment.chooseSetting(setting, value)
        case .allPrograms: environment.viewPreferenceOverrides?.setForAllPrograms(setting, value)
        }
    }
}

/// One of TUI's settings in a row: its box, saying whether `level` sets it,
/// then its control, faint where the level does not and it shows the value
/// inherited, and a line of help under it where its name is not enough.
///
/// For this program, the control shows the value in force, and a change
/// chooses it for the run and saves it for the program, as the View menu's do.
/// For all programs, it shows the person's value, or faint, the one it
/// inherits. Ticking the box sets the value shown at the level; unticking
/// gives the setting back. The box is a check of its own, before the control
/// in Tab order. Disabled outside a running app, which has no settings to hold.
private struct _SettingRow: View {
    let setting: UserSetting
    let environment: EnvironmentValues
    let level: SettingsLevel

    var body: some View {
        let overrides = environment.viewPreferenceOverrides
        let shown = shown
        let isSet = level.sets(setting, in: overrides)
        HStack(alignment: .top, spacing: 1) {
            Toggle(boxTitle, isOn: isSetHere(shown: shown))
                .focusID("tui.settings.setHere.\(setting.key)")
                .labelsHidden()
                .disabled(!canSetHere(isSet))
            VStack(alignment: .leading, spacing: 0) {
                control(shown: shown)
                if let help = setting.help {
                    Text(verbatim: help).foregroundStyle(.secondary)
                }
            }
            .foregroundStyle(isSet ? HierarchicalShapeStyle.primary : HierarchicalShapeStyle.tertiary)
        }
        .disabled(overrides == nil)
    }

    private var boxTitle: String {
        switch level {
        case .thisProgram: UserSetting.word(LocalizationKey.Menu.keepForThisProgram)
        case .allPrograms: UserSetting.word(LocalizationKey.Menu.setForAllPrograms)
        }
    }

    /// The value the row shows.
    private var shown: SettingValue {
        let overrides = environment.viewPreferenceOverrides
        switch (level, setting) {
        case (.thisProgram, .display(let option)):
            return .identifier(DisplayChoices(environment: environment).identifierShown(option))
        case (.thisProgram, _):
            return setting.value(in: environment)
        case (.allPrograms, _):
            return overrides?.allPrograms[setting] ?? overrides?.inheritedBeneathAllPrograms(setting)
                ?? setting.defaultValue
        }
    }

    /// Whether the box can be ticked, or unticked where it `isSet`: not for a
    /// display option the app decides itself.
    private func canSetHere(_ isSet: Bool) -> Bool {
        guard case .display(let option) = setting, level == .thisProgram else { return true }
        return isSet || DisplayChoices(environment: environment).choosesThroughSettings(option)
    }

    /// The row's box, where the value shown is `shown`.
    private func isSetHere(shown: SettingValue) -> Binding<Bool> {
        let (setting, environment, level) = (setting, environment, level)
        let overrides = environment.viewPreferenceOverrides
        return Binding(
            get: { level.sets(setting, in: overrides) },
            set: { isSet in
                switch (level, isSet) {
                case (_, true): level.set(setting, to: shown, in: environment)
                case (.thisProgram, false): overrides?.giveBack(setting)
                case (.allPrograms, false): overrides?.setForAllPrograms(setting, nil)
                }
            })
    }

    @ViewBuilder
    private func control(shown: SettingValue) -> some View {
        let (setting, environment, level) = (setting, environment, level)
        switch setting {
        case .display(let option):
            displayChoices.formRow(option)
        case .preference, .value:
            SettingControl(setting: setting, value: shown, focusID: "tui.settings.\(setting.key)") {
                level.set(setting, to: $0, in: environment)
            }
        }
    }

    /// The display options' choices at this level: for this program, the ones
    /// in force, chosen as the View menu's are — into the app's state where it
    /// handed `DisplayCommands` some, which the app keeps as it likes, and
    /// otherwise through TUI's managers, saved for the program; for all
    /// programs, the person's, chosen through bindings into them.
    private var displayChoices: DisplayChoices {
        guard level == .allPrograms, let overrides = environment.viewPreferenceOverrides else {
            return DisplayChoices(environment: environment)
        }
        func id(_ option: DisplayOption) -> String {
            overrides.allPrograms.identifier(option) ?? option.defaultIdentifier
        }
        func set(_ option: DisplayOption, _ id: String) {
            overrides.setForAllPrograms(.display(option), .identifier(id))
        }
        let palette = Binding<any Palette>(
            get: { PaletteRegistry.palette(withId: id(.palette)) ?? PaletteRegistry.all[0] },
            set: { set(.palette, $0.id) })
        let appearance = Binding<Appearance>(
            get: { AppearanceRegistry.all.first { $0.id == id(.borderStyle) } ?? AppearanceRegistry.all[0] },
            set: { set(.borderStyle, $0.id) })
        let controlStyle = Binding<ControlStyle>(
            get: { ControlStyle.standardStyles.first { $0.id == id(.controlStyle) } ?? .automatic },
            set: { set(.controlStyle, $0.id) })
        return DisplayChoices(
            managers: (nil, nil, nil), setByScene: [],
            inForce: (environment.palette, environment.appearance, environment.controlStyle),
            bindings: (palette, appearance, controlStyle))
    }
}
