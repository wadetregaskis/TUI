//  🖥️ TUI — A Terminal UI framework for Swift
//  SubtreeLocaleTitledControlsTests.swift
//
//  The titles, prompts and hints of controls and presentations made from a
//  key (text fields, cards and panels, alerts and dialogs, menu pickers,
//  `.help`, a list's title and the toolbar customisation panel) follow
//  `.environment(\.locale, _)`. Split from SubtreeLocaleControlsTests.swift,
//  which keeps TUI's own built-in chrome.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIChrome
@testable import TUICore
import TUIForms
@testable import TUIFoundation
import TUIPickers
import TUIScenes
@testable import TUIStrings
import TUITables
@testable import TUITesting
@testable import TUITestSupport
import TUITextInput

@MainActor
@Suite("Keyed control titles and prompts follow a subtree's locale", .rendersEnglishUI)
struct SubtreeLocaleTitledControlsTests {
    private func frame(_ app: TestApp, _ now: inout Int64) {
        now += 16_666_667
        app.frame(atNanos: now)
    }

    private struct Item: Identifiable {
        let id: Int
        let name: String
        let note: String
    }

    @Test("TextField and SecureField titles and prompts follow a subtree's locale")
    func textFieldAndSecureFieldPromptsFollowSubtreeLocale() {
        LocalizationService.shared.register(translations: [
            "en": ["test.field.title": "Translated!", "test.field.prompt": "**Saved!**"],
            "de": ["test.field.title": "Übersetzt!", "test.field.prompt": "**Gespeichert!**"],
        ])
        let app = TestApp(width: 40, height: 12) {
            VStack(alignment: .leading) {
                TextField("test.field.title", text: .constant(""))
                TextField("Name", text: .constant(""), prompt: Text("test.field.prompt"))
                TextField("test.field.title", text: .constant(""), axis: .vertical)
                SecureField("test.field.title", text: .constant(""))
                SecureField("Password", text: .constant(""), prompt: Text("test.field.prompt"))
            }
            .environment(\.locale, Locale(identifier: "de"))
        }
        let out = app.screen.lines.joined(separator: "\n")
        #expect(
            out.components(separatedBy: "Übersetzt!").count - 1 == 3,
            "TextField horizontal, vertical and SecureField title placeholders: \(out)")
        #expect(
            out.components(separatedBy: "Gespeichert!").count - 1 == 2,
            "TextField and SecureField explicit prompts: \(out)")
    }

    @Test("Card and Panel LocalizedStringKey titles follow a subtree's locale")
    func cardAndPanelTitlesFollowSubtreeLocale() {
        LocalizationService.shared.register(translations: [
            "en": ["test.box.card": "Summary", "test.box.panel": "Inspector"],
            "de": ["test.box.card": "Übersicht", "test.box.panel": "Inspektor"],
        ])
        let app = TestApp(width: 40, height: 12) {
            VStack(alignment: .leading) {
                Card(title: "test.box.card") { Text("A") }
                Panel("test.box.panel") { Text("B") }
            }
            .environment(\.locale, Locale(identifier: "de"))
        }
        let out = app.screen.lines.joined(separator: "\n")
        #expect(out.contains("Übersicht"), "Card title:\n\(out)")
        #expect(out.contains("Inspektor"), "Panel title:\n\(out)")
        #expect(!out.contains("Summary") && !out.contains("Inspector"), "English leaked:\n\(out)")
    }

    private struct AlertSceneKeyLocaleApp: App {
        init() {}
        var body: some Scene {
            WindowGroup {
                Text("Base")
            }
            AlertScene("test.dlg.scene", isPresented: .constant(true)) {
                Button("OK") {}
            }
            .environment(\.locale, Locale(identifier: "de"))
        }
    }

    private struct AlertSceneTextLocaleApp: App {
        init() {}
        var body: some Scene {
            WindowGroup {
                Text("Base")
            }
            AlertScene(Text("test.dlg.scene"), isPresented: .constant(true)) {
                Button("OK") {}
            }
            .environment(\.locale, Locale(identifier: "de"))
        }
    }

    @Test("AlertScene and Text-titled alert/confirmationDialog follow a subtree's locale")
    func alertSceneAndTextTitledDialogsFollowSubtreeLocale() {
        LocalizationService.shared.register(translations: [
            "en": [
                "test.dlg.scene": "Scene Title",
                "test.dlg.text": "Text Alert",
                "test.dlg.confirm": "Text Confirm",
            ],
            "de": [
                "test.dlg.scene": "Szenentitel",
                "test.dlg.text": "Textmeldung",
                "test.dlg.confirm": "Textbestätigung",
            ],
        ])
        for app in [
            TestApp(AlertSceneKeyLocaleApp(), width: 44, height: 12),
            TestApp(AlertSceneTextLocaleApp(), width: 44, height: 12),
        ] {
            var now: Int64 = 0
            frame(app, &now)
            let screen = app.screen.lines.joined(separator: "\n")
            #expect(screen.contains("Szenentitel"), "AlertScene:\n\(screen)")
            #expect(!screen.contains("Scene Title"), "AlertScene leaked English:\n\(screen)")
        }

        let alertApp = TestApp(width: 44, height: 12) {
            Text("Base")
                .alert(Text("test.dlg.text"), isPresented: .constant(true)) {
                    Button("OK") {}
                }
                .environment(\.locale, Locale(identifier: "de"))
        }
        let alertOut = alertApp.screen.lines.joined(separator: "\n")
        #expect(alertOut.contains("Textmeldung"), "Text alert title:\n\(alertOut)")
        #expect(!alertOut.contains("Text Alert"), "Text alert leaked English:\n\(alertOut)")

        let confirmApp = TestApp(width: 44, height: 12) {
            Text("Base")
                .confirmationDialog(Text("test.dlg.confirm"), isPresented: .constant(true)) {
                    Button("OK") {}
                }
                .environment(\.locale, Locale(identifier: "de"))
        }
        let confirmOut = confirmApp.screen.lines.joined(separator: "\n")
        #expect(confirmOut.contains("Textbestätigung"), "Text confirmationDialog title:\n\(confirmOut)")
        #expect(!confirmOut.contains("Text Confirm"), "Text confirmationDialog leaked English:\n\(confirmOut)")
    }

    @Test("Picker(.menu), MenuPresentationLabels, List title, empty placeholders, .help and ToolbarCustomizationPanel follow subtree locale")
    func menuStatusLabelsHelpListPlaceholdersAndToolbarFollowSubtreeLocale() throws {
        LocalizationService.shared.register(translations: [
            "en": [
                "test.locale.help.key": "English Help",
                "test.locale.list.title": "English List",
                "test.locale.placeholder": "English Empty",
            ],
            "de": [
                "test.locale.help.key": "Deutsche Hilfe",
                "test.locale.list.title": "Deutsche Liste",
                "test.locale.placeholder": "Deutsch Leer",
            ],
        ])

        let deLocale = Locale(identifier: "de")
        let service = LocalizationService.shared
        let deNoun = [service.frameworkReading(LocalizationKey.StatusBar.menuDropDown.rawValue, in: "de").text]
        let expectedOpen = LocalizedStringKey.substituting(
            deNoun, into: service.frameworkReading(LocalizationKey.StatusBar.openMenu.rawValue, in: "de").text)
        let expectedClose = LocalizedStringKey.substituting(
            deNoun, into: service.frameworkReading(LocalizationKey.StatusBar.closeMenu.rawValue, in: "de").text)
        let enNoun = [service.string(for: LocalizationKey.StatusBar.menuDropDown)]
        let englishOpen = LocalizedStringKey.substituting(enNoun, into: service.string(for: .openMenu))
        let englishClose = LocalizedStringKey.substituting(enNoun, into: service.string(for: .closeMenu))
        try #require(expectedOpen != englishOpen)
        try #require(expectedClose != englishClose)

        // Focused menu Picker publishes localized open/choose/close labels.
        let harness = InputChainHarness(width: 40, height: 10)
        var choice = 1
        func makeMenuPicker() -> some View {
            Picker("Choice", selection: Binding(get: { choice }, set: { choice = $0 })) {
                Text("One").tag(1)
                Text("Two").tag(2)
            }
            .focusID("mp")
            .pickerStyle(.menu)
            .environment(\.locale, deLocale)
        }
        harness.focusManager.focus(id: "mp")
        _ = harness.frame(makeMenuPicker())
        #expect(harness.statusBar.activationLabelOverride == expectedOpen)

        // Open the menu picker -> escapeLabelOverride uses localized close label.
        harness.press(KeyEvent(key: .space))
        harness.focusManager.focus(id: harness.focusManager.currentFocusedID ?? "")
        _ = harness.frame(makeMenuPicker())
        #expect(harness.statusBar.escapeLabelOverride == expectedClose)

        // List title, .listEmptyPlaceholder(key), .tableEmptyPlaceholder(key), .help(key), .help(Text(key)).
        let listAndTable = VStack {
            List("test.locale.list.title") { EmptyView() }
                .listEmptyPlaceholder("test.locale.placeholder")
                .frame(height: 5)
            Table([Item]()) {
                TableColumn("Name", value: \.name)
            }
            .tableEmptyPlaceholder("test.locale.placeholder")
            .frame(height: 5)
        }
        .environment(\.locale, deLocale)

        let rendered = renderToBuffer(listAndTable, context: makeRenderContext(width: 50, height: 16))
            .lines.joined(separator: "\n")
        #expect(rendered.contains("Deutsche Liste"), "List title:\n\(rendered)")
        #expect(!rendered.contains("English List"), "List leaked English:\n\(rendered)")
        #expect(rendered.components(separatedBy: "Deutsch Leer").count >= 3, "placeholders:\n\(rendered)")
        #expect(!rendered.contains("English Empty"), "placeholder leaked English:\n\(rendered)")

        let helpApp = TestApp(width: 50, height: 12) {
            HStack(spacing: 20) {
                Button("KeyHelp") {}
                    .help("test.locale.help.key")
                Button("TextHelp") {}
                    .help(Text("test.locale.help.key"))
            }
            .environment(\.tooltipTrigger, .always)
            .environment(\.tooltipStyle, .popover)
            .environment(\.locale, deLocale)
        }
        let helpScreen = helpApp.screen.lines.joined(separator: "\n")
        #expect(helpScreen.components(separatedBy: "Deutsche Hilfe").count >= 3, "help popovers:\n\(helpScreen)")
        #expect(!helpScreen.contains("English Help"), "help leaked English:\n\(helpScreen)")

        // Toolbar customization panel label-style toggles use localized framework labels.
        let panel = _ToolbarCustomizationPanel(
            toolbar: CustomizableToolbarDeclaration(
                id: "tb", items: [], environment: EnvironmentValues(),
                setShown: { _, _ in }, move: { _, _ in }, neighbour: { _, _ in nil }, reset: {}),
            labelStyle: .titleAndIcon,
            choosesLabelStyle: { _ in },
            close: {}
        )
        .environment(\.locale, deLocale)
        let panelScreen = renderToBuffer(panel, context: makeRenderContext(width: 60, height: 10))
            .lines.map(\.stripped).joined(separator: "\n")
        let expectedShow = LocalizationService.shared.frameworkReading(
            LocalizationKey.Label.iconAndText.rawValue, in: "de"
        ).text
        let englishShow = LocalizationService.shared.string(for: LocalizationKey.Label.iconAndText)
        if expectedShow != englishShow {
            #expect(panelScreen.contains(expectedShow), "ToolbarCustomizationPanel:\n\(panelScreen)")
            #expect(!panelScreen.contains(englishShow), "ToolbarCustomizationPanel leaked English:\n\(panelScreen)")
        }
    }
}
