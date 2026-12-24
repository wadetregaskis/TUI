//  🖥️ TUI — A Terminal UI framework for Swift
//  SettingControl.swift
//
//  One of TUI's own settings as a control: a check, or a picker of its
//  values, as the settings panel and the View menu both draw it.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation
import TUIPickers

/// `setting`'s control, showing `value`: a `Toggle` for a check, and a
/// `Picker` — in a menu, a submenu — for a choice from a list. Not for a
/// display option, whose picker is ``DisplayChoices``'.
package struct SettingControl: View {
    let setting: UserSetting
    let value: SettingValue
    let focusID: String?
    let choose: (SettingValue) -> Void
    @Environment(\.locale) private var locale

    package init(setting: UserSetting, value: SettingValue, focusID: String? = nil, choose: @escaping (SettingValue) -> Void) {
        self.setting = setting
        self.value = value
        self.focusID = focusID
        self.choose = choose
    }

    package var body: some View {
        let (value, choose) = (value, choose)
        switch setting {
        case .display:
            EmptyView()
        case .preference(let preference):
            let toggle = Toggle(
                preference.title, isOn: Binding(get: { value == .bool(true) }, set: { choose(.bool($0)) }))
            focusID.map(toggle.focusID) ?? toggle
        case .value(let preference):
            let picker = Picker(preference.title, selection: Binding(get: { value }, set: choose)) {
                ForEach(preference.options(including: value), id: \.self) { option in
                    Text(verbatim: preference.title(of: option, in: locale)).tag(option)
                }
            }
            focusID.map(picker.focusID) ?? picker
        }
    }
}

extension EnvironmentValues {
    /// Chooses `value` for `setting` this run, and saves it for the program:
    /// what a choice in the View menu, or in the settings panel for this
    /// program, does. A choice of when tooltips show starts from it, whatever
    /// the Help menu's two items were turned to.
    @MainActor
    package func chooseSetting(_ setting: UserSetting, _ value: SettingValue) {
        if setting == .value(.tooltipTrigger), let tooltipState {
            tooltipState.showsTooltips = true
            tooltipState.showsAllTooltips = false
        }
        viewPreferenceOverrides?.choose(setting, value)
    }
}
