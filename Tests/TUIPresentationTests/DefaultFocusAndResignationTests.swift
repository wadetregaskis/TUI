//  🖥️ TUI — A Terminal UI framework for Swift
//  DefaultFocusAndResignationTests.swift
//
//  Created by Testing
//  License: MIT

import Observation
import Testing

@testable import TUIApp
@testable import TUIFoundation
import TUIPresentation
import TUITesting
@testable import TUIView

private enum SheetFocusField: Hashable {
    case first
    case second
}

@MainActor
@Observable
private final class SheetFocusControl {
    var showSheet = false
    var showContent = true
    // Written by the body, so not observed.
    @ObservationIgnored var setFocus: ((SheetFocusField?) -> Void)?
    @ObservationIgnored var currentFocus: (() -> SheetFocusField?)?
}

private struct DefaultFocusSheetView: View {
    @FocusState private var focus: SheetFocusField?
    let control: SheetFocusControl

    var body: some View {
        control.setFocus = { focus = $0 }
        control.currentFocus = { focus }
        return VStack {
            if control.showContent {
                VStack {
                    Button("First") {}
                        .focused($focus, equals: .first)
                    Button("Second") {}
                        .focused($focus, equals: .second)
                }
                .defaultFocus($focus, .second)
            }
        }
        .sheet(isPresented: Binding(
            get: { control.showSheet },
            set: { control.showSheet = $0 }
        )) {
            Button("Close") { control.showSheet = false }
        }
    }
}

private struct ResignWithScopeView: View {
    @FocusState private var focus: SheetFocusField?
    @Namespace private var scope
    let control: SheetFocusControl
    var showSecond: Bool

    var body: some View {
        control.setFocus = { focus = $0 }
        control.currentFocus = { focus }
        return VStack {
            Button("First") {}
                .focused($focus, equals: .first)
            if showSecond {
                Button("Second") {}
                    .focused($focus, equals: .second)
                    .prefersDefaultFocus(in: scope)
            }
        }
        .focusScope(scope)
    }
}

@MainActor
@Suite("defaultFocus and @FocusState = nil resignation across sheets and scopes", .serialized)
struct DefaultFocusAndResignationTests {

    @Test("Presenting and dismissing a sheet does not re-apply .defaultFocus")
    func sheetDoesNotReapplyDefaultFocus() {
        let control = SheetFocusControl()
        let app = TestApp(width: 40, height: 12) { DefaultFocusSheetView(control: control) }
        _ = app.screen
        #expect(control.currentFocus?() == .second)

        // Move focus away from the default.
        control.setFocus?(.first)
        app.advance(by: .milliseconds(16))
        #expect(control.currentFocus?() == .first)

        // Present a sheet (backdrop render) and then dismiss it.
        control.showSheet = true
        app.advance(by: .milliseconds(16))
        #expect(app.screen.contains("Close"))

        control.showSheet = false
        app.advance(by: .milliseconds(16))
        #expect(
            control.currentFocus?() == .first,
            "dismissing a sheet must not re-apply .defaultFocus; got \(String(describing: control.currentFocus?()))")
    }

    @Test("Removing and re-inserting the .defaultFocus view re-applies .defaultFocus")
    func removingViewReappliesDefaultFocus() {
        let control = SheetFocusControl()
        let app = TestApp(width: 40, height: 12) { DefaultFocusSheetView(control: control) }
        _ = app.screen
        #expect(control.currentFocus?() == .second)

        control.setFocus?(.first)
        app.advance(by: .milliseconds(16))
        #expect(control.currentFocus?() == .first)

        control.showContent = false
        app.advance(by: .milliseconds(16))
        control.showContent = true
        app.advance(by: .milliseconds(16))
        #expect(control.currentFocus?() == .second)
    }

    @Test("Presenting and dismissing a sheet preserves @FocusState = nil resignation on underlying section")
    func sheetPreservesResignedFocus() {
        let control = SheetFocusControl()
        let app = TestApp(width: 40, height: 12) { DefaultFocusSheetView(control: control) }
        _ = app.screen
        #expect(control.currentFocus?() == .second)

        // An earlier sheet, which gives the focus back as it closes.
        control.showSheet = true
        app.advance(by: .milliseconds(16))
        #expect(app.screen.contains("Close"))
        control.showSheet = false
        app.advance(by: .milliseconds(16))
        #expect(!app.screen.contains("Close"))
        #expect(control.currentFocus?() == .second)

        // Resign focus in the underlying section.
        control.setFocus?(nil)
        app.advance(by: .milliseconds(16))
        #expect(control.currentFocus?() == nil)

        // Present and dismiss a sheet (which focuses its own Close button).
        control.showSheet = true
        app.advance(by: .milliseconds(16))
        #expect(app.screen.contains("Close"))

        control.showSheet = false
        app.advance(by: .milliseconds(16))
        #expect(
            control.currentFocus?() == nil,
            "dismissing a sheet must preserve @FocusState = nil resignation; got \(String(describing: control.currentFocus?()))")
    }

    @Test("resolveScopeDefaults does not steal focus back into a resigned section")
    func scopeDefaultRespectsResignedSection() {
        let control = SheetFocusControl()
        var showSecond = false
        let app = TestApp(width: 40, height: 12) {
            ResignWithScopeView(control: control, showSecond: showSecond)
        }
        _ = app.screen
        #expect(control.currentFocus?() == .first)

        control.setFocus?(nil)
        app.advance(by: .milliseconds(16))
        #expect(control.currentFocus?() == nil)

        // A new .prefersDefaultFocus appears in the resigned section: must not steal focus.
        showSecond = true
        app.advance(by: .milliseconds(16))
        #expect(control.currentFocus?() == nil)
    }
}
