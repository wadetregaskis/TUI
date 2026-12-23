//  🖥️ TUI — A Terminal UI framework for Swift
//  TestAppLanguageTests.swift
//
//  A TestApp speaks English unless the test names another language, whatever
//  the machine's is, and a language its app chooses is written to no file.
//  No `@testable`, as a client's tests.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing
import TUIPresentation
import TUITesting

/// An alert whose buttons are TUI's own words: their roles' titles.
private struct DeleteAlert: View {
    var body: some View {
        Text("Notes")
            .alert("Delete the note?", isPresented: .constant(true)) {
                Button(role: .cancel) {}
                Button(role: .destructive) {}
            }
    }
}

/// A language picker of one language.
private struct GermanPicker: View {
    var body: some View {
        VStack {
            Button("Deutsch") { LocalizationService.shared.setLanguage(.german) }
            Button(role: .cancel) {}
        }
    }
}

@MainActor
@Suite("A TestApp speaks English unless told, wherever its tests run")
struct TestAppLanguageTests {
    /// Makes the child's locale German, as a developer's in Germany is, before
    /// anything reads it.
    private static func speakGerman() {
        for name in ["LANGUAGE", "LC_ALL", "LC_MESSAGES"] { ChildProcessEnvironment.set(name, to: nil) }
        ChildProcessEnvironment.set("LANG", to: "de_DE.UTF-8")
    }

    #if !os(WASI)  // Exit tests need a child process, which WASI cannot start.
        @Test("Under a German locale an alert's buttons read English")
        func englishUnderAGermanLocale() async {
            await #expect(processExitsWith: .success) {
                await MainActor.run {
                    Self.speakGerman()
                    // What a running app would draw in: the process's language.
                    #expect(LocalizationService.shared.currentLanguage == .german)
                    let screen = TestApp(width: 50, height: 12) { DeleteAlert() }.screen
                    #expect(screen.contains("Cancel"), "\(screen)")
                    #expect(screen.contains("Delete"), "\(screen)")
                    #expect(!screen.contains("Abbrechen"), "\(screen)")
                }
            }
        }

        @Test("A language the app chooses is drawn, and written to no file")
        func chosenLanguageIsKeptInMemory() async {
            await #expect(processExitsWith: .success) {
                await MainActor.run {
                    // The app's configuration folder, and the home it would be in
                    // by default, are a folder of this test's: what a write would
                    // leave, it leaves there.
                    let folder = FileManager.default.temporaryDirectory
                        .appendingPathComponent("TestAppLanguageTests-\(UUID().uuidString)")
                    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    defer { try? FileManager.default.removeItem(at: folder) }
                    ChildProcessEnvironment.set("TUI_CONFIG_DIR", to: folder.path)
                    ChildProcessEnvironment.set("HOME", to: folder.path)
                    let app = TestApp(width: 30, height: 4) { GermanPicker() }
                    #expect(app.screen.contains("Cancel"))
                    #expect(throws: Never.self) { try app.click("Deutsch") }
                    #expect(app.screen.contains("Abbrechen"), "\(app.screen)")
                    let left = (try? FileManager.default.subpathsOfDirectory(atPath: folder.path)) ?? []
                    #expect(left.isEmpty, "\(left)")
                }
            }
        }
    #endif

    @Test("A test names the language its app speaks")
    func namedLanguage() {
        let screen = TestApp(width: 50, height: 12, locale: Locale(identifier: "de")) { DeleteAlert() }.screen
        #expect(screen.contains("Abbrechen"), "\(screen)")
    }
}
