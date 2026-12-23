//  🖥️ TUI — A Terminal UI framework for Swift
//  StorageFailureTests.swift
//
//  Created by LAYERED.work
//  License: MIT

#if canImport(Dispatch)
    import Dispatch
#endif
import Foundation
import Testing

import TUIApp
@testable import TUIAppTestSupport
@testable import TUIFoundation
@testable import TUIStrings
@testable import TUITestSupport

/// A value whose encoding always fails, for exercising the encode path.
private struct Unencodable: Codable {
    struct Nope: Error {}

    func encode(to encoder: any Encoder) throws {
        throw Nope()
    }

    init() {}
    init(from decoder: any Decoder) throws { self.init() }
}

/// An error whose printed form is fixed, so the assertions on
/// ``StorageFailure/description`` can name the exact string a user would read.
private struct Boom: Error, CustomStringConvertible {
    var description: String { "boom" }
}

/// `@AppStorage`'s file backend used to drop every failure at its `catch`, so an
/// app reported "Saved" for a write that never reached the disk. These pin each
/// reporting path — and each one fails on the pre-fix code, where nothing at all
/// arrives at the handler.
///
/// Serialized because ``StorageDiagnostics`` is a process-wide channel (the same
/// shape as `StorageDefaults.backend` beside it) and these tests take turns
/// installing its one handler. `.serialized` orders this suite internally but
/// not against the others, which run in parallel and also report. So a handler
/// here keeps only the failures under *this* test's own directory or key.
/// The two tests that assert on the channel's process-wide half — "the latest
/// failure is mine", the count, and `reset()`, which clears both for everyone
/// — run in exit tests, whose child process no other suite reports into. See
/// `ProcessWideState`.
@Suite("Storage failure reporting", .serialized)
struct StorageFailureTests {

    /// Runs `body` against a private temporary directory with a capturing
    /// handler installed, restoring whatever was there before.
    ///
    /// Returns only the failures raised *under that directory*: another suite's
    /// storage work reaches this handler too, and counting it would make these
    /// assertions depend on unrelated tests.
    private func capturingFailures(_ body: (URL) throws -> Void) rethrows -> [StorageFailure] {
        let root = URL(fileURLWithPath: TestFiles.path)
            .appendingPathComponent("tui-storage-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let box = Lock(initialState: [StorageFailure]())
        let previous = StorageDiagnostics.onFailure
        StorageDiagnostics.onFailure = { failure in
            guard failure.path?.hasPrefix(root.path) == true else { return }
            box.withLock { $0.append(failure) }
        }
        defer { StorageDiagnostics.onFailure = previous }

        try body(root)
        return box.withLock { $0 }
    }

    #if !os(WASI)  // Exit tests need a child process, which WASI cannot start.
        // Each in a process of its own, which a handler that waits for itself would end.
        @Test("A failure handler may read a setting as the settings are first loaded")
        func handlerMayReadTheDefaultStore() async {
            await #expect(processExitsWith: .success) {
                let root = TestFiles.folder
                    .appendingPathComponent("tui-storage-\(UUID().uuidString)")
                ProcessWideState.setEnvironment("TUI_CONFIG_DIR", to: root.path)
                let folder = appConfigDirectory()
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                defer { try? FileManager.default.removeItem(at: root) }
                try Data("{ not json".utf8).write(to: folder.appendingPathComponent("settings.json"))
                let told = Lock(initialState: 0)
                StorageDiagnostics.onFailure = { _ in
                    told.withLock { $0 += 1 }
                    _ = StorageDefaults.backend.value(forKey: "showsErrors") as Bool?
                }
                _ = StorageDefaults.backend.value(forKey: "anything") as Bool?
                #expect(told.withLock { $0 } == 1)
            }
        }

        @Test("A failure handler may try the save again")
        func handlerMaySaveAgain() async {
            await #expect(processExitsWith: .success) {
                let root = TestFiles.folder.appendingPathComponent("tui-storage-\(UUID().uuidString)")
                // A file where the store's folder should be.
                try Data().write(to: root)
                defer { try? FileManager.default.removeItem(at: root) }
                let store = JSONFileStorage(fileURL: root.appendingPathComponent("settings.json"))
                let told = Lock(initialState: 0)
                StorageDiagnostics.onFailure = { _ in
                    told.withLock { $0 += 1 }
                    store.synchronize()
                }
                store.setValue(1, forKey: "one")
                store.synchronize()
                #expect(told.withLock { $0 } >= 1)
                #expect(StorageDiagnostics.failureCount >= 2, "the second attempt's is recorded")
            }
        }

        @Test("A failure handler may open the file that failed")
        func handlerMayOpenTheDamagedFile() async {
            await #expect(processExitsWith: .success) {
                let file = TestFiles.folder
                    .appendingPathComponent("tui-storage-\(UUID().uuidString).json")
                try Data("{ not json".utf8).write(to: file)
                defer { try? FileManager.default.removeItem(at: file) }
                let told = Lock(initialState: 0)
                StorageDiagnostics.onFailure = { _ in
                    told.withLock { $0 += 1 }
                    _ = JSONFileStorage(fileURL: file).value(forKey: "a") as Int?
                }
                _ = JSONFileStorage(fileURL: file).value(forKey: "a") as Int?
                #expect(told.withLock { $0 } >= 1)
            }
        }
    #endif

    @Test("A failure handler may localize its own message")
    func handlerMayLocalize() {
        // Under `/dev/null`, so every write below it fails, and unique, so the
        // handler can tell this service's reports from a parallel suite's. On
        // Windows `/dev/null` is an ordinary path (`C:\dev\null`) that can be
        // made, so the folder goes under a file instead, which no folder can be.
        #if os(Windows)
            let file = TestFiles.path + "tui-unwritable-\(UUID().uuidString)"
            _ = FileManager.default.createFile(atPath: file, contents: Data())
            defer { try? FileManager.default.removeItem(atPath: file) }
            let directory = file + "/settings"
        #else
            let directory = "/dev/null/tui-unwritable-\(UUID().uuidString)"
        #endif
        let unwritable = LocalizationService(configDirectoryPath: directory)
        let observed = Lock(initialState: String?.none)
        let previous = StorageDiagnostics.onFailure
        StorageDiagnostics.onFailure = { failure in
            guard failure.path?.hasPrefix(directory) == true else { return }
            observed.withLock { $0 = unwritable.string(for: LocalizationKey.Button.cancel) }
        }
        defer { StorageDiagnostics.onFailure = previous }
        // The report is synchronous, from inside the language switch. It used
        // to run under the service's lock — which is not recursive — so a
        // handler that localized deadlocked the switch.
        unwritable.setLanguage(.german)
        #expect(observed.withLock { $0 } as String? == "Abbrechen")
    }

    @Test("A failure handler may read the backend that reported")
    func handlerMayReadBackend() {
        let root = URL(fileURLWithPath: TestFiles.path)
            .appendingPathComponent("tui-storage-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let storage = JSONFileStorage(fileURL: root.appendingPathComponent("settings.json"))
        // Scoped to this test's own key: the parallel suites report here too.
        let key = "doomed-\(UUID().uuidString)"

        let previous = StorageDiagnostics.onFailure
        StorageDiagnostics.onFailure = { failure in
            guard failure.key == key else { return }
            // The coalescing shape ``StorageDiagnostics`` invites: consult what
            // was reported last before showing the same failure again.
            _ = storage.value(forKey: "lastStorageError") as String?
        }
        defer { StorageDiagnostics.onFailure = previous }

        // Not a plain call, and not a `Task`: `setValue` used to report the
        // encode failure while still holding its lock, so the handler's read
        // re-entered a non-recursive `NSLock` and never came back. On the test
        // thread that hangs the whole suite instead of failing this one test,
        // and a wedged cooperative-pool thread is one the suite never gets back.
        #if canImport(Dispatch)
            let done = DispatchSemaphore(value: 0)
            Thread.detachNewThread {
                storage.setValue(Unencodable(), forKey: key)
                done.signal()
            }

            #expect(
                done.wait(timeout: .now() + 2) == .success,
                "setValue reported the encode failure while still holding its lock")
        #else
            // wasip1 has no second thread: a plain call, so a lock held across
            // the report stops the run here rather than failing this test.
            storage.setValue(Unencodable(), forKey: key)
        #endif
    }

    @Test("A write to an unwritable path is reported, not dropped")
    func unwritablePathReportsSave() {
        let failures = capturingFailures { root in
            // A *file* where the storage file's parent directory should be, so
            // every write below it fails with ENOTDIR. More portable than
            // relying on a permission mode, which root ignores.
            let blocker = root.appendingPathComponent("blocked")
            // `_ =`: Darwin's Foundation marks the result discardable, and
            // swift-corelibs-foundation does not, so Linux warned here.
            _ = FileManager.default.createFile(atPath: blocker.path, contents: Data())

            let storage = JSONFileStorage(fileURL: blocker.appendingPathComponent("settings.json"))
            storage.setValue(42, forKey: "answer")
            storage.synchronize()
        }

        #expect(failures.contains { $0.operation == .save })
        #expect(failures.allSatisfy { $0.path?.contains("blocked") == true })
    }

    @Test("A corrupt settings file is reported at load")
    func corruptFileReportsLoad() {
        let failures = capturingFailures { root in
            let file = root.appendingPathComponent("settings.json")
            try? Data("this is not JSON".utf8).write(to: file)
            _ = JSONFileStorage(fileURL: file)
        }

        #expect(failures.count == 1)
        #expect(failures.first?.operation == .load)
    }

    /// Only a file that failed to parse was reported: one that parsed as
    /// something other than an object read as empty without a word.
    @Test("A settings file that is not an object is reported at load")
    func arrayFileReportsLoad() {
        let failures = capturingFailures { root in
            let file = root.appendingPathComponent("settings.json")
            try? Data("[]".utf8).write(to: file)
            _ = JSONFileStorage(fileURL: file)
        }

        #expect(failures.count == 1)
        #expect(failures.first?.operation == .load)
    }

    @Test("A value that cannot be encoded is reported with its key")
    func encodeFailureCarriesKey() {
        let failures = capturingFailures { root in
            let storage = JSONFileStorage(fileURL: root.appendingPathComponent("settings.json"))
            storage.setValue(Unencodable(), forKey: "doomed")
        }

        #expect(failures.count == 1)
        #expect(failures.first?.operation == .encode)
        #expect(failures.first?.key == "doomed")
    }

    #if !os(WASI)  // Exit tests need a child process, which WASI cannot start.
        /// In an exit test: "the latest failure is this one" is a claim about the
        /// whole process, which a parallel suite's report falsifies if it lands
        /// between the write and the read — and `reset()` clears the latest failure
        /// and the count for every suite, not just this one.
        @Test("A failure is recorded even with no handler installed")
        func failureRecordedWithoutHandler() async {
            await #expect(processExitsWith: .success) {
                #expect(StorageDiagnostics.onFailure == nil, "the fixture: a child installs no handler")

                let root = URL(fileURLWithPath: TestFiles.path)
                    .appendingPathComponent("tui-storage-\(UUID().uuidString)")
                try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
                defer { try? FileManager.default.removeItem(at: root) }

                let key = "doomed-\(UUID().uuidString)"
                let storage = JSONFileStorage(fileURL: root.appendingPathComponent("settings.json"))
                storage.setValue(Unencodable(), forKey: key)

                // The whole point of retaining it: silence at the handler is not
                // the same as losing the failure.
                #expect(StorageDiagnostics.lastFailure?.key == key)
                #expect(StorageDiagnostics.lastFailure?.operation == .encode)

                // And `reset()` clears it.
                ProcessWideState.resetStorageDiagnostics()
                #expect(StorageDiagnostics.lastFailure == nil)
            }
        }
    #endif

    // MARK: - The reported string

    // `description` is the entire user-facing output of this subsystem — what
    // an app prints when `@AppStorage` cannot write, and the one report a user
    // can send back. Every branch of it was unexecuted: the existing cases all
    // read `lastFailure`'s FIELDS and never its rendering, so dropping the
    // `key` clause (or renaming `operation.rawValue`) would leave "storage
    // failed" with no indication of which key or which file, and nothing would
    // have failed.

    @Test("The description names the operation, and only what it has")
    func descriptionWithNothingElse() {
        #expect(StorageFailure(operation: .save).description == "storage save failed")
        #expect(StorageFailure(operation: .load).description == "storage load failed")
        #expect(StorageFailure(operation: .encode).description == "storage encode failed")
        #expect(
            StorageFailure(operation: .createDirectory).description
                == "storage createDirectory failed")
    }

    @Test("Each optional field adds its own clause")
    func descriptionClauses() {
        #expect(
            StorageFailure(operation: .encode, key: "answer").description
                == #"storage encode failed for key "answer""#)
        #expect(
            StorageFailure(operation: .load, path: "/tmp/settings.json").description
                == "storage load failed at /tmp/settings.json")
        #expect(
            StorageFailure(operation: .save, underlying: Boom()).description
                == "storage save failed: boom")
    }

    @Test("All three clauses appear together, in that order")
    func descriptionWithEverything() {
        let failure = StorageFailure(
            operation: .save, key: "answer", path: "/tmp/settings.json", underlying: Boom())

        #expect(
            failure.description
                == #"storage save failed for key "answer" at /tmp/settings.json: boom"#)
        // Through `CustomStringConvertible`, which is how the doc comment's own
        // example reaches it: `.error("Couldn't save settings: \(failure)")`.
        #expect("\(failure)" == failure.description)
    }

    // MARK: - The counter

    #if !os(WASI)  // Exit tests need a child process, which WASI cannot start.
        /// In an exit test. The counter and the latest failure are process-wide,
        /// and other suites report into them while this one runs; in the shared
        /// process "the latest wins" failed whenever one landed between the report
        /// and the read, and `reset()` cleared the record under whichever suite was
        /// about to read it. In the child nothing else reports, so the counts are
        /// asserted exactly rather than as a one-sided bound.
        @Test("failureCount rises with every report and reset() clears it")
        func failureCountTracksReports() async {
            await #expect(processExitsWith: .success) {
                let before = StorageDiagnostics.failureCount
                ProcessWideState.reportStorageFailure(StorageFailure(operation: .save, key: "counted-1"))
                ProcessWideState.reportStorageFailure(StorageFailure(operation: .load, path: "/counted-2"))

                #expect(StorageDiagnostics.failureCount == before + 2)
                #expect(StorageDiagnostics.lastFailure?.path == "/counted-2", "the latest wins")

                ProcessWideState.resetStorageDiagnostics()
                #expect(StorageDiagnostics.failureCount == 0, "reset() left the count where it was")
                #expect(StorageDiagnostics.lastFailure == nil)
            }
        }
    #endif

    @Test("Reading back an undecodable value stays silent")
    func decodeOnReadIsNotReported() {
        let failures = capturingFailures { root in
            let file = root.appendingPathComponent("settings.json")
            let storage = JSONFileStorage(fileURL: file)
            storage.setValue("a string", forKey: "mixed")

            // Read it back as the wrong type: `@AppStorage` falls back to its
            // default, which is defined behaviour, on a per-frame path.
            let read: Int? = storage.value(forKey: "mixed")
            #expect(read == nil)
        }

        #expect(failures.isEmpty)
    }
}
