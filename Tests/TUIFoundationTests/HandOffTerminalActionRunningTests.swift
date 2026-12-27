//  🖥️ TUI — A Terminal UI framework for Swift
//  HandOffTerminalActionRunningTests.swift
//
//  `handOffTerminal(running:arguments:)`: the program started inside the
//  hand-off, found in PATH or at a path, its ending reported as a value, a
//  failure to start thrown, and its signals at their defaults. The terminal
//  side, and ⌃Z, are the PTY smoke's (`Tools/Smoke/hand_off_smoke.py`).
//
//  Created by Wade Tregaskis
//  License: MIT

#if canImport(Darwin) || canImport(Glibc) || canImport(Musl)

    import Foundation
    import Synchronization
    import Testing
    import TUICore
    import TUITestSupport

    @testable import TUIFoundation

    #if canImport(Darwin)
        import Darwin
    #elseif canImport(Glibc)
        import Glibc
    #elseif canImport(Musl)
        import Musl
    #endif

    @MainActor
    @Suite("HandOffTerminalAction running a program")
    struct HandOffTerminalActionRunningTests {
        private let shell = HandOffTerminalAction.Executable.path("/bin/sh")

        @Test("The program runs inside the hand-off, and its exit status comes back as a value")
        func exitStatus() throws {
            var log: [String] = []
            let handOff = TerminalHandOff()
            handOff.handler = { body in
                log.append("out")
                body()
                log.append("back")
            }
            let action = HandOffTerminalAction(handOff: handOff)
            #expect(try action(running: shell, arguments: ["-c", "exit 3"]) == .exit(3))
            #expect(log == ["out", "back"])
            #expect(try action(running: shell, arguments: ["-c", "true"]) == .exit(0))
        }

        @Test("A name is looked up in PATH, and the arguments follow it")
        func nameInPath() throws {
            let action = HandOffTerminalAction(handOff: nil)
            #expect(try action(running: .name("sh"), arguments: ["-c", "exit $#", "sh", "a", "b"]) == .exit(2))
        }

        @Test("A program ended by a signal says which")
        func uncaughtSignal() throws {
            let action = HandOffTerminalAction(handOff: nil)
            #expect(try action(running: shell, arguments: ["-c", "kill -TERM $$"]) == .uncaughtSignal(SIGTERM))
        }

        /// What the run loop's handler reads once the program has ended, before
        /// it takes the terminal back: a killed program put nothing back.
        @Test("The hand-off knows, as the terminal is taken back, whether a signal ended the program")
        func signalEndingIsKnownToTheHandler() throws {
            var seen: [Bool] = []
            let handOff = TerminalHandOff()
            handOff.handler = { body in
                body()
                seen.append(handOff.programEndedBySignal)
            }
            let action = HandOffTerminalAction(handOff: handOff)
            #expect(try action(running: shell, arguments: ["-c", "kill -KILL $$"]) == .uncaughtSignal(SIGKILL))
            #expect(try action(running: shell, arguments: ["-c", "exit 3"]) == .exit(3))
            action { _ = 1 }
            #expect(seen == [true, false, false], "and one hand-off's ending is not the next one's")
        }

        @Test("A program that cannot be started is thrown, not reported as an ending")
        func cannotStart() {
            let action = HandOffTerminalAction(handOff: nil)
            #expect(throws: HandOffTerminalAction.LaunchError.couldNotStart(errno: ENOENT)) {
                try action(running: .path("/nonexistent/tui-hand-off-test"))
            }
            #expect(throws: HandOffTerminalAction.LaunchError.couldNotStart(errno: ENOENT)) {
                try action(running: .name("tui-hand-off-test-no-such-program"))
            }
        }

        /// Points descriptor 2 at `/dev/null` for `body`, as a picture's draw does
        /// on macOS (`PlatformImageLoader.suppressingStandardError`), by the same
        /// steps under the same lock, so that draws under way in other tests
        /// count with it.
        private func discardingStandardError(_ body: () throws -> Void) rethrows {
            StandardError.lock.withLock { redirect in
                redirect.discards += 1
                guard redirect.discards == 1 else { return }
                let devNull = unsafe open("/dev/null", O_WRONLY)
                guard devNull >= 0 else { return }
                redirect.setAside = dup(STDERR_FILENO)
                if redirect.setAside >= 0 { dup2(devNull, STDERR_FILENO) }
                close(devNull)
            }
            defer {
                StandardError.lock.withLock { redirect in
                    redirect.discards -= 1
                    if redirect.discards == 0, redirect.setAside >= 0 {
                        dup2(redirect.setAside, STDERR_FILENO)
                        close(redirect.setAside)
                        redirect.setAside = -1
                    }
                }
            }
            try body()
        }

        /// Whether `descriptor` is the null device.
        private func isNullDevice(_ descriptor: Int32) -> Bool {
            var own = stat()
            var null = stat()
            guard unsafe fstat(descriptor, &own) == 0, unsafe stat("/dev/null", &null) == 0 else { return false }
            return own.st_dev == null.st_dev && own.st_ino == null.st_ino
        }

        @Test("A program started while a picture's draw has descriptor 2 on /dev/null gets standard error's own")
        func standardErrorWhileAPictureIsDrawn() throws {
            // Where this process's own standard error is the null device the
            // program's is too, rightly, and there is nothing to tell apart.
            guard !StandardError.lock.withLock({ isNullDevice($0.descriptor) }) else { return }
            let report = TestFiles.path + "tui-hand-off-stderr-\(UUID().uuidString)"
            defer { try? FileManager.default.removeItem(atPath: report) }
            // `-ef`: the two names are one file. `/dev/fd/2` is the program's own 2.
            let script = "if [ /dev/fd/2 -ef /dev/null ]; then echo null; else echo own; fi > \"$0\""
            let action = HandOffTerminalAction(handOff: nil)
            try discardingStandardError {
                #expect(isNullDevice(STDERR_FILENO), "the draw's redirect is in place")
                let ended = try action(running: shell, arguments: ["-c", script, report])
                #expect(ended == .exit(0))
            }
            #expect(try String(contentsOfFile: report, encoding: .utf8) == "own\n")
            // And with no draw under way, as before.
            #expect(try action(running: shell, arguments: ["-c", script, report]) == .exit(0))
            #expect(try String(contentsOfFile: report, encoding: .utf8) == "own\n")
        }

        @Test("The program gets its signals at their defaults, whatever the app ignores")
        func signalsAtTheirDefaults() throws {
            // The app ignores SIGINT and SIGQUIT during a hand-off; SIGUSR2 stands
            // in here, which nothing else in the tests uses. Ignored by this
            // process, it would be ignored by a program spawned without the
            // defaults, which would then exit 0.
            let previous = signal(SIGUSR2, SIG_IGN)
            defer { signal(SIGUSR2, previous) }
            let action = HandOffTerminalAction(handOff: nil)
            #expect(try action(running: shell, arguments: ["-c", "kill -USR2 $$; exit 0"]) == .uncaughtSignal(SIGUSR2))
        }
    }

#endif
