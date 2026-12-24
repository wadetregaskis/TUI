//  🖥️ TUI — A Terminal UI framework for Swift
//  SettingsPageApp.swift
//
//  An app of one page under a menu bar, with whichever of TUI's settings
//  saved for it, or for all programs, and whichever excluded: what the tests of
//  the settings run.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

@testable import TUIApp
import TUICommands
import TUIFoundation
import TUITesting
import TUITestSupport

/// `page` in a window, excluding `excluded` of TUI's settings, under a menu
/// bar.
package struct SettingsPageApp: App {
    let page: () -> AnyView
    let excluded: Set<BuiltInSetting>

    package init() { self.init(page: { AnyView(EmptyView()) }, excluded: []) }

    package init(page: @escaping () -> AnyView, excluded: Set<BuiltInSetting>) {
        self.page = page
        self.excluded = excluded
    }

    package var body: some Scene {
        WindowGroup { page() }
            .builtInSettings(excluding: excluded)
            .commands { CommandMenu("Note") {} }
    }
}

/// Where one run of a program keeps its settings, for the next to read.
@MainActor
package struct SettingsFiles {
    /// The program's own store.
    package let store: JSONFileStorage
    /// The person's file for all programs.
    package let allPrograms: AllProgramsSettingsFile

    /// Files of a test's own, holding `program` for the program and
    /// `allPrograms` for every program.
    package init(
        program: [UserSetting: SettingValue] = [:], allPrograms saved: [UserSetting: SettingValue] = [:]
    ) {
        let folder = TestFiles.folder.appendingPathComponent("tui-settings-\(UUID().uuidString)", isDirectory: true)
        store = JSONFileStorage(fileURL: folder.appendingPathComponent("settings.json"))
        allPrograms = AllProgramsSettingsFile(url: folder.appendingPathComponent("TUI/defaults.json"))
        for (setting, value) in program {
            switch value {
            case .bool(let isOn): store.setValue(isOn, forKey: setting.programStoreKey)
            case .identifier(let name): store.setValue(name, forKey: setting.programStoreKey)
            case .number(let number): store.setValue(number, forKey: setting.programStoreKey)
            }
        }
        for (setting, value) in saved { allPrograms.write(value, for: setting) }
    }

    /// A run of an app of `page` that keeps its settings here, not drawn yet.
    package func launch(
        excluding excluded: Set<BuiltInSetting> = [], width: Int = 60, height: Int = 14,
        @ViewBuilder page: @escaping () -> some View
    ) -> TestApp {
        let app = TestApp(
            SettingsPageApp(page: { AnyView(page()) }, excluded: excluded), width: width, height: height)
        app.headless.keepSettings(programStore: store, allProgramsFile: allPrograms)
        return app
    }
}
