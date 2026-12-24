//  🖥️ TUI — A Terminal UI framework for Swift
//  ListSectionRowCostTests.swift
//
//  What a `List` of `Section`s asks of its rows in a frame: the rows it draws
//  and the row it focuses, however many the sections hold.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUICore
@testable import TUIFoundation
@testable import TUILists
@testable import TUITestSupport

@MainActor
@Suite("A list of sections costs the rows it draws", .rendersEnglishUI)
struct ListSectionRowCostTests {
    /// A list of three headed sections of `count` rows each, the second with a
    /// footer, their ids running on from one section to the next.
    static func sections(of count: Int, selection: Binding<Int?> = .constant(nil)) -> some View {
        List(selection: selection) {
            Section("One") { ForEach(0..<count, id: \.self) { Text(verbatim: "n\($0)") } }
            Section {
                ForEach(count..<(2 * count), id: \.self) { Text(verbatim: "n\($0)") }
            } header: {
                Text(verbatim: "Two")
            } footer: {
                Text(verbatim: "The end of two")
            }
            Section("Three") { ForEach((2 * count)..<(3 * count), id: \.self) { Text(verbatim: "n\($0)") } }
        }
    }

    /// Frames of one list through one state store and one render cache, each
    /// bracketed as the run loop brackets it.
    @MainActor
    final class Frames {
        let tui = TUIContext()
        var environment = EnvironmentValues()

        init() {
            environment.focusManager = FocusManager()
            environment.applyRuntimeServices(from: tui)
        }

        /// Draws one frame: its lines, stripped.
        @discardableResult
        func frame(_ view: some View) -> [String] {
            tui.stateStorage.beginRenderPass()
            environment.focusManager?.beginRenderPass()
            let context = RenderContext(availableWidth: 40, availableHeight: 12, environment: environment, tuiContext: tui)
            context.renderCache?.beginRenderPass()
            let lines = renderToBuffer(view, context: context).lines.map(\.stripped)
            environment.focusManager?.endRenderPass()
            tui.stateStorage.endRenderPass()
            context.renderCache?.removeInactive()
            return lines
        }
    }

    /// Seen failing without the ids of a list of sections asked a row at a
    /// time: a header among the rows made the list name every row, and build a
    /// set of every row the cursor can land on, on every pass.
    @Test("a list of sections names its rows a row at a time, not every row each pass")
    func sectionsAnswerWhenAsked() throws {
        let frames = Frames()
        var screen: [String] = []
        for _ in 0..<3 { screen = frames.frame(Self.sections(of: 300)) }
        let handler = try #require(frames.environment.focusManager?.currentFocused as? ItemListHandler<Int>)
        #expect(screen.contains { $0.contains("n3") }, "\(screen)")
        #expect(handler.rowAnswersAreUnsettled, "a frame named the rows it drew, not all 904")
        // Asked, they are the answers the maps built every pass gave.
        #expect(handler.id(at: 0) == nil && handler.id(at: 1) == 0 && handler.id(at: 300) == 299)
        #expect(handler.id(at: 301) == nil && handler.id(at: 302) == 300 && handler.id(at: 602) == nil)
        #expect(handler.id(at: 604) == 600 && handler.id(at: 903) == 899 && handler.id(at: 904) == nil)
        #expect(handler.rowAnswersAreUnsettled, "asking one row settles nothing")
        #expect(handler.itemIDs.count == 904 && handler.selectableIndices.count == 900)
        #expect(!handler.selectableIndices.contains(301) && !handler.selectableIndices.contains(602))
    }
}
