//  🖥️ TUI — A Terminal UI framework for Swift
//  JSONFileStorageEmptyFlushTests.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import Synchronization
import Testing
import TUITestSupport

@testable import TUIFoundation

@Suite("JSONFileStorage empty flush and malformed file preservation")
struct JSONFileStorageEmptyFlushTests {

    @Test("Untouched JSONFileStorage synchronize does not create a file on disk")
    func untouchedSynchronizeDoesNotCreateFile() {
        let directory = TestFiles.folder
            .appendingPathComponent("tui-empty-flush-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let url = directory.appendingPathComponent("settings.json")
        let storage = JSONFileStorage(fileURL: url)
        let missing: Int? = storage.value(forKey: "absent")
        #expect(missing == nil)

        storage.synchronize()
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test("Malformed file bytes survive load and synchronize without writes")
    func malformedFilePreservedAcrossSynchronize() throws {
        let directory = TestFiles.folder
            .appendingPathComponent("tui-malformed-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let url = directory.appendingPathComponent("settings.json")
        let original = "not valid json {"
        try Data(original.utf8).write(to: url)

        let storage = JSONFileStorage(fileURL: url, table: JSONFileStorageTable())
        let value: String? = storage.value(forKey: "key")
        #expect(value == nil)

        storage.synchronize()
        let after = try String(data: Data(contentsOf: url), encoding: .utf8)
        #expect(after == original)
    }

    // MARK: - A damaged file, at the first write

    /// A folder of a test's own, with the settings file's place in it.
    private func settingsFolder() throws -> (folder: URL, file: URL) {
        let directory = TestFiles.folder
            .appendingPathComponent("tui-damaged-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return (directory, directory.appendingPathComponent("settings.json"))
    }

    private func text(at url: URL) -> String? {
        (try? Data(contentsOf: url)).flatMap { String(data: $0, encoding: .utf8) }
    }

    /// A flush took a file it could not read as an object for an empty one,
    /// and wrote the keys that had changed over it: a file cut short, or
    /// mistyped in an edit by hand, became one setting, and the rest were nowhere.
    @Test(
        "A file that cannot be read as settings is set aside whole by the first write, never written over",
        arguments: [#"{"a": "MQ==", "b": "#, "[]"])
    func damagedFileIsSetAside(original: String) throws {
        let (folder, url) = try settingsFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data(original.utf8).write(to: url)

        let storage = JSONFileStorage(fileURL: url, table: JSONFileStorageTable())
        storage.setValue(2, forKey: "b")
        storage.synchronize()

        let aside = folder.appendingPathComponent("settings.json.damaged")
        #expect(text(at: aside) == original)
        let reader = JSONFileStorage(fileURL: url, table: JSONFileStorageTable())
        #expect(reader.value(forKey: "b") == 2)

        // Damaged again: the first set aside is never replaced.
        try Data("junk".utf8).write(to: url)
        storage.setValue(3, forKey: "c")
        storage.synchronize()
        #expect(text(at: aside) == original)
        #expect(text(at: folder.appendingPathComponent("settings.json.damaged-2")) == "junk")
        let again = JSONFileStorage(fileURL: url, table: JSONFileStorageTable())
        #expect(again.value(forKey: "b") == 2, "a setting held in memory was not written with the one changed")
        #expect(again.value(forKey: "c") == 3)
    }

    @Test("A file damaged while the app runs is replaced by every setting the app holds, not only the one changed")
    func damagedWhileRunningKeepsEverySetting() throws {
        let (folder, url) = try settingsFolder()
        defer { try? FileManager.default.removeItem(at: folder) }

        let storage = JSONFileStorage(fileURL: url, table: JSONFileStorageTable())
        storage.setValue("one", forKey: "a")
        storage.setValue("two", forKey: "b")
        storage.synchronize()
        try Data("junk".utf8).write(to: url)
        storage.setValue("three", forKey: "c")
        storage.synchronize()

        let reader = JSONFileStorage(fileURL: url, table: JSONFileStorageTable())
        #expect(reader.value(forKey: "a") == "one")
        #expect(reader.value(forKey: "b") == "two")
        #expect(reader.value(forKey: "c") == "three")
        #expect(text(at: folder.appendingPathComponent("settings.json.damaged")) == "junk")
    }

    /// The damaged file was moved aside before its replacement was written, so
    /// a write that failed left no file, and the next flush wrote only the
    /// keys changed since.
    @Test("A write that fails over a damaged file leaves it in place, and the next writes every setting held")
    func failedWriteOverDamagedFileLosesNothing() throws {
        let (folder, url) = try settingsFolder()
        defer { try? FileManager.default.removeItem(at: folder) }

        struct NoSpace: Error {}
        let fails = Mutex(false)
        let storage = JSONFileStorage(fileURL: url, table: JSONFileStorageTable()) { data, url in
            if fails.withLock({ $0 }) { throw NoSpace() }
            try data.writeAtomicallyWherePossible(to: url)
        }
        storage.setValue("one", forKey: "a")
        storage.setValue("two", forKey: "b")
        storage.synchronize()
        try Data("junk".utf8).write(to: url)

        fails.withLock { $0 = true }
        storage.setValue("three", forKey: "c")
        storage.synchronize()
        #expect(text(at: url) == "junk", "the damaged file was moved though nothing could be written in its place")
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["settings.json"])

        fails.withLock { $0 = false }
        storage.setValue("four", forKey: "c")
        storage.synchronize()
        let reader = JSONFileStorage(fileURL: url, table: JSONFileStorageTable())
        #expect(reader.value(forKey: "a") == "one")
        #expect(reader.value(forKey: "b") == "two")
        #expect(reader.value(forKey: "c") == "four")
        #expect(text(at: folder.appendingPathComponent("settings.json.damaged")) == "junk")
    }

    #if !os(Windows) && !canImport(WASILibc)
        /// Any failure to read counted as damage, so a sound file that could
        /// not be opened for a moment was moved aside.
        @Test(
            "A sound file that cannot be read is neither set aside nor written over",
            .enabled(if: getuid() != 0, "the superuser can read a file of mode 000"))
        func unreadableFileIsLeftAlone() throws {
            let (folder, url) = try settingsFolder()
            defer { try? FileManager.default.removeItem(at: folder) }

            let storage = JSONFileStorage(fileURL: url, table: JSONFileStorageTable())
            storage.setValue("one", forKey: "a")
            storage.synchronize()
            let sound = try Data(contentsOf: url)

            try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: url.path)
            storage.setValue("two", forKey: "b")
            storage.synchronize()
            try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path)
            #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["settings.json"])
            #expect(try Data(contentsOf: url) == sound)

            // Readable again: the key kept back is merged as usual.
            storage.synchronize()
            let reader = JSONFileStorage(fileURL: url, table: JSONFileStorageTable())
            #expect(reader.value(forKey: "a") == "one")
            #expect(reader.value(forKey: "b") == "two")
        }
    #endif

    @Test("An empty file has nothing to keep, and is written like one that is not there")
    func emptyFileIsNotSetAside() throws {
        let (folder, url) = try settingsFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data().write(to: url)

        let storage = JSONFileStorage(fileURL: url, table: JSONFileStorageTable())
        storage.setValue(2, forKey: "b")
        storage.synchronize()
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["settings.json"])
        #expect(JSONFileStorage(fileURL: url, table: JSONFileStorageTable()).value(forKey: "b") == 2)
    }

    @Test("A sound file is merged with as before, and nothing is set aside")
    func soundFileIsNotSetAside() throws {
        let (folder, url) = try settingsFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        // A value of a kind this build does not read stays as it is.
        try Data(#"{"later": {"kept": true}, "a": "MQ=="}"#.utf8).write(to: url)

        let storage = JSONFileStorage(fileURL: url, table: JSONFileStorageTable())
        storage.setValue(2, forKey: "b")
        storage.synchronize()
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["settings.json"])
        let written = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        #expect(written.keys.sorted() == ["a", "b", "later"])
    }
}
