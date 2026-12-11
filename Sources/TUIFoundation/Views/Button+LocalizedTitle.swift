//  🖥️ TUI — A Terminal UI framework for Swift
//  Button+LocalizedTitle.swift
//
//  A button's title read from a key follows a subtree's `\.locale`, as a
//  `Text` made from a key does (`Text+Locale.swift`): its words are read
//  when the button is made, and again when it is drawn where `\.locale`
//  names a language.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

extension LocalizedTextSource {
    /// The words of the key this came from, read in `language` first: as a
    /// `Text` made from it reads them there (``Text/relocalized(in:)``), or,
    /// for one of TUI's keys, in TUI's order.
    @MainActor
    func words(in language: String, locale: Locale? = nil) -> String {
        guard !isFramework else { return LocalizationService.shared.frameworkReading(key.key, in: language).text }
        return Text(key, tableName: tableName, bundle: bundle, language: language, locale: locale ?? self.locale).content
    }

    /// The words as they read under `language` and `wantedLocale`: read again
    /// where a subtree's `\.locale` names another language — or another number
    /// formatting locale for a key with interpolated numbers — and `nil` where
    /// it does not.
    @MainActor
    package func relocalizedWords(language: String?, locale wantedLocale: Locale? = nil) -> String? {
        guard let language else { return nil }
        if isFramework {
            guard language != self.language else { return nil }
            return LocalizationService.shared.frameworkReading(key.key, in: language).text
        }
        var effectiveLocale = self.locale
        if !key.numberArguments.isEmpty, let wantedLocale,
            wantedLocale != (self.locale ?? LocalizationService.shared.currentLocale)
        {
            effectiveLocale = wantedLocale
        }
        guard language != self.language || effectiveLocale != self.locale else { return nil }
        return words(in: language, locale: effectiveLocale)
    }

    /// The words as they read where `context` draws them: read again where a
    /// subtree's `\.locale` names a language other than the one they were
    /// read in, and `nil` where it does not — one environment read.
    @MainActor
    package func relocalizedWords(in context: RenderContext) -> String? {
        relocalizedWords(language: context.environment.stringLanguage, locale: context.environment.locale)
    }
}

/// Plain text paired with its optional localization source, so eager callers
/// (help modifiers, list titles, empty placeholders) re-localise inside
/// subtrees that override `\.locale`.
package struct _LocalizedPlainText: Equatable, Sendable {
    package let text: String
    package let source: LocalizedTextSource?

    package init(_ text: String, source: LocalizedTextSource? = nil) {
        self.text = text
        self.source = source
    }

    package init(_ key: LocalizedStringKey) {
        let resolved = key.resolvedLocalizedTitle
        self.text = resolved.plain
        self.source = resolved.source
    }

    @MainActor
    package func resolved(in context: RenderContext) -> String {
        source?.relocalizedWords(in: context) ?? text
    }
}

extension Text {
    /// One of TUI's own words, of any family, read again where it is drawn
    /// under a locale of another language (``init(frameworkKey:language:)``).
    package init(localized key: some FrameworkLocalizationKey) {
        self.init(frameworkKey: key.rawValue, language: nil)
    }
}
