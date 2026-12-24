//  🖥️ TUI — A Terminal UI framework for Swift
//  StderrRedirectRaceTests.swift
//
//  A report written to stderr while an image draw has it pointed at /dev/null.
//  Here rather than beside the redirect's own tests in TUIImageTests: it writes
//  through TUICore's DiagnosticChannel, and a module's test target imports only
//  the modules that module depends on directly.
//
//  Created by Wade Tregaskis
//  License: MIT

#if canImport(AppKit)

    import Foundation
    import Synchronization
    import Testing

    @testable import TUICore
    @testable import TUIImage

    @Suite("stderr reports during an image draw's redirect")
    struct StderrRedirectRaceTests {
        /// Darwin's `dup2` reserves descriptor 2 while it swaps it, and a write
    /// from another thread in that window fails with `EBADF`, which
    /// `FileHandle.write(_:)` raises: a report written while an image was
    /// drawn ended the process ("Bad file descriptor", `DepthLimit`'s report
    /// in a parallel run). In a process of its own, as the failure ends it.
    @Test("A report to stderr while an image draw has it redirected is written, not a crash")
    func reportDuringASuppression() async {
        await #expect(processExitsWith: .success) {
            let done = Atomic<Bool>(false)
            let redirecting = Thread {
                while !done.load(ordering: .relaxed) {
                    PlatformImageLoader.suppressingStandardError {}
                }
            }
            redirecting.start()
            for _ in 0..<20_000 { DiagnosticChannel.emit("[test] report\n", to: nil) }
            done.store(true, ordering: .relaxed)
        }
    }

    /// While a picture is drawn, a report goes to standard error itself, at
    /// once; what else is written to descriptor 2 is dropped; and what points
    /// standard error elsewhere for good meanwhile isn't undone at the end.
    @Test("A report made while an image is drawn is written then, and a redirect made then lasts")
    func duringASuppression() async throws {
        let result = try #require(
            await #expect(processExitsWith: .success, observing: [\.standardErrorContent, \.standardOutputContent]) {
                let written = DispatchSemaphore(value: 0)
                PlatformImageLoader.suppressingStandardError {
                    Thread {
                        DiagnosticChannel.emit("[report]", to: nil)
                        written.signal()
                    }.start()
                    // A report that waited for the draw would never be written.
                    guard written.wait(timeout: .now() + 20) == .success else { exit(3) }
                    try? FileHandle.standardError.write(contentsOf: Data("[stray]".utf8))
                    StandardError.lock.withLock { _ = dup2(STDOUT_FILENO, $0.descriptor) }
                }
                try? FileHandle.standardError.write(contentsOf: Data("[after]".utf8))
            })
        // Latin-1, which reads any bytes: the testing library's own writes are
        // there too, and aren't all UTF-8.
        let error = String(bytes: result.standardErrorContent, encoding: .isoLatin1) ?? ""
        let output = String(bytes: result.standardOutputContent, encoding: .isoLatin1) ?? ""
        #expect(error.contains("[report]"))
        #expect(!error.contains("[stray]") && !output.contains("[stray]"))
        #expect(output.contains("[after]") && !error.contains("[after]"))
    }
    }

#endif
