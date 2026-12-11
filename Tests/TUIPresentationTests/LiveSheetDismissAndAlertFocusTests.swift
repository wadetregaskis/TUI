//  🖥️ TUI — A Terminal UI framework for Swift
//  LiveSheetDismissAndAlertFocusTests.swift
//
//  Verifies Escape handling on interactiveDismissDisabled live docked
//  sheets and focus preservation when an alert waits behind a live sheet.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Observation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIChrome
@testable import TUICore
@testable import TUIFoundation
@testable import TUIPresentation
@testable import TUIStrings
import TUITesting
@testable import TUITestSupport
@testable import TUIView

@MainActor
@Observable
private final class SheetAlertModel {
    var sheet = false
    var alert = false
}

@MainActor
private struct LiveDismissDisabledView: View {
    let hasCancelButton: Bool
    var cancelled: @MainActor () -> Void = {}
    var pageEscaped: @MainActor () -> Void = {}
    @State private var isPresented = true

    var body: some View {
        Button("Page") {}
            .focusID("page")
            .onKeyEvent { event in
                guard event.key == .escape else { return false }
                pageEscaped()
                return true
            }
            .sheet(isPresented: $isPresented) {
                VStack {
                    Text("Live Sheet")
                    if hasCancelButton {
                        Button("Cancel", role: .cancel) {
                            cancelled()
                            isPresented = false
                        }
                        .focusID("sheet-cancel")
                        .keyboardShortcut(.cancelAction)
                    } else {
                        Button("Keep") {}
                            .focusID("sheet-keep")
                    }
                }
                .presentationDetents([.height(6)])
                .presentationBackgroundInteraction(.enabled)
                .interactiveDismissDisabled(true)
            }
            .inRegularSizeClasses()
    }
}

@MainActor
@Suite("Live docked sheet dismiss and waiting alert focus")
struct LiveSheetDismissAndAlertFocusTests {
    @Test("Live docked sheet with interactiveDismissDisabled runs cancel button and blocks page Escape")
    func liveSheetInteractiveDismissDisabledEscape() {
        var cancelledCount = 0
        var pageEscapedCount = 0
        let withCancel = TUITesting.TestApp(width: 60, height: 18) {
            LiveDismissDisabledView(
                hasCancelButton: true,
                cancelled: { cancelledCount += 1 },
                pageEscaped: { pageEscapedCount += 1 }
            )
        }
        #expect(withCancel.focusedID == "sheet-cancel")
        withCancel.press(.escape)
        #expect(cancelledCount == 1, "Escape in focused live sheet with cancel button should invoke cancel")
        #expect(pageEscapedCount == 0)

        var withoutCancelPageEscaped = 0
        let withoutCancel = TUITesting.TestApp(width: 60, height: 18) {
            LiveDismissDisabledView(
                hasCancelButton: false,
                pageEscaped: { withoutCancelPageEscaped += 1 }
            )
        }
        #expect(withoutCancel.focusedID == "sheet-keep")
        withoutCancel.press(.escape)
        let stayText = "Live Sheet"
        #expect(withoutCancel.screen.contains(stayText), "interactiveDismissDisabled should keep sheet open")
        #expect(withoutCancelPageEscaped == 0, "Escape inside live sheet pane must not leak to page")
    }

    @Test("Alert presented over already-open live sheet does not strand focus in alert section")
    func alertWaitingOverAlreadyOpenLiveSheetPreservesFocus() {
        let model = SheetAlertModel()
        let app = TUITesting.TestApp(width: 60, height: 18) {
            VStack {
                Button("Page") {}.focusID("page")
            }
            .sheet(isPresented: Bindable(model).sheet) {
                VStack {
                    Text("Live Sheet")
                    Button("Inside") {}.focusID("inside")
                }
                .presentationDetents([.height(6)])
                .presentationBackgroundInteraction(.enabled)
            }
            .alert("Waiting Alert", isPresented: Bindable(model).alert) {
                Button("Answer") {}
            }
            .inRegularSizeClasses()
        }
        model.sheet = true
        let sheetText = "Live Sheet"
        #expect(app.screen.contains(sheetText))
        #expect(app.focusedID == "inside")

        model.alert = true
        let screen = app.screen
        let alertText = "Waiting Alert"
        #expect(screen.contains(sheetText))
        #expect(!screen.contains(alertText))
        #expect(app.focusedID == "inside", "Focused control lost focus when alert started waiting: \(app.focusedID ?? "nil")")
    }
}
