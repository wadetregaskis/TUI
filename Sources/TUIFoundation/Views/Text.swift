//  🖥️ TUI — A Terminal UI framework for Swift
//  Text.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation

/// A view that displays text in the terminal.
///
/// `Text` is one of the most fundamental views in TUI. It displays
/// a string in the terminal and supports various formatting options.
///
/// # Example
///
/// ```swift
/// Text("Hello, World!")
///
/// Text("Bold")
///     .bold()
///
/// Text("Colored")
///     .foregroundStyle(.red)
/// ```
nonisolated public struct Text: View, Equatable, Sendable {
    /// A capitalisation transform — mirrors SwiftUI's `Text.Case`.
    ///
    /// The same type as the top-level ``TextCase``, under SwiftUI's spelling,
    /// so `.textCase(Text.Case.uppercase)` compiles as written. Same shape and
    /// same reason as ``Font/Weight``.
    public typealias Case = TextCase

    /// Where text is elided when it does not fit — mirrors SwiftUI's
    /// `Text.TruncationMode`.
    ///
    /// The same type as the top-level ``TruncationMode``, under SwiftUI's
    /// spelling.
    public typealias TruncationMode = TUIFoundation.TruncationMode

    /// A scale to apply to text — mirrors SwiftUI's `Text.Scale`.
    ///
    /// SwiftUI draws `.secondary` text about a tenth smaller. A terminal has one
    /// glyph size, so here the scale is the step ``Font`` already takes for
    /// "smaller": one intensity tier down — bold text becomes plain, and plain
    /// text faint. Faint text stays faint.
    public struct Scale: Sendable, Hashable {
        /// Whether this is the secondary scale.
        let isSecondary: Bool

        /// The default text scale.
        public static let `default` = Self(isSecondary: false)

        /// A scale for text secondary to the text around it: one intensity
        /// tier down.
        public static let secondary = Self(isSecondary: true)
    }

    // Declared so there is no padding between them for the per-pass memos'
    // value hash to skip (see the note on `TextStyle`'s properties): the two
    // 8-byte-aligned fields first, then `style`, whose 32 bytes end on a byte
    // boundary. Style between them left 7 undefined bytes before `runs`.

    /// The text to display.
    package let content: String

    /// The runs this text is made of, or `nil` when it is a single fragment.
    ///
    /// `nil` is not an empty list: it is the overwhelmingly common case, and it
    /// takes the original render path untouched — no re-attribution, no extra
    /// allocation, byte-identical output. See `Text.Run`.
    package var runs: [Run]?

    /// Where this text's words came from, when it was made from a key: so a
    /// subtree whose `\.locale` names another language reads them again in
    /// that one when it draws (``LocalizedTextSource``). `nil` for every other
    /// text. A word, so the layout gains no padding; one object per key and
    /// language wherever two texts can be equal, so equal texts hold the same
    /// one (``LocalizedTextSource/source(_:tableName:bundle:language:locale:words:)``).
    package var localization: LocalizedTextSource?

    /// The style of the text (colour, formatting, etc.).
    ///
    /// For a text of several runs this is the *base* beneath every run's own
    /// attributes — see `Text.Run`.
    package var style: TextStyle

    /// Whether this text draws nothing but its characters: no style or styled
    /// runs of its own. On a table column of several lines such a text is laid
    /// out as the string it holds, as `Text` lays itself out.
    ///
    /// Here, beside the two fields it reads, rather than with the table that
    /// asks (module split): compiled in this module, the comparison calls
    /// `TextStyle`'s synthesised `==` directly. Compiled in TUILists, it
    /// went through `Equatable`'s witness table and dispatch thunk on every
    /// cell, as a `package` type's conformance has no witness table another
    /// module can see into. Not `@inlinable`, for the same reason.
    @MainActor package var isUnstyled: Bool {
        runs == nil && style == TextStyle()
    }

    /// Creates a text view displaying a localised string.
    ///
    /// A string **literal** binds here, so it is treated as a lookup key and
    /// resolved through ``LocalizationService`` — falling back to English and
    /// then to the literal itself, which is why adopting this changes nothing
    /// for an app that registers no translations. A `String` you computed
    /// binds to ``init(_:)-(S)`` instead and is displayed as-is. That split is
    /// SwiftUI's, and it is plain overload resolution: Swift prefers the
    /// concrete ``LocalizedStringKey`` over the generic one for a literal.
    ///
    /// ```swift
    /// Text("button.save")           // looked up
    /// Text("Rows: \(count)")        // key "Rows: %@", then substituted
    /// Text(verbatim: "button.save") // opted out — shown as written
    /// ```
    ///
    /// A key that interpolates the clock — `"Ends \(date, style: .relative)"`
    /// — makes a live text, read again at each frame it is drawn; see
    /// ``init(_:style:)``.
    ///
    /// ## Markdown
    ///
    /// The text the key resolves to is read as inline Markdown, as SwiftUI
    /// reads it:
    ///
    /// ```swift
    /// Text("**Thank You!** Please visit our [website](https://example.com).")
    /// Text("Saved **\(count)** files")   // the count is bold
    /// ```
    ///
    /// `**strong**` and `__strong__` draw bold, `*emphasis*` and `_emphasis_`
    /// italic, `~~strikethrough~~` struck through, and a code span (between
    /// backticks) as it is, every cell being monospaced already. A `[link](destination)` — and a
    /// bare `https://…`, `www.…` or email address — draws as a link (see
    /// ``init(_:)-(AttributedString)``). Everything else is text: headings,
    /// lists and quotes are not inline syntax, whitespace is kept as written,
    /// and a delimiter with nothing to pair with stays on the screen. An
    /// interpolated value is never parsed — it takes the style of where it
    /// stands — and neither is a `String` you pass, nor ``init(verbatim:)``.
    /// The rules are Foundation's, measured: see `InlineMarkdown`.
    ///
    /// What the other modifiers do is there too, through Apple's
    /// `^[text](key: value, …)` — TUI's own keys, which SwiftUI's `Text` does
    /// not read: `foregroundColor`, `backgroundColor`, `underlineStyle`,
    /// `underlineColor`, `strikethroughStyle`, `strikethroughColor`, `font`,
    /// `fontWeight`, `dim`, `blink`, `inverse` and `textScale`, each applying
    /// its value as the modifier it names does. *Appearance and Colours* lists
    /// the values.
    ///
    /// ```swift
    /// Text("Disk is ^[90% full](foregroundColor: warning, fontWeight: bold)")
    /// ```
    ///
    /// ## String tables
    ///
    /// The key is looked up in the string table `tableName` of `bundle` — the
    /// app's `Localizable.strings` in the main bundle unless they say
    /// otherwise, as SwiftUI reads them — beside the dictionaries
    /// ``LocalizationService`` holds: any strings the app registered, and
    /// TUI's own. In the app's language first, then in English, and in
    /// each the app's strings before TUI's: a table named here, then the
    /// registered strings, then `Localizable`'s `.lproj` for that language,
    /// then TUI's own strings. So a key the app registered in English and
    /// ships in `de.lproj/Localizable.strings` reads in German when the app
    /// is. Naming the default (`tableName: "Localizable"`, `bundle: .main`)
    /// reads exactly as leaving it off.
    ///
    /// ```swift
    /// Text("greeting", tableName: "Onboarding", bundle: .module)
    /// ```
    ///
    /// `.strings` tables only: a String Catalog (`.xcstrings`) is compiled
    /// into them by Xcode alone, so a SwiftPM app ships `.strings` files or
    /// registers a dictionary.
    ///
    /// - Parameters:
    ///   - key: The key to look up in `tableName`.
    ///   - tableName: Which `.strings` table to look in, or `nil` for
    ///     `Localizable.strings`.
    ///   - bundle: Where the table lives, or `nil` for the main bundle.
    ///   - comment: Contextual information about this key-value pair, for a
    ///     translator; not read.
    public init(
        _ key: LocalizedStringKey, tableName: String? = nil, bundle: Bundle? = nil, comment: StaticString? = nil
    ) {
        self.init(key, tableName: tableName, bundle: bundle, language: nil)
    }

    /// Creates a text view with the specified string, displayed as-is.
    ///
    /// This is the overload a non-literal `String` binds to, so text you
    /// computed — a name, a file path, a value already localised — is never
    /// used as a lookup key.
    ///
    /// - Parameter content: The text to display.
    ///
    /// - Note: `@_disfavoredOverload` is what makes a *literal* choose
    ///   ``init(_:tableName:bundle:comment:)`` instead of this one. Without it Swift
    ///   picks `String` — the default type for a string literal — and no literal
    ///   would ever be looked up. SwiftUI marks its own `StringProtocol`
    ///   initialiser the same way, for the same reason.
    @_disfavoredOverload
    @inlinable
    public init<S: StringProtocol>(_ content: S) {
        // `@inlinable` (module split step A3), as a shim onto the concrete
        // `init(verbatim:)`: a caller in another module then makes the `String`
        // itself and calls that, instead of calling this generic initializer
        // unspecialised (measured by the module split plan's step 0b, probes
        // t13b/c and t13f/g). A `//` comment, not `///`: this initializer is
        // public, and a doc comment would put the note in its DocC page.
        self.init(verbatim: String(content))
    }

    /// Creates a text view with a verbatim string.
    ///
    /// - Parameter verbatim: The text to display verbatim.
    public init(verbatim: String) {
        self.content = verbatim
        self.style = TextStyle()
        self.runs = nil
        self.localization = nil
    }

    /// Creates a text view that displays a value formatted with the given
    /// format style.
    ///
    /// ```swift
    /// Text(0.5, format: .percent)     // "50%"
    /// Text(1234, format: .number)     // "1,234"
    /// Text(price, format: .currency(code: "USD"))
    /// ```
    ///
    /// - Parameters:
    ///   - input: The underlying value to format.
    ///   - format: A format style that converts `input` into a `String`.
    ///
    /// - Note: SwiftUI re-resolves the format against the environment's
    ///   `\.locale` when the view renders. TUI formats eagerly here using the
    ///   format style's own locale (`.current` unless the style pins one), so
    ///   pin a locale on the style if you need deterministic output.
    public init<F: FormatStyle>(_ input: F.FormatInput, format: F)
    where F.FormatInput: Equatable, F.FormatOutput == String {
        self.init(format.format(input))
    }

    @MainActor public var body: Never {
        fatalError("Text is a primitive view and renders directly")
    }
}

// MARK: - Text Modifiers

extension Text {
    // `foregroundStyle(_:)` is in `Text+ForegroundStyle.swift`.

    // Each of these takes SwiftUI's `isActive`, and `false` is a STATEMENT
    // rather than a shrug: it beats a `.bold()` cascaded from an ancestor,
    // because the nearest answer wins. That is what ``TextStyle``'s tri-state
    // flags exist for — before them a `false` here was indistinguishable from
    // silence and the cascade won by default.
    //
    // `bold()` / `italic()` keep their no-argument spellings because SwiftUI
    // declares both, not merely a defaulted parameter.
    //
    // Of two of one kind on one text, the FIRST written wins, as in SwiftUI
    // (measured): `Text("x").bold(false).bold(true)` is not bold, and
    // `.font(.title).font(.caption)` is a title. A later one fills in only what
    // no earlier one said. Where a bold and a weight meet, see
    // `Text+StatementOrder.swift`.

    /// Makes the text bold.
    ///
    /// - Returns: A new text with bold formatting.
    public func bold() -> Text {
        bold(true)
    }

    // Measured: Tools/SwiftUIProbes/Text foregroundStyle levels (TXTFG)/nested.out and variants.out.
    /// Applies or removes bold — mirrors SwiftUI's `bold(_:)`.
    ///
    /// A bold applies to the weight in force, as SwiftUI's does, and leaves a
    /// light or a medium one as it is: under a view's `.fontWeight(.ultraLight)`,
    /// `.thin` or `.light`, `Text("x").bold()` is drawn faint, not bold and
    /// faint, and under `.medium` normal, as medium is drawn (measured, macOS
    /// 15.8.3). A view's `.bold()` farther out than that weight
    /// makes it bold after all, as SwiftUI's does.
    ///
    /// - Parameter isActive: Whether the text is bold. `false` states that it
    ///   is not, overriding a ``View/bold(_:)`` cascaded from an ancestor.
    /// - Returns: A new text with the bold setting applied.
    public func bold(_ isActive: Bool) -> Text {
        var copy = self
        copy.style.stateBold(isActive)
        return copy
    }

    /// Makes the text italic.
    ///
    /// - Returns: A new text with italic formatting.
    public func italic() -> Text {
        italic(true)
    }

    /// Applies or removes italics — mirrors SwiftUI's `italic(_:)`.
    ///
    /// - Parameter isActive: Whether the text is italic. `false` overrides an
    ///   ancestor's ``View/italic(_:)``.
    /// - Returns: A new text with the italic setting applied.
    public func italic(_ isActive: Bool) -> Text {
        guard style.isItalic == nil else { return self }
        var copy = self
        copy.style.isItalic = isActive
        return copy
    }

    /// Applies or removes a solid underline — mirrors SwiftUI's
    /// `underline(_:color:)`.
    ///
    /// - Parameters:
    ///   - isActive: Whether the text is underlined. `false` overrides an
    ///     ancestor's ``View/underline(_:pattern:color:)``.
    ///   - color: The line's colour, or `nil` for the text's own. Drawn where
    ///     the terminal colours underlines (see ``LineStyle``).
    /// - Returns: A new text with the underline setting applied.
    public func underline(_ isActive: Bool = true, color: Color? = nil) -> Text {
        underline(isActive, pattern: .solid, color: color)
    }

    /// Applies or removes an underline in a pattern — mirrors SwiftUI's
    /// `underline(_:pattern:color:)`.
    ///
    /// The line is drawn as the terminal can: a pattern it lacks is a single
    /// line, a colour it lacks the text's own (see ``LineStyle``).
    ///
    /// - Parameters:
    ///   - isActive: Whether the text is underlined.
    ///   - pattern: The line's pattern.
    ///   - color: The line's colour, or `nil` for the text's own.
    /// - Returns: A new text with the underline setting applied.
    public func underline(_ isActive: Bool = true, pattern: LineStyle.Pattern, color: Color? = nil) -> Text {
        // The line, its pattern and its colour are one statement.
        guard style.underline == nil else { return self }
        var copy = self
        copy.style.underline = .some(isActive ? LineStyle(pattern: pattern, color: color) : nil)
        return copy
    }

    /// Applies or removes a strikethrough — mirrors SwiftUI's
    /// `strikethrough(_:color:)`.
    ///
    /// A change under an animation draws the line along the text, left to
    /// right, and takes it back right to left, where SwiftUI cross-fades: a
    /// terminal has no half-struck cell to fade through.
    ///
    /// - Parameters:
    ///   - isActive: Whether the text is struck through. `false` overrides an
    ///     ancestor's ``View/strikethrough(_:pattern:color:)``.
    ///   - color: The line's colour, or `nil` for the text's own. Only iTerm2
    ///     colours a strikethrough (see ``LineStyle``).
    /// - Returns: A new text with the strikethrough setting applied.
    public func strikethrough(_ isActive: Bool = true, color: Color? = nil) -> Text {
        strikethrough(isActive, pattern: .solid, color: color)
    }

    /// Applies or removes a strikethrough in a pattern — mirrors SwiftUI's
    /// `strikethrough(_:pattern:color:)`.
    ///
    /// A terminal's strikethrough is one solid line, whatever the pattern.
    ///
    /// - Parameters:
    ///   - isActive: Whether the text is struck through.
    ///   - pattern: The line's pattern.
    ///   - color: The line's colour, or `nil` for the text's own.
    /// - Returns: A new text with the strikethrough setting applied.
    public func strikethrough(_ isActive: Bool = true, pattern: LineStyle.Pattern, color: Color? = nil) -> Text {
        guard style.strikethrough == nil else { return self }
        var copy = self
        copy.style.strikethrough = .some(isActive ? LineStyle(pattern: pattern, color: color) : nil)
        return copy
    }

    /// Dims the text (reduced intensity).
    ///
    /// TUI-only — SwiftUI has no faint attribute — but it takes the
    /// parameter its four neighbours do, because being the one emphasis a
    /// `Text` could not turn off would read as an oversight rather than a
    /// decision. `.dim(false)` declines a dim arriving through the style
    /// cascade (`.style(.text) { $0.dim = true }`).
    ///
    /// - Important: It cannot decline ``View/dimmed()``. That modifier is a
    ///   buffer post-processor — it rewrites the rendered lines rather than
    ///   contributing to the cascade — so by the time it acts, this `Text` has
    ///   already had its say. The asymmetry is `dimmed()`'s, not this
    ///   parameter's.
    ///
    /// - Parameter isActive: Whether the text is dimmed.
    /// - Returns: A new text with the dim setting applied.
    public func dim(_ isActive: Bool = true) -> Text {
        var copy = self
        copy.style.stateDim(isActive)
        return copy
    }

    /// Applies a text scale to this text — mirrors SwiftUI's
    /// `textScale(_:isEnabled:)`.
    ///
    /// `.secondary` draws one intensity tier down (see ``Scale``); a scale on
    /// the text itself wins over one cascaded from ``View/textScale(_:isEnabled:)``.
    ///
    /// - Parameters:
    ///   - scale: The text scale to apply.
    ///   - isEnabled: Whether to apply it; `false` leaves the text as it was.
    /// - Returns: A new text with the scale applied.
    public func textScale(_ scale: Scale, isEnabled: Bool = true) -> Text {
        guard isEnabled, style.textScale == nil else { return self }
        var copy = self
        copy.style.textScale = scale
        return copy
    }

    /// Sets the semantic font for this text — mirrors SwiftUI's `font(_:)`.
    ///
    /// The `Text`-level spelling of ``View/font(_:)``, meaning the same thing: a
    /// terminal has one typeface at one size, so a font selects **intensity**
    /// rather than metrics (see ``Font``). What it adds is *survival through
    /// interpolation* — a fragment carries its font into the text it is
    /// interpolated into, so both halves of
    ///
    /// ```swift
    /// Text("\(Text(name)) \(Text("edited just now").font(.caption))")
    /// ```
    ///
    /// render as what they are. A container's `.font(_:)` cannot do that: it
    /// reaches the whole subtree, and the result is one view.
    ///
    /// - Parameter font: The font to use, or `nil` for the default appearance —
    ///   which, inside a `.font(...)` subtree, is how this one text opts out.
    /// - Returns: A new text with the font applied.
    public func font(_ font: Font?) -> Text {
        // `font(nil)` is a statement too: the outer optional is the "said".
        guard style.font == nil else { return self }
        var copy = self
        copy.style.font = .some(font)
        return copy
    }

    // Measured on macOS 15.8.3: Tools/SwiftUIProbes/Text foregroundStyle levels (TXTFG)/stacked.out.
    /// Sets this text's weight — mirrors SwiftUI's `fontWeight(_:)`.
    ///
    /// A terminal has three weights rather than nine, so they map the way
    /// ``FontWeight`` describes: heavier than regular renders bold, lighter
    /// renders faint, and `.regular` renders neither — *actively*, so it clears
    /// a bold arriving from anywhere else, a font's own tier included.
    ///
    /// Because a font contributes a baseline and this states an attribute, the
    /// two compose in either order: `.font(.caption).fontWeight(.bold)` and
    /// `.fontWeight(.bold).font(.caption)` are both a bold caption.
    ///
    /// The first weight written wins, as in SwiftUI. A ``bold(_:)`` written
    /// before it applies to it: `.bold().fontWeight(.light)` is light, and
    /// `.bold().fontWeight(.regular)` is bold.
    ///
    /// - Parameter weight: The weight to apply, or `nil` for the font's own:
    ///   what the text's font makes it, over any weight or bold stated around
    ///   it (for example, under `.fontWeight(.heavy)` or `.bold()`,
    ///   `Text("x").fontWeight(nil)` is regular, while `.font(.body.bold())`
    ///   keeps it bold).
    /// - Returns: A new text at the corresponding intensity.
    public func fontWeight(_ weight: FontWeight?) -> Text {
        var copy = self
        copy.style.stateWeight(weight)
        return copy
    }

    /// Sets the font design of this text — mirrors SwiftUI's `fontDesign(_:)`.
    ///
    /// Either design ``Font/Design`` offers is the terminal's face already; see
    /// ``View/fontDesign(_:)``.
    ///
    /// - Parameter design: The font design, or `nil` for the default.
    /// - Returns: This text, unchanged.
    public func fontDesign(_ design: Font.Design?) -> Text {
        self
    }

    /// Renders with a monospaced font — mirrors SwiftUI's `monospaced(_:)`.
    ///
    /// Already true of every glyph in a character grid; see
    /// `MediumGuaranteedModifiers.swift` for the guarantee and the tests that
    /// pin it. Returns the text unchanged.
    ///
    /// Safe to add alongside ``View/monospaced(_:)``: both spellings are the
    /// identity, so which one a call binds to cannot change what it does. (The
    /// emphasis toggles above needed more than that — see ``bold(_:)`` — but
    /// they have it now.)
    ///
    /// - Parameter isActive: Ignored — a terminal cannot render
    ///   proportionally, so `false` cannot mean what it means in SwiftUI.
    public func monospaced(_ isActive: Bool = true) -> Text {
        self
    }

    /// Renders digits at uniform width — mirrors SwiftUI's
    /// `monospacedDigit()`.
    ///
    /// Already true: every digit is one cell, which is why a percentage
    /// read-out has never jittered. Returns the text unchanged.
    public func monospacedDigit() -> Text {
        self
    }

    /// Makes the text blink (if supported by the terminal).
    ///
    /// - Returns: A new text with blink effect.
    public func blink() -> Text {
        var copy = self
        copy.style.isBlink = true
        return copy
    }

    /// Inverts foreground and background colours.
    ///
    /// - Returns: A new text with inverted colours.
    public func inverted() -> Text {
        var copy = self
        copy.style.isInverted = true
        return copy
    }

    /// Sets how the text is shortened when it cannot fit its available space.
    ///
    /// When the text needs more lines than its line limit or the rows it is
    /// given allow (a word longer than a line breaks across lines first, as in
    /// SwiftUI), the last line shown is truncated and the truncation point is
    /// marked with an ellipsis (`…`). The default is `.tail`, or
    /// whatever ``View/truncationMode(_:)`` cascaded from above — this one,
    /// being about this `Text` specifically, wins over that.
    ///
    /// Resting the pointer on a truncated text shows the whole of it as a
    /// tooltip, unless a ``View/help(_:)-(LocalizedStringKey)`` on it or round it
    /// says something else. `.tooltips(.never)` turns that off.
    ///
    /// ```swift
    /// Text("/very/long/path/to/file.txt")
    ///     .truncationMode(.head)   // "…/to/file.txt"
    /// ```
    ///
    /// - Parameter mode: Which part of the text to keep when truncating.
    /// - Returns: A new text with the truncation mode applied.
    public func truncationMode(_ mode: TruncationMode) -> Text {
        guard style.truncationMode == nil else { return self }
        var copy = self
        copy.style.truncationMode = mode
        return copy
    }

    // Not public. Could be public if an app needs truncation to stop at a word boundary.
    /// Sets whether truncation cuts only at word boundaries.
    ///
    /// By default an over-long line is cut at any character position
    /// (`"Hello Wor…"`). Enable this to pull the cut back to the nearest
    /// word boundary so a partial word is never left dangling
    /// (`"Hello…"`). A single word longer than the available width is
    /// still cut mid-word — there is no boundary to honour.
    ///
    /// ```swift
    /// Text("Hello World Foo")
    ///     .truncatesAtWordBoundary()
    /// ```
    ///
    /// - Parameter enabled: Whether to truncate only at word boundaries.
    /// - Returns: A new text with the word-boundary truncation setting.
    package func truncatesAtWordBoundary(_ enabled: Bool = true) -> Text {
        var copy = self
        copy.style.truncatesAtWordBoundary = enabled
        return copy
    }

    /// Sets the maximum number of lines the text may occupy.
    ///
    /// When the wrapped text would exceed the limit, the final visible line
    /// absorbs the remaining content and is truncated with an ellipsis.
    /// Passing `nil` removes the limit — including one that
    /// ``View/lineLimit(_:)-(Int?)`` cascaded from above, since a limit stated here
    /// always wins for this one view. Of two written on one text, the first
    /// wins, as the nearer of two `View` modifiers does in SwiftUI.
    ///
    /// ```swift
    /// Text(longParagraph)
    ///     .lineLimit(2)
    /// ```
    ///
    /// - Parameter limit: The maximum number of lines, or `nil` for no limit.
    /// - Returns: A new text with the line limit applied.
    public func lineLimit(_ limit: Int?) -> Text {
        guard style.lineLimit == nil else { return self }
        var copy = self
        copy.style.lineLimit = LineLimit(limit)
        return copy
    }
}

// MARK: - TextStyle

/// The concrete, fully-resolved set of attributes a run of text draws with —
/// what `ANSIRenderer` turns into escape sequences.
///
/// **Internal on purpose.** This is the framework's own end-of-pipeline value,
/// not a knob: every flag here is a plain `Bool`, so it can say "bold" but not
/// "explicitly NOT bold". The type an app styles with is ``StyleAttributes``,
/// the *partial overlay* the style cascade carries, whose tri-state `Bool?`
/// lets a subtree turn an attribute on and a descendant turn it back off. It
/// was `public` by drift — nothing public ever accepted or returned one, so a
/// caller could construct a `TextStyle` and then had nowhere to put it.
///
/// Do not widen this back to `public` to expose an attribute; add the attribute
/// to ``StyleAttributes`` and let it cascade.
package struct TextStyle: Sendable, Equatable {
    /// This style with both colours at full strength — what goes into the SGR
    /// bytes when a colour's alpha travels separately as an `OpacityRegion`.
    ///
    /// See `Color.opaqueSpelling`. The two halves are one claim, and the byte half
    /// is deliberately opaque so the compositor has a real colour to blend from.
    package var opaqueColours: Self {
        var copy = self
        // A level is left as it is: it has no spelling until it is resolved.
        if let foregroundColor { copy.foregroundColor = foregroundColor.opaqueSpelling }
        copy.backgroundColor = backgroundColor?.opaqueSpelling
        return copy
    }

    // The stored properties are declared widest alignment first, so the
    // struct has no padding between them: the per-pass memos key a view by its
    // bytes (`viewValueHash`), and a padding byte is whatever the memory held
    // before — two equal styles can differ there. Linux did, and a button's
    // caps missed the memo on every probe. `statedLineLimit` (8-byte aligned)
    // comes first; everything after it is byte-aligned.
    // `TextLayoutPaddingTests` pins it.
    //
    // And the optionals whose payload is several fields — the line limit, the
    // two colours, the font — are stored as enums of this module's own
    // (`TextStyleStatements.swift`), so every byte of a `Text` is always
    // written and the value hash reads it whole. As `Optional`s, a `nil` stored
    // by generic code writes only the field whose spare values spell it, and
    // the hash has to read each one's case first: four typed steps on every
    // measured `Text`.

    /// How many lines the text may occupy, or `nil` to inherit `\.lineLimit`
    /// from the environment.
    ///
    /// Optional for the same reason ``truncationMode`` is, and with one extra
    /// twist: the limit's own "no limit" answer is a *value*
    /// (``LineLimit/unlimited``), not the absence of one — otherwise
    /// `Text(x).lineLimit(nil)` inside a `.lineLimit(2)` subtree could not say
    /// "not me" and the inherited cap would be unresettable.
    var lineLimit: LineLimit? {
        get { statedLineLimit.value }
        set { statedLineLimit = StatedLineLimit(newValue) }
    }
    private var statedLineLimit = StatedLineLimit.unstated

    /// The foreground colour of the text: `nil` when it stated none, or stated
    /// a content level (``foregroundInk``), which is no colour until it is
    /// drawn.
    package var foregroundColor: Color? {
        get { foregroundInk.value }
        set { foregroundInk = StatedInk(newValue) }
    }

    /// What the text stated for its ink: a colour, a content level, or nothing.
    var foregroundInk = StatedInk.unstated

    /// The background colour of the text.
    package var backgroundColor: Color? {
        get { statedBackgroundColor.value }
        set { statedBackgroundColor = StatedColor(newValue) }
    }
    private var statedBackgroundColor = StatedColor.unstated

    // The five flags a STYLE CASCADE can also state are tri-state, and for the
    // reason ``StyleAttributes`` is: `nil` is "this `Text` never said", which a
    // plain `Bool` cannot tell apart from "this `Text` said no". Without the
    // distinction the merge below can only ever turn an attribute ON — so a
    // `Text` inside a `.bold()` subtree has no way to opt out, and
    // `Text.bold(false)` cannot be written at all.
    //
    // ``isBlink`` and ``isInverted`` stay plain: nothing cascades them (they
    // have no ``StyleAttributes`` counterpart — they are terminal attributes
    // SwiftUI has no concept of), so there is no second opinion for a stated
    // value to beat.

    /// Whether the text is bold, or `nil` if this `Text` never said.
    package var isBold: Bool?

    /// Whether the text is italic, or `nil` if this `Text` never said.
    package var isItalic: Bool?

    /// The underline this `Text` stated: the outer `nil` means it never said,
    /// the inner `nil` that it said none, and a line how it is drawn.
    ///
    /// Doubly optional for ``font``'s reason: "not underlined" must be a
    /// statement, or `Text(x).underline(false)` could not escape an inherited
    /// `.underline()`. Its line goes with it, so the nearest statement decides
    /// the shape and colour as well as whether there is a line at all.
    package var underline: Text.LineStyle?? {
        get { statedUnderline.value }
        set { statedUnderline = StatedLine(newValue) }
    }
    private var statedUnderline = StatedLine.unstated

    /// The strikethrough this `Text` stated, as ``underline`` states the
    /// underline.
    package var strikethrough: Text.LineStyle?? {
        get { statedStrikethrough.value }
        set { statedStrikethrough = StatedLine(newValue) }
    }
    private var statedStrikethrough = StatedLine.unstated

    /// The colour SGR 58 draws: the underline's, or where the underline has
    /// none, the strikethrough's — which only a terminal that colours a
    /// strikethrough is left holding (``fittingLines(to:)``).
    var lineColour: Color? {
        underline.flatMap { $0 }?.color ?? strikethrough.flatMap { $0 }?.color
    }

    /// Whether the text is underlined, or `nil` if this `Text` never said.
    /// Turning it on keeps a line already stated, and states a single one
    /// otherwise.
    package var isUnderlined: Bool? {
        get { underline.map { $0 != nil } }
        set { underline = Self.line(newValue, keeping: underline) }
    }

    /// Whether the text is strikethrough, or `nil` if this `Text` never said,
    /// as ``isUnderlined`` says it for the underline.
    var isStrikethrough: Bool? {
        get { strikethrough.map { $0 != nil } }
        set { strikethrough = Self.line(newValue, keeping: strikethrough) }
    }

    /// The line `isOn` states: unstated, off, or `current`'s line if it was
    /// on, a single one if not.
    private static func line(_ isOn: Bool?, keeping current: Text.LineStyle??) -> Text.LineStyle?? {
        guard let isOn else { return .none }
        guard isOn else { return .some(.none) }
        if case .some(.some(let line)) = current { return .some(line) }
        return .some(.single)
    }

    /// Whether the text is dimmed, or `nil` if this `Text` never said.
    package var isDim: Bool? {
        get { statedDim.isDim }
        set { statedDim = StatedDim(isDim: newValue, weightIsFonts: weightIsFonts) }
    }

    /// Whether the text stated its font's own weight, `fontWeight(nil)`: the
    /// weight its font gives it, whatever weight or bold is stated around it
    /// (``Text/fontWeight(_:)``). Kept in ``isDim``'s byte, so a `Text` is no
    /// bigger for it.
    var weightIsFonts: Bool {
        get { statedDim.weightIsFonts }
        set { statedDim = StatedDim(isDim: isDim, weightIsFonts: newValue) }
    }
    private var statedDim = StatedDim.unstated

    /// The text scale this `Text` stated, or `nil` if it never said.
    var textScale: Text.Scale?

    /// The semantic font this text stated for itself: the outer `nil` means it
    /// never stated one, the inner `nil` that it stated *none*.
    ///
    /// Doubly optional because `\.font` is itself `Font?` — "no font" is a value
    /// that key can hold, so a `Text`'s statement is *a value for the key, if it
    /// made one*. Collapsing the two would make `Text(x).font(nil)`
    /// indistinguishable from silence, and an inherited `.font(.headline)` could
    /// not be escaped from: the hole the tri-state flags above close for
    /// emphasis, reopened in the one place a font can open it.
    var font: Font?? {
        get { statedFont.value }
        set { statedFont = StatedFont(newValue) }
    }
    private var statedFont = StatedFont.unstated

    /// Whether the text blinks.
    var isBlink: Bool = false

    /// Whether foreground and background colours are inverted.
    package var isInverted: Bool = false

    /// How the text is shortened when it cannot fit its available space, or
    /// `nil` to inherit `\.truncationMode` from the environment.
    ///
    /// Optional so "this `Text` was told" and "nobody said" stay
    /// distinguishable: `View.truncationMode(_:)` cascades a default to a whole
    /// subtree, and a `Text` that set its own must still win inside it.
    var truncationMode: TruncationMode?

    /// Whether truncation cuts only at word boundaries rather than at any
    /// character position.
    var truncatesAtWordBoundary: Bool = false

    /// Creates a default TextStyle with no formatting.
    package init() {}
}

// MARK: - Text Rendering

@MainActor extension Text: Renderable, Layoutable {
    /// The style cascade's attributes for this `Text` — the scopes it matches
    /// (`.all`/`.text`, its semantic colour role, its chrome role, its control
    /// kind and variant) resolved over the chrome role's defaults.
    ///
    /// Used by BOTH passes. The render needs every attribute; the measure needs
    /// only ``StyleAttributes/textCase``, but it must get that from the same
    /// resolution — a case that changes width (ß → SS) measured from the
    /// untransformed string reserves the wrong number of cells.
    ///
    /// Returns empty attributes — every field `nil`, so every caller's `??`
    /// falls through — when nothing cascades and there is no chrome role, which
    /// is the common case and the reason this early-outs rather than resolving.
    ///
    /// The font is a parameter rather than another environment read because a
    /// fragment of a concatenation can bring its own, and it decides two things
    /// at once: the baseline attributes below, and which `.font(_:)` scope
    /// entries match. Neither can be borrowed from the enclosing text.
    func cascadedAttributes(context: RenderContext, font stated: Font?) -> StyleAttributes {
        // `Font.default` becomes the font it stands for here, as it does in
        // `resolvedFont`; a font that is already resolved passes through.
        let font = stated?.resolvingDefault(against: context.environment.font)
        let cascade = context.environment.styleCascade
        let chromeRole = context.environment.chromeRole
        guard !cascade.isEmpty || chromeRole != nil || font != nil else {
            return StyleAttributes()
        }

        var scopes: Set<StyleScope> = [.all, .text]
        if let font {
            scopes.insert(.font(font.textStyle))
        }
        if let role = Self.semanticRole(
            explicit: explicitRoleInk(in: context.environment), environment: context.environment) {
            scopes.insert(.semanticColor(role))
        }
        if let chromeRole {
            scopes.insert(.chrome(chromeRole))
        }
        // A control's label (set by the control around its label subtree)
        // matches `.control(kind)`. (A button's variant is matched by the
        // button, which draws its label itself.)
        if let controlKind = context.environment.controlKind {
            scopes.insert(.control(controlKind))
        }
        var base = chromeRole?.defaultTextAttributes ?? StyleAttributes()
        // `.headerProminence(_:)` adjusts the BASELINE, so an explicit style
        // cascaded over it still wins — the prominence says how loud a header
        // is by default, not what an app may not override.
        if chromeRole == .sectionHeader {
            base = context.environment.headerProminence.headerAttributes(over: base)
        }
        // A semantic font is likewise a BASELINE — `.font(.headline)` says what
        // a heading looks like when nobody said otherwise. It sits above the
        // chrome default (asking for `.caption` on a section header should get
        // you a caption) and below the cascade, so both a theme's
        // `.style(.font(.headline))` and a plain `.bold(false)` still win.
        if let font {
            base = font.defaultAttributes.merged(over: base)
        }
        return cascade.resolve(for: scopes).merged(over: base)
    }

    /// The font in effect for a set of stated attributes: what they state if
    /// they stated anything, otherwise the subtree's `\.font`.
    ///
    /// One accessor for both passes, because a font can reach
    /// ``StyleAttributes/textCase`` through a `.font(_:)`-scoped cascade entry —
    /// and a case that changes width (ß → SS) measured against a different font
    /// than it is drawn with reserves the wrong number of cells.
    func resolvedFont(stating stated: Font??, context: RenderContext) -> Font? {
        let font = stated ?? context.environment.font
        // `Font.default` is the environment's font, with its own statements
        // over it — never itself, which names no style.
        return font?.resolvingDefault(against: context.environment.font)
    }

    /// `own` with the cascade's answers filling in every emphasis it did not
    /// state.
    ///
    /// The NEAREST statement wins, which is SwiftUI's rule and what
    /// ``TextStyle``'s tri-state flags exist for. It used to be an `||` — an
    /// attribute any layer could turn on and none could turn off — which is why
    /// nothing could opt out of an inherited `.bold()`.
    ///
    /// Shared with any fragment of a concatenation that brought its own font,
    /// since such a fragment resolves its own cascade and must fold the result
    /// in the same way.
    private func applyingCascadedEmphasis(
        to own: TextStyle, _ cascaded: StyleAttributes, font: Font?, context: RenderContext
    ) -> TextStyle {
        var result = own
        if own.weightIsFonts {
            // `fontWeight(nil)`: the weight `font` gives the text, whatever
            // weight or bold the cascade states (SwiftUI's, measured). A bold
            // the text stated before it makes that weight bold, unless it is
            // light, as `bold()` before a light `fontWeight` does
            // (`Text+StatementOrder.swift`).
            let weight = font?.defaultAttributes
            let light = weight?.dim == true
            result.isBold = own.isBold.map { $0 && !light } ?? (weight?.bold == true)
            result.isDim = own.isDim ?? light
            result.weightIsFonts = false
        } else if own.isDim == nil {
            // A bold applies to the weight below it and leaves a light or a
            // medium one as it is, as SwiftUI's does: under such a weight
            // above, neither the text's own `bold()` nor a view's makes it
            // bold, unless a view's `.bold()` farther out than the weight does
            // (`StyleAttributes.emphasis(ownBold:)`). Only a weight of the
            // text's own, which states the faint attribute too, says otherwise.
            let emphasis = cascaded.emphasis(ownBold: own.isBold)
            result.isBold = emphasis.bold
            result.isDim = emphasis.faint ?? cascaded.dim
        } else {
            result.isBold = own.isBold ?? cascaded.bold
            result.isDim = own.isDim
        }
        result.isItalic = own.isItalic ?? cascaded.italic
        result.underline = own.underline ?? cascaded.underlineLine
        result.strikethrough = own.strikethrough ?? cascaded.strikethroughLine
        // A secondary scale steps the RESOLVED intensity down one tier, so it
        // is applied after everything else has had its say: bold → plain,
        // plain → faint, faint stays faint.
        if (own.textScale ?? cascaded.textScale)?.isSecondary == true {
            if result.isBold == true {
                result.isBold = false
            } else {
                result.isDim = true
            }
        }
        // A legibility weight steps the resolved WEIGHT a tier up — after the
        // scale, so text under `.bold` is a tier heavier than it would be
        // whatever its scale, and before redaction's dim, which is not a
        // weight. Only a weight that changes is written back: an unstated
        // flag stays unstated.
        let weight = context.environment.legibilityWeight.applied(
            bold: result.isBold == true, faint: result.isDim == true)
        if weight.bold != (result.isBold == true) { result.isBold = weight.bold }
        if weight.faint != (result.isDim == true) { result.isDim = weight.faint }
        // Redaction is the system speaking, not a style: `.invalidated` says the
        // content is STALE, not absent — so it is shown and dimmed rather than
        // replaced with a skeleton, even where the text asked not to be dimmed.
        // An out-of-date figure is still worth reading, which is the whole point
        // of the distinction from `.placeholder`. The one place an OR is still
        // right.
        if context.environment.redactionReasons.contains(.invalidated) {
            result.isDim = true
        }
        return result
    }

    /// This text's line cap in rows, or `nil` for none.
    ///
    /// One resolution for both passes: a limit set on this `Text` wins, a
    /// cascaded ``View/lineLimit(_:)-(Int?)`` fills in otherwise. Measure and render
    /// must agree — a divergence here reserves rows nothing draws into, or
    /// clips text the parent left no room for.
    func resolvedLineLimit(context: RenderContext) -> Int? {
        resolvedLineLimitPolicy(context: context).rowCount
    }

    /// The whole resolved policy, cap and reservation together.
    ///
    /// Both walks read it through here for the same reason they read the cap
    /// through one accessor: a reservation the measure claimed and the render
    /// did not fill leaves blank rows the parent allocated and nothing draws
    /// into, and one the render padded but the measure did not report spills
    /// past the space it was granted.
    private func resolvedLineLimitPolicy(context: RenderContext) -> LineLimit {
        style.lineLimit ?? context.environment.lineLimitPolicy
    }

    /// Blank rows between wrapped lines, from ``View/lineSpacing(_:)``.
    ///
    /// Read through one accessor for the same reason as the line limit: the
    /// measure adds these rows to the height it reports, and the render both
    /// draws them and subtracts them from the lines it is allowed to lay out.
    /// If the two disagreed, spacing would either reserve rows nothing fills or
    /// push the last line past the space the parent granted.
    func resolvedLineSpacing(context: RenderContext) -> Int {
        context.environment.lineSpacing
    }

    /// The size this text lays itself out at, whatever renderer draws it
    /// (``sizeThatFits(proposal:context:)``, in `TextRenderer.swift`, asks a
    /// renderer in force first).
    func ownSize(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        // A key's words in the language a subtree's `\.locale` names; a text
        // that is no key pays a nil check.
        if localization != nil, let read = relocalized(in: context) {
            return read.ownSize(proposal: proposal, context: context)
        }
        // A live text measures the words it reads at this frame. Only a text
        // with runs can be live, so a plain one pays a nil check.
        if runs != nil, let read = readingLive(declaringIn: context, measuring: true) {
            return read.ownSize(proposal: proposal, context: context)
        }
        // Measured as it is drawn: the plain text (`drawn`).
        if runs != nil, let (plain, _) = wholeTextShape() {
            return plain.ownSize(proposal: proposal, context: context)
        }
        // Text has a fixed size based on its content.
        // If a width is proposed, we may word-wrap.
        //
        // Asked for its ideal width by the natural-extent ladder — no width
        // proposed, under the ideal-width mark, on one of the ladder's budgets
        // — a text answers with its lines unwrapped, as SwiftUI's does. Wrapped
        // at the budget instead, a paragraph wider than it broke at the last
        // space before it and reported a width SHORT of the budget, which the
        // ladder took for a width the text chose rather than one it was cut
        // to: the paragraph was drawn broken there, in a horizontal
        // `ScrollView`, an alert's message and a field's prompt. Unwrapped, it
        // reports more than the budget, and the ladder climbs past it. Only
        // the ladder's budgets: a `ViewThatFits` or a toolbar asking the same
        // question within the screen's width keeps the wrapped answer.
        let unwraps = proposal.width == nil && context.asksIdealWidth && NaturalExtent.isBudget(context.availableWidth)
        let maxWidth = proposal.width ?? (unwraps ? Int.max : context.availableWidth)
        // Measure the string the render will DRAW, not the one that was
        // written: `.textCase(.uppercase)` can change the width (ß → SS, ﬁ →
        // FI), and a measure of the untransformed text would reserve the wrong
        // number of cells for it.
        let font = resolvedFont(stating: style.font, context: context)
        let textCase = cascadedAttributes(context: context, font: font).effectiveTextCase
        let shown = shownWords(in: context.environment)
        let contentString = Self.displayString(
            shown.content, textCase: textCase,
            redaction: context.environment.effectiveRedactionReasons,
            context: context)
        // The blank rows a paragraph's `lineHeight` puts after its lines, as
        // the render draws them (`Text+ParagraphStyle.swift`).
        let gaps = Self.lineGaps(of: shown.runs, in: contentString, width: maxWidth)

        let policy = resolvedLineLimitPolicy(context: context)
        // Offered fewer rows than its lines take, a text gives up lines, as
        // SwiftUI's does: down to one, or to the lines a reservation keeps
        // (`lineLimit(2...)`, `lineLimit(3, reservesSpace: true)`), the last
        // kept one truncated — so a column short of rows can deal a sibling
        // with a higher `layoutPriority` its lines while this text keeps its
        // minimum (`Tools/SwiftUIProbes/Layout priority/vpriority.out`). The
        // render lays it out in the rows it is dealt by the same rule.
        let spacing = resolvedLineSpacing(context: context)
        var rowLimit = policy.rowCount
        var offerBinds = false
        let fitting = proposal.height.map { offered in
            max(policy.reservedLines ?? 1, LineSpacingRows.lines(fittingRows: offered, spacing: spacing, gaps: gaps))
        }
        let mode = style.truncationMode ?? context.environment.truncationMode
        // Reuse the per-line widths the wrap already computed instead of
        // re-`strippedLength`-ing every line. When there is a line limit and
        // more lines than it allows, the render folds the extra lines into the
        // last kept line, which can make it wider; measure via `fitMeasured`.
        //
        // All that is asked of the lines past the limit is whether there are
        // any, so the wrap stops at the first of them, as the render's does:
        // for a text cut at its tail, the others being cut from the whole.
        let wrapped = TextWrapping.wrapMeasured(
            contentString, width: maxWidth, lineLimit: mode == .tail ? Self.linesToTell(rowLimit, fitting) : nil)
        if let fitting, fitting < min(wrapped.lines.count, rowLimit ?? wrapped.lines.count) {
            rowLimit = fitting
            offerBinds = true
        }
        let naturalWidth: Int
        if let limit = rowLimit, wrapped.lines.count > limit {
            let atWordBoundary = style.truncatesAtWordBoundary
            let fitted = TextWrapping.fitMeasured(
                contentString, width: maxWidth, maxLines: limit, mode: mode, atWordBoundary: atWordBoundary)
            naturalWidth = fitted.widths.max() ?? 0
        } else {
            naturalWidth = wrapped.widths.max() ?? 0
        }
        // Never advertise a width wider than the wrap boundary: a word
        // longer than `maxWidth` is truncated at render time, so claiming
        // its full width would make the parent reserve unusable space. A
        // budget of zero (or less — a container squeezed past its chrome)
        // means the render draws nothing at all, so report nothing: claiming
        // the natural width there had the parent reserve space for text that
        // `truncatedToWidth(0)` then wiped.
        let width = maxWidth > 0 ? min(maxWidth, naturalWidth) : 0
        // A line limit caps the reported height so a parent allocates only
        // the rows the text is allowed to occupy. Resolved against the
        // environment exactly as the render does, or a cascaded
        // `.lineLimit(_:)` would reserve rows the render then refuses to draw.
        var drawnLines = min(wrapped.lines.count, rowLimit ?? wrapped.lines.count)
        // …and a reservation is a FLOOR on the same number, so a text shorter
        // than its limit still asks its parent for the rows it will pad out to.
        if let reserved = policy.reservedLines { drawnLines = max(drawnLines, reserved) }
        // …and then the blank rows `.lineSpacing(_:)` interleaves. The limit
        // counts LINES, as in SwiftUI, so it is applied first and the spacing
        // expands what survives it.
        let height = LineSpacingRows.displayRows(forLines: drawnLines, spacing: spacing, gaps: gaps)

        // Text is never flexible - it has a fixed size…
        // …and, unless the offered height took lines from it, a NATURAL size:
        // everything above reads the effective width (`proposal.width ??
        // context.availableWidth`) and the environment, and the vertical
        // budget only where it bound. So the per-pass memo may answer a query
        // under any budget at least this tall from it; an answer the offer cut
        // short is kept for that offer alone.
        return ViewSize.fixed(width, height).declaringNaturalSize(!offerBinds)
    }

    /// How many of a text's lines tell whether it has more than the lower of
    /// two limits, one past it: `nil`, for all of them, where neither limits.
    private static func linesToTell(_ limit: Int?, _ other: Int?) -> Int? {
        let lower = min(limit ?? .max, other ?? .max)
        return lower < .max ? max(0, lower) + 1 : nil
    }

    /// Whether this text, laid out `width` cells wide and at most `height`
    /// rows tall (`nil` for no bound), shows every character: no word cut or
    /// broken at the width, no line past its line limit or the height. What a
    /// `.sizeDependent` text asks of each spelling (`_SizeDependentText`),
    /// by the rules the measure above and the render below lay a text out by.
    func fitsWhole(width: Int, height: Int?, context: RenderContext) -> Bool {
        guard width > 0 else { return false }
        if localization != nil, let read = relocalized(in: context) {
            return read.fitsWhole(width: width, height: height, context: context)
        }
        let font = resolvedFont(stating: style.font, context: context)
        let textCase = cascadedAttributes(context: context, font: font).effectiveTextCase
        let shown = shownWords(in: context.environment)
        let displayed = Self.displayString(
            shown.content, textCase: textCase, redaction: context.environment.effectiveRedactionReasons,
            context: context)
        // Stopped at the first line past either limit: it does not fit then,
        // whatever the lines after are.
        let limit = resolvedLineLimitPolicy(context: context).rowCount
        let wrapped = TextWrapping.wrapMeasured(displayed, width: width, lineLimit: Self.linesToTell(limit, height))
        // A word broken between its characters shows every one of them, but
        // not whole: a spelling that needs that is one that did not fit.
        guard (wrapped.widths.max() ?? 0) <= width, !wrapped.brokeAWord else { return false }
        if let limit, wrapped.lines.count > limit { return false }
        guard let height else { return true }
        return LineSpacingRows.displayRows(
            forLines: wrapped.lines.count, spacing: resolvedLineSpacing(context: context),
            gaps: Self.lineGaps(of: shown.runs, in: displayed, width: width)) <= height
    }

    public func renderToBuffer(context: RenderContext) -> FrameBuffer {
        if context.isFocusWalkProbe, !mayRegisterFocus { return FrameBuffer() }
        // A change under an animation dissolves where a content transition
        // that dissolves is in force (`ContentDissolve`, decisions B61). A
        // text that draws another in its place (a relocalized or a live text)
        // asks that one for `rendered(context:linkSpans:routesLinks:)`, its
        // drawing before any dissolve, so the dissolve is kept once, at this
        // text's identity.
        //
        // A strikethrough that changes under an animation is drawn along the
        // text (`Text+StrikeSweep.swift`).
        //
        // A text renderer in force redraws the result from its layout
        // (`TextRenderer.swift`).
        let drawn = sweepingStrike(context: context) { text in
            ContentDissolve.drawn(text.rendered(context: context, linkSpans: nil, routesLinks: true), context: context)
        }
        // Where it is drawn, for a screen selection's highlight
        // (`FrameBuffer.filingTextFrame(context:)`).
        return renderedThroughRenderer(drawn, context: context).filingTextFrame(context: context)
    }

    /// The text drawn, and in `shadowing` the paint whose shadows it casts:
    /// the foreground style's, where the letters are drawn in it. `linkSpans`
    /// and `routesLinks` are `rendered(context:linkSpans:routesLinks:)`'s.
    func drawn(
        context: RenderContext, shadowing: inout Paint?, linkSpans: TextLinkSpans?, routesLinks: Bool
    ) -> FrameBuffer {
        if localization != nil, let read = relocalized(in: context) {
            return read.rendered(context: context, linkSpans: linkSpans, routesLinks: routesLinks)
        }
        // A live text draws the words it reads at this frame — see
        // `sizeThatFits` for why a plain one pays only a nil check.
        if runs != nil, let read = readingLive(declaringIn: context, measuring: false) {
            return read.rendered(context: context, linkSpans: linkSpans, routesLinks: routesLinks)
        }
        // Resolve cascading attributes (container-level .bold()/.style(...) etc.)
        // and any chrome-role default (e.g. a Section header's bold+dim) beneath
        // this Text's own explicit attributes. A per-Text attribute always wins;
        // otherwise the cascade's resolved value (closest matching scope) wins
        // over the chrome-role default. The text's semantic colour role lets
        // `.semanticColor` entries match; its chrome role lets `.chrome(...)`
        // entries match.
        let cascade = context.environment.styleCascade
        let font = resolvedFont(stating: style.font, context: context)
        let cascaded = cascadedAttributes(context: context, font: font)
        var effectiveStyle = applyingCascadedEmphasis(to: style, cascaded, font: font, context: context)
            .fittingLines(to: context.environment.lineStyleSupport)
        let effectiveCase = cascaded.effectiveTextCase

        // Foreground precedence: an explicit *concrete* colour on this Text wins;
        // an explicit *semantic* colour (a palette-role reference) may be remapped
        // by a same-role `.semanticColor(role)` cascade entry; otherwise a scoped
        // cascade colour > the broad `.foregroundStyle` environment value >
        // palette default fills it. Background: explicit > cascade (Text has no
        // environment background — nil means "no background").
        //
        // A gradient can only arrive by the environment route — the two nearer
        // sources name one colour each — and only when nothing nearer has
        // spoken. `effectiveStyle` still takes its representative, so
        // everything downstream that wants one colour (the measure pass, the
        // semantic-role lookup, an attributed run) has one.
        let ramp = Self.resolveForeground(
            into: &effectiveStyle, stated: style.foregroundInk, cascade: cascade,
            cascaded: cascaded, context: context, shadowing: &shadowing)
        if effectiveStyle.backgroundColor == nil {
            effectiveStyle.backgroundColor = cascaded.background
        }

        let resolvedStyle = effectiveStyle.resolved(with: context.environment.palette)

        // Word-wrap text to fit available width.
        let maxWidth = context.availableWidth
        // Lay the (cased) content into the available width and height: wrap on
        // word boundaries, honour an explicit line limit, and clip an over-long
        // run with an ellipsis. Shared with multi-line Table cells via
        // `TextWrapping` so text lays out the same way wherever it's shown.
        // Read once for the content and every run of a concatenation, which
        // each used to read it again — see `displayString`.
        let redaction = context.environment.effectiveRedactionReasons
        // The words as shown: a link's destination written out where
        // `.linkDisplay` asks for it, as the measure counted it.
        let shown = shownWords(in: context.environment)
        let displayed = Self.displayString(shown.content, textCase: effectiveCase, redaction: redaction, context: context)
        let (wrapped, spacing, gaps, linesThatFit) = fitted(displayed, runs: shown.runs, context: context)

        let knownWidth = wrapped.widths.max() ?? 0

        // `multilineTextAlignment`, and an attributed string's paragraph
        // `alignment`, line by line (`Text+ParagraphStyle.swift`).
        let plainLines = wrapped.lines
        let pads = Self.linePads(
            wrapped, blockWidth: knownWidth, runs: shown.runs, text: displayed, width: maxWidth,
            alignment: context.environment.multilineTextAlignment)
        let lineWidths = pads == nil ? wrapped.widths : Array(repeating: knownWidth, count: plainLines.count)

        // Apply styling to each line. ANSI escapes occupy zero visible cells, so
        // the styled lines have exactly the same per-line widths as the plain
        // (possibly alignment-padded) lines — carry those widths (and the known
        // max width) into the buffer so neither this construction nor a parent
        // aligning the column re-`strippedLength`s the (now ANSI-laden) lines.
        let styledLines: [String]
        // One list of alpha claims per LINE, in that line's own columns. Rowed
        // only once the line spacing has been interleaved, below — the two arms
        // that produce claims both work in line indices, and spacing shifts rows.
        var perLineClaims: [[OpacityRegion]] = []
        if let runs = shown.runs {
            let runTexts = runs.map {
                Self.displayString($0.text, textCase: effectiveCase, redaction: redaction, context: context)
            }
            let concatenated = concatenatedLines(
                (plainLines, pads), runs: runs, runTexts: runTexts, blockWidth: lineWidths.max() ?? 0,
                effectiveStyle: effectiveStyle, font: font, ink: (ramp, cascaded),
                linkSpans: linkSpans.map { ($0, gaps) }, context: context)
            styledLines = concatenated.lines
            perLineClaims = concatenated.claims
        } else if let ramp, !context.isMeasuring {
            // The extent is this text's own BLOCK — measured against SwiftUI,
            // where a two-line `Text` under a horizontal gradient ends its
            // short first line partway along the ramp rather than at the far
            // end. A concatenation bands the same way, one fragment at a time
            // (above).
            let painted = PaintRenderer.styled(
                plainLines, pads: pads, blockWidth: knownWidth, lineWidths: lineWidths,
                frame: context.gradientFrame, paint: ramp, style: resolvedStyle,
                depth: ColorDepth.current, cellAspect: context.environment.imageCellAspect)
            styledLines = painted.lines
            // A ramped ink used to claim NOTHING — for all four alpha shapes, not just
            // the per-cell one — because `styled` returned only bytes. §34.
            perLineClaims = painted.claims
        } else {
            // The OPAQUE spelling into the bytes; the alpha travels as a region
            // below. A translucent colour has no SGR spelling at all — the
            // terminal has no alpha channel — so the only honest answer is the
            // compositor's, blended against what is actually behind these cells.
            let sequence = ANSIRenderer.styleSequence(for: resolvedStyle.opaqueColours)
            styledLines = plainLines.enumerated().map { index, line in
                let styled = ANSIRenderer.wrap(line, in: sequence)
                return pads?[index].around(styled) ?? styled
            }
            perLineClaims = Self.uniformAlphaClaims(style: resolvedStyle, lineWidths: wrapped.widths, pads: pads)
        }

        // A reservation pads the block out to its full height with blank lines
        // — added here, before the spacing is interleaved, so the reserved rows
        // are spaced like the real ones and the height matches what the measure
        // reported. Capped at what the parent actually granted: squeezed into
        // fewer rows than were reserved, the text draws what fits rather than
        // spilling out of its box.
        var paddedLines = styledLines
        var paddedWidths = lineWidths
        if let reserved = resolvedLineLimitPolicy(context: context).reservedLines {
            let target = min(reserved, linesThatFit)
            while paddedLines.count < target {
                paddedLines.append("")
                paddedWidths.append(0)
                // Only when there is something to stay parallel WITH: an empty
                // `perLineClaims` means no claims at all, and padding it would
                // make it a ragged array of nothings instead.
                if !perLineClaims.isEmpty { perLineClaims.append([]) }
            }
        }

        // Interleave the spacing LAST, after styling: a blank row carries no
        // text, so it needs no ANSI run, and inserting it earlier would have the
        // run-attribution walk step over rows that are not part of the content.
        guard spacing > 0 || gaps != nil, paddedLines.count > 1 else {
            var buffer = FrameBuffer(
                lines: paddedLines, width: knownWidth, lineWidths: paddedWidths)
            buffer.opacityRegions += Self.rowed(perLineClaims, spacing: 0, gaps: nil)
            if wrapped.isCut { buffer.fileCutText(displayed, context: context) }
            return buffer
        }
        let spacedWidths = LineSpacingRows.interleaved(paddedWidths, spacing: spacing, gaps: gaps, blank: 0)
        var buffer = FrameBuffer(
            lines: LineSpacingRows.interleaved(paddedLines, spacing: spacing, gaps: gaps, blank: ""),
            width: knownWidth,
            lineWidths: spacedWidths)
        buffer.opacityRegions += Self.rowed(perLineClaims, spacing: spacing, gaps: gaps)
        if wrapped.isCut { buffer.fileCutText(displayed, context: context) }
        return buffer
    }

    /// Puts `perLine` claims on the rows their lines ended up on.
    ///
    /// Through the same ``LineSpacingRows/interleaved(_:spacing:blank:)`` the
    /// lines and the widths go through, rather than by arithmetic on `spacing`:
    /// three parallel arrays that must agree about which row is which, and the one
    /// derived a different way is the one that drifts.
    private static func rowed(_ perLine: [[OpacityRegion]], spacing: Int, gaps: [Int]?) -> [OpacityRegion] {
        // EMPTY means "no claims anywhere", not "one empty list per line". The
        // distinction is the whole cost of this feature on a page with no
        // translucency: spelling the nothing case as `Array(repeating: [], count:)`
        // allocated an array per `Text` per frame and then interleaved and
        // flat-mapped it to arrive back at nothing, which measured as `fanout`
        // +4.3%, `textwall` +2.1% and four more scenarios slower with intervals
        // clear of zero. Every producer below returns `[]` for it.
        guard !perLine.isEmpty else { return [] }
        let spaced = LineSpacingRows.interleaved(perLine, spacing: spacing, gaps: gaps, blank: [])
        return spaced.enumerated().flatMap { row, claims in
            claims.map { claim in
                var region = claim
                region.offsetY = row
                return region
            }
        }
    }

    /// One claim per drawn line, for a text whose whole block shares one style.
    ///
    /// Per LINE rather than one rectangle over the block, because a wrapped text
    /// is ragged: a single rectangle would claim the blank cells past the end of
    /// every short line and fade whatever a sibling drew there. `Text` already
    /// computes exact per-line widths for the buffer, so the ragged shape costs
    /// nothing to describe.
    private static func uniformAlphaClaims(
        style: TextStyle, lineWidths: [Int], pads: [LinePads]?
    ) -> [[OpacityRegion]] {
        let ink = style.foregroundColor
        let field = style.backgroundColor
        // Asked once, of the STYLE, before the per-line walk — and `[]` rather
        // than a list of empties, see `rowed`.
        guard ink?.isOpaque == false || field?.isOpaque == false else { return [] }
        return lineWidths.enumerated().map { index, width in
            OpacityRegion.claim(offsetX: pads?[index].leading ?? 0, width: width, height: 1, ink: ink, field: field)
                .map { [$0] } ?? []
        }
    }

    /// One claim per FRAGMENT of a concatenation, in that line's own columns.
    ///
    /// A concatenation carries a style per fragment, which reads like the case
    /// that needs a claim finer than a rectangle — and does not. A fragment
    /// occupies a contiguous column range of one line, so a height-1 rectangle
    /// per fragment says exactly what is true. What genuinely cannot be a
    /// rectangle is a RAMP, where the colour and therefore the alpha change per
    /// cell along the row; that arm is still declined, above.
    ///
    /// Adjacent fragments claiming the same alphas are coalesced. A concatenation
    /// is usually a handful of fragments differing in WEIGHT rather than in
    /// translucency, so the common case collapses to the one region per line the
    /// uniform arm would have produced — and the resolver's per-cell lookup walks
    /// every region covering a row.
    ///
    /// Widths in `strippedLength`, not `count`: a fragment holding an emoji or
    /// CJK is wider in cells than in characters, and a start column off by one
    /// puts every later fragment's claim on the wrong cells.
    private static func fragmentAlphaClaims(
        _ fragments: [[(text: String, run: Int)]], styles: [TextStyle]
    ) -> [[OpacityRegion]] {
        // Nothing translucent anywhere: answered from the STYLES, which are a
        // handful, before touching the fragments. The walk below is a
        // `strippedLength` per fragment per line — a grapheme scan in the general
        // case — and every concatenated `Text` in an app would pay it every frame
        // to discover that all its colours are opaque, which is the answer for
        // essentially all of them.
        guard
            styles.contains(where: {
                $0.foregroundColor?.isOpaque == false || $0.backgroundColor?.isOpaque == false
            })
        else { return [] }  // `[]` rather than a list of empties — see `rowed`.
        return fragments.map { line in
            var claims: [OpacityRegion] = []
            var column = 0
            for fragment in line {
                let width = fragment.text.strippedLength
                defer { column += width }
                guard width > 0, styles.indices.contains(fragment.run) else { continue }
                let style = styles[fragment.run]
                claims.appendCoalescing(
                    OpacityRegion.claim(
                        offsetX: column, width: width, height: 1,
                        ink: style.foregroundColor, field: style.backgroundColor))
            }
            return claims
        }
    }

    /// The styled lines of a CONCATENATION: each fragment in its own run's
    /// style, with a spanning ramp banded across them.
    ///
    /// The wrap ran on the plain text (it must, or a break either side of a
    /// fragment boundary would be chosen blind), so this puts the per-fragment
    /// styling back by walking the same source the runs describe — see
    /// ``TextRunAttribution``.
    ///
    /// - Parameters:
    ///   - laidOut: The laid-out lines, unstyled, and the blanks that align
    ///     each, drawn bare.
    ///   - runs: The fragments this text was concatenated from.
    ///   - runTexts: The runs' texts as DRAWN — cased and redacted exactly as
    ///     the content was, so they are matched against the same source the
    ///     wrap saw.
    ///   - blockWidth: The widest line, for a ramp's own rectangle.
    ///   - effectiveStyle: This text's resolved attributes, cascade included.
    ///   - font: This text's font, for deciding which fragments re-cascade.
    ///   - ink: The gradient in force, when there is one; and the style
    ///     cascade's attributes for this text: its colour, if it gives one,
    ///     and whether a light weight above leaves a fragment's own bold light.
    ///   - context: The render context.
    /// - Returns: One styled string per line.
    private func concatenatedLines(
        _ laidOut: (lines: [String], pads: [LinePads]?), runs: [Text.Run], runTexts: [String], blockWidth: Int,
        effectiveStyle: TextStyle, font: Font?, ink: (ramp: Paint?, cascaded: StyleAttributes),
        linkSpans: (spans: TextLinkSpans, gaps: [Int]?)? = nil, context: RenderContext
    ) -> (lines: [String], claims: [[OpacityRegion]]) {
        // Read once for every run, not copied out of the environment per run.
        let palette = context.environment.palette
        // What `.primary` is for a run that states a content level: the style
        // this text draws in, as stated rather than defaulted, so that with
        // none stated, or only a content level of none, the run draws the
        // palette's tier
        // (``Text/Run/styleResolvingInk(over:in:)``).
        let levelPrimary = style.foregroundColor.map(Paint.color)
            ?? ink.cascaded.foreground.map(Paint.color) ?? context.environment.levelPrimaryForegroundStyle
        // What a fragment's own bold comes to under the weight and bold this
        // text resolved under, as the text's own does; `nil` where the text
        // states a weight, which decides for its fragments.
        let fragmentBold = style.isDim == nil ? ink.cascaded.emphasis(ownBold: true) : nil
        // A ramp a fragment states for itself, banded across this text as an
        // inherited one is, where none is inherited (`Text.Run.statedRamp`).
        // The styles the runs carry, each image among them asked for its
        // pixels once (`TextShapePaints`).
        var paints = TextShapePaints(context)
        let ownRamp = ink.ramp == nil ? Run.firstStatedRamp(in: runs, paints: &paints) : nil
        let ramp = ink.ramp ?? ownRamp
        // Whether the ramp arm at the end runs. Only it reads `runTakesRamp`,
        // so without one that array is not built at all.
        let paintsRamp = ramp != nil && !context.isMeasuring
        var resolvedRunStyles: [TextStyle] = []
        resolvedRunStyles.reserveCapacity(runs.count)
        // Which fragments the ramp is entitled to colour: the ones that stated
        // no colour of their own and so took this text's, which under a ramp is
        // only the ramp's stand-in.
        var runTakesRamp: [Bool] = []
        if paintsRamp { runTakesRamp.reserveCapacity(runs.count) }
        for run in runs {
            // What the run states, its ink resolved here, with what being a
            // link adds beneath that.
            let own = run.statingLink(
                on: run.styleResolvingInk(over: levelPrimary, in: &paints), in: context.environment)
            // Under a fragment's own ramp, the fragments that state it take it.
            let takesOwnRamp = ownRamp.map { run.statedRamp(in: &paints) == $0 }
            var runStyle: TextStyle
            if own.font.map({ $0 != font }) == true || own.textScale != nil {
                // A fragment that brought its own font resolves its OWN cascade
                // — the font decides both the baseline intensity and which
                // `.font(_:)` scope entries match, neither of which can be
                // borrowed from the enclosing text. It starts from the explicit
                // attributes alone (this text's, with the fragment's over them)
                // so that what the cascade fills in is the fragment's answer and
                // not the text's. So does one that states a scale: the scale
                // steps the intensity it RESOLVES, which the text's resolved
                // intensity has already been stepped by the text's own.
                let runFont = own.font ?? font
                runStyle = applyingCascadedEmphasis(
                    to: own.merged(over: style),
                    cascadedAttributes(context: context, font: runFont),
                    font: runFont?.resolvingDefault(against: context.environment.font), context: context)
                // The colours were resolved once, at text level (the
                // semantic-role remapping there reads this text's own
                // foreground); a fragment states its own or takes those.
                if paintsRamp { runTakesRamp.append(takesOwnRamp ?? (runStyle.foregroundColor == nil)) }
                runStyle.foregroundColor =
                    runStyle.foregroundColor ?? effectiveStyle.foregroundColor
                runStyle.backgroundColor =
                    runStyle.backgroundColor ?? effectiveStyle.backgroundColor
            } else {
                // The run's own attributes sit above the base this Text resolved
                // (its own style + the cascade); anything the run left unset
                // falls through to that.
                if paintsRamp { runTakesRamp.append(takesOwnRamp ?? (own.foregroundColor == nil)) }
                runStyle = own.merged(over: effectiveStyle)
                // A fragment's own bold — a `**` included — applies to the
                // weight this text resolved under, as the text's does
                // (``applyingCascadedEmphasis(to:_:font:context:)``).
                if let fragmentBold, own.isBold == true, own.isDim == nil {
                    runStyle.isBold = fragmentBold.bold
                    if let faint = fragmentBold.faint { runStyle.isDim = faint }
                }
            }
            resolvedRunStyles.append(
                runStyle.fittingLines(to: context.environment.lineStyleSupport).resolved(with: palette))
        }

        let fragments = TextRunAttribution.fragments(of: laidOut.lines, pads: laidOut.pads, runTexts: runTexts)
        linkSpans?.spans.note(fragments, runs: runs, gaps: linkSpans?.gaps)
        var openings = Self.hyperlinkOpenings(for: runs, lineCount: laidOut.lines.count, context: context)
        if laidOut.pads != nil {
            // The run the aligning blanks are of: no style, ramp or link.
            resolvedRunStyles.append(TextStyle())
            if paintsRamp { runTakesRamp.append(false) }
            openings?.append(nil)
        }
        guard let ramp, !context.isMeasuring else {
            // The OPAQUE spelling into the bytes and the alpha into a claim, as
            // the single-style arm does — a translucent colour has no SGR spelling
            // at all, so the compositor is the only place it can be answered.
            // One SGR introducer per RUN, however many fragments it spans.
            let sequences = resolvedRunStyles.map { ANSIRenderer.styleSequence(for: $0.opaqueColours) }
            linkSpans?.spans.recordRecipe(
                fragments: fragments, resolvedRunStyles: resolvedRunStyles, sequences: sequences, openings: openings)
            return (
                lines: fragments.map { Self.styledLine($0, sequences: sequences, openings: openings) },
                claims: Self.fragmentAlphaClaims(fragments, styles: resolvedRunStyles)
            )
        }
        // The ramp bands ACROSS the fragments — the cell decides the colour, the
        // fragment decides everything else about it. A fragment that stated its
        // own colour keeps it.
        //
        // Claims come back beside the bytes now (§36.5). They used to be `[]`, on the
        // grounds that a ramp states an alpha per cell along the row and a rectangle
        // cannot say that — which was true of the arithmetic and not of the ramps: a
        // run of equal alpha is a rectangle, and `RampSampler.alphaClaims` states one
        // per run. The fragments' OWN colours were dropped here too, which was the
        // stranger half: the very same colour on an unramped concatenation was
        // claimed by `fragmentAlphaClaims` two branches up.
        let painted = PaintRenderer.styled(
            pieces: fragments.map { line in
                line.map { fragment in
                    StyledPiece(
                        text: fragment.text, style: resolvedRunStyles[fragment.run],
                        takesRamp: runTakesRamp[fragment.run], hyperlink: openings.flatMap { $0[fragment.run] })
                }
            },
            blockWidth: blockWidth, frame: context.gradientFrame, paint: ramp,
            depth: ColorDepth.current, cellAspect: context.environment.imageCellAspect)
        return (lines: painted.lines, claims: painted.claims)
    }

    /// The palette role this text draws with, used to match `.semanticColor`
    /// style-cascade entries. A `.semantic(...)` foreground (explicit on the
    /// Text, or inherited via `.foregroundStyle`) reports its role; an explicit
    /// concrete colour reports `nil` (no role); no foreground at all reports
    /// `.foreground` (the palette default this text will use).
    private static func semanticRole(
        explicit: Color?, environment: EnvironmentValues
    ) -> SemanticColor? {
        if let explicit {
            if case .semantic(let role) = explicit.value { return role }
            return nil
        }
        guard let paint = environment.foregroundStyle else { return .foreground }
        // A ramp has no palette role: it is not one colour, so it cannot BE the
        // colour a `.semanticColor` cascade entry is talking about.
        guard let colour = paint.solid else { return nil }
        if case .semantic(let role) = colour.value { return role }
        return nil
    }

    /// Applies a `TextCase` transform, or returns the string unchanged for `nil`.
    static func applyingCase(_ textCase: TextCase?, to string: String) -> String {
        switch textCase {
        case .uppercase: return string.uppercased()
        case .lowercase: return string.lowercased()
        case nil: return string
        }
    }
}
