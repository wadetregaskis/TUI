//  🖥️ TUI — A Terminal UI framework for Swift
//  BundleStringTables.swift
//
//  An app's own string tables (`de.lproj/Localizable.strings` and the like),
//  read through Foundation for the keys TUI's registered dictionaries miss.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

/// The string tables of the bundles a ``LocalizationService`` has been asked to
/// look in, read through `Bundle.localizedString(forKey:value:table:)`.
///
/// SwiftUI resolves a `LocalizedStringKey` in a bundle's string table —
/// `Localizable` in the main bundle unless `Text(_:tableName:bundle:comment:)`
/// names others — and an app ported from it arrives with those tables. TUI's
/// own strings, and anything an app registers with
/// ``LocalizationService/register(translations:)``, stay in its dictionaries;
/// ``LocalizationService`` interleaves the two by language (see
/// `LocalizationService.string(for:tableName:bundle:)`), so the app's table
/// in its language is read before any English.
///
/// The language is TUI's, not the process's: ``string(for:tableName:bundle:language:)``
/// reads the `.lproj` that best matches the language it is asked for (`zh`
/// finds `zh-Hans.lproj`, `zh-Hant` finds `zh-Hant.lproj` or `zh_TW.lproj`),
/// and ``fallbackString(for:tableName:bundle:)`` reads
/// as Foundation picks for the bundle on its own (its development region, or
/// a table outside any `.lproj`), the last place a key is looked for.
/// Switching the language at run time therefore switches these strings too.
///
/// Only `.strings` tables are read, which swift-corelibs-foundation reads off
/// Darwin as well. A String Catalog (`.xcstrings`) is compiled into them by
/// Xcode only, so a SwiftPM app ships `.strings` files or registers a
/// dictionary. A `.stringsdict` plural rule is not applied: TUI substitutes
/// `%@` itself.
///
/// Not thread-safe: the service calls it under its own lock.
final class BundleStringTables {
    /// One table of one bundle: whether it exists at all, the `.lproj`
    /// bundles that hold it, by language, and the answers already read.
    private final class Table {
        let bundle: Bundle
        let name: String
        /// Whether the bundle holds a table of this name anywhere — the one
        /// question asked on every miss of an app that ships no tables.
        let exists: Bool
        /// The `.lproj` sub-bundle each language code reads, `.some(nil)`
        /// where the bundle has none for it.
        var localizations: [String: Bundle?] = [:]
        /// What each key resolved to in each language's `.lproj`, by language
        /// code, `.some(nil)` for a key the table lacks — bounded, see
        /// ``Answers``.
        var answers: [String: Answers] = [:]
        /// What each key resolved to as Foundation chooses for the bundle.
        var fallbackAnswers = Answers(limit: BundleStringTables.answerLimit)

        init(bundle: Bundle, name: String) {
            self.bundle = bundle
            self.name = name
            self.exists =
                bundle.path(forResource: name, ofType: "strings") != nil
                || bundle.localizations.contains {
                    bundle.path(forResource: name, ofType: "strings", inDirectory: nil, forLocalization: $0) != nil
                }
        }
    }

    /// A table of a bundle. The entry holds the bundle, so its address cannot
    /// be reused by another while it is a key here.
    private struct Key: Hashable {
        let bundle: ObjectIdentifier
        let table: String
    }

    private var tables: [Key: Table] = [:]

    /// The main bundle's `Localizable` table: every key a dictionary misses
    /// asks it, so it is found without hashing anything.
    private var defaultTable: Table?

    /// The main bundle's `TUI` table (``frameworkTableName``): every one of
    /// TUI's own words asks it, so it is found without hashing too.
    private var frameworkTable: Table?

    /// The name of the default table, as SwiftUI names it.
    static let defaultTableName = "Localizable"

    /// The name of the table an app writes to change TUI's own words:
    /// `TUI.strings` in its `.lproj` folders. See
    /// `LocalizationService.frameworkString(for:)`.
    static let frameworkTableName = "TUI"

    /// The bundle a key with no bundle of its own is looked up in.
    let defaultBundle: Bundle

    /// What Foundation answers for a key the table lacks: a value no table
    /// spells, so a translation that happens to equal its key still counts.
    private static let missing = "\u{FFFF}TUI.missing\u{FFFF}"

    /// How many answers one generation of a table's answers holds, per
    /// language and for its fallback — see ``Answers``.
    ///
    /// The answers only spare Foundation's lookup, which reads a table it has
    /// already loaded, so forgetting costs a re-read and nothing else. Without
    /// a bound, an app with tables that makes its keys at run time —
    /// `LocalizedStringKey(someString)` over data — kept one entry per key it
    /// ever asked for, for the life of the process. An app's literal keys are
    /// far fewer than this, so they are never forgotten in practice.
    static let answerLimit = 4_096

    /// The answers one table keeps for one language (or its fallback): at
    /// most two generations of ``BundleStringTables/answerLimit`` each, an
    /// answer of `nil` for a key the table was found to lack. See
    /// ``GenerationalMemo`` for why two generations.
    typealias Answers = GenerationalMemo<String, String?>

    init(defaultBundle: Bundle = .main) {
        self.defaultBundle = defaultBundle
    }

    /// The text of `key` in the table named `tableName` (`Localizable` for
    /// `nil`) of `bundle` (the default bundle for `nil`), read from the
    /// `.lproj` that matches `language` — a language code, `"de"` — or `nil`
    /// where that has none or does not hold the key.
    func string(for key: String, tableName: String?, bundle: Bundle?, language: String) -> String? {
        let table = self.table(named: tableName, in: bundle)
        guard table.exists else { return nil }
        if let answer = table.answers[language]?.answer(for: key) { return answer }
        var answer: String?
        if let source = localization(of: table, for: language) {
            foundationReads &+= 1
            let value = source.localizedString(forKey: key, value: Self.missing, table: table.name)
            if value != Self.missing { answer = value }
        }
        table.answers[language, default: Answers(limit: Self.answerLimit)].remember(answer, for: key)
        return answer
    }

    /// The text of `key` in the same table as Foundation chooses for the
    /// bundle itself, with no language asked for: its development region, or
    /// a table outside any `.lproj`. The last place a key is looked for.
    func fallbackString(for key: String, tableName: String?, bundle: Bundle?) -> String? {
        let table = self.table(named: tableName, in: bundle)
        guard table.exists else { return nil }
        if let answer = table.fallbackAnswers.answer(for: key) { return answer }
        foundationReads &+= 1
        let value = table.bundle.localizedString(forKey: key, value: Self.missing, table: table.name)
        let answer = value == Self.missing ? nil : value
        table.fallbackAnswers.remember(answer, for: key)
        return answer
    }

    /// Whether `tableName` of `bundle` is the default table — the default
    /// bundle's `Localizable` — however it is spelt: `nil` and `nil`, or
    /// either written out (`tableName: "Localizable"`, `bundle: .main`), which
    /// SwiftUI reads as the same call.
    func isDefaultTable(_ tableName: String?, in bundle: Bundle?) -> Bool {
        let isDefaultName = tableName == nil || tableName == Self.defaultTableName
        let isDefaultBundle = bundle == nil || bundle === defaultBundle
        return isDefaultName && isDefaultBundle
    }

    /// How many answers the tables keep, in all — for the tests of the bound.
    var keptAnswerCount: Int {
        let tables = Array(tables.values) + [defaultTable, frameworkTable].compactMap { $0 }
        return tables.reduce(0) { total, table in
            total + table.fallbackAnswers.count + table.answers.values.reduce(0) { $0 + $1.count }
        }
    }

    /// How many times a table was read through Foundation, for an answer not
    /// kept — for the tests of the bound's hit rate. One increment a miss.
    private(set) var foundationReads = 0

    /// The table named `tableName` of `bundle`, `nil` meaning `Localizable`
    /// and the default bundle: made once and kept.
    private func table(named tableName: String?, in bundle: Bundle?) -> Table {
        if bundle == nil || bundle === defaultBundle {
            if tableName == nil || tableName == Self.defaultTableName {
                if let defaultTable { return defaultTable }
                let table = Table(bundle: defaultBundle, name: Self.defaultTableName)
                defaultTable = table
                return table
            }
            if tableName == Self.frameworkTableName {
                if let frameworkTable { return frameworkTable }
                let table = Table(bundle: defaultBundle, name: Self.frameworkTableName)
                frameworkTable = table
                return table
            }
        }
        let bundle = bundle ?? defaultBundle
        let name = tableName ?? Self.defaultTableName
        let tableKey = Key(bundle: ObjectIdentifier(bundle), table: name)
        if let found = tables[tableKey] { return found }
        let table = Table(bundle: bundle, name: name)
        tables[tableKey] = table
        return table
    }

    /// The `.lproj` sub-bundle of `table`'s bundle that best matches the
    /// language `code` — `nil` where it has none in that language, rather
    /// than the fallback Foundation's matching offers.
    ///
    /// "In that language" is in its script too (``LanguageTag/bare``): a
    /// Traditional Chinese code finds `zh-Hant.lproj` or `zh_TW.lproj`, never
    /// `zh.lproj` or `zh-Hans.lproj`, as Foundation's own matching on Darwin
    /// gives it none of those.
    private func localization(of table: Table, for code: String) -> Bundle? {
        if let known = table.localizations[code] { return known }
        var found: Bundle?
        let name: String? = {
            #if canImport(Darwin)
            let matches = Bundle.preferredLocalizations(from: table.bundle.localizations, forPreferences: [code])
            if let name = matches.first, let wanted = LanguageTag(code), LanguageTag(name)?.bare == wanted.bare {
                return name
            }
            return nil
            #else
            return Self.localization(for: code, among: table.bundle.localizations)
            #endif
        }()
        if let name, let path = table.bundle.path(forResource: name, ofType: "lproj") {
            found = Bundle(path: path)
        }
        table.localizations[code] = .some(found)
        return found
    }

    /// The one of `localizations` that the language `code` reads where
    /// Foundation has no matching of its own to ask (swift-corelibs-foundation,
    /// off Darwin): the folder named exactly so, else the one naming the same
    /// tag however spelt (`zh_TW` for `zh-Hant-TW`), else one of the same
    /// language and script (``LanguageTag/bare``), the one with no region
    /// first. Its own function so either platform's tests can pose it.
    static func localization(for code: String, among localizations: [String]) -> String? {
        if localizations.contains(code) {
            return code
        }
        guard let wanted = LanguageTag(code) else { return nil }
        // Each candidate read once, and the three choices as statements: as one
        // `??` chain of closures the solver ran past its scope threshold.
        let alike: [(name: String, tag: LanguageTag)] = localizations.compactMap { name in
            guard let tag = LanguageTag(name), tag.bare == wanted.bare else { return nil }
            return (name, tag)
        }
        if let same = alike.first(where: { $0.tag == wanted }) { return same.name }
        if let bare = alike.first(where: { $0.tag.region == nil }) { return bare.name }
        return alike.first?.name
    }
}
