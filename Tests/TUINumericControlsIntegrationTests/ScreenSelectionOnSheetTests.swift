//  🖥️ TUI — A Terminal UI framework for Swift
//  ScreenSelectionOnSheetTests.swift
//
//  Text on a sheet or an alert can be selected and copied, and nothing beside
//  one can.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
import TUIPresentation
import TUITesting
@testable import TUITestSupport

@MainActor
@Suite("Screen selection: on a sheet and an alert")
struct ScreenSelectionOnSheetTests {
    enum Kind: CaseIterable {
        case sheet, plainSheet, alert
    }

    struct Page: View {
        let kind: Kind
        @State private var isUp = true

        var body: some View {
            VStack(alignment: .leading) {
                Text("page alpha text")
                Text("second row of it")
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .sheet(isPresented: isUp(.sheet)) { Dialog(title: "Warnings") { message } }
            // Its top row and its edges move it, so its text is inside them.
            .sheet(isPresented: isUp(.plainSheet)) { message.padding() }
            .alert("Failed", isPresented: isUp(.alert)) {
                Button("OK") {}
            } message: {
                Text("disk omega is full")
            }
        }

        var message: some View {
            VStack(alignment: .leading) {
                Text("disk omega is full")
                Button("Done") { isUp = false }.keyboardShortcut(.defaultAction)
            }
        }

        func isUp(_ kind: Kind) -> Binding<Bool> {
            Binding(get: { isUp && self.kind == kind }, set: { isUp = $0 })
        }
    }

    @MainActor
    final class Harness {
        let app: TestApp
        let log = SystemClipboardLog()
        private var nanos: Int64 = 1_000_000_000

        init(_ kind: Kind) {
            app = TestApp(width: 60, height: 20) { Page(kind: kind).inRegularSizeClasses() }
            app.services.clipboardWriter = ClipboardWriter.stated(terminal: .unsupported, isLocal: true, log: log)
            frame()
            frame()
        }

        func frame() {
            nanos += 16_666_667
            app.frame(atNanos: nanos)
        }

        func place(of text: String) throws -> (x: Int, y: Int) {
            let lines = app.screen.lines
            let y = try #require(lines.firstIndex { $0.contains(text) }, "\(app.screen)")
            let found = try #require(lines[y].range(of: text))
            return (lines[y].distance(from: lines[y].startIndex, to: found.lowerBound), y)
        }

        func drag(from start: (x: Int, y: Int), to end: (x: Int, y: Int)) {
            app.send(MouseEvent(button: .left, phase: .pressed, x: start.x, y: start.y))
            frame()
            app.send(MouseEvent(button: .left, phase: .dragged, x: end.x, y: end.y))
            frame()
            app.send(MouseEvent(button: .left, phase: .released, x: end.x, y: end.y))
            frame()
        }

        var selected: String? { app.services.screenSelection.current?.text }
    }

    @Test("A drag over its text selects it, and Control-C copies it", arguments: Kind.allCases)
    func dragAndCopy(kind: Kind) throws {
        let harness = Harness(kind)
        let place = try harness.place(of: "omega")
        harness.drag(from: place, to: (place.x + 4, place.y))
        #expect(harness.selected == "omega", "\(harness.app.screen)")
        // It stays while nothing changes.
        harness.frame()
        #expect(harness.selected == "omega")
        harness.app.send(KeyEvent(key: .character("c"), ctrl: true))
        #expect(harness.log.writes == ["omega"] as [String])
    }

    @Test("A drag beside it selects nothing", arguments: Kind.allCases)
    func beside(kind: Kind) throws {
        let harness = Harness(kind)
        let place = try harness.place(of: "alpha")
        harness.drag(from: place, to: (place.x + 4, place.y))
        #expect(harness.selected == nil, "\(harness.app.screen)")
    }

    @Test("A drag that leaves it takes none of the page", arguments: Kind.allCases)
    func leaving(kind: Kind) throws {
        let harness = Harness(kind)
        let place = try harness.place(of: "omega")
        harness.drag(from: place, to: (0, 0))
        let text = try #require(harness.selected)
        #expect(!text.contains("page") && !text.contains("second"), "\(text)")
    }

    @Test("A right-click on the highlight opens Copy over it, and choosing it copies")
    func menu() throws {
        let harness = Harness(.sheet)
        let place = try harness.place(of: "omega")
        harness.drag(from: place, to: (place.x + 4, place.y))
        harness.app.send(MouseEvent(button: .right, phase: .pressed, x: place.x + 1, y: place.y))
        harness.app.send(MouseEvent(button: .right, phase: .released, x: place.x + 1, y: place.y))
        harness.frame()
        let copy = LocalizationService.shared.string(for: LocalizationKey.Button.copy)
        _ = try harness.place(of: copy)
        #expect(harness.selected == "omega")
        harness.app.send(KeyEvent(key: .down))
        harness.frame()
        harness.app.send(KeyEvent(key: .enter))
        harness.frame()
        #expect(harness.log.writes == ["omega"] as [String])
        #expect(!harness.app.screen.lines.contains { $0.contains(copy) })
        _ = try harness.place(of: "omega")
    }

    @Test("Closing it leaves nothing selected, and the page's text selects again")
    func closing() throws {
        let harness = Harness(.sheet)
        let place = try harness.place(of: "omega")
        harness.drag(from: place, to: (place.x + 4, place.y))
        #expect(harness.selected == "omega")
        harness.app.send(KeyEvent(key: .enter))
        harness.frame()
        harness.frame()
        #expect(harness.selected == nil, "\(harness.app.screen)")
        let onPage = try harness.place(of: "alpha")
        harness.drag(from: onPage, to: (onPage.x + 4, onPage.y))
        #expect(harness.selected == "alpha")
    }
}
