//  🖥️ TUI — A Terminal UI framework for Swift
//  AttributeScopes+SwiftUI.swift
//
//  SwiftUI's attribute scope: the attributes an `AttributedString` can carry
//  for a `Text` to draw, under SwiftUI's names, so that
//  `string.foregroundColor = .red` compiles and means what it means there.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

extension AttributeScopes {
    /// The attribute scope SwiftUI defines — mirrors SwiftUI's
    /// `AttributeScopes.swiftUI`.
    public var swiftUI: SwiftUIAttributes.Type { SwiftUIAttributes.self }

    // Owner's rulings A-ATTRED-3 (2026-11-17, paragraph alignment), attralign
    // (2026-11-19, TUI's own `paragraphAlignment`) and A-ATTRED-13
    // (2026-11-19, line height).
    /// The attributes a ``Text`` draws from an `AttributedString` — mirrors
    /// SwiftUI's `AttributeScopes.SwiftUIAttributes`.
    ///
    /// ```swift
    /// var status = AttributedString("FAILED")
    /// status.foregroundColor = .red
    /// status.font = .headline
    /// Text("Build \(Text(status))")
    /// ```
    ///
    /// Each of these has a cell to go in: a foreground and a background colour,
    /// a semantic font (which a terminal draws as an intensity — see ``Font``),
    /// and a single underline or strikethrough. A paragraph's `alignment`
    /// places its lines across the width, as SwiftUI's does; on Apple platforms
    /// it is Core Text's, macOS 26 only, and TUI's own ``paragraphAlignment``
    /// does the same on every macOS. A paragraph's `lineHeight` draws blank
    /// rows after its lines, its factor rounded to whole rows; it too is Core
    /// Text's on Apple platforms, macOS 26 only. Foundation's own attributes come along through
    /// ``foundation``, and a `Text` draws the `link` among them.
    ///
    /// SwiftUI's sub-cell typography is not here — `kern`, `tracking`,
    /// `baselineOffset` and the `adaptiveImageGlyph` — so setting one fails to
    /// compile instead of being dropped on the way to the screen. Nor is
    /// `accessibility`: the Accessibility framework's scope does not exist on
    /// Linux or Windows.
    ///
    /// > Important: On macOS, SwiftUI's scope of the same name is visible to
    /// > an app too, because TUI imports AppKit and AppKit loads SwiftUICore.
    /// > Setting an attribute picks this scope (`AttributeDynamicLookup`'s
    /// > subscripts here are more specific than SwiftUI's), but spelling the
    /// > scope's NAME in a type position — `let k: AttributeScopes.SwiftUIAttributes.FontAttribute.Type`
    /// > — is ambiguous there, and an attribute only SwiftUI has, such as
    /// > `kern`, compiles and then fails to link. Linux and Windows have neither problem.
    public struct SwiftUIAttributes: AttributeScope {
        /// The font a run asks for.
        public let font: FontAttribute

        /// The colour a run's characters are drawn in.
        public let foregroundColor: ForegroundColorAttribute

        /// The colour that fills the cells behind a run.
        public let backgroundColor: BackgroundColorAttribute

        /// The line struck through a run, if any.
        public let strikethroughStyle: StrikethroughStyleAttribute

        /// The line drawn under a run, if any.
        public let underlineStyle: UnderlineStyleAttribute

        #if !canImport(CoreText)
            /// A property for accessing a paragraph's alignment
            /// (``AttributedString/TextAlignment``) — mirrors SwiftUI's.
            ///
            /// Here TUI declares Core Text's types itself, so it needs no
            /// macOS 26; on Apple's platforms it is Core Text's, and macOS 26
            /// only (`AttributeScopes+CoreText.swift`).
            public let alignment: AttributeScopes.CoreTextAttributes.TextAlignmentAttribute

            /// A property for accessing a paragraph's line height
            /// (``AttributedString/LineHeight``) — mirrors SwiftUI's.
            ///
            /// Here TUI declares Core Text's types itself, so it needs no
            /// macOS 26; on Apple's platforms it is Core Text's, and macOS 26
            /// only (`AttributeScopes+LineHeight.swift`).
            public let lineHeight: AttributeScopes.CoreTextAttributes.LineHeightAttribute
        #endif

        /// A property for accessing a paragraph's alignment as TUI's
        /// ``TextAlignment``, on every platform and macOS — TUI's own
        /// (``ParagraphAlignmentAttribute``).
        public let paragraphAlignment: ParagraphAlignmentAttribute

        /// Foundation's own attributes, reached through this scope. Of
        /// those, a ``Text`` draws `link` (and, where
        /// Foundation has it, `inlinePresentationIntent`); see
        /// ``Text/init(_:)-(AttributedString)``.
        public let foundation: FoundationAttributes

        public typealias DecodingConfiguration = AttributeScopeCodableConfiguration
        public typealias EncodingConfiguration = AttributeScopeCodableConfiguration
    }
}

extension AttributeScopes.SwiftUIAttributes {
    /// The semantic font of a run of text.
    @frozen public enum FontAttribute: AttributedStringKey {
        public typealias Value = Font
        /// The serialisation name for this attribute key.
        public static let name = "SwiftUI.Font"
    }

    /// The colour of a run of text.
    @frozen public enum ForegroundColorAttribute: AttributedStringKey {
        public typealias Value = Color
        /// The serialisation name for this attribute key.
        public static let name = "SwiftUI.ForegroundColor"
    }

    /// The colour behind a run of text.
    @frozen public enum BackgroundColorAttribute: AttributedStringKey {
        public typealias Value = Color
        /// The serialisation name for this attribute key.
        public static let name = "SwiftUI.BackgroundColor"
    }

    /// The line through a run of text.
    @frozen public enum StrikethroughStyleAttribute: AttributedStringKey {
        public typealias Value = Text.LineStyle
        /// The serialisation name for this attribute key.
        public static let name = "SwiftUI.StrikethroughStyle"
    }

    /// The line under a run of text.
    @frozen public enum UnderlineStyleAttribute: AttributedStringKey {
        public typealias Value = Text.LineStyle
        /// The serialisation name for this attribute key.
        public static let name = "SwiftUI.UnderlineStyle"
    }
}

// One subscript per attribute rather than SwiftUI's single generic one, and
// that is load-bearing on macOS: SwiftUICore declares the generic one over ITS
// scope and it is visible to an app there (see the note on the scope). Two
// generic subscripts tie, and `string.foregroundColor = .red` would be
// ambiguous; a concrete one is more specific than a generic one, so these win
// — measured against a module that imports AppKit, as TUI does. AppKit's own
// subscript is `@_disfavoredOverload`, which is how SwiftUI's beats it.
extension AttributeDynamicLookup {
    /// The ``AttributeScopes/SwiftUIAttributes/font`` attribute, as
    /// `string.font`.
    public subscript(
        dynamicMember keyPath: KeyPath<AttributeScopes.SwiftUIAttributes, AttributeScopes.SwiftUIAttributes.FontAttribute>
    ) -> AttributeScopes.SwiftUIAttributes.FontAttribute {
        self[AttributeScopes.SwiftUIAttributes.FontAttribute.self]
    }

    /// The ``AttributeScopes/SwiftUIAttributes/foregroundColor`` attribute, as
    /// `string.foregroundColor`.
    public subscript(
        dynamicMember keyPath: KeyPath<
            AttributeScopes.SwiftUIAttributes, AttributeScopes.SwiftUIAttributes.ForegroundColorAttribute
        >
    ) -> AttributeScopes.SwiftUIAttributes.ForegroundColorAttribute {
        self[AttributeScopes.SwiftUIAttributes.ForegroundColorAttribute.self]
    }

    /// The ``AttributeScopes/SwiftUIAttributes/backgroundColor`` attribute, as
    /// `string.backgroundColor`.
    public subscript(
        dynamicMember keyPath: KeyPath<
            AttributeScopes.SwiftUIAttributes, AttributeScopes.SwiftUIAttributes.BackgroundColorAttribute
        >
    ) -> AttributeScopes.SwiftUIAttributes.BackgroundColorAttribute {
        self[AttributeScopes.SwiftUIAttributes.BackgroundColorAttribute.self]
    }

    /// The ``AttributeScopes/SwiftUIAttributes/strikethroughStyle`` attribute,
    /// as `string.strikethroughStyle`.
    public subscript(
        dynamicMember keyPath: KeyPath<
            AttributeScopes.SwiftUIAttributes, AttributeScopes.SwiftUIAttributes.StrikethroughStyleAttribute
        >
    ) -> AttributeScopes.SwiftUIAttributes.StrikethroughStyleAttribute {
        self[AttributeScopes.SwiftUIAttributes.StrikethroughStyleAttribute.self]
    }

    /// The ``AttributeScopes/SwiftUIAttributes/underlineStyle`` attribute, as
    /// `string.underlineStyle`.
    public subscript(
        dynamicMember keyPath: KeyPath<
            AttributeScopes.SwiftUIAttributes, AttributeScopes.SwiftUIAttributes.UnderlineStyleAttribute
        >
    ) -> AttributeScopes.SwiftUIAttributes.UnderlineStyleAttribute {
        self[AttributeScopes.SwiftUIAttributes.UnderlineStyleAttribute.self]
    }
}
