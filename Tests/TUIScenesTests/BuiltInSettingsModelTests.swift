//  🖥️ TUI — A Terminal UI framework for Swift
//  BuiltInSettingsModelTests.swift
//
//  TUI's own settings as a set: every one in the panel and the View menu
//  once, saved for the program and for all programs and read back, whichever
//  kind of value it holds; and which layer decides one with a list of values.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIFoundation
import TUIScenes
import TUITesting
import TUITextInput

/// What the page read.
@MainActor
private final class Probe {
    var springLoading: Duration?
    var reduceMotion = false
    var paletteID = ""
}

private struct ProbePage: View {
    let probe: Probe
    @State private var text = ""
    @Environment(\.springLoadingDelay) private var springLoading
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.palette) private var palette

    var body: some View {
        probe.springLoading = springLoading
        probe.reduceMotion = reduceMotion
        probe.paletteID = palette.id
        return TextField("", text: $text).frame(width: 12)
    }
}

/// An app whose scene states a bar for the text cursor.
private struct BarCursorApp: App {
    init() {}
    var body: some Scene {
        WindowGroup { ProbePage(probe: Probe()) }
            .environment(\.textCursorStyle, TextCursorStyle(shape: .bar))
    }
}

@MainActor
@Suite("TUI's settings, all of them")
struct BuiltInSettingsModelTests {
    private static let tabs: [BuiltInSettingsTab] = [.view, .input, .scrolling, .accessibility]

    /// A value for `setting` that isn't its default.
    private func other(_ setting: UserSetting) throws -> SettingValue {
        switch setting {
        case .preference(let preference): .bool(!preference.defaultValue)
        case .display(.palette): "amber"
        case .display(.borderStyle): "heavy"
        case .display(.controlStyle): "lines"
        case .value(let value): try #require(value.options.first { $0 != value.defaultValue })
        }
    }

    /// The focus stops of the panel's `tab`th tab, walked with Tab from the
    /// strip until they come round.
    private func stops(tab: Int, in app: TestApp) -> [String] {
        app.press(.f2)
        if app.screen.contains("│ Input") {
            for _ in 0..<tab { app.press(.right) }
            app.press(.space)
        } else {
            // A narrow terminal's menu of the tabs.
            app.press(.space)
            for _ in 0..<tab { app.press(.down) }
            app.press(.enter)
        }
        var stops: [String] = []
        for _ in 0..<80 {
            app.press(.tab)
            guard let id = app.focusedID, !stops.contains(id) else { break }
            stops.append(id)
        }
        app.press(.escape)
        return stops
    }

    @Test("Every setting is in one section, has a title, and has a name an app can leave it out by")
    func everySettingOnce() {
        let laidOut = SettingsSection.allCases.flatMap(\.settings)
        #expect(Set(laidOut).count == laidOut.count)
        let all = DisplayOption.allCases.map(UserSetting.display) + ViewPreference.allCases.map(UserSetting.preference)
            + ValuePreference.allCases.map(UserSetting.value)
        #expect(Set(laidOut) == Set(all))
        #expect(Set(UserSetting.allCases.map(\.key)).count == all.count, "a key each")
        #expect(Set(SettingsSection.submenus.flatMap(\.sections) + [.display, .accessibility]) == Set(SettingsSection.allCases))
        for setting in all { #expect(!setting.title.isEmpty) }
        for value in ValuePreference.allCases {
            #expect(value.options.contains(value.defaultValue), "\(value)")
            #expect(value.options.allSatisfy(value.accepts), "\(value)")
            #expect(Set(value.options.map { value.title(of: $0, in: Locale(identifier: "en")) }).count == value.options.count, "\(value)")
        }
    }

    @Test("The keyboard reaches every setting in the panel, and its box, in an 80 by 24 terminal and a small one", arguments: [80, 44])
    func panelReachesEverySetting(width: Int) {
        for (index, tab) in Self.tabs.enumerated() {
            let settings = SettingsSection.inTab(tab).flatMap(\.settings)
            // One set, so that Restore Defaults has something to restore.
            let app = SettingsFiles(program: [settings[0]: settings[0].defaultValue])
                .launch(width: width, height: width == 80 ? 24 : 12) { Text("PAGE") }
            let stops = stops(tab: index, in: app)
            for setting in settings {
                #expect(stops.contains("tui.settings.\(setting.key)"), "\(setting.key): \(stops)")
                #expect(stops.contains("tui.settings.setHere.\(setting.key)"), "\(setting.key)")
            }
            #expect(stops.contains("tui.settings.restoreDefaults"), "\(tab)")
        }
    }

    @Test("Each is saved for the program and for all programs, and the next run reads it back")
    func savedAndReadBack() throws {
        for setting in UserSetting.allCases {
            let value = try other(setting)
            let files = SettingsFiles()
            let first = files.launch { Text("PAGE") }.headless.viewPreferenceOverrides
            first.choose(setting, value)
            let again = files.launch { Text("PAGE") }.headless.viewPreferenceOverrides
            #expect(again.saved(setting) == value && again.program[setting] == value, "\(setting.key)")

            let shared = SettingsFiles()
            shared.launch { Text("PAGE") }.headless.viewPreferenceOverrides.setForAllPrograms(setting, value)
            let other = shared.launch { Text("PAGE") }.headless.viewPreferenceOverrides
            #expect(other.saved(setting) == value && other.program[setting] == nil, "\(setting.key)")
        }
    }

    @Test("A saved value outside what a setting takes is passed over")
    func nonsenseSaved() {
        let files = SettingsFiles(program: [
            .value(.wheelScrollLines): 900, .value(.textCursorShape): "triangle", .value(.tooltipDelay): "soon",
            .value(.textCursorSpeed): true, .value(.springLoadingDelay): 2,
        ])
        let overrides = files.launch { Text("PAGE") }.headless.viewPreferenceOverrides
        #expect(overrides.program.values == [.value(.springLoadingDelay): 2])
    }

    @Test("A choice in the panel takes effect at once, and is saved: the wheel's lines, by keyboard")
    func chosenInThePanel() {
        let files = SettingsFiles()
        let app = files.launch(width: 80, height: 24) { Text("PAGE") }
        app.press(.f2)
        app.press(.right, times: 2)
        app.press(.space)
        for _ in 0..<60 where app.focusedID != "tui.settings.wheelScrollLines" { app.press(.tab) }
        #expect(app.focusedID == "tui.settings.wheelScrollLines")
        app.press(.space)
        app.press(.down)
        app.press(.enter)
        #expect(files.store.value(forKey: "TUISettings.wheelScrollLines") == 5.0, "\(app.screen)")
    }

    @Test("A number is written as the app's locale writes it")
    func numbersInTheLocale() {
        let app = TestApp(SettingsPageApp(), width: 80, height: 24, locale: Locale(identifier: "de"))
        app.press(.f2)
        #expect(app.screen.contains("0,6 s"), "\(app.screen)")
    }

    @Test("Restore Defaults gives back every setting of its tab, and no other tab's")
    func restoreDefaults() {
        let files = SettingsFiles(program: [
            .value(.textCursorShape): "bar", .preference(.focusBreathing): false, .value(.wheelScrollLines): 1,
        ])
        let app = files.launch(width: 80, height: 24) { Text("PAGE") }
        app.press(.f2)
        app.press(.right)
        app.press(.space)
        for _ in 0..<60 where app.focusedID != "tui.settings.restoreDefaults" { app.press(.tab) }
        app.press(.space)
        #expect(app.headless.viewPreferenceOverrides.program.values == [.value(.wheelScrollLines): 1])
        #expect(files.store.value(forKey: "TUISettings.textCursorShape") as String? == nil)
        #expect(files.store.value(forKey: "TUISettings.wheelScrollLines") == 1.0)
    }

    // MARK: Which Layer Decides

    @Test("A list of values goes through the same layers as a check: this run, variable, program, all programs, computer, default")
    func precedence() {
        let setting = UserSetting.value(.springLoadingDelay)
        func read(
            run: SettingValue? = nil, variable: SettingValue? = nil, program: SettingValue? = nil,
            all: SettingValue? = nil, host: Duration? = nil
        ) -> Duration? {
            let probe = Probe()
            let files = SettingsFiles(
                program: program.map { [setting: $0] } ?? [:], allPrograms: all.map { [setting: $0] } ?? [:])
            let app = files.launch { ProbePage(probe: probe) }
            let overrides = app.headless.viewPreferenceOverrides
            overrides.host.springLoadingDelay = host
            if let variable { overrides.variables[setting] = variable }
            app.advance(by: .milliseconds(20))
            if let run {
                overrides.choose(setting, run)
                app.advance(by: .milliseconds(20))
            }
            return probe.springLoading
        }
        let usual = read()
        #expect(read(host: .seconds(4)) == .seconds(4) && usual != .seconds(4))
        #expect(read(all: 2, host: .seconds(4)) == .seconds(2))
        #expect(read(program: 3, all: 2, host: .seconds(4)) == .seconds(3))
        #expect(read(variable: 1, program: 3, all: 2, host: .seconds(4)) == .seconds(1))
        #expect(read(run: 0.2, variable: 1, program: 3, all: 2, host: .seconds(4)) == .milliseconds(200))
    }

    @Test("The program's code goes over what was saved, and this run's choice over the code")
    func codeOverSaved() {
        let files = SettingsFiles(program: [.value(.textCursorShape): "underscore"])
        let app = TestApp(BarCursorApp(), width: 40, height: 6)
        app.headless.keepSettings(programStore: files.store, allProgramsFile: files.allPrograms)
        #expect(app.screen.contains("▎"), "\(app.screen)")
        app.headless.viewPreferenceOverrides.choose(.value(.textCursorShape), "underscore")
        app.advance(by: .milliseconds(20))
        #expect(app.screen.contains("▁") && !app.screen.contains("▎"), "\(app.screen)")
    }
}
