//  🖥️ TUI — A Terminal UI framework for Swift
//  LocalizationBundleDiagnosticsTests.swift
//
//  Missing bundled translation files stay silent, while unreadable existing
//  files, corrupt JSON, and wrong JSON shapes report through DiagnosticChannel.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUICore
@testable import TUIStrings
@testable import TUITestSupport

@Suite("Bundled localization diagnostics")
final class LocalizationBundleDiagnosticsTests {
    private let tempDir = TestFiles.path + "tui-loc-diag-\(UUID().uuidString)"
    private var logPath: String { (tempDir as NSString).appendingPathComponent("diagnostics.log") }
    private var bundleURL: URL { URL(fileURLWithPath: (tempDir as NSString).appendingPathComponent("bundle")) }
    private var translationsURL: URL { bundleURL.appendingPathComponent("translations") }

    init() throws {
        try FileManager.default.createDirectory(at: translationsURL, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(atPath: tempDir)
    }

    private func makeService() -> LocalizationService {
        LocalizationService(
            configDirectoryPath: (tempDir as NSString).appendingPathComponent("config"),
            resources: ModuleResources(bundleURL: bundleURL))
    }

    private func readLog() -> String? {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: logPath)) else { return nil }
        return String(bytes: data, encoding: .utf8)
    }

    @Test("A valid bundled translation table parses without emitting diagnostics")
    func validTableIsSilent() {
        let table = LocalizationService.translationTable(
            from: Data(#"{"greeting":"hi"}"#.utf8),
            source: "valid.json",
            diagnosticsDestination: logPath)
        #expect(table == ["greeting": "hi"])
        #expect(readLog() == nil)
    }

    @Test("A missing bundled translation file returns nil without emitting diagnostics")
    func missingFileIsSilent() {
        let service = makeService()
        let table = service.loadTranslationsFromBundle(language: "zz", diagnosticsDestination: logPath)
        #expect(table == nil)
        #expect(readLog() == nil)
    }

    @Test("Corrupt bundled JSON returns nil and reports the file name")
    func corruptJSONReportsDiagnostic() throws {
        let file = translationsURL.appendingPathComponent("bad.json")
        try Data("{not valid json".utf8).write(to: file)
        let service = makeService()
        let table = service.loadTranslationsFromBundle(language: "bad", diagnosticsDestination: logPath)
        #expect(table == nil)
        let log = try #require(readLog())
        #expect(log.contains("could not parse bad.json"), "\(log)")
    }

    @Test("A bundled JSON file with the wrong shape returns nil and reports it")
    func wrongShapeReportsDiagnostic() throws {
        let file = translationsURL.appendingPathComponent("shape.json")
        try Data(#"{"count": 42}"#.utf8).write(to: file)
        let service = makeService()
        let table = service.loadTranslationsFromBundle(language: "shape", diagnosticsDestination: logPath)
        #expect(table == nil)
        let log = try #require(readLog())
        #expect(log.contains("invalid table shape in shape.json"), "\(log)")
    }

    @Test("An existing but unreadable bundle entry returns nil and reports the read error")
    func unreadableEntryReportsDiagnostic() throws {
        let directory = translationsURL.appendingPathComponent("dir.json")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let service = makeService()
        let table = service.loadTranslationsFromBundle(language: "dir", diagnosticsDestination: logPath)
        #expect(table == nil)
        let log = try #require(readLog())
        #expect(log.contains("could not read dir.json"), "\(log)")
    }

    @Test("An unreadable existing language preference file reports a storage load failure")
    func unreadableLanguagePreferenceReportsStorageFailure() throws {
        let configDir = (tempDir as NSString).appendingPathComponent("lang-config")
        let languagePath = (configDir as NSString).appendingPathComponent("language")
        try FileManager.default.createDirectory(atPath: languagePath, withIntermediateDirectories: true)

        let reported = Lock<[StorageFailure]>(initialState: [])
        let token = StorageDiagnostics.listen { failure in
            if failure.path == languagePath {
                reported.withLock { $0.append(failure) }
            }
        }
        defer { StorageDiagnostics.stopListening(token) }

        let loaded = LocalizationService.loadLanguagePreference(from: configDir)
        #expect(loaded == nil)
        let failures = reported.withLock { $0 }
        let failure = try #require(failures.first)
        #expect(failures.count == 1)
        #expect(failure.operation == .load)
        #expect(failure.key == "language")
        #expect(failure.path == languagePath)
        #expect(failure.underlying != nil)
    }
}
