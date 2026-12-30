//  🖥️ TUI — A Terminal UI framework for Swift
//  AppStorageTests.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import Testing

@testable import TUIFoundation
@testable import TUITestSupport

// MARK: - Fixtures

private struct Profile: Codable, Equatable {
    var name: String
    var age: Int
    var tags: [String]
}

private enum Theme: String, Codable, Equatable {
    case light
    case dark
}

// MARK: - sanitizedProcessName

@Suite("sanitizedProcessName")
struct SanitizedProcessNameTests {

    @Test(
        "Sanitizes process names for safe path use",
        arguments: [
            ("normal", "normal"),
            ("with/slash", "withslash"),
            ("a/b/c", "abc"),
            ("dot..dot", "dotdot"),
            ("../../etc", "etc"),
            ("a\u{0}b", "ab"),
            ("  spaced  ", "spaced"),
            ("\tleading-tab", "leading-tab"),
            ("", "app"),
            ("   ", "app"),
            ("/", "app"),
            ("..", "app"),
            ("/..", "app"),
            (".", "app"),
            ("...", "app"),
            (". ..", "app"),
            ("a\\b", "ab"),
            ("C:foo", "Cfoo"),
        ]
    )
    func sanitizes(input: String, expected: String) {
        #expect(sanitizedProcessName(input) == expected)
    }

    @Test("Result never contains a path separator, null byte, or '..'")
    func resultHasNoUnsafeSequences() {
        for raw in ["a/b", "x..y", "..//..", "name\u{0}\u{0}", "/etc/passwd"] {
            let sanitized = sanitizedProcessName(raw)
            #expect(!sanitized.contains("/"))
            #expect(!sanitized.contains("\u{0}"))
            #expect(!sanitized.contains(".."))
            #expect(!sanitized.isEmpty)
        }
    }

    @Test("Forbidden ASCII bytes combined with combining marks or C0 controls are still stripped")
    func stripsCombinedForbiddenScalarsAndControls() {
        let combinedSlash = "foo/\u{0301}bar"
        let combinedBackslash = "foo\\\u{0301}bar"
        let combinedColon = "foo:\u{0301}bar"
        let withControl = "foo\u{01}bar"
        for raw in [combinedSlash, combinedBackslash, combinedColon, withControl] {
            let sanitized = sanitizedProcessName(raw)
            #expect(!sanitized.utf8.contains(UInt8(ascii: "/")), "\(raw)")
            #expect(!sanitized.utf8.contains(UInt8(ascii: "\\")), "\(raw)")
            #expect(!sanitized.utf8.contains(UInt8(ascii: ":")), "\(raw)")
            #expect(!sanitized.utf8.contains(where: { $0 < 32 }), "\(raw)")
        }
    }
}

// MARK: - JSONFileStorage

@Suite("JSONFileStorage")
struct JSONFileStorageTests {

    /// Runs `body` against a fresh `JSONFileStorage` backed by a unique
    /// temp file, cleaning the file up afterwards.
    private func withTempStorage(_ body: (JSONFileStorage, URL) -> Void) {
        let url = TestFiles.folder
            .appendingPathComponent("tui-appstorage-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let storage = JSONFileStorage(fileURL: url)
        // A write queues its save on the storage's own queue, which could
        // land after the removal above and leave the file behind: flush it
        // first (defers run last-declared first).
        defer { storage.synchronize() }
        body(storage, url)
    }

    private func expectRoundTrip<T: Codable & Equatable>(_ value: T) {
        withTempStorage { storage, _ in
            storage.setValue(value, forKey: "key")
            let read: T? = storage.value(forKey: "key")
            #expect(read == value)
        }
    }

    // MARK: Round-trips across the documented supported types

    @Test("Round-trips a String")
    func roundTripString() { expectRoundTrip("hello world") }

    @Test("Round-trips an Int")
    func roundTripInt() { expectRoundTrip(42) }

    @Test("Round-trips a negative Int")
    func roundTripNegativeInt() { expectRoundTrip(-12_345) }

    @Test("Round-trips a Double")
    func roundTripDouble() { expectRoundTrip(3.141_592_653_589_793) }

    @Test("Round-trips a Bool")
    func roundTripBool() {
        expectRoundTrip(true)
        expectRoundTrip(false)
    }

    @Test("Round-trips a Date")
    func roundTripDate() { expectRoundTrip(Date(timeIntervalSinceReferenceDate: 1_000.5)) }

    @Test("Round-trips Data")
    func roundTripData() { expectRoundTrip(Data([0x00, 0x01, 0xFE, 0xFF])) }

    @Test("Round-trips a URL")
    func roundTripURL() { expectRoundTrip(URL(string: "https://example.com/a/b?c=d")!) }

    @Test("Round-trips an array")
    func roundTripArray() { expectRoundTrip([1, 2, 3, 4, 5]) }

    @Test("Round-trips a dictionary")
    func roundTripDictionary() { expectRoundTrip(["a": 1, "b": 2]) }

    @Test("Round-trips a custom Codable struct")
    func roundTripStruct() {
        expectRoundTrip(Profile(name: "Wade", age: 40, tags: ["swift", "tui"]))
    }

    @Test("Round-trips a custom Codable enum")
    func roundTripEnum() { expectRoundTrip(Theme.dark) }

    // MARK: Missing / removed / mismatched

    @Test("Reading an absent key returns nil")
    func absentKeyReturnsNil() {
        withTempStorage { storage, _ in
            let value: String? = storage.value(forKey: "missing")
            #expect(value == nil)
        }
    }

    @Test("removeValue clears a stored value")
    func removeClearsValue() {
        withTempStorage { storage, _ in
            storage.setValue(99, forKey: "k")
            storage.removeValue(forKey: "k")
            let value: Int? = storage.value(forKey: "k")
            #expect(value == nil)
        }
    }

    @Test("setValue overwrites an existing value")
    func overwriteValue() {
        withTempStorage { storage, _ in
            storage.setValue(1, forKey: "k")
            storage.setValue(2, forKey: "k")
            #expect(storage.value(forKey: "k") == 2)
        }
    }

    @Test("Reading a value as the wrong type returns nil")
    func typeMismatchReturnsNil() {
        withTempStorage { storage, _ in
            storage.setValue("not a number", forKey: "k")
            let asInt: Int? = storage.value(forKey: "k")
            #expect(asInt == nil)
        }
    }

    // MARK: Disk persistence

    @Test("Values persist to disk and reload in a new instance after synchronize")
    func persistsAcrossInstances() {
        let url = TestFiles.folder
            .appendingPathComponent("tui-appstorage-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }

        do {
            let writer = JSONFileStorage(fileURL: url)
            writer.setValue("hello", forKey: "greeting")
            writer.setValue(42, forKey: "answer")
            writer.setValue(Profile(name: "x", age: 1, tags: ["t"]), forKey: "profile")
            writer.synchronize()  // force a synchronous flush to disk
        }

        let reader = JSONFileStorage(fileURL: url, table: JSONFileStorageTable())  // the file
        #expect(reader.value(forKey: "greeting") == "hello")
        #expect(reader.value(forKey: "answer") == 42)
        let profile: Profile? = reader.value(forKey: "profile")
        #expect(profile == Profile(name: "x", age: 1, tags: ["t"]))
    }

    @Test("Two instances on one file keep each other's keys")
    func siblingInstancesMerge() {
        // The flush used to rewrite the whole file from a cache loaded once
        // at startup, so two instances of one app — two terminal tabs —
        // silently clobbered each other: the second to write anything erased
        // everything the first had saved since launch. A flush now merges
        // only this instance's own dirty keys over what is on disk.
        let url = TestFiles.folder
            .appendingPathComponent("tui-appstorage-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }

        // Another process's store: in this one, two stores over a file share
        // one backing.
        let first = JSONFileStorage(fileURL: url)
        let second = JSONFileStorage(fileURL: url, table: JSONFileStorageTable())  // loaded before first writes

        first.setValue("from-first", forKey: "alpha")
        first.synchronize()
        second.setValue("from-second", forKey: "beta")
        second.synchronize()

        let reader = JSONFileStorage(fileURL: url, table: JSONFileStorageTable())  // the file, not `first`
        #expect(reader.value(forKey: "alpha") == "from-first", "the sibling's key was clobbered")
        #expect(reader.value(forKey: "beta") == "from-second")
    }

    @Test("A flush writes only what changed since the last one, so a sibling's newer value stays")
    func flushForgetsWhatItWrote() {
        // `dirtyKeys` was never emptied, so every flush overlaid every key the
        // instance had EVER written, with the bytes it held for it — and the
        // instance never reads the disk back. A wrote x, B wrote a newer x, A
        // wrote y: A's flush put its stale x back over B's.
        let url = TestFiles.folder
            .appendingPathComponent("tui-appstorage-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }

        let first = JSONFileStorage(fileURL: url)
        let second = JSONFileStorage(fileURL: url, table: JSONFileStorageTable())  // another process's
        first.setValue(1, forKey: "x")
        first.synchronize()
        second.setValue(2, forKey: "x")
        second.synchronize()
        first.setValue(1, forKey: "y")
        first.synchronize()

        let reader = JSONFileStorage(fileURL: url, table: JSONFileStorageTable())  // the file, not `first`
        #expect(reader.value(forKey: "x") == 2, "the first instance's stale x overwrote the second's newer one")
        #expect(reader.value(forKey: "y") == 1)
    }

    #if canImport(Dispatch)  // A second thread, which wasip1 does not have.
        @Test("Concurrent writes race no reader: the flush snapshots under the lock")
        func concurrentWritesAreSafe() {
            // The old implementation's detached save iterated `cache` with NO
            // lock while setValue mutated it under one — a dictionary read/write
            // race (TSan-visible; occasionally a CoW heap corruption). This
            // hammers the same interleaving: many writers while flushes drain.
            withTempStorage { storage, _ in
                DispatchQueue.concurrentPerform(iterations: 200) { index in
                    storage.setValue(index, forKey: "k\(index % 8)")
                }
                storage.synchronize()
                // Every key must read back as a value some writer stored for it.
                for slot in 0..<8 {
                    let value: Int? = storage.value(forKey: "k\(slot)")
                    #expect(value != nil && value! % 8 == slot)
                }
            }
        }
    #endif

    @Test("synchronize flushes behind queued asynchronous saves, losing nothing")
    func synchronizeFlushesQueuedSaves() {
        let url = TestFiles.folder
            .appendingPathComponent("tui-appstorage-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }

        do {
            let writer = JSONFileStorage(fileURL: url)
            // A burst of writes queues (coalesced) async saves; synchronize
            // must land the LAST value even if no queued save ran yet —
            // this is the "change a setting and quit" path.
            for index in 0...50 {
                writer.setValue(index, forKey: "counter")
            }
            writer.synchronize()
        }

        let reader = JSONFileStorage(fileURL: url, table: JSONFileStorageTable())  // the file
        #expect(reader.value(forKey: "counter") == 50)
    }

    #if !canImport(WASILibc)
        /// The queued save holds the store weakly, so a store let go before
        /// it ran wrote nothing, and said nothing (bug hunt FENV-2,
        /// 2026-11-20). The store's queue is held here, so no save can have
        /// run: what is in the file is what the store wrote as it went.
        @Test("A store let go with a save queued writes it as it goes")
        func releasedStoreWritesItsQueuedSave() {
            let url = TestFiles.folder
                .appendingPathComponent("tui-appstorage-\(UUID().uuidString).json")
            defer { try? FileManager.default.removeItem(at: url) }
            let queue = DispatchQueue(label: "JSONFileStorageTests.held")
            queue.suspend()
            defer { queue.resume() }
            do {
                let writer = JSONFileStorage(fileURL: url, saveQueue: queue)
                writer.setValue(7, forKey: "counter")
                writer.setValue("kept", forKey: "name")
            }
            let reader = JSONFileStorage(fileURL: url, table: JSONFileStorageTable())  // the file
            #expect(reader.value(forKey: "counter") == 7)
            #expect(reader.value(forKey: "name") == "kept")
        }
    #endif

    @Test("A nonexistent backing file behaves as empty storage")
    func nonexistentFileIsEmpty() {
        let url = TestFiles.folder
            .appendingPathComponent("tui-appstorage-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        // File is never created.
        let storage = JSONFileStorage(fileURL: url)
        let value: String? = storage.value(forKey: "k")
        #expect(value == nil)
    }

    @Test("A corrupt backing file is ignored and storage starts fresh")
    func corruptFileStartsFresh() {
        let url = TestFiles.folder
            .appendingPathComponent("tui-appstorage-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        // And the file the first write sets the corrupt one aside as.
        defer { try? FileManager.default.removeItem(atPath: url.path + ".damaged") }
        try? "this is not valid json".write(to: url, atomically: false, encoding: .utf8)

        let storage = JSONFileStorage(fileURL: url)
        defer { storage.synchronize() }  // the write below queues a save: land it before the removal
        let value: String? = storage.value(forKey: "k")
        #expect(value == nil)  // didn't crash; treated as empty
        // …and it's still usable.
        storage.setValue("recovered", forKey: "k")
        #expect(storage.value(forKey: "k") == "recovered")
    }
}

// MARK: - AppStorage property wrapper

@Suite("AppStorage property wrapper")
struct AppStoragePropertyWrapperTests {

    @Test("Returns the default value when the key is absent")
    func defaultWhenAbsent() {
        let backend = MockStorageBackend()
        let storage = AppStorage(wrappedValue: "Guest", "username", store: backend)
        #expect(storage.wrappedValue == "Guest")
    }

    @Test("Reading the default value does not write to the backend")
    func readingDefaultDoesNotWrite() {
        let backend = MockStorageBackend()
        let storage = AppStorage(wrappedValue: "Guest", "username", store: backend)
        _ = storage.wrappedValue
        #expect(!backend.hasValue(forKey: "username"))
        #expect(backend.storedKeyCount == 0)
    }

    @Test("Reads a previously stored value")
    func readsStoredValue() {
        let backend = MockStorageBackend()
        backend.setValue("Wade", forKey: "username")
        let storage = AppStorage(wrappedValue: "Guest", "username", store: backend)
        #expect(storage.wrappedValue == "Wade")
    }

    @Test("Setting wrappedValue persists to the backend")
    func setPersists() {
        let backend = MockStorageBackend()
        let storage = AppStorage(wrappedValue: 0, "count", store: backend)
        storage.wrappedValue = 7
        #expect(storage.wrappedValue == 7)
        #expect(backend.value(forKey: "count") == 7)
    }

    @Test("projectedValue exposes a Binding that round-trips through storage")
    func projectedValueBinding() {
        let backend = MockStorageBackend()
        let storage = AppStorage(wrappedValue: false, "flag", store: backend)
        let binding = storage.projectedValue

        #expect(binding.wrappedValue == false)
        binding.wrappedValue = true
        #expect(storage.wrappedValue == true)
        #expect(backend.value(forKey: "flag") == true)
    }

    @Test("Distinct keys are independent")
    func distinctKeysAreIndependent() {
        let backend = MockStorageBackend()
        let a = AppStorage(wrappedValue: "a", "ka", store: backend)
        let b = AppStorage(wrappedValue: "b", "kb", store: backend)
        a.wrappedValue = "A"
        #expect(b.wrappedValue == "b")
        #expect(a.wrappedValue == "A")
    }

    @Test("Persists a custom Codable value type")
    func customCodableValue() {
        let backend = MockStorageBackend()
        let storage = AppStorage(
            wrappedValue: Profile(name: "x", age: 1, tags: []),
            "profile",
            store: backend
        )
        let updated = Profile(name: "y", age: 2, tags: ["t"])
        storage.wrappedValue = updated
        #expect(storage.wrappedValue == updated)
    }
}

// MARK: - Raw-representable values

/// SwiftUI's commonest `@AppStorage` after a `Bool`: a `String`-backed enum
/// that is not `Codable` (the semantic audit's item 85).
private enum Mode: String {
    case light, dark
}

private enum Level: Int {
    case low = 1, high = 2
}

/// The spellings SwiftUI source writes, compiled against TUI's overloads:
/// the raw-value forms where a value is only raw-representable, the
/// `Codable` ones where it is both, and the optional forms. Built, never
/// read: reading would reach the process's default store.
private struct Spellings {
    @AppStorage("mode") var mode: Mode = .light
    @AppStorage("maybeMode") var maybeMode: Mode?
    @AppStorage("theme") var theme: Theme = .light
    @AppStorage("count") var count: Int?
    @AppStorage("level", store: MockStorageBackend()) var level: Level = .low
}

@Suite("AppStorage of raw-representable values")
struct AppStorageRawValueTests {
    @Test("A raw-representable that is not Codable is stored as its raw value")
    func storedAsRawValue() {
        let backend = MockStorageBackend()
        let mode = AppStorage(wrappedValue: Mode.light, "mode", store: backend)
        #expect(mode.wrappedValue == .light)
        mode.wrappedValue = .dark
        #expect(mode.wrappedValue == .dark)
        #expect(backend.value(forKey: "mode") == Optional("dark"))
        let level = AppStorage(wrappedValue: Level.low, "level", store: backend)
        level.wrappedValue = .high
        #expect(backend.value(forKey: "level") == Optional(2))
        #expect(AppStorage(wrappedValue: Level.low, "level", store: backend).wrappedValue == .high)
    }

    @Test("A stored raw value that is no case reads as nothing stored")
    func unknownRawValue() {
        let backend = MockStorageBackend()
        backend.setValue("sepia", forKey: "mode")
        #expect(AppStorage(wrappedValue: Mode.light, "mode", store: backend).wrappedValue == .light)
    }

    @Test("An optional raw-representable is nil until stored, and nil again once nil is stored")
    func optionalRawValue() {
        let backend = MockStorageBackend()
        let mode = AppStorage<Mode?>("mode", store: backend)
        #expect(mode.wrappedValue == nil)
        mode.wrappedValue = .dark
        #expect(mode.wrappedValue == .dark)
        #expect(backend.value(forKey: "mode") == Optional("dark"))
        mode.wrappedValue = nil
        #expect(mode.wrappedValue == nil)
    }

    @Test("A raw-representable that is Codable too keeps its Codable form, which stores the same raw value")
    func codableRawRepresentable() {
        let backend = MockStorageBackend()
        let theme = AppStorage(wrappedValue: Theme.light, "theme", store: backend)
        theme.wrappedValue = .dark
        #expect(backend.value(forKey: "theme") == Optional("dark"))
        #expect(AppStorage(wrappedValue: Theme.light, "theme", store: backend).wrappedValue == .dark)
    }

    @Test("SwiftUI's spellings resolve")
    func spellingsResolve() {
        _ = Spellings()
    }
}
