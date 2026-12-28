//  🖥️ TUI — A Terminal UI framework for Swift
//  OnStorageFailureTests.swift
//
//  `View.onStorageFailure(perform:)`: the environment route to what
//  `StorageDiagnostics` reports, beside its one process-wide handler.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing
import TUITesting

@testable import TUIAppTestSupport
@testable import TUIFoundation
@testable import TUIStrings
@testable import TUITestSupport

/// A folder nothing can be made in, and a way to fail to save there. Unique,
/// so a view that hears every store's failures can tell this test's from a
/// parallel suite's.
private struct UnwritableFolder: Sendable {
    /// A file, which no folder can be made under.
    let file = TestFiles.path + "tui-unwritable-\(UUID().uuidString)"

    init() { _ = FileManager.default.createFile(atPath: file, contents: Data()) }

    func remove() { try? FileManager.default.removeItem(atPath: file) }

    /// Fails to save a language, which is two failures: to make its folder, and to write its file.
    func fail() { LocalizationService(configDirectoryPath: file + "/settings").setLanguage(.german) }

    func isMine(_ failure: StorageFailure) -> Bool { failure.path?.hasPrefix(file) == true }
}

/// Two views that listen, one of which can go, each counting what it hears.
private struct Listeners: View {
    let folder: UnwritableFolder
    @State private var outer = 0
    @State private var inner = 0
    @State private var step = 1
    @State private var showsInner = true

    var body: some View {
        // Read in the action, so the action of the first render would count by 1.
        let step = step
        VStack {
            Text("outer \(outer) inner \(inner)")
            if showsInner {
                Text("listening").onStorageFailure { if folder.isMine($0) { inner += 1 } }
            }
            Button("By ten") { self.step = 10 }.keyboardShortcut("t", modifiers: [])
            Button("Hide") { showsInner = false }.keyboardShortcut("h", modifiers: [])
        }
        .onStorageFailure { if folder.isMine($0) { outer += step } }
    }
}

/// A group of two in a row, listening as one.
private struct ListeningGroup: View {
    let folder: UnwritableFolder
    @State private var heard = 0

    var body: some View {
        VStack {
            Text("heard \(heard)")
            HStack(spacing: 1) {
                Group {
                    Text("left")
                    Text("right")
                }
                .onStorageFailure { if folder.isMine($0) { heard += 1 } }
            }
        }
    }
}

@MainActor
@Suite("onStorageFailure")
struct OnStorageFailureTests {
    @Test("Every view that listens hears a failure, with its latest action, until it goes")
    func viewsHear() async throws {
        let folder = UnwritableFolder()
        defer { folder.remove() }
        let app = TestApp(width: 40, height: 8) { Listeners(folder: folder) }
        // Looking draws the first frame, which is when the views appear.
        #expect(app.screen.contains("outer 0 inner 0"))
        folder.fail()
        try await app.wait(for: "outer 2 inner 2")

        app.press(.character("t"))
        app.press(.character("h"))
        folder.fail()
        try await app.wait(for: "outer 22 inner 2")
    }

    @Test("On a group in a row, the members stay side by side and the action runs once a failure")
    func groupHearsOnce() async throws {
        let folder = UnwritableFolder()
        defer { folder.remove() }
        let app = TestApp(width: 40, height: 8) { ListeningGroup(folder: folder) }
        #expect(app.screen.contains("left right"))
        folder.fail()
        // One failure to save is two reports: the folder's and the file's.
        try await app.wait(for: "heard 2")
        folder.fail()
        try await app.wait(for: "heard 4")
        // Whatever a second listener would have been told is told by now: the main actor takes its jobs in order.
        await Task { @MainActor in }.value
        #expect(app.screen.contains("heard 4"))
    }

    #if !os(WASI)  // Exit tests need a child process, which WASI cannot start.
        // In a process of its own: the handler and the failures are the whole process's.
        @Test("A listener is told beside the process's own handler, and neither replaces the other")
        func handlerIsKept() async {
            await #expect(processExitsWith: .success) {
                let heard = Lock(initialState: [String]())
                StorageDiagnostics.onFailure = { _ in heard.withLock { $0.append("handler") } }
                let first = StorageDiagnostics.listen { _ in heard.withLock { $0.append("first") } }
                _ = StorageDiagnostics.listen { _ in heard.withLock { $0.append("second") } }
                ProcessWideState.reportStorageFailure(StorageFailure(operation: .save))
                #expect(heard.withLock { $0 } == ["handler", "first", "second"])

                StorageDiagnostics.stopListening(first)
                StorageDiagnostics.onFailure = nil
                ProcessWideState.reportStorageFailure(StorageFailure(operation: .save))
                #expect(heard.withLock { $0 } == ["handler", "first", "second", "second"])
            }
        }
    #endif
}
