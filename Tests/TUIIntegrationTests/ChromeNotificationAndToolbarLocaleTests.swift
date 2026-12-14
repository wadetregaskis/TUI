//  🖥️ TUI — A Terminal UI framework for Swift
//  ChromeNotificationAndToolbarLocaleTests.swift
//
//  Verifies subtree locale on NotificationKeyboard/NotificationToast and
//  toolbar.environment preservation in _ToolbarCustomizationPanel previews.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIChrome
@testable import TUICore
@testable import TUIFoundation
@testable import TUISearch
@testable import TUIStrings
@testable import TUIStyling
import TUITesting
@testable import TUITestSupport

@MainActor
@Suite("Notification chrome and toolbar customisation environment", .rendersEnglishUI)
struct ChromeNotificationAndToolbarLocaleTests {
    @Test("NotificationKeyboard hints and NotificationToast auto-Close button follow subtree locale")
    func notificationKeyboardAndToastFollowSubtreeLocale() {
        let fr = Locale(identifier: "fr")
        let de = Locale(identifier: "de")
        let focusExpected = LocalizationService.shared.frameworkReading(
            LocalizationKey.StatusBar.focusNotification.rawValue, in: "fr"
        ).text
        let dismissExpected = LocalizationService.shared.frameworkReading(
            LocalizationKey.StatusBar.dismiss.rawValue, in: "fr"
        ).text
        let closeExpected = LocalizationService.shared.frameworkReading(
            LocalizationKey.Button.close.rawValue, in: "de"
        ).text

        // NotificationKeyboard F6 hint when unfocused + Escape hint when notification section is active.
        let harness = InputChainHarness(width: 70, height: 14)
        var unfocusedContext = makeRenderContext(width: 70, height: 14) { environment, tui in
            environment.applyRuntimeServices(from: tui)
            environment.focusManager = harness.focusManager
            environment.statusBar = harness.statusBar
        }
        let service = NotificationService()
        unfocusedContext.environment.locale = fr
        let id = NotificationID()
        NotificationKeyboard.register(
            toasts: [id], service: service, context: unfocusedContext)
        #expect(harness.statusBar.notificationFocusLabel == focusExpected)

        harness.focusManager.registerSection(id: NotificationKeyboard.sectionID)
        harness.focusManager.activateSection(id: NotificationKeyboard.sectionID)
        var focusedContext = makeRenderContext(width: 70, height: 14) { environment, tui in
            environment.applyRuntimeServices(from: tui)
            environment.focusManager = harness.focusManager
            environment.statusBar = harness.statusBar
        }
        focusedContext.environment.locale = fr
        NotificationKeyboard.register(
            toasts: [id], service: service, context: focusedContext)
        let escLabels = harness.statusBar.currentItems.filter { $0.shortcut == Shortcut.escape }.map(\.label)
        #expect(escLabels == [dismissExpected] as [String], "Expected French dismiss '\(dismissExpected)', got \(escLabels)")

        // NotificationToast staysUntilDismissed with no explicit actions localizes its auto-Close button.
        service.post("Persistent message", duration: nil)
        let entry = service.activeEntries().first!
        let toastScreen = renderToBuffer(
            NotificationToast(entry: entry, width: 40, opacity: 1, choose: { _ in })
                .environment(\.locale, de),
            context: makeRenderContext(width: 50, height: 8)
        ).lines.map(\.stripped).joined(separator: "\n")
        #expect(toastScreen.contains(closeExpected), "Expected German Close '\(closeExpected)' in:\n\(toastScreen)")
    }

    @Test("_ToolbarCustomizationPanel renders item previews under toolbar.environment")
    func toolbarCustomizationPanelPreviewUsesToolbarEnvironment() {
        let key = "test.toolbar.customization.preview"
        LocalizationService.shared.register(translations: [
            "en": [key: "EnglishItem"],
            "de": [key: "DeutschItem"],
        ])
        var toolbarEnv = EnvironmentValues()
        toolbarEnv.locale = Locale(identifier: "de")
        let decl = CustomizableToolbarDeclaration(
            id: "tb-custom",
            items: [
                CustomizableToolbarDeclaration.Item(
                    id: "item1",
                    view: AnyView(Text(LocalizedStringKey(stringLiteral: "test.toolbar.customization.preview"))),
                    isRemovable: true,
                    canMoveEarlier: false,
                    canMoveLater: false,
                    isShown: true,
                    isHiddenByApp: false)
            ],
            environment: toolbarEnv,
            setShown: { _, _ in },
            move: { _, _ in },
            neighbour: { _, _ in nil },
            reset: {})

        let panel = _ToolbarCustomizationPanel(
            toolbar: decl,
            labelStyle: nil,
            choosesLabelStyle: nil,
            close: {})
        // Render panel in English outer environment; preview item must render in toolbar.environment (German).
        let drawn = renderToBuffer(panel, context: makeRenderContext(width: 50, height: 10))
            .lines.map(\.stripped).joined(separator: "\n")
        #expect(drawn.contains("DeutschItem"), "Customization preview ignored toolbar.environment:\n\(drawn)")
        #expect(!drawn.contains("EnglishItem"), "Customization preview leaked outer English:\n\(drawn)")
    }
}
