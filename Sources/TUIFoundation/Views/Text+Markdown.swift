//  🖥️ TUI — A Terminal UI framework for Swift
//  Text+Markdown.swift
//
//  The Markdown SwiftUI applies to a `Text` made from a key, as a `Text`'s
//  runs. The parse itself is `InlineMarkdown`; `MarkdownTemplate` keeps it
//  per template.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Synchronization

@MainActor extension Text {
    /// A key's text with its Markdown applied: the plain text, and the runs
    /// that style it — `nil` when one plain run is all there is.
    ///
    /// The template is parsed BEFORE the arguments go in, each placeholder one
    /// opaque slot, because that is SwiftUI's order (measured on macOS 15.8):
    /// `Text("**\(name)**")` is bold whatever `name` holds, a `*` inside a
    /// value is drawn rather than parsed, and a URL that arrives as a value is
    /// not autolinked. A value takes the style of where its placeholder
    /// stands, so `"**\(count)** new"` makes the count bold.
    ///
    /// A run holding a live argument — `\(date, style: .relative)` — is a live
    /// run, read again at each frame as any live text is, and keeps its style.
    ///
    /// That order is also why the parse is kept: it never sees a value, so
    /// one parse of a template serves every `Text` built from it, and a
    /// literal rebuilt each frame only puts its values in. See
    /// ``MarkdownTemplate``.
    nonisolated static func markdownRuns(
        in template: String, key: LocalizedStringKey
    ) -> (content: String, runs: [Run]?) {
        MarkdownTemplate.parsed(template, for: key).filled(by: key)
    }

    /// The URL a Markdown link's destination names, or `nil` for none.
    ///
    /// `URL(string:)`, as Foundation's parse makes a link (measured: `<a b>`
    /// links to `a%20b`, and an empty destination is no link at all). Where
    /// that refuses a destination — swift-foundation is stricter about some
    /// characters than Darwin's — the destination is percent-encoded first, so
    /// the link survives on both.
    nonisolated static func linkURL(_ destination: String) -> URL? {
        guard !destination.isEmpty else { return nil }
        if let url = URL(string: destination) { return url }
        return destination.addingPercentEncoding(withAllowedCharacters: Self.linkCharacters)
            .flatMap(URL.init(string:))
    }

    /// Everything a URL may hold as written: the unreserved characters, the
    /// reserved ones (which are its syntax) and `%`.
    nonisolated private static let linkCharacters = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~:/?#[]@!$&'()*+,;=%")
}

extension LocalizedStringKey {
    /// This key's title as a control that keeps its title as a `String` (a
    /// `Button`, a `ColorPicker`) needs it, from ONE lookup: the words, as
    /// ``localized`` resolves them, and the key drawn as a `Text` would draw it
    /// when its Markdown styles any of it — `nil` for a key Markdown leaves
    /// alone, which is most of them and costs a byte scan.
    ///
    /// SwiftUI parses a control's title key as it parses a `Text`'s (measured:
    /// `Button("**Save**") {}` draws the bold), so such a control draws a
    /// styled key as this `Text`, and keeps the plain words as the title for
    /// whatever reads it as text.
    ///
    /// A key with a live argument (`\(date, style: .relative)`, a timer) is
    /// drawn as its `Text` too, which reads the clock at each frame it is
    /// drawn, as SwiftUI's button title does (measured on macOS 15.8, lane
    /// TEXTFMT); its words as they read now stay the title. Only such keys pay
    /// for the `Text`.
    nonisolated package var resolvedTitle: (plain: String, styled: Text?) {
        if !liveArguments.isEmpty {
            let text = Text(self)
            return (text.content, text)
        }
        let reading = LocalizationService.shared.reading(
            key, swiftUIKey: swiftUIKey, tableName: nil, bundle: nil, in: nil)
        let template = reading.text
        // As `Text(_:)` reads a key: past the byte scan, the parse's words.
        guard InlineMarkdown.mightContainMarkup(template) || !styledArguments.isEmpty else {
            return (arguments.isEmpty ? template : Self.substituting(arguments, into: template), nil)
        }
        let parsed = Text.markdownRuns(in: template, key: self)
        guard let runs = parsed.runs else { return (parsed.content, nil) }
        var text = Text(verbatim: parsed.content)
        text.runs = runs
        text.localization = LocalizedTextSource.source(
            self, tableName: nil, bundle: nil, language: reading.language, locale: nil, words: parsed.content)
        return (parsed.content, text)
    }

    /// ``resolvedTitle`` together with the ``LocalizedTextSource`` a control
    /// keeps so its plain words can be read again under a subtree's `\.locale`.
    nonisolated package var resolvedLocalizedTitle: (plain: String, styled: Text?, source: LocalizedTextSource) {
        let resolved = resolvedTitle
        let source =
            resolved.styled?.localization
            ?? LocalizedTextSource.source(
                self, tableName: nil, bundle: nil, language: LocalizationService.shared.stringLanguage, locale: nil,
                words: resolved.plain)
        return (resolved.plain, resolved.styled, source)
    }
}

// MARK: - A template's parse, kept

/// A key template's Markdown as far as it goes without the key's values: the
/// spans, and each one's words, style and link.
///
/// The parse reads the template and one thing about the key — whether it has
/// values at all, since without them a `%` is a percent and not a placeholder.
/// It never reads a value: they go in after it (see
/// ``Text/markdownRuns(in:key:)``). So one parse serves every `Text` built
/// from the template, and ``parsed(_:for:)`` keeps it, filed under those two
/// inputs. The template is the RESOLVED one, not the key, so a language
/// switched at runtime is another template rather than a stale entry.
///
/// What is left for each `Text` is what its values decide: the words of a
/// span a placeholder stands in, whether that span is live, and a link whose
/// destination a placeholder completes — and so which neighbouring spans
/// merge into one run. Where no value can be live and no link waits on one,
/// that merge is the template's too, and is kept as well (`plan`).
nonisolated struct MarkdownTemplate: Sendable {
    /// One span of the parse, as far as it goes without values.
    struct Span {
        /// The words, each placeholder a piece of its own.
        let pieces: [MarkdownRunSource.Piece]
        /// The words themselves, when no placeholder stands in them — the
        /// same for every key.
        let text: String?
        /// What the span's traits draw as.
        let style: TextStyle
        /// Where the span links, when no placeholder stands in its
        /// destination.
        let link: URL?
        /// The destination's pieces, when a placeholder does: that link is
        /// each key's values' to finish.
        let linkPieces: [MarkdownRunSource.Piece]?
    }

    /// One run of a key with no live values, as far as it goes without them:
    /// neighbouring spans merged, their pieces laid end to end.
    struct PlannedRun {
        /// The merged spans' pieces, in order.
        let pieces: [MarkdownRunSource.Piece]
        /// The style they share.
        let style: TextStyle
        /// The link they share.
        let link: URL?
    }

    let spans: [Span]

    /// The text and runs, when no span holds a placeholder: then they are
    /// every key's alike, so they are made once, with the parse.
    private var finished: (content: String, runs: [Text.Run]?)?

    /// The runs, merged, for a key with no live values — when no placeholder
    /// stands in a link's destination; `nil` otherwise, and when `finished`
    /// answers.
    ///
    /// For such a key everything the merge in ``filledBySpans(by:)`` decides
    /// by is the template's: no span is live (liveness is a key's live
    /// VALUES), and every link is the parse's. So it is decided once, here,
    /// and a build only fills each merged run's words. Spans that merge
    /// become ONE run whose words are their pieces end to end — the same
    /// text, since a span's words are only its pieces joined.
    private var plan: [PlannedRun]?

    /// Whether `plan` makes no runs worth keeping: at most one, unstyled
    /// and unlinked — the guard at the end of ``filledBySpans(by:)``, with no
    /// run live.
    private var planIsPlain = false

    /// Whether ``filled(by:)`` answers a key with no live values from
    /// `plan`, for the tests.
    @MainActor var fillsFromPlan: Bool { plan != nil }

    /// Parses `template` as `key` reads it.
    nonisolated init(parsing template: String, for key: LocalizedStringKey) {
        var atoms: [InlineMarkdown.Atom] = []
        var placeholders: [LocalizedStringKey.Placeholder] = []
        if key.arguments.isEmpty {
            // A key with no interpolations has no placeholders to read: its
            // `%` is a percent, as everywhere else.
            atoms = template.unicodeScalars.map(InlineMarkdown.Atom.scalar)
        } else {
            // A UTF-8 byte count bounds the scalar count, so this is the one
            // allocation.
            atoms.reserveCapacity(template.utf8.count)
            LocalizedStringKey.walk(
                template,
                text: { atoms.append(.scalar($0)) },
                placeholder: { placeholder in
                    atoms.append(.argument(placeholders.count))
                    placeholders.append(placeholder)
                })
        }
        spans = InlineMarkdown.parse(atoms).map { span in
            // Read through `key` as a `Text` would, which for words with no
            // placeholder in them reads nothing of the key at all.
            let words = MarkdownRunSource(
                pieces: MarkdownRunSource.pieces(of: span.atoms, placeholders: placeholders), key: key)
            let destination = span.link.map { link in
                MarkdownRunSource(pieces: MarkdownRunSource.pieces(of: link, placeholders: placeholders), key: key)
            }
            let linkIsFilled = destination?.hasPlaceholders == true
            return Span(
                pieces: words.pieces,
                text: words.hasPlaceholders ? nil : words.text,
                style: Self.style(of: span.traits, attributes: span.attributes),
                link: linkIsFilled ? nil : destination.flatMap { Text.linkURL($0.text) },
                linkPieces: linkIsFilled ? destination?.pieces : nil)
        }
        if spans.allSatisfy({ $0.text != nil && $0.linkPieces == nil }) {
            finished = filledBySpans(by: key)
        } else if spans.allSatisfy({ $0.linkPieces == nil }) {
            // `filledBySpans`' merge, with no run live: neighbours of one style
            // and link merge, and the merged run takes the later span's (equal)
            // style and link, as it does there.
            var planned: [PlannedRun] = []
            planned.reserveCapacity(spans.count)
            for span in spans {
                if let last = planned.last, last.style == span.style, last.link == span.link {
                    planned[planned.count - 1] = PlannedRun(
                        pieces: last.pieces + span.pieces, style: span.style, link: span.link)
                } else {
                    planned.append(PlannedRun(pieces: span.pieces, style: span.style, link: span.link))
                }
            }
            plan = planned
            planIsPlain = planned.count <= 1 && planned.allSatisfy { $0.style == TextStyle() && $0.link == nil }
        }
    }

    /// The text and runs `key`'s values make of this template.
    nonisolated func filled(by key: LocalizedStringKey) -> (content: String, runs: [Text.Run]?) {
        // An interpolated `Text` with styling of its own is runs to splice,
        // which neither the finished text nor the plan has room for.
        if !key.styledArguments.isEmpty { return filledSplicing(by: key) }
        if let finished { return finished }
        if let plan, key.liveArguments.isEmpty {
            // No value is live, so the spans merge as they did at parse time:
            // only the words are this key's. Each run's fields are read in
            // place, by index — a `for planned in plan` copies the whole
            // element out, pieces, style and the resilient `URL?` (through
            // its value witnesses) with it, which is the cost this saves.
            if planIsPlain {
                return (plan.isEmpty ? "" : MarkdownRunSource(pieces: plan[0].pieces, key: key).text, nil)
            }
            var runs: [Text.Run] = []
            runs.reserveCapacity(plan.count)
            var length = 0
            for index in plan.indices {
                let text = MarkdownRunSource(pieces: plan[index].pieces, key: key).text
                length += text.utf8.count
                runs.append(Text.Run(text: text, style: plan[index].style, link: plan[index].link))
            }
            // The runs' words joined, into a string reserved to their length.
            var content = ""
            content.reserveCapacity(length)
            for index in runs.indices { content += runs[index].text }
            return (content, runs)
        }
        return filledBySpans(by: key)
    }

    /// ``filled(by:)`` span by span: any key, live values and links a value
    /// completes included — and the reading the plan must agree with.
    nonisolated func filledBySpans(by key: LocalizedStringKey) -> (content: String, runs: [Text.Run]?) {
        var content = ""
        var runs: [Text.Run] = []
        runs.reserveCapacity(spans.count)
        for span in spans {
            let link: URL? =
                if let pieces = span.linkPieces {
                    Text.linkURL(MarkdownRunSource(pieces: pieces, key: key).text)
                } else {
                    span.link
                }
            let run: Text.Run
            if let text = span.text {
                run = Text.Run(text: text, style: span.style, link: link)
            } else {
                let source = MarkdownRunSource(pieces: span.pieces, key: key)
                run = Text.Run(
                    text: source.text, style: span.style, live: source.isLive ? LiveTextBox(source) : nil, link: link)
            }
            // Every span's words, in order: what the runs below join to,
            // merged or not.
            content += run.text
            if let last = runs.last, last.live == nil, run.live == nil, last.style == run.style,
                last.link == run.link
            {
                runs[runs.count - 1] = Text.Run(text: last.text + run.text, style: run.style, link: run.link)
            } else {
                runs.append(run)
            }
        }
        guard runs.count > 1 || runs.first.map({ $0.style != TextStyle() || $0.link != nil || $0.live != nil }) == true
        else { return (content, nil) }
        return (content, runs)
    }

    /// What a span's traits and attributes draw as. Code is monospaced, which
    /// every cell already is, so it draws as the text around it. The
    /// attributes go on after the traits, as modifiers on a `Text` of them
    /// would (``Text/applyingMarkdownAttributes(_:)``) — once per template,
    /// with the parse, so a span with none costs what it did.
    nonisolated private static func style(
        of traits: InlineMarkdown.Traits, attributes: [InlineMarkdown.Attribute]
    ) -> TextStyle {
        var style = TextStyle()
        if traits.contains(.strong) { style.isBold = true }
        if traits.contains(.emphasized) { style.isItalic = true }
        if traits.contains(.strikethrough) { style.isStrikethrough = true }
        guard !attributes.isEmpty else { return style }
        var text = Text(verbatim: "")
        text.style = style
        return text.applyingMarkdownAttributes(attributes).style
    }

    // MARK: Keeping

    /// What a kept parse is filed under: everything the parse reads.
    private struct CacheKey: Hashable {
        let template: String
        let hasArguments: Bool
    }

    /// The most parses kept: a backstop against an app that makes keys at
    /// runtime, not a working-set estimate — an app's Markdown templates are
    /// a handful. A flat cap (both by entry count and by estimated bytes,
    /// mirroring ``TextWrapping/tableByteLimit``), emptied when full: short
    /// entries are small, and the byte cap stops a streaming multi-kilobyte
    /// `LocalizedStringKey` from retaining tens of megabytes of keys and spans.
    static let cacheLimit = 1024

    /// Maximum estimated bytes held by ``cache`` before flushing whole.
    static let tableByteLimit = 4 << 20

    private struct CacheTable {
        var entries: [CacheKey: MarkdownTemplate] = [:]
        var bytes = 0
    }

    /// Process-wide memo of a pure function. Key: template string and whether the
    /// key carries arguments (everything `init(parsing:for:)` reads). Bound:
    /// `cacheLimit` (1024) parses and `tableByteLimit` (4 MiB) estimated bytes.
    /// Dropped: emptied whole when either bound is reached.
    private static let cache = Mutex(CacheTable())

    /// How many parses are kept, for the tests.
    @MainActor static var keptCount: Int { cache.withLock { $0.entries.count } }

    /// Estimated bytes currently kept in ``cache``, for the tests.
    @MainActor static var keptBytes: Int { cache.withLock { $0.bytes } }

    /// The parse of `template` as `key` reads it: the kept one, or one made
    /// now and kept.
    nonisolated static func parsed(_ template: String, for key: LocalizedStringKey) -> Self {
        let cacheKey = CacheKey(template: template, hasArguments: !key.arguments.isEmpty)
        if let hit = cache.withLock({ $0.entries[cacheKey] }) { return hit }
        let parsed = Self(parsing: template, for: key)
        // Each entry holds the template string in the key plus the parsed
        // spans' text slices (~2x the template's UTF-8 bytes) and overhead.
        let entryBytes = template.utf8.count * 2 + 128
        cache.withLock { table in
            if table.entries[cacheKey] == nil {
                if table.entries.count >= cacheLimit || table.bytes + entryBytes > tableByteLimit {
                    table.entries.removeAll(keepingCapacity: true)
                    table.bytes = 0
                }
                table.entries[cacheKey] = parsed
                table.bytes += entryBytes
            }
        }
        return parsed
    }
}

// MARK: - A run of a key's Markdown

/// The words of one Markdown run of a key: its text, and the placeholders the
/// key's arguments fill — read with the arguments as they were when the key
/// was built, or, for a live run, at the frame being drawn.
struct MarkdownRunSource: LiveTextSource, Equatable {
    enum Piece: Equatable, Sendable {
        case text(String)
        case argument(LocalizedStringKey.Placeholder)
    }

    let pieces: [Piece]
    let key: LocalizedStringKey

    /// `atoms` as pieces, each argument slot its placeholder.
    static func pieces(
        of atoms: [InlineMarkdown.Atom], placeholders: [LocalizedStringKey.Placeholder]
    ) -> [Piece] {
        var pieces: [Piece] = []
        var text = String.UnicodeScalarView()
        for atom in atoms {
            switch atom {
            case .scalar(let scalar):
                text.append(scalar)
            case .argument(let slot):
                if !text.isEmpty {
                    pieces.append(.text(String(text)))
                    text = String.UnicodeScalarView()
                }
                pieces.append(.argument(placeholders[slot]))
            }
        }
        if !text.isEmpty { pieces.append(.text(String(text))) }
        return pieces
    }

    /// Whether any piece is a placeholder: without one, the words are the
    /// same whatever the key's values.
    var hasPlaceholders: Bool {
        pieces.contains {
            if case .argument = $0 { true } else { false }
        }
    }

    /// Whether any placeholder here takes an argument that reads the clock.
    var isLive: Bool {
        pieces.contains {
            if case .argument(let placeholder) = $0 { key.liveArguments[placeholder.argument] != nil } else { false }
        }
    }

    /// The words as the key's arguments read when it was built.
    var text: String {
        words { key.arguments.indices.contains($0) ? key.arguments[$0] : nil }
    }

    func text(at date: Date, in environment: LiveTextEnvironment) -> String {
        words { argument in
            if let live = key.liveArguments[argument] { return live.source.text(at: date, in: environment) }
            return key.arguments.indices.contains(argument) ? key.arguments[argument] : nil
        }
    }

    /// Each live argument's ladder, filled in rung by rung.
    func sizeVariants(at date: Date, in environment: LiveTextEnvironment) -> [String] {
        let ladders = Dictionary(
            uniqueKeysWithValues: key.liveArguments.map { ($0.key, $0.value.source.sizeVariants(at: date, in: environment)) })
        let count = ladders.values.map(\.count).max() ?? 1
        return (0..<count).map { rung in
            words { argument in
                if let ladder = ladders[argument], !ladder.isEmpty { return ladder[min(rung, ladder.count - 1)] }
                return key.arguments.indices.contains(argument) ? key.arguments[argument] : nil
            }
        }
    }

    func nextChange(after date: Date, in environment: LiveTextEnvironment) -> Date? {
        pieces.compactMap { piece -> Date? in
            guard case .argument(let placeholder) = piece, let live = key.liveArguments[placeholder.argument]
            else { return nil }
            return live.source.nextChange(after: date, in: environment)
        }.min()
    }

    /// The pieces joined, each placeholder filled with `value(argument)` — or
    /// with nothing, for an argument the key does not have, as the plain
    /// substitution does.
    private func words(_ value: (Int) -> String?) -> String {
        var result = ""
        for piece in pieces {
            switch piece {
            case .text(let text): result += text
            case .argument(let placeholder):
                if let filled = value(placeholder.argument) { result += placeholder.filled(with: filled) }
            }
        }
        return result
    }
}
