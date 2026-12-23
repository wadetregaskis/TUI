//  🖥️ TUI — A Terminal UI framework for Swift
//  DiagnosticChannelTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing
import TUITestProcess

@testable import TUICore

/// Pins the file half of the channel every framework diagnostic reports through.
/// The stderr half is pinned where it is used, by an exit test that reads the
/// child's stderr (`BodyMutationDiagnosticTests`).
@Suite("Diagnostic channel")
struct DiagnosticChannelTests {

    @Test("A named file is created by the first report and appended to by the next")
    func fileIsCreatedThenAppended() throws {
        let path = TestFiles.folder
            .appendingPathComponent("tui-diagnostic-channel-\(UUID().uuidString).log").path
        defer { try? FileManager.default.removeItem(atPath: path) }
        #expect(!FileManager.default.fileExists(atPath: path))

        DiagnosticChannel.emit("first\n", to: path)
        DiagnosticChannel.emit("second\n", to: path)

        let written = try String(contentsOfFile: path, encoding: .utf8)
        #expect(written == "first\nsecond\n")
    }

    #if canImport(Darwin) || canImport(Glibc) || canImport(Musl)
        @Test("A report that can't be written is dropped, and the app goes on")
        func unwritableReport() async {
            await #expect(processExitsWith: .success) {
                signal(SIGPIPE, SIG_IGN)  // As it is while an app runs.
                var ends: [Int32] = [0, 0]
                precondition(unsafe pipe(&ends) == 0)
                close(ends[0])
                dup2(ends[1], 2)
                // To a pipe nobody reads, then to a descriptor that isn't open.
                StandardError.write("dropped\n")
                close(2)
                StandardError.write("dropped\n")
                #if os(Linux)
                    DiagnosticChannel.emit("dropped\n", to: "/dev/full")
                #endif
            }
        }
    #endif
}
