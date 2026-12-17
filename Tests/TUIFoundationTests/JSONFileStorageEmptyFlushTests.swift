//  🖥️ TUI — A Terminal UI framework for Swift
//  JSONFileStorageEmptyFlushTests.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import Testing

@testable import TUIFoundation

@Suite("JSONFileStorage empty flush and malformed file preservation")
struct JSONFileStorageEmptyFlushTests {

    @Test("Untouched JSONFileStorage synchronize does not create a file on disk")
    func untouchedSynchronizeDoesNotCreateFile() {
        let directory = FileManager.default.temporaryDirectory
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
        let directory = FileManager.default.temporaryDirectory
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
}
