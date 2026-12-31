//  🖥️ TUI — A Terminal UI framework for Swift
//  ConfigurationFolderTests.swift
//
//  Where an app's settings are kept on each system, and that `TUI_CONFIG_DIR`
//  moves them off the home folder. Every system's rule is asked on this
//  machine, with a made-up home: nothing here touches a real one.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIStrings

@Suite("Configuration folders")
struct ConfigurationFolderTests {
    private let home = URL(fileURLWithPath: "/home/someone", isDirectory: true)

    private func folder(_ system: ConfigurationFolder.System, _ environment: [String: String] = [:]) -> String {
        ConfigurationFolder.folder(named: "myapp", for: system, environment: environment, home: home).path
    }

    @Test("TUI_CONFIG_DIR moves an app's folder on every system")
    func configDirectoryMovesAppFolder() {
        let environment = ["TUI_CONFIG_DIR": "/tmp/try", "XDG_CONFIG_HOME": "/xdg", "APPDATA": "/appdata"]
        for system: ConfigurationFolder.System in [.macOS, .windows, .other] {
            let app = folder(system, environment)
            #expect(app == "/tmp/try/myapp", "\(system): \(app)")
        }
    }

    @Test("An empty TUI_CONFIG_DIR is no setting")
    func emptyConfigDirectory() {
        #expect(folder(.other, ["TUI_CONFIG_DIR": ""]) == "/home/someone/.config/myapp")
    }

    /// The XDG Base Directory Specification has a relative path ignored; taken,
    /// the settings followed whichever folder the app was started in.
    @Test("An XDG_CONFIG_HOME that isn't a full path is no setting", arguments: ["config", "./config", "~/config", ""])
    func relativeConfigHome(_ path: String) {
        #expect(folder(.other, ["XDG_CONFIG_HOME": path]) == "/home/someone/.config/myapp")
    }

    @Test("An app's own folder is beside TUI's, in Foundation's Application Support on macOS")
    func appFolder() {
        let support = URL(fileURLWithPath: "/sandbox/Application Support", isDirectory: true)
        let mac = ConfigurationFolder.folder(
            named: "myapp", for: .macOS, environment: [:], home: home, applicationSupport: support)
        #expect(mac.path == "/sandbox/Application Support/myapp")
        let linux = ConfigurationFolder.folder(named: "myapp", for: .other, environment: [:], home: home)
        #expect(linux.path == "/home/someone/.config/myapp")
    }
}
