//  🖥️ TUI — A Terminal UI framework for Swift
//  StyleCascade.swift
//
//  Created by LAYERED.work
//  License: MIT

// MARK: - Style cascade

/// The ordered set of scoped style entries an ancestor chain has contributed,
/// carried down the view tree in the environment (`EnvironmentValues.styleCascade`).
///
/// Entries are stored **outermost-first**: each container-level style modifier
/// appends as the environment propagates down, so the last entries are the
/// closest to the view. Resolution merges every entry whose scope matches the
/// view, applying each `merged(over:)` the accumulator — so, **per property, the
/// closest (innermost) matching entry wins**. This is SwiftUI's "nearest modifier
/// wins" rule, generalised with scopes.
///
/// Within a single application point — a `Theme` bundle or one multi-scope
/// `.style` call — entries are appended in order of how specific their scope is
/// (broad first, specific last) so the more specific wins there, while any deeper
/// subtree entry still wins by proximity.
public struct StyleCascade: Sendable, Hashable {

    /// One scoped contribution.
    public struct Entry: Sendable, Hashable {
        /// The role or view scope this entry applies to.
        public let scope: StyleScope
        /// The partial attributes contributed for ``scope``.
        public let attributes: StyleAttributes

        /// Creates a scoped style entry.
        public init(scope: StyleScope, attributes: StyleAttributes) {
            self.scope = scope
            self.attributes = attributes
        }
    }

    private var entries: [Entry]

    /// An empty cascade (the environment default).
    public init() {
        self.entries = []
    }

    /// Whether no entries have been contributed.
    public var isEmpty: Bool { entries.isEmpty }

    /// Whether any entry, in any scope, says whether text is underlined or
    /// struck through: when it is false, no text below can be decorated by the
    /// cascade, so a view that only undoes decorations has nothing to undo.
    var statesLineDecoration: Bool {
        entries.contains { $0.attributes.underline != nil || $0.attributes.strikethrough != nil }
    }

    /// Returns a copy with `(scope, attributes)` appended as the new innermost
    /// (closest) entry. No-op for empty attributes.
    public func appending(_ scope: StyleScope, _ attributes: StyleAttributes) -> Self {
        guard !attributes.isEmpty else { return self }
        var copy = self
        copy.entries.append(Entry(scope: scope, attributes: attributes))
        return copy
    }

    /// Returns a copy with each of `added`'s entries appended in order, as that
    /// many ``appending(_:_:)`` calls would — those with empty attributes
    /// skipped — in one copy of the entries rather than one a call, and none
    /// where nothing is added, so the storage stays this cascade's.
    package func appending(contentsOf added: [Entry]) -> Self {
        guard added.contains(where: { !$0.attributes.isEmpty }) else { return self }
        var copy = self
        copy.entries.reserveCapacity(entries.count + added.count)
        for entry in added where !entry.attributes.isEmpty { copy.entries.append(entry) }
        return copy
    }

    /// The effective attributes for a view matching any of `scopes`, resolved
    /// per property with the closest matching entry winning.
    public func resolve(for scopes: Set<StyleScope>) -> StyleAttributes {
        var result = StyleAttributes()
        for entry in entries where scopes.contains(entry.scope) {
            // entries are outermost-first, so a later (inner) entry merged over
            // the accumulator overrides — innermost wins, per property.
            result = entry.attributes.merged(over: result)
        }
        return result
    }
}
