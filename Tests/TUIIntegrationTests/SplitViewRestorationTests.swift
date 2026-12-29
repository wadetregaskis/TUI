//  🖥️ TUI — A Terminal UI framework for Swift
//  SplitViewRestorationTests.swift
//
//  A split view's divider positions and an inspector's width kept in the
//  window's scene storage, so the next launch of the app puts them back.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
@testable import TUINavigation
import TUITesting
@testable import TUITestSupport
import TUIView

/// Two panes that fill, each its name at its leading edge, so the second
/// name's column is where the divider is, plus one.
private struct Panes: View {
    var body: some View {
        HSplitView {
            Text("left").frame(maxWidth: .infinity, alignment: .leading)
            Text("right").frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

@MainActor
@Suite("Split view restoration", .rendersEnglishUI)
struct SplitViewRestorationTests {
    /// The column of the first `text` in `buffer`.
    private func column(of text: String, in buffer: FrameBuffer) -> Int? {
        for line in buffer.lines.map(\.stripped) {
            if let range = line.range(of: text) { return line.distance(from: line.startIndex, to: range.lowerBound) }
        }
        return nil
    }

    /// A launch of an app that keeps its view state in `store`, as a running
    /// app keeps it in its own.
    private func launch(keepingStateIn store: MockStorageBackend) -> InputChainHarness {
        InputChainHarness(width: 41, height: 4) { environment in
            environment.keepsViewState = true
            environment.defaultAppStorage = DefaultAppStorage(store)
        }
    }

    @Test("A divider moved in one launch is where the next launch starts")
    func relaunchRestores() throws {
        let store = MockStorageBackend()
        let first = launch(keepingStateIn: store)
        first.frame(Panes())
        #expect(column(of: "right", in: first.frame(Panes())) == 21, "an even start")
        first.play([KeyEvent(key: .right, shift: true), KeyEvent(key: .right)]) { Panes() }
        #expect(column(of: "right", in: first.frame(Panes())) == 27)

        let second = launch(keepingStateIn: store)
        second.frame(Panes())
        #expect(column(of: "right", in: second.frame(Panes())) == 27, "where the first launch left it")
    }

    @Test("A launch in a wider terminal scales the kept sizes, as a resize does")
    func relaunchWider() throws {
        let store = MockStorageBackend()
        let first = launch(keepingStateIn: store)
        first.play([KeyEvent(key: .left, shift: true), KeyEvent(key: .left, shift: true)]) { Panes() }
        #expect(column(of: "right", in: first.frame(Panes())) == 11)

        let wider = InputChainHarness(width: 81, height: 4) { environment in
            environment.keepsViewState = true
            environment.defaultAppStorage = DefaultAppStorage(store)
        }
        wider.frame(Panes())
        // 10 of 40 cells, a quarter, is 20 of 80.
        #expect(column(of: "right", in: wider.frame(Panes())) == 21)
    }

    @Test("A fresh start is not a choice: nothing is kept until a divider moves")
    func freshStartKeepsNothing() throws {
        let store = MockStorageBackend()
        let launch = launch(keepingStateIn: store)
        launch.frame(Panes())
        launch.frame(Panes())
        #expect(store.sceneStateMock.storedKeyCount == 0)
        launch.play([KeyEvent(key: .right)]) { Panes() }
        #expect(store.sceneStateMock.storedKeyCount == 1)
        #expect(store.storedKeyCount == 0, "scene state, never the app's own settings")
    }

    @Test("A render outside an app that keeps its settings reads and writes no store")
    func bareRenderKeepsNothing() throws {
        let store = MockStorageBackend()
        let bare = InputChainHarness(width: 41, height: 4) { environment in
            environment.defaultAppStorage = DefaultAppStorage(store)
        }
        bare.play([KeyEvent(key: .right)]) { Panes() }
        #expect(column(of: "right", in: bare.frame(Panes())) == 22)
        #expect(store.sceneStateMock.storedKeyCount == 0)
    }

    @Test("An inspector's width is kept across launches, and each edge's apart")
    func inspectorWidth() throws {
        let store = MockStorageBackend()
        let page = {
            Text("content").inspector(isPresented: .constant(true)) { Text("traits") }
        }
        let first = InputChainHarness(width: 60, height: 6) { environment in
            environment.keepsViewState = true
            environment.defaultAppStorage = DefaultAppStorage(store)
        }
        let start = try #require(column(of: "traits", in: first.frame(page())))
        first.play([KeyEvent(key: .left, shift: true)]) { page() }
        #expect(column(of: "traits", in: first.frame(page())) == start - 5)

        let second = InputChainHarness(width: 60, height: 6) { environment in
            environment.keepsViewState = true
            environment.defaultAppStorage = DefaultAppStorage(store)
        }
        second.frame(page())
        #expect(column(of: "traits", in: second.frame(page())) == start - 5)
        // At the leading edge, the inspector has no choice kept: its default.
        let leading = { page().inspectorPlacement(.leading) }
        second.frame(leading())
        #expect(column(of: "content", in: second.frame(leading())) == _InspectorModifier<Text, Text>.defaultWidth + 1)
    }

    @Test("An app's run loop keeps a split's sizes where the app keeps its settings")
    func throughTheRunLoop() throws {
        let store = MockStorageBackend()
        let first = TestApp(width: 41, height: 4) { Panes().defaultAppStorage(store) }
        #expect(first.screen.location(of: "right")?.x == 21)
        first.press(.right, times: 3)
        #expect(first.screen.location(of: "right")?.x == 24)

        let second = TestApp(width: 41, height: 4) { Panes().defaultAppStorage(store) }
        #expect(second.screen.location(of: "right")?.x == 24)
    }

    @Test("Turned off, a split neither reads the sizes kept nor keeps its own")
    func offNeitherReadsNorWrites() throws {
        let store = MockStorageBackend()
        let first = launch(keepingStateIn: store)
        first.play([KeyEvent(key: .right, shift: true), KeyEvent(key: .right)]) { Panes() }
        #expect(column(of: "right", in: first.frame(Panes())) == 27)
        #expect(store.sceneStateMock.storedKeyCount == 1)

        let off = { Panes().splitViewRestoresSizes(false) }
        let second = launch(keepingStateIn: store)
        second.frame(off())
        #expect(column(of: "right", in: second.frame(off())) == 21, "an even start, not the kept sizes")
        second.play([KeyEvent(key: .left, shift: true)]) { off() }
        #expect(column(of: "right", in: second.frame(off())) == 16, "still resizable while the app runs")

        let third = launch(keepingStateIn: store)
        third.frame(Panes())
        #expect(column(of: "right", in: third.frame(Panes())) == 27, "what the first launch kept, untouched by the second")
    }

    /// How many splits' sizes a page of a split view and an inspector, in a
    /// `VStack` that says `restores` if anything, keeps once both dividers move.
    private func splitsKept(restores: Bool?) -> Int {
        let store = MockStorageBackend()
        let page = {
            VStack {
                Panes()
                Text("content").inspector(isPresented: .constant(true)) { Text("traits") }
            }
            .modifier(RestoresSizes(restores: restores))
        }
        let launch = InputChainHarness(width: 60, height: 8) { environment in
            environment.keepsViewState = true
            environment.defaultAppStorage = DefaultAppStorage(store)
        }
        launch.frame(page())
        launch.play([KeyEvent(key: .right), KeyEvent(key: .tab), KeyEvent(key: .left)]) { page() }
        #expect(store.storedKeyCount == 0, "scene state, never the app's own settings")
        return store.sceneStateMock.storedKeyCount
    }

    @Test("Turned off on an outer view, restoring is off for the splits and inspectors inside it")
    func offReachesInnerSplits() throws {
        #expect(splitsKept(restores: nil) == 2, "by default, each split keeps its sizes")
        #expect(splitsKept(restores: true) == 2)
        #expect(splitsKept(restores: false) == 0)
    }

    /// Ids that hash alike, whose keys the app tells apart by which it met
    /// first: what a hash seeded for each launch does to every id of a type
    /// of the app's own, done in one process.
    private enum Pane: Hashable {
        case files, search

        func hash(into hasher: inout Hasher) {}
    }

    /// `panes` in order, the files' one split.
    private func page(_ panes: [Pane]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(panes, id: \.self) { pane in
                if pane == .files { Panes() } else { Text("search") }
            }
        }
    }

    @Test("A split under an id of the app's own type is found again, whatever its key is in the next launch")
    func relaunchUnderAnEnumID() {
        let store = MockStorageBackend()
        // Under the app's own state, as the run loop draws: its table tells the ids apart.
        let first = launch(keepingStateIn: store)
        AmbientApp.$renderState.withValue(first.tui.appState) {
            first.frame(page([.files]))
            first.play([KeyEvent(key: .right, shift: true), KeyEvent(key: .right)]) { page([.files]) }
            #expect(column(of: "right", in: first.frame(page([.files]))) == 27)
        }

        let second = launch(keepingStateIn: store)
        AmbientApp.$renderState.withValue(second.tui.appState) {
            second.frame(page([.search, .files]))
            #expect(column(of: "right", in: second.frame(page([.search, .files]))) == 27)
        }
    }
}

/// `.splitViewRestoresSizes(restores)`, or nothing where `restores` is `nil`.
private struct RestoresSizes: ViewModifier {
    let restores: Bool?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let restores {
            content.splitViewRestoresSizes(restores)
        } else {
            content
        }
    }
}
