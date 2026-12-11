//  🖥️ TUI — A Terminal UI framework for Swift
//  SubtreeLocaleChromeTests.swift
//
//  Remaining built-in chrome strings — Toggle's activation hint, modal and
//  popover Escape hints, NavigationSplitView panel toggles and divider hints,
//  and multi-rung size-dependent localized live Text — follow `.environment(\.locale, _)`.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

import TUI
@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIChrome
@testable import TUICore
@testable import TUIFoundation
@testable import TUINavigation
@testable import TUIPresentation
@testable import TUIStrings
@testable import TUITesting
@testable import TUITestSupport

@MainActor
@Suite("Subtree locale propagation across toggles, presentations, panel toggles and live text", .rendersEnglishUI)
struct SubtreeLocaleChromeTests {
    private let deLocale = Locale(identifier: "de")

    private struct SplitHarnessApp: App {
        let locale = Locale(identifier: "fr")
        init() {}

        var body: some Scene {
            WindowGroup {
                NavigationSplitView {
                    Text("SIDE")
                } detail: {
                    Text("DETAIL")
                        .toolbar {
                            DefaultToolbarItem(kind: .sidebarToggle, placement: .navigation)
                            ToolbarItem(placement: .bottomBar) { StatusBar() }
                        }
                }
                .environment(\.tooltipDelay, 0)
                .environment(\.locale, locale)
            }
            .inRegularSizeClasses()
        }
    }

    @Test("Focused Toggle activation hint follows the subtree's locale")
    func toggleActivationLabelRespectsSubtreeLocale() {
        let harness = InputChainHarness(width: 40, height: 6)
        var isOn = false
        let view = Toggle("Wi-Fi", isOn: Binding(get: { isOn }, set: { isOn = $0 }))
            .focusID("tgl")
            .environment(\.locale, deLocale)
        harness.focusManager.focus(id: "tgl")
        _ = harness.frame(view)

        let expected = LocalizationService.shared.frameworkReading(
            LocalizationKey.StatusBar.toggle.rawValue, in: "de"
        ).text
        let english = LocalizationService.shared.string(for: LocalizationKey.StatusBar.toggle)
        #expect(expected != english)
        #expect(harness.statusBar.activationLabelOverride == expected)
    }

    @Test("Modal sheet and popover Escape hints follow the subtree's locale")
    func modalAndPopoverEscapeLabelsRespectSubtreeLocale() {
        let service = LocalizationService.shared
        let expectedDismiss = service.frameworkReading(LocalizationKey.StatusBar.dismiss.rawValue, in: "de").text
        let expectedCancel = service.frameworkReading(LocalizationKey.StatusBar.cancel.rawValue, in: "de").text
        let expectedClosePopover = service.frameworkReading(
            LocalizationKey.StatusBar.closePopover.rawValue, in: "de"
        ).text

        // Sheet without a cancel button -> localized "dismiss"
        let sheetHarness = InputChainHarness(width: 60, height: 14)
        let plainSheet = Text("Base")
            .sheet(isPresented: .constant(true)) { Text("Body") }
            .environment(\.locale, deLocale)
        _ = sheetHarness.frame(plainSheet)
        _ = sheetHarness.frame(plainSheet)
        let plainEsc = sheetHarness.statusBar.currentItems.filter { $0.shortcut == Shortcut.escape }.map(\.label)
        #expect(plainEsc == [expectedDismiss], "plain sheet escape labels: \(plainEsc)")

        // Sheet with a Cancel button -> localized "cancel"
        let cancelHarness = InputChainHarness(width: 60, height: 14)
        let cancelSheet = Text("Base")
            .sheet(isPresented: .constant(true)) {
                VStack {
                    Text("Body")
                    Button("Revert") {}
                        .keyboardShortcut(.cancelAction)
                }
            }
            .environment(\.locale, deLocale)
        _ = cancelHarness.frame(cancelSheet)
        _ = cancelHarness.frame(cancelSheet)
        let cancelEsc = cancelHarness.statusBar.currentItems.filter { $0.shortcut == Shortcut.escape }.map(\.label)
        #expect(cancelEsc == [expectedCancel], "cancel-button sheet escape labels: \(cancelEsc)")

        // Popover -> localized "close popover"
        let popoverHarness = InputChainHarness(width: 60, height: 14)
        let popoverView = Text("Base")
            .popover(isPresented: .constant(true)) { Text("Note") }
            .environment(\.locale, deLocale)
        _ = popoverHarness.frame(popoverView)
        _ = popoverHarness.frame(popoverView)
        #expect(popoverHarness.statusBar.escapeLabelOverride == expectedClosePopover)
    }

}
