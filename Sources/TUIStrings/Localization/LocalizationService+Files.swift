//  🖥️ TUI — A Terminal UI framework for Swift
//  LocalizationService+Files.swift
//
//  The files a LocalizationService reads: TUI's own translations, and the
//  language a user chose, where it was stored.
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUICore

extension LocalizationService {
    /// Loads TUI's translations into `language` from the JSON file in
    /// ``resources``; `nil` where there is no such file, or it cannot be read.
    ///
    /// A missing file is normal and stays silent (the bundle lookup may return
    /// a path that does not exist). An existing file that cannot be read or
    /// parsed as a JSON object of strings is reported through
    /// ``DiagnosticChannel``.
    func loadTranslationsFromBundle(
        language: String,
        diagnosticsDestination: String? = DiagnosticChannel.destination
    ) -> [String: String]? {
        guard let url = resources.url(named: language, extension: "json", subdirectory: "translations"),
            FileManager.default.fileExists(atPath: url.path)
        else {
            return nil
        }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            DiagnosticChannel.emit(
                "[localization] could not read \(url.lastPathComponent): \(error)\n",
                to: diagnosticsDestination)
            return nil
        }
        return Self.translationTable(
            from: data, source: url.lastPathComponent, diagnosticsDestination: diagnosticsDestination)
    }

    /// A translation file's table — a JSON object of strings — or `nil` where
    /// `data` is not one. The one parser for the bundled files and for the
    /// English compiled in (``builtInEnglish``).
    ///
    /// Corrupt JSON or a non-object / non-string shape is reported through
    /// ``DiagnosticChannel``.
    static func translationTable(
        from data: Data,
        source: String? = nil,
        diagnosticsDestination: String? = DiagnosticChannel.destination
    ) -> [String: String]? {
        let label = source ?? "built-in translations"
        let parsed: Any
        do {
            parsed = try JSONSerialization.jsonObject(
                with: data,
                options: .fragmentsAllowed
            )
        } catch {
            DiagnosticChannel.emit(
                "[localization] could not parse \(label): \(error)\n",
                to: diagnosticsDestination)
            return nil
        }
        guard let table = parsed as? [String: String] else {
            DiagnosticChannel.emit(
                "[localization] invalid table shape in \(label): expected JSON object of strings\n",
                to: diagnosticsDestination)
            return nil
        }
        return table
    }

    /// Loads stored language preference from the default config file.
    static func loadLanguagePreference() -> Language? {
        loadLanguagePreference(from: defaultConfigDirectoryPath())
    }

    /// Loads stored language preference from a specific config directory.
    static func loadLanguagePreference(from configDirectory: String) -> Language? {
        let path = (configDirectory as NSString).appendingPathComponent("language")
        guard FileManager.default.fileExists(atPath: path) else {
            return nil
        }

        do {
            let content = try String(contentsOfFile: path, encoding: .utf8).trimmingCharacters(
                in: .whitespacesAndNewlines
            )
            return Language(rawValue: content)
        } catch {
            StorageDiagnostics.report(
                StorageFailure(operation: .load, key: "language", path: path, underlying: error))
            return nil
        }
    }

    /// The default config directory for the language preference.
    ///
    /// This is the app-specific, platform-idiomatic directory shared with
    /// `@AppStorage` (see `appConfigDirectory()`): `~/Library/Application
    /// Support/<App>` on macOS, `$XDG_CONFIG_HOME/<App>` (else `~/.config/<App>`)
    /// elsewhere. Per-app, so the language preference lives alongside the app's
    /// other settings and no longer leaks between TUI apps.
    static func defaultConfigDirectoryPath() -> String {
        appConfigDirectory().path
    }
}
