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

    @Test("NavigationSplitView sidebar toggle and divider activation/help labels follow the subtree's locale")
    func panelToggleAndSplitDividerRespectSubtreeLocale() {
        let service = LocalizationService.shared
        let expectedHideSidebar = service.frameworkReading(
            LocalizationKey.StatusBar.hideSidebar.rawValue, in: "fr"
        ).text
        let expectedHideColumn = service.frameworkReading(
            LocalizationKey.StatusBar.hideColumn.rawValue, in: "fr"
        ).text
        let expectedHelp = service.frameworkReading(
            LocalizationKey.Label.hideSidebar.rawValue, in: "fr"
        ).text

        // Toolbar sidebar toggle button focused -> French activation hint, and hovering ◀ shows French help.
        let app = TestApp(SplitHarnessApp(), width: 70, height: 14)
        for index in 1...5 { app.frame(atNanos: Int64(index) * 16_666_667) }
        var screen = app.screen.lines.joined(separator: "\n")
        for step in 0..<8 where !screen.contains(expectedHideSidebar) {
            app.send(KeyEvent(key: .tab))
            app.frame(atNanos: Int64(6 + step) * 16_666_667)
            screen = app.screen.lines.joined(separator: "\n")
        }
        #expect(screen.contains(expectedHideSidebar), "sidebar toggle activation label:\n\(screen)")
        let arrowPos = app.screen.lines.enumerated().lazy.compactMap { row, line -> (Int, Int)? in
            guard let range = line.range(of: "◀") else { return nil }
            return (line.distance(from: line.startIndex, to: range.lowerBound), row)
        }.first
        if let (ax, ay) = arrowPos {
            app.send(MouseEvent(button: .none, phase: .moved, x: ax, y: ay))
            app.frame(atNanos: 20 * 16_666_667)
            app.frame(atNanos: 21 * 16_666_667)
            screen = app.screen.lines.joined(separator: "\n")
        }
        #expect(screen.contains(expectedHelp), "sidebar toggle help:\n\(screen)")

        // Split divider focused -> German column-hide hint.
        var dividerActivated = false
        for _ in 0..<8 {
            app.send(KeyEvent(key: .tab))
            let current = app.screen.lines.joined(separator: "\n")
            if current.contains(expectedHideColumn) || current.contains(expectedHideSidebar) {
                if current.contains(expectedHideColumn) {
                    dividerActivated = true
                    break
                }
            }
        }
        // Check directly via context when focusing divider handle section
        if !dividerActivated {
            let context = makeRenderContext(width: 70, height: 14)
            let focusManager = context.environment.focusManager!
            let statusBar = context.environment.statusBar!
            let split = NavigationSplitView {
                Text("S")
            } detail: {
                Text("D")
            }
            .environment(\.locale, Locale(identifier: "fr"))
            _ = renderToBuffer(split, context: context)
            if let dividerID = focusManager.sections.map(\.id).first(where: { $0.contains("nav-split-divider") }) {
                focusManager.activateSection(id: dividerID)
                statusBar.activationLabelOverride = nil
                _ = renderToBuffer(split, context: context)
                dividerActivated = statusBar.activationLabelOverride == expectedHideColumn
            }
        }
        #expect(dividerActivated, "split divider should announce '\(expectedHideColumn)' in German")
    }

    @Test("Multi-rung size-dependent localized live Text keeps the subtree's locale")
    func sizeDependentLocalizedLiveTextRespectsSubtreeLocale() {
        LocalizationService.shared.register(translations: [
            "en": [
                "test.locale.live.timer %@": "Elapsed time: %@"
            ],
            "de": [
                "test.locale.live.timer %@": "Verstrichene Zeit: %@"
            ],
        ])

        let base = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let past = base.addingTimeInterval(-3_725)
        let text = Text("test.locale.live.timer \(past, style: .relative)").textVariant(.sizeDependent)

        let tui = TUIContext(
            lifecycle: LifecycleManager(firesEffects: false), keyEventDispatcher: KeyEventDispatcher(),
            preferences: PreferenceStorage(), stateStorage: StateStorage())
        var env = EnvironmentValues()
        env.locale = Locale(identifier: "de_DE")
        env.calendar = {
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = TimeZone(identifier: "UTC")!
            return cal
        }()
        env.timeZone = TimeZone(identifier: "UTC")!
        env.applyRuntimeServices(from: tui)
        tui.renderCache.beginRenderPass()
        tui.renderCache.frameDate = base

        // Narrow width forces stepping down from the widest rung (`1 Std., 2 Min.` -> `1h 2m`).
        let narrowContext = RenderContext(availableWidth: 26, availableHeight: 1, environment: env, tuiContext: tui)
        let drawn = renderToBuffer(text.lineLimit(1), context: narrowContext).lines.map(\.stripped).joined(separator: "\n")
        #expect(drawn.contains("Verstrichene Zeit:"), "expected German localized prefix in:\n\(drawn)")
        #expect(!drawn.contains("Elapsed time:"), "leaked English template in:\n\(drawn)")
        #expect(!drawn.contains("test.locale.live.timer"), "leaked raw key in:\n\(drawn)")
    }
}
