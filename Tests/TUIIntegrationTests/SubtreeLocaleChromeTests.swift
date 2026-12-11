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

}
