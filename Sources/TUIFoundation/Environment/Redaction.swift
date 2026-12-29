//  🖥️ TUI — A Terminal UI framework for Swift
//  Redaction.swift
//
//  Hiding content while keeping its shape — placeholder skeletons, private
//  values, stale data.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

// MARK: - Reasons

/// The reasons a view's content might be hidden, mirroring SwiftUI's
/// `RedactionReasons`.
///
/// An option set, so reasons combine: a view can be both a placeholder and
/// privacy-sensitive.
public struct RedactionReasons: OptionSet, Sendable, Equatable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    /// The content is not available yet — draw its skeleton.
    ///
    /// Text is replaced with a shade glyph per cell, keeping the spaces, so the
    /// result has the length and word rhythm of the real thing.
    public static let placeholder = Self(rawValue: 1 << 0)

    /// The content is stale: shown, but marked as no longer trustworthy.
    ///
    /// Rendered dim rather than replaced — an out-of-date figure is still worth
    /// reading, which is the whole point of the distinction.
    public static let invalidated = Self(rawValue: 1 << 1)

    /// The content is private and should not be shown.
    ///
    /// As in SwiftUI, this redacts only the views marked
    /// ``View/privacySensitive(_:)`` — "Account #" stays readable and the number
    /// beside it does not. A terminal has no blur, so their text is drawn in a
    /// ``SecureField``'s bullets: every character, spaces included, becomes
    /// bullets, one for each cell it takes. The text keeps its width, so
    /// nothing around it moves, but not where its words break.
    public static let privacy = Self(rawValue: 1 << 2)
}

extension RedactionReasons {
    /// The glyph a placeholder's cell is filled with.
    ///
    /// A light shade rather than a full block: it reads as "something belongs
    /// here" instead of as a solid bar of foreground colour, and it stays
    /// legible on both light and dark palettes.
    static let glyph: Character = "░"

    // Owner, 2026-10-28: could not tell loading from hiding side by side; recorded in
    // Documentation/SwiftUI parity/Deliberate deviations from SwiftUI.md.
    /// The glyph private data's cell is filled with: a secure field's mask
    /// (`TerminalSymbols.maskBullet`), so text hidden for privacy reads as a
    /// secret, not as text still to come. SwiftUI draws both reasons alike;
    /// side by side here, loading and hiding could not be told apart.
    static let privacyGlyph: Character = TerminalSymbols.maskBullet

    /// The glyph these reasons fill a cell with: a placeholder's where content
    /// is still to come, which wins over privacy — there is nothing yet to
    /// hide — and otherwise privacy's.
    package var glyph: Character {
        contains(.placeholder) ? Self.glyph : Self.privacyGlyph
    }

    /// Whether these reasons replace the text rather than merely restyle it.
    package var replacesContent: Bool {
        contains(.placeholder) || contains(.privacy)
    }

    /// `text` as it should be DRAWN under these reasons.
    ///
    /// Cell-preserving, not character-preserving: a double-width character
    /// becomes *two* glyphs, so a redacted CJK or emoji string occupies exactly
    /// the columns the real one did. Counting characters here would silently
    /// halve the width of any non-Latin text — the cells-not-characters trap.
    ///
    /// A placeholder keeps its spaces and newlines, so wrapping still breaks
    /// in the same places and the skeleton keeps the shape of the sentence it
    /// stands in for. Privacy keeps only the newlines: every other character,
    /// spaces included, becomes a bullet for each cell it takes, so where the
    /// words break does not show, and the text is exactly as wide as before.
    /// A character that takes no cell, such as a zero-width space, becomes
    /// none.
    package func redacting(_ text: String) -> String {
        guard replacesContent, !text.isEmpty else { return text }
        let glyph = self.glyph
        let preservesSkeleton = contains(.placeholder)
        var redacted = ""
        redacted.reserveCapacity(text.count)
        for character in text {
            if preservesSkeleton {
                if character.isWhitespace {
                    redacted.append(character)
                } else {
                    redacted.append(
                        String(repeating: glyph, count: max(1, character.terminalWidth)))
                }
            } else if character.isNewline {
                redacted.append(character)
            } else {
                // Its cells, not one: counting characters made a CJK or emoji
                // string half as wide, and so moved what came after it.
                redacted.append(String(repeating: glyph, count: character.terminalWidth))
            }
        }
        return redacted
    }
}

// MARK: - Environment

extension EnvironmentValues {
    private struct RedactionReasonsKey: EnvironmentKey {
        static let defaultValue = RedactionReasons()
    }

    /// Why the content in this environment is hidden, if it is.
    ///
    /// Read this to redact something the framework cannot redact for you — a
    /// procedurally-drawn control, say:
    ///
    /// ```swift
    /// @Environment(\.redactionReasons) private var reasons
    /// // ...
    /// if reasons.contains(.placeholder) { … }
    /// ```
    public var redactionReasons: RedactionReasons {
        get { self[RedactionReasonsKey.self] }
        set { self[RedactionReasonsKey.self] = newValue }
    }

    private struct PrivacySensitiveKey: EnvironmentKey {
        static let defaultValue = false
    }

    /// Whether this subtree is marked ``View/privacySensitive(_:)``.
    var isPrivacySensitive: Bool {
        get { self[PrivacySensitiveKey.self] }
        set { self[PrivacySensitiveKey.self] = newValue }
    }

    /// The reasons that actually apply here: ``RedactionReasons/privacy`` only
    /// inside a privacy-sensitive subtree.
    package var effectiveRedactionReasons: RedactionReasons {
        var reasons = redactionReasons
        if !isPrivacySensitive { reasons.remove(.privacy) }
        return reasons
    }
}

// MARK: - Modifiers

extension View {
    /// Hides this view's content for the given reason.
    ///
    /// The standard use is a loading state that keeps its layout, so nothing
    /// jumps when the real content arrives:
    ///
    /// ```swift
    /// ArticleRow(article: article ?? .placeholder)
    ///     .redacted(reason: article == nil ? .placeholder : [])
    /// ```
    ///
    /// Redaction cascades: every ``Text`` beneath this point is drawn as a
    /// skeleton. Chrome — borders, scrollbars, a control's own glyphs — is not
    /// redacted, matching SwiftUI, where redaction hides content rather than
    /// structure.
    ///
    /// - Parameter reason: The reasons to add to those already in force.
    /// - Returns: A view whose content is redacted.
    nonisolated public func redacted(reason: RedactionReasons) -> some View {
        RedactionScope(added: reason, content: self)
    }

    /// Removes any redaction applied above this view.
    ///
    /// For the one element that must stay readable inside a redacted subtree —
    /// a heading, a control the user can still press.
    ///
    /// - Returns: A view whose content is not redacted.
    nonisolated public func unredacted() -> some View {
        environment(\.redactionReasons, [])
    }
}

/// Adds reasons to whatever is already in force, rather than replacing them.
///
/// `redacted(reason:)` *adds*, so it has to read the inherited value before it
/// can write one — and `environment(_:_:)` only writes. Reading it here, in a
/// view's own body, and then deferring to the ordinary
/// `EnvironmentModifier` keeps the render cache's environment-change tracking
/// intact; writing `environment.setting(_:to:)` by hand would skip
/// `noteAppliedEnvironment`, and a memoised subtree would never learn the
/// redaction had changed.
private struct RedactionScope<Content: View> {
    @Environment(\.redactionReasons) private var inherited
    let added: RedactionReasons
    let content: Content

    @MainActor @ViewBuilder var body: some View {
        content.environment(\.redactionReasons, inherited.union(added))
    }
}
extension RedactionScope: View {}

// MARK: - Seeing Through the Wrapper

/// - Note: An environment value reaches a subtree whether it was set one level
///   up or two, so publishing it around each member is the same thing as
///   publishing it once around the pair. What changes is only that the members
///   stay the enclosing container's own children.
@MainActor extension RedactionScope: ContentRewrapping {
    var wrappedContent: Content { content }

    /// Its content's context: the reasons in force, these added, as its body
    /// publishes them (``SingleContentWrapper/wrappedContentContext(_:)``).
    func wrappedContentContext(_ context: RenderContext) -> RenderContext? {
        let reasons = context.environment.redactionReasons.union(added)
        return context.withDerivedEnvironment(context.environment.setting(\.redactionReasons, to: reasons))
    }

    func rewrapping<V: View>(_ view: V) -> any View {
        RedactionScope<V>(added: added, content: view)
    }
}

/// Body deliberately empty: `ChildViewProvider` has the whole implementation
/// for a ``SingleContentWrapper``.
@MainActor extension RedactionScope: ChildViewProvider where Content: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``SingleContentWrapper``.
@MainActor extension RedactionScope: GridRowProviding where Content: GridRowProviding {}

extension View {
    /// Flags this view's content as private to the user, such as an account
    /// number or a balance.
    ///
    /// A ``View/redacted(reason:)`` with ``RedactionReasons/privacy`` hides the
    /// text of views marked this way, and only theirs:
    ///
    /// ```swift
    /// VStack {
    ///     Text("Account #")
    ///     Text(accountNumber)
    ///         .privacySensitive()   // hide only the account number
    /// }
    /// .redacted(reason: .privacy)
    /// ```
    ///
    /// - Parameter sensitive: Whether the view's content is private; `false`
    ///   un-marks a subtree inside a marked one.
    /// - Returns: A view marked as privacy-sensitive, or not.
    nonisolated public func privacySensitive(_ sensitive: Bool = true) -> some View {
        environment(\.isPrivacySensitive, sensitive)
    }
}

// MARK: - Environment without reflection

@MainActor extension RedactionScope: ResolvesOwnEnvironment {
    package func resolveOwnEnvironment(_ environment: EnvironmentValues) {
        _inherited.resolveEnvironment(environment)
    }
}
