//  🖥️ TUI — A Terminal UI framework for Swift
//  Color.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation  // `String(format:)` / `trimmingCharacters` — stated, not borrowed from a sibling file (SE-0444)

// `@frozen`, as its value is: `Text` keeps a colour in an enum of TUI's
// own (`StatedColor`) that the per-pass memos' value hash reads whole, which
// is sound only because every byte of it is written — and that holds only
// where the enum's layout, so this struct's, is known. In a build without
// library evolution, which is how TUI is built, it always is, and this
// changes nothing; with it, TUI would see this struct resiliently and
// build a `StatedColor` with no colour through the runtime's inject witness,
// which leaves the colour's bytes as they were.
/// A colour for use in TUI views.
///
/// `Color` states a colour as RGB, as one of the terminal's own sixteen slots,
/// as a 256-colour index, as the terminal's default, or as a palette role.
///
/// # Named Colors
///
/// SwiftUI's names are the colours they read as, at Apple's values for the
/// colour scheme where they are drawn:
///
/// ```swift
/// Text("Red").foregroundStyle(.red)      // #FF3B30 light, #FF453A dark
/// Text("Green").foregroundStyle(.green)  // #28CD41 light, #32D74B dark
/// Text("Blue").foregroundStyle(.blue)    // #007AFF light, #0A84FF dark
/// ```
///
/// # Terminal Colors
///
/// A slot is whatever the user's terminal profile keeps there:
///
/// ```swift
/// Text("Slot 1").foregroundStyle(.ansi(.red))
/// ```
///
/// # RGB Colors
///
/// ```swift
/// Text("Custom").foregroundStyle(.rgb(255, 128, 0))
/// ```
@frozen
public struct Color: Sendable, Hashable {
    // Not public. Could be public if an app needs to tell what kind of colour this is (a terminal slot, a
    // palette role, RGB); a query such as `kind` would be offered rather than the stored representation.
    /// The internal colour value.
    @usableFromInline package let value: ColorValue

    // See `Documentation/Colour and styling/Opacity as composition.md`.
    /// How opaque this colour is, 0 (invisible) through 255 (fully opaque).
    ///
    /// ## Why a byte and not a `Double`
    ///
    /// `ColorValue`'s widest payloads are three `UInt8`s (`.rgb` and the two
    /// terminal colours), so `Color` is four bytes at alignment 1. A `UInt8`
    /// makes it five, still with no
    /// padding; a `Double` makes it sixteen, aligned to eight, WITH padding
    /// bytes — undefined, which the per-pass memos' value hash would have to
    /// skip, where a colour with none is read, with everything that holds one
    /// (a `Text` above all), as plain words. 1/255 steps are also finer than
    /// the 256-colour cube can show. The public API is `Double`, quantised
    /// on the way in.
    ///
    /// ## What honours it
    ///
    /// The composite. A view that draws a colour (a background, a fill) spells
    /// it at full strength (`opaqueSpelling`) and carries the alpha beside
    /// it as an `OpacityRegion`, which is mixed where what is behind the cell
    /// is known. The paths that resolve a colour straight to SGR bytes still
    /// assert it is opaque (see `Color+ANSICodes.swift`), so a translucent
    /// colour that reaches one without that split is a debug failure rather
    /// than a silently opaque cell. The public spellings are ``clear``,
    /// ``opacity(_:)`` and the `opacity:` initialisers.
    public var alpha: UInt8 = 255

    /// Whether this colour is fully opaque — the common case, and the one every
    /// emitter asserts.
    public var isOpaque: Bool { alpha == .max }

    // Not public. Could be public if custom drawing that carries opacity regions itself needs the opaque half.
    /// This colour at full strength — what goes into the SGR bytes when the
    /// alpha travels separately, as an `OpacityRegion`.
    ///
    /// Named rather than spelled `var c = self; c.alpha = .max` at each site so
    /// the intent is legible: the bytes and the region are two halves of one
    /// claim, and a reader has to be able to see that the byte half was
    /// deliberately opaque.
    @usableFromInline package var opaqueSpelling: Self {
        var copy = self
        copy.alpha = .max
        return copy
    }

    /// The opaque colour `value` names — for a holder that keeps only a
    /// colour's value, as a text's line does (SGR has no alpha for a line).
    package static func opaque(_ value: ColorValue) -> Self {
        Self(value: value)
    }

    // Opacity as composition §44: the scrollbar's breath.
    /// This colour with `alpha` carried over from `source`.
    ///
    /// Every `Color` → `Color` derivation ends in this, so "did it carry the
    /// alpha" is one call to look for rather than a field to remember at each
    /// `return`. `ColourAlphaStorageTests.derivationsCarryAlpha` is the table
    /// that fails when a new derivation forgets.
    ///
    /// `package` rather than internal because not every derivation lives in this
    /// module: the scrollbar's lift is TUI's, and spelling
    /// `copy.alpha = source.alpha` out there would be the one site this exists to
    /// make unnecessary. Not public: an app has `opacity(_:)` for stating an
    /// alpha, and has no derivations of the framework's to keep honest.
    package func carryingAlpha(of source: Self) -> Self {
        var copy = self
        copy.alpha = source.alpha
        return copy
    }

    /// This colour with `factor`'s alpha COMPOSED into its own, rather than
    /// substituted for it.
    ///
    /// The distinction matters at exactly one place, and it is not a style
    /// preference. ``carryingAlpha(of:)`` is for a re-SPELLING — a downsample, a
    /// contrast floor — where the result is the same colour written differently and
    /// there is only ever one alpha in play, so replacing it is right and composing
    /// it would fade a colour twice for having been quantised.
    ///
    /// Resolving a SEMANTIC colour is not a re-spelling: `.palette.accent` and the
    /// theme's `accent` slot are two different colours, each entitled to its own
    /// alpha, and the paint is subject to both. `.palette.accent.opacity(0.5)` on a
    /// theme whose accent is already half-faded means a quarter — the same
    /// multiplication ``opacity(_:)`` performs, for the same reason.
    ///
    /// Multiplied on the 0…255 integers with rounding, which is what keeps a chain
    /// of full-strength hops exact: 255 × 255 / 255 is 255 and not 254.
    func composingAlpha(of factor: Self) -> Self {
        guard !factor.isOpaque else { return self }
        var copy = self
        copy.alpha = UInt8(
            ((Double(alpha) * Double(factor.alpha)) / 255).rounded())
        return copy
    }

    /// Internal enum for different colour types.
    ///
    /// `@frozen` so that every module building one knows its layout and
    /// writes every byte of it, which is what lets the per-pass memos' value
    /// hash read a colour whole (`_AllBytesDefined`: declared in TUICore,
    /// conformed to in TUIView — this module depends on neither). In a
    /// build without library evolution — which is how TUI is built — it
    /// changes nothing at all; with it, a module that saw this enum
    /// resiliently would build a case through its inject witness, which
    /// leaves a smaller case's unused payload bytes as they were.
    @frozen
    @usableFromInline
    package enum ColorValue: Sendable, Hashable {
        /// One of the terminal's sixteen colour slots: SGR 30–37 or 90–97 as a
        /// foreground, 40–47 or 100–107 as a background. It measures as the colour
        /// the terminal reported for the slot (OSC 4), and as nothing until it has
        /// reported all sixteen: `rgbComponents` is nil, and xterm's value is not
        /// guessed in its place.
        case ansi(ANSIColor)
        /// The terminal's default colour in whichever slot it is drawn: SGR 39 as
        /// a foreground and 49 as a background. This is `Color.default`. It
        /// measures as nothing, even once the terminal has reported its colours:
        /// `rgbComponents` is nil, because no single RGB is both.
        case terminalDefault
        case palette256(UInt8)
        case rgb(red: UInt8, green: UInt8, blue: UInt8)
        case semantic(SemanticColor)
        /// The terminal's own default foreground, SGR 39.
        ///
        /// As a foreground it is 39 at every depth that has colour: the terminal
        /// paints its own colour. It measures as the RGB the terminal reported for
        /// that colour (OSC 10), which is what a blend, a contrast check or a
        /// surface walk reads. Until the terminal has reported it, it measures as
        /// nothing: `rgbComponents` is nil, and no colour is guessed. That is the
        /// difference from `Color.default`, which is also 39 as a foreground but
        /// 49 as a background, so it stands for no single colour and never
        /// measures.
        ///
        /// As a BACKGROUND no SGR names the default foreground. Once reported it is
        /// spelled as that RGB, quantised for the depth as a `.rgb` of the same
        /// components is. Until then there is nothing to spell, so it is the
        /// background slot's own default, 49.
        ///
        /// Downsampling returns it unchanged, because `downsampledToPalette256()`
        /// does not know which slot a colour is for; the emitter makes the choice.
        /// So something measuring it as a fill at 256 or 16 colours reads the exact
        /// reported RGB where the terminal is shown the quantised one.
        case terminalForeground
        /// The terminal's own default background, SGR 49: 49 as a background, and
        /// as a foreground the RGB the terminal reported for it (OSC 11),
        /// quantised, or 39 until it has reported one. It measures as that RGB, or
        /// as nothing. The twin of `terminalForeground`.
        case terminalBackground
        /// One of SwiftUI's named colours that follows the colour scheme, such as
        /// `Color.red`: its value for the palette's scheme where it is resolved, and
        /// its light value wherever it is measured unresolved. See
        /// ``Color/SystemColor``.
        ///
        /// A one-byte payload, under `.rgb`'s three, so `Color` stays five bytes.
        case system(SystemColor)
        /// A colour with a light and a dark RGB value of its own — an asset
        /// catalogue's colour set, a dynamic `NSColor` — by its place in the
        /// process-wide table of such pairs (``Color/LightDarkIndex``). Like
        /// `.system`, its value for the palette's scheme where it is resolved,
        /// and its light value wherever it is measured unresolved. Made by
        /// `Color.lightDark(light:dark:)` only.
        ///
        /// A two-byte payload at alignment one, under `.rgb`'s three, so `Color`
        /// stays five bytes with no padding.
        case lightDark(LightDarkIndex)
    }

    /// A colour that is fully transparent — SwiftUI's `Color.clear`.
    ///
    /// Not `Color.default`, and the difference is not a footnote: `.default` is
    /// SGR 39/49, *the terminal's own* colour, which is perfectly visible. The one
    /// thing a reader reaches for `.clear` to do is hide something, and a modifier
    /// that renders the thing legibly instead is worse than one that does not
    /// exist.
    ///
    /// As a background — or as a view — it paints nothing and what is behind shows
    /// through.
    ///
    /// As a foreground it still draws its glyph, in the colour of the field the
    /// glyph sits on, so the text is present and selectable and invisible. That is
    /// deliberate and it is where a terminal differs from a canvas: a cell's
    /// character is the text a reader copies out, so dropping the glyph would hand
    /// them whatever was underneath instead. `.clear` ink is the field's colour
    /// wearing another name, exactly as `.foregroundColor(.black)` on a black
    /// field is — and neither reveals what is behind. To take a view out of the
    /// picture, use `View.hidden()` or `View.opacity(_:)` at zero, which say so.
    ///
    /// > Note: the underlying colour is black, as it is in SwiftUI, so anything
    /// > reading a colour's components and ignoring its alpha sees black. That
    /// > matters for a gradient stop — `Gradient(colors: [.red, .clear])` fades
    /// > toward transparent BLACK — which is also SwiftUI's behaviour.
    public static let clear = Self(value: .rgb(red: 0, green: 0, blue: 0), alpha: 0)

    // MARK: - The Terminal's Default

    /// The terminal's own default colour in whichever slot it is drawn: SGR 39
    /// as a foreground and SGR 49 as a background.
    ///
    /// It is the one spelling that means whatever the user chose, and it follows
    /// their terminal profile when they change it.
    ///
    /// It has no value to measure. As ink it is the terminal's foreground and as
    /// a fill its background, and no single colour is both, so ``rgbComponents``
    /// is `nil`, and so is every measurement built on it, such as
    /// ``relativeLuminance``. That holds even once the terminal has reported its
    /// colours, and nothing is guessed in their place: it is not white, and not
    /// xterm's grey.
    public static let `default` = Self(value: .terminalDefault)

    /// The terminal's own default foreground: 39 as ink, measured as what the
    /// terminal reported for it (see `ColorValue.terminalForeground`).
    ///
    /// Package-only: grounding a palette's `Color.default` inks is what spells it
    /// outside this module, and an app has `Color.default` for the colour it paints.
    package static let terminalForeground = Self(value: .terminalForeground)

    /// The terminal's own default background: 49 as a fill, measured as what the
    /// terminal reported for it (see `ColorValue.terminalBackground`).
    ///
    /// Package-only, for the reason `terminalForeground` is: grounding a palette's
    /// roots spells it outside this module.
    package static let terminalBackground = Self(value: .terminalBackground)

    // MARK: - SwiftUI's Named Colors

    // SwiftUI's fifteen named colours, and `magenta`.
    //
    // Thirteen follow the colour scheme, as SwiftUI's do: each is a
    // ``SystemColor``, Apple's light value on a light page and its dark value on a
    // dark one, chosen where the colour is resolved for drawing (see
    // ``resolve(with:)``). Measured in a view body — `rgbComponents`, a blend, a
    // contrast floor — each reads its light value, as SwiftUI's
    // `resolve(in: EnvironmentValues())` does. `white` and `black` are the same in
    // both appearances, so they are plain RGB. The values are measured, not
    // guessed: `Tools/SwiftUIProbes/Named colours by scheme/`.
    //
    // They are colours, not the terminal's slots: `.red` is `38;2;255;59;48` at
    // truecolor on a light page, and on a 16-colour terminal the nearest slot by
    // xterm's table (SGR 91). A colour the user's terminal profile should decide
    // is `Color.ansi(_:)`.
    //
    // - Important: These are deliberately NOT the CSS colours of the same name.
    //   `Color.orange` is Apple's `#FF9500`; CSS "orange" is `#FFA500`, and the
    //   colour picker's Named-colours tab (``SwatchPalettes``) lists the CSS
    //   value under that name. Both are correct for what they are: the picker
    //   browses the web vocabulary, this matches the SwiftUI source you are
    //   porting. Do not reconcile them.
    //
    // `magenta` is TUI's own: SwiftUI has none. It is full-strength #FF00FF in
    // both schemes, because Apple's system palette has no magenta to borrow.

    /// Black, `#000000`, in both colour schemes.
    public static let black = Self.hex(0x00_00_00)

    /// White, `#FFFFFF`, in both colour schemes.
    public static let white = Self.hex(0xFF_FF_FF)

    /// Red: Apple's system red, `#FF3B30` light and `#FF453A` dark.
    public static let red = Self(value: .system(.red))

    /// Yellow: Apple's system yellow, `#FFCC00` light and `#FFD60A` dark.
    public static let yellow = Self(value: .system(.yellow))

    /// Green: Apple's system green, `#28CD41` light and `#32D74B` dark.
    public static let green = Self(value: .system(.green))

    /// Cyan: Apple's system cyan, `#55BEF0` light and `#5AC8F5` dark.
    public static let cyan = Self(value: .system(.cyan))

    /// Blue: Apple's system blue, `#007AFF` light and `#0A84FF` dark.
    public static let blue = Self(value: .system(.blue))

    /// Magenta, `#FF00FF`, in both colour schemes. TUI's own: SwiftUI has no
    /// magenta.
    public static let magenta = Self.hex(0xFF_00_FF)

    /// Grey: Apple's system grey, `#8E8E93` light and `#98989D` dark.
    public static let gray = Self(value: .system(.gray))

    /// Orange: Apple's system orange, `#FF9500` light and `#FF9F0A` dark.
    public static let orange = Self(value: .system(.orange))

    /// Pink: Apple's system pink, `#FF2D55` light and `#FF375F` dark.
    public static let pink = Self(value: .system(.pink))

    /// Purple: Apple's system purple, `#AF52DE` light and `#BF5AF2` dark.
    public static let purple = Self(value: .system(.purple))

    /// Brown: Apple's system brown, `#A2845E` light and `#AC8E68` dark.
    public static let brown = Self(value: .system(.brown))

    /// Mint: Apple's system mint, `#00C7BE` light and `#63E6E2` dark.
    public static let mint = Self(value: .system(.mint))

    /// Teal: Apple's system teal, `#59ADC4` light and `#6AC4DC` dark.
    public static let teal = Self(value: .system(.teal))

    /// Indigo: Apple's system indigo, `#5856D6` light and `#5E5CE6` dark.
    public static let indigo = Self(value: .system(.indigo))

    // MARK: - Semantic Colors

    // See "What an ANSI colour actually paints" in
    // `Documentation/Terminals/Terminal compatibility survey.md`.
    /// These are the SwiftUI-shaped spellings of the palette roles below, and
    /// they mean exactly those roles — they are not fixed colours that happen
    /// to be named after them.
    ///
    /// They used to be: `primary` was `Color.blue` and `accent` was
    /// `Color.cyan`. That was wrong twice over. It disagreed with SwiftUI,
    /// where `.primary` is the colour a label defaults to rather than a hue;
    /// and, more fundamentally, **a fixed ANSI name is not a colour anyone can
    /// predict** — `SGR 34` selects slot 4 of the user's scheme, which they are
    /// free to make orange. A colour the framework chooses on the user's behalf
    /// has to be either a palette role, which the app's theme defines, or
    /// ``default``, which is explicitly the user's own.
    ///
    /// Being semantic, they resolve at render time and return `nil` from
    /// ``rgbComponents`` until they do — see ``resolve(with:)``.

    /// The colour text defaults to — SwiftUI's `.primary`, and the palette's
    /// ``Palette/foreground``.
    public static let primary = Self.palette.foreground

    /// A lower-emphasis label colour — SwiftUI's `.secondary`, and the
    /// palette's ``Palette/foregroundSecondary``.
    public static let secondary = Self.palette.foregroundSecondary

    /// The app's accent — SwiftUI's `.accentColor`, and the palette's
    /// ``Palette/accent``.
    ///
    /// Spelled as SwiftUI spells it. It was `Color.accent`, which was a second
    /// name for a thing `Color.palette.accent` already said, and named the
    /// FIXED cyan rather than the themed role — so ported SwiftUI code that
    /// wrote `.accentColor` did not compile, and code that wrote `.accent` got
    /// the un-themed one.
    public static let accentColor = Self.palette.accent

    /// Warning colour — the palette's ``Palette/warning``.
    public static let warning = Self.palette.warning

    /// Error colour — the palette's ``Palette/error``.
    public static let error = Self.palette.error

    /// Success colour — the palette's ``Palette/success``.
    public static let success = Self.palette.success

    // MARK: - Palette-Aware Semantic Colors

    /// Namespace for palette-aware semantic colours.
    ///
    /// These colours are resolved at render time against the current ``Palette``
    /// via ``resolve(with:)``. Use them in view `body` properties where no
    /// ``RenderContext`` is available:
    ///
    /// ```swift
    /// Text("Hello").foregroundStyle(.palette.accent)
    /// ```
    public enum Semantic {
        // Background colors
        /// The palette's primary screen background (``Palette/background``).
        public static let background = Color(value: .semantic(.background))
        /// The palette's status bar background (``Palette/statusBarBackground``), defaulting to ``appHeaderBackground``.
        public static let statusBarBackground = Color(value: .semantic(.statusBarBackground))
        /// The palette's header bar background (``Palette/appHeaderBackground``).
        public static let appHeaderBackground = Color(value: .semantic(.appHeaderBackground))
        /// The palette's surface for overlays, sheets, and popovers (``Palette/overlayBackground``).
        public static let overlayBackground = Color(value: .semantic(.overlayBackground))

        // Foreground colors
        /// The palette's primary text and foreground colour (``Palette/foreground``).
        public static let foreground = Color(value: .semantic(.foreground))
        /// The palette's secondary text colour for supporting labels (``Palette/foregroundSecondary``).
        public static let foregroundSecondary = Color(value: .semantic(.foregroundSecondary))
        /// The palette's tertiary text colour for subtle chrome and hints (``Palette/foregroundTertiary``).
        public static let foregroundTertiary = Color(value: .semantic(.foregroundTertiary))
        /// The palette's faintest text colour for disabled or muted elements (``Palette/foregroundQuaternary``).
        public static let foregroundQuaternary = Color(value: .semantic(.foregroundQuaternary))

        // Accent colors
        /// The palette's accent colour for highlights and active controls (``Palette/accent``).
        public static let accent = Color(value: .semantic(.accent))

        // Status colors
        /// The palette's success status colour (``Palette/success``).
        public static let success = Color(value: .semantic(.success))
        /// The palette's warning status colour (``Palette/warning``).
        public static let warning = Color(value: .semantic(.warning))
        /// The palette's error status colour (``Palette/error``).
        public static let error = Color(value: .semantic(.error))
        /// The palette's informational status colour (``Palette/info``).
        public static let info = Color(value: .semantic(.info))

        // UI element colors
        /// The palette's border and divider colour (``Palette/border``).
        public static let border = Color(value: .semantic(.border))
        /// The palette's focus indicator colour (``Palette/focus``).
        public static let focus = Color(value: .semantic(.focus))
        /// The palette's focused row wash colour (``Palette/focusBackground``).
        public static let focusBackground = Color(value: .semantic(.focusBackground))
        /// The palette's text cursor colour (``Palette/cursorColor``).
        public static let cursorColor = Color(value: .semantic(.cursorColor))
        /// The palette's editable field surface colour (``Palette/fieldBackground``).
        public static let fieldBackground = Color(value: .semantic(.fieldBackground))
    }

    /// Access palette-aware semantic colours.
    ///
    /// Colors returned by this namespace are not resolved until render time,
    /// when the current ``Palette`` is available via ``RenderContext``.
    ///
    /// ```swift
    /// Text("Hello").foregroundStyle(.palette.accent)
    /// ```
    public static var palette: Semantic.Type { Semantic.self }

    /// The RGB components of this colour.
    ///
    /// Converts any colour type to its RGB representation:
    /// - `.rgb` — returned directly
    /// - `.ansi` — the RGB the terminal reported for the slot (OSC 4), or nil
    ///   until it has reported all sixteen
    /// - `.terminalDefault` — nil, always: it is the terminal's foreground as
    ///   ink and its background as a fill, and no single RGB is both
    /// - `.palette256` — indices 0–15 are the sixteen slots, measured as `.ansi`;
    ///   16–255, the 6×6×6 cube and the grey ramp, xterm's values
    /// - `.terminalForeground` / `.terminalBackground` — the RGB the terminal
    ///   reported for its default foreground or background, or nil until it has
    /// - `.semantic` — returns nil (must be resolved first via ``resolve(with:)``)
    /// - `.system` — the named colour's LIGHT value, as SwiftUI's
    ///   `resolve(in: EnvironmentValues())` answers it in a view body; resolved
    ///   with a palette it is the value for that palette's scheme
    /// - `.lightDark` — an asset catalogue colour's LIGHT value, as `.system`
    ///
    /// Nothing the terminal decides is guessed: a slot it has not reported is not
    /// xterm's value, ``ANSIColor/xtermRGB``, which the user's profile need not
    /// keep. A colour with no RGB is one a blend snaps across, a contrast floor
    /// leaves as asked, and a focus breath holds still in.
    public var rgbComponents: (red: UInt8, green: UInt8, blue: UInt8)? {
        switch value {
        case .rgb(let red, let green, let blue):
            return (red, green, blue)
        case .terminalForeground:
            return TerminalColors.current.foreground.map { (red: $0.red, green: $0.green, blue: $0.blue) }
        case .terminalBackground:
            return TerminalColors.current.background.map { (red: $0.red, green: $0.green, blue: $0.blue) }
        case .ansi(let slot):
            return Self.reportedRGB(of: slot)
        case .terminalDefault:
            // Not the reported foreground, even once there is one: as a fill this
            // is 49, the background. It stands for whichever of the two its slot
            // paints, so there is no one colour to measure, and no guess is made.
            return nil
        case .palette256(let index):
            // Indices 0-15 are the sixteen slots, spelled by index; a slot's raw value
            // is its index, so every index here is a slot.
            if index < 16, let slot = ANSIColor(rawValue: index) { return Self.reportedRGB(of: slot) }
            return Self.palette256ToRGB(index)
        case .semantic:
            return nil
        case .system(let name):
            return name.lightComponents
        case .lightDark(let index):
            return index.lightComponents
        }
    }

    /// The colour the terminal reported for `slot`, or nil until it has reported
    /// its sixteen.
    private static func reportedRGB(of slot: ANSIColor) -> (red: UInt8, green: UInt8, blue: UInt8)? {
        guard let reported = TerminalColors.current.slots?[Int(slot.rawValue)] else { return nil }
        return (reported.red, reported.green, reported.blue)
    }

    // See "What an ANSI colour actually paints" in
    // `Documentation/Terminals/Terminal compatibility survey.md`.
    /// Whether the TERMINAL decides what this colour paints, rather than its
    /// components: the sixteen slots, `.default`, 256-colour indices 0-15 (the
    /// same sixteen slots, spelled by index), and the two carried cases, SGR 39
    /// and 49.
    ///
    /// Indices 16-255, the cube and the grey ramp, count as ordinary RGB, being
    /// conventionally fixed. A semantic colour is not one until it is resolved.
    package var isTerminalDefined: Bool {
        switch value {
        case .ansi, .terminalDefault, .terminalForeground, .terminalBackground: return true
        case .palette256(let index): return index < 16
        case .rgb, .semantic, .system, .lightDark: return false
        }
    }

    /// Whether ``resolve(with:)`` would change this colour: a palette role, a
    /// named colour that follows the scheme (``SystemColor``), or one with light
    /// and dark values of its own (``ColorValue/lightDark(_:)``).
    ///
    /// Not "has no RGB", which is what a gradient's stops were once gated on: a
    /// named colour HAS RGB, its light value, so a ramp of nothing but named
    /// colours passed as concrete and was drawn light on every dark palette. The
    /// cases are listed here so the next one added is listed once.
    package var needsPaletteResolution: Bool {
        switch value {
        case .semantic, .system, .lightDark: return true
        case .ansi, .terminalDefault, .palette256, .rgb, .terminalForeground, .terminalBackground: return false
        }
    }
}

// MARK: - Public API

extension Color {
    /// Resolves this colour against a palette.
    ///
    /// A named colour that follows the scheme (`Color.red`,
    /// `.blue` and the others) becomes its value for `palette`'s
    /// ``Palette/colorScheme``, so it is drawn light or dark by the scheme in force
    /// where it is resolved — a `.colorScheme` pin included, since a pin is stated
    /// on the palette. Its alpha is carried: the result is the same colour spelled
    /// for one scheme. A colour with light and dark values of its own (an asset
    /// catalogue's colour set) is chosen the same
    /// way.
    ///
    /// Other non-semantic colours are returned unchanged. Semantic colours are mapped to
    /// the corresponding palette property — *transitively*, because a palette
    /// slot may itself hold a semantic reference (a palette editor can set
    /// `accent` to `.semantic(.success)`, so resolving `.accent` yields another
    /// semantic colour that must be resolved in turn).
    ///
    /// The result is **always concrete**. A reference cycle (e.g. a slot set to
    /// its own role, `accent` → `.semantic(.accent)`) is broken after a bounded
    /// number of hops and falls back to a neutral RGB, so resolution can neither
    /// loop forever nor return a `.semantic` colour to the renderer — which
    /// `ANSIRenderer` traps on. (Without this, clicking a role in a colour
    /// picker's semantic tab while editing that same role crashed the app.)
    ///
    /// - Parameter palette: The palette to resolve against.
    /// - Returns: A concrete (non-semantic) colour.
    public func resolve(with palette: any Palette) -> Color {
        resolve(with: palette, systemColorsIn: nil)
    }

    /// ``resolve(with:)``, with the scheme a named colour takes stated rather than
    /// read from `palette` — or read from it, lazily, where `scheme` is nil.
    ///
    /// For `Palette.colorScheme`'s own default, which resolves the page to measure
    /// it: a page in a named colour would otherwise ask the scheme it is being
    /// asked for, forever. Asked only once a named colour (or a light-and-dark
    /// one, ``ColorValue/lightDark(_:)``, which `scheme` chooses too) is met, so
    /// resolving any other colour never computes a scheme.
    package func resolve(with palette: any Palette, systemColorsIn scheme: ColorScheme?) -> Color {
        var resolved = self
        // 32 > the number of palette roles, so any acyclic reference chain
        // resolves fully within the cap; only a cycle reaches it.
        for _ in 0..<32 {
            // `resolved` carries the accumulated alpha of every hop so far — it
            // starts as `self`, so the reference's own alpha is in it from the
            // outset and the exits need no further arithmetic.
            let token: SemanticColor
            switch resolved.value {
            case .semantic(let role): token = role
            case .system(let name):
                return name.color(in: scheme ?? palette.colorScheme).carryingAlpha(of: resolved)
            case .lightDark(let index):
                return index.color(in: scheme ?? palette.colorScheme).carryingAlpha(of: resolved)
            case .ansi, .terminalDefault, .palette256, .rgb, .terminalForeground, .terminalBackground:
                return resolved
            }
            // The hop's alpha COMPOSES with what it points at rather than replacing
            // it — see ``composingAlpha(of:)``. A slot's translucency is the theme's
            // statement and the reference's is the call site's, and the paint is
            // subject to both. `carryingAlpha` here silently discarded whatever the
            // theme had said, so a faded palette role rendered solid.
            resolved = token.resolve(with: palette).composingAlpha(of: resolved)
        }
        switch resolved.value {
        case .semantic: return Self.rgb(128, 128, 128).carryingAlpha(of: resolved)
        // The sixteenth hop's answer, which the loop has not looked at.
        case .system(let name): return name.color(in: scheme ?? palette.colorScheme).carryingAlpha(of: resolved)
        case .lightDark(let index): return index.color(in: scheme ?? palette.colorScheme).carryingAlpha(of: resolved)
        case .ansi, .terminalDefault, .palette256, .rgb, .terminalForeground, .terminalBackground: return resolved
        }
    }

    // Bold drawn as the bright twin: "What an ANSI colour actually paints" in
    // `Documentation/Terminals/Terminal compatibility survey.md`.
    /// One of the terminal's sixteen colour slots, by name: `Color.ansi(.red)`,
    /// `Color.ansi(.brightBlack)`.
    ///
    /// A slot is a name, not a colour. As a foreground it is SGR 30–37, or 90–97
    /// for a bright slot, and 40–47 or 100–107 as a background. The terminal paints
    /// whatever the user's profile keeps in that slot, which need not be red at
    /// all. Reach for it where a colour should follow the user's terminal scheme;
    /// for one that looks the same everywhere, use ``rgb(_:_:_:)`` or a palette
    /// role.
    ///
    /// It measures as the colour the terminal reported for the slot, and as nothing
    /// until it has: ``rgbComponents`` is `nil`, and xterm's value,
    /// ``ANSIColor/xtermRGB``, is not guessed in its place, because the user's
    /// profile need not keep it. So until the terminal reports its sixteen, a blend
    /// with a slot takes the heavier end rather than a colour between, a contrast
    /// floor leaves it as asked, and a focus breath in it holds still. It still
    /// emits its slot's code either way. Bold may draw a standard slot's text in its
    /// bright twin on some terminals.
    ///
    /// `Color.palette256(1)` is the same slot spelled by index, which stays `38;5;1`
    /// where the terminal has 256 colours, and measures the same way.
    ///
    /// - Parameter slot: The slot.
    /// - Returns: That slot, fully opaque.
    public static func ansi(_ slot: ANSIColor) -> Self {
        Self(value: .ansi(slot))
    }

    /// One of the terminal's 256 colours, by index: `Color.palette256(202)`.
    ///
    /// Indices 0–15 are the sixteen slots, 16–231 a 6×6×6 cube and 232–255
    /// twenty-four greys. It is SGR `38;5;n` as a foreground and `48;5;n` as a
    /// background wherever the terminal has 256 colours; at sixteen colours an
    /// index below 16 becomes that slot and the rest quantise to the nearest of
    /// them.
    ///
    /// The first sixteen are NAMES, exactly as ``ansi(_:)`` is: the terminal
    /// paints whatever the user's profile keeps in the slot, so
    /// `Color.palette256(1)` measures as the colour it reported for slot 1, and as
    /// nothing until it has reported all sixteen — ``rgbComponents`` is `nil`, and
    /// xterm's value is not guessed in its place. The cube and the greys are fixed
    /// colours, the same on every terminal that has them, and always measure.
    ///
    /// Spelled `palette256` rather than `palette` because ``palette`` is this
    /// type's semantic namespace: `.palette.accent` is a palette ROLE, resolved
    /// against whichever theme is in force, where this is one fixed index into the
    /// terminal's own repertoire. The two read alike and mean opposite things.
    ///
    /// - Parameter index: The index, 0–255.
    /// - Returns: That colour, fully opaque.
    public static func palette256(_ index: UInt8) -> Self {
        Self(value: .palette256(index))
    }

    /// Creates a True Color RGB colour.
    ///
    /// - Parameters:
    ///   - red: The red component (0-255).
    ///   - green: The green component (0-255).
    ///   - blue: The blue component (0-255).
    /// - Returns: The RGB colour.
    public static func rgb(_ red: UInt8, _ green: UInt8, _ blue: UInt8) -> Self {
        Self(value: .rgb(red: red, green: green, blue: blue))
    }

    /// Creates a colour from a hex value.
    ///
    /// - Parameter hex: The hex value (e.g., 0xFF5500).
    /// - Returns: The corresponding RGB colour.
    public static func hex(_ hex: UInt32) -> Self {
        let red = UInt8(truncatingIfNeeded: hex >> 16)
        let green = UInt8(truncatingIfNeeded: hex >> 8)
        let blue = UInt8(truncatingIfNeeded: hex)
        return .rgb(red, green, blue)
    }

    /// Creates a colour from a hex string.
    ///
    /// Supports formats: "#RGB", "#RRGGBB", "RGB", "RRGGBB"
    ///
    /// - Parameter hex: The hex string (e.g., "#FF5500", "F50", "#abc").
    /// - Returns: The corresponding RGB colour, or nil if invalid.
    public static func hex(_ hex: String) -> Self? {
        var hexString = hex.trimmingCharacters(in: .whitespacesAndNewlines)

        // Remove # prefix if present
        if hexString.hasPrefix("#") {
            hexString.removeFirst()
        }

        guard hexString.allSatisfy(\.isHexDigit) else { return nil }

        // Handle shorthand format (RGB -> RRGGBB)
        if hexString.count == 3 {
            let chars = Array(hexString)
            hexString = String([chars[0], chars[0], chars[1], chars[1], chars[2], chars[2]])
        }

        // Must be 6 characters now
        guard hexString.count == 6 else { return nil }

        // Parse hex value
        guard let hexValue = UInt32(hexString, radix: 16) else { return nil }

        return .hex(hexValue)
    }

    /// Returns a lighter version of this colour.
    ///
    /// The percentage is relative to the remaining lightness headroom.
    /// For example, a colour with HSL lightness 60 lightened by 0.5 (50%)
    /// moves halfway toward 100: `60 + (100 − 60) × 0.5 = 80`.
    ///
    /// - Parameter percentage: The fraction to lighten (0–1, default 0.2 = 20%).
    /// - Returns: A lighter colour with preserved hue and saturation.
    public func lighter(by percentage: Double = 0.2) -> Self {
        adjusted(by: percentage)
    }

    /// Returns a darker version of this colour.
    ///
    /// The percentage is relative to the current lightness.
    /// For example, a colour with HSL lightness 60 darkened by 0.5 (50%)
    /// moves halfway toward 0: `60 × (1 − 0.5) = 30`.
    ///
    /// - Parameter percentage: The fraction to darken (0–1, default 0.2 = 20%).
    /// - Returns: A darker colour with preserved hue and saturation.
    public func darker(by percentage: Double = 0.2) -> Self {
        adjusted(by: -percentage)
    }

    /// This colour at `opacity` — SwiftUI's `Color.opacity(_:)`, and real alpha.
    ///
    /// The result carries the opacity rather than approximating it. What it is
    /// finally drawn over is decided at the composite, where what is behind the
    /// cell is known: `Color.blue.opacity(0.4)` over a red pane is 40% of the way
    /// from RED, and over a green one 40% of the way from green.
    ///
    /// This used to mix toward BLACK, which was right only on a black terminal
    /// and turned every "dim" into a near-black smudge on a light palette. It
    /// also returned `self` untouched for any `.semantic` colour — so
    /// `Color.primary.opacity(0.5)`, `Color.accentColor.opacity(0.5)` and
    /// everything under `Color.palette` compiled and did nothing at all. Both are
    /// gone: the alpha is stored, and it survives ``resolve(with:)``.
    ///
    /// ``opacity(_:over:)`` is the other thing, and still useful: it composites
    /// against a surface the CALLER names and answers with a concrete colour, for
    /// the many places in this framework that derive a style from a palette and
    /// know exactly what it sits on.
    ///
    /// **Multiplies** the alpha already there rather than replacing it, which is
    /// SwiftUI's documented behaviour and is measured: `Color.red.opacity(0.5)`
    /// `.opacity(0.5)` resolves to alpha 0.25 there, and `.opacity(0.25)`
    /// `.opacity(0.5)` to 0.125.
    ///
    /// The case that makes it matter rather than merely differ is
    /// `Color.clear.opacity(1)`. SwiftUI answers 0 — nothing times anything is
    /// nothing. Replacing the alpha answers 255, which turns `.clear` into the
    /// solid black its underlying value happens to be, in code that reads like a
    /// no-op.
    ///
    /// - Parameter opacity: The factor (0–1; clamped, and a NaN reads as 0).
    /// - Returns: This colour, at that fraction of the opacity it had.
    public func opacity(_ opacity: Double) -> Self {
        var copy = self
        // Clamped, because a caller is allowed to hand this a number out of
        // range and `UInt8(_: Double)` traps on one. `min`/`max` in this order
        // also fold a NaN to 0, which is the only answer available.
        let factor = min(1, max(0, opacity))
        copy.alpha = UInt8.clampedByte(Double(alpha) * factor)
        return copy
    }

    /// Returns the colour composited at `opacity` over `surface`, a surface the
    /// caller names, as a concrete colour — where ``opacity(_:)`` carries the
    /// alpha to the composite, which mixes it over whatever the cell turns out
    /// to sit on.
    ///
    /// For a style derived from a palette, where what it sits on is known:
    /// palette-aware rendering should pass the surface the colour actually
    /// draws on. A mix toward black instead, which ``opacity(_:)`` used to be,
    /// turns every "dim" into a near-black smudge on a light palette (the
    /// dark-on-dark controls once seen there).
    ///
    /// **The mix is in ENCODED sRGB**, which is the whole difference from
    /// `compositing(_:over:)` and is deliberate: encoded space is near enough
    /// perceptually uniform that equal steps of `opacity` look like equal steps,
    /// where a linear-light mix puts 22× more visible change at the transparent
    /// end than at the opaque one. This is what every style derivation, every
    /// fade and every transition dissolve uses, and what SwiftUI is measured to
    /// composite with.
    ///
    /// **The ends are the colours as spelled.** At full coverage this is the
    /// colour itself and at none the surface, so `Color.ansi(.red).opacity(1,
    /// over: page)` is still SGR 31. Where either side has no RGB
    /// (``Color/default``, or the terminal's own foreground or background before
    /// it has reported them) there is nothing to mix, and the answer is the
    /// heavier side: the colour at a coverage of ½ or more, the surface below.
    /// So a 0.5 disabled dim of such an ink keeps the ink, and a 0.2 tint over
    /// such a page is the page. See ``lerp(_:_:phase:)``.
    ///
    /// - Parameters:
    ///   - opacity: The opacity (0–1).
    ///   - surface: The colour beneath, typically the palette background the
    ///     view draws over.
    /// - Returns: The blended colour, opaque: RGB, an end as it is spelled, or the
    ///   heavier side where one has no RGB; `self` if either side is semantic.
    public func opacity(_ opacity: Double, over surface: Color) -> Self {
        // This colour's OWN alpha is part of the coverage, not something separate
        // from it. `.tint(.red.opacity(0.5))` reaches here through
        // `restingControlFace` as `accent.opacity(focusBorderDim, over: background)`,
        // and reading only the parameter discarded the tint's own translucency
        // outright — silently, because the result is stamped opaque and so never
        // trips the emitter's assertion. Folded in, a half-faded tint gives a
        // subtler face, which is what asking for it means.
        //
        // Exact for the overwhelming case: an opaque source multiplies by 1.
        let coverage = Double(alpha) / 255 * min(1, max(0, opacity))
        // CONSUMES the alpha rather than carrying it: this composites over a
        // surface that is KNOWN, so its answer is a concrete colour and any
        // further alpha would apply the same fade twice. `lerp` interpolates
        // alpha as a fourth channel, which is right for an animation and wrong
        // here, so the result is stamped opaque.
        var result = Self.lerp(self, surface, phase: 1 - coverage)
        result.alpha = .max
        return result
    }

    // Not public. Could be public if an app animating its own colours needs one end spent over a ground without
    // the other.
    /// This colour with a translucent alpha SPENT against `ground` — the bright
    /// end of a focus breath.
    ///
    /// An opaque colour is returned **untouched**. Composited at 1 it would come
    /// back the same, spelling and all, since a blend's ends keep their spelling
    /// (see ``lerp(_:_:phase:)``); this is the short way to that answer. It was
    /// once the only thing keeping `.ansi(.red)` (SGR 31, the terminal's OWN red)
    /// from becoming `38;2;205;0;0` at the bright end of every focus pulse, when a
    /// lerp re-spelled its ends as RGB.
    ///
    /// - Parameter ground: What the breath is drawn on. The dim end must be
    ///   composited over the same colour, or the two ends will not agree.
    @usableFromInline
    package func spendingAlpha(over ground: Color) -> Self {
        isOpaque ? self : opacity(1, over: ground)
    }

    /// The two ends of a breath between a dimmed version of this colour and this
    /// colour itself, **both** spending a translucent alpha against one ground.
    ///
    /// Both ends, together, because a pulse's ends must agree about alpha and
    /// four separate copies of this pair had already drifted apart in exactly the
    /// same way: a dim end through ``opacity(_:over:)``, which consumes the alpha
    /// and stamps the result opaque, beside a bright end that was the colour
    /// itself and carried it. `.tint(.red.opacity(0.5))` then breathed between an
    /// opaque colour and a translucent one — half the cycle honoured, half of it a
    /// debug trap — and no static claim could describe the run, because its alpha
    /// genuinely differed per phase.
    ///
    /// ## A side with no RGB
    ///
    /// Where this colour or `ground` has no RGB (``Color/default``, or the
    /// terminal's own foreground or background before it has reported them), both
    /// ends are the bright one. The dim end is a composite, and a composite with such
    /// a side snaps to the heavier end (see ``opacity(_:over:)``), so at any factor
    /// below ½ the dim end would be the ground itself: not a quieter version of the
    /// mark, but no mark at all, and the breath a blink between the two. Held at its
    /// bright end instead, the breath is a still picture, and a focus cycle between
    /// two equal ends leaves nothing for the run loop to replay.
    ///
    /// - Parameters:
    ///   - factor: How far the quiet end recedes toward `ground` (0–1).
    ///   - ground: What the breath is drawn on — the enclosing surface, not the
    ///     page, wherever a container has painted one.
    /// - Returns: The two ends, or the bright end twice where either side has no RGB.
    public func breathEnds(dimmedTo factor: Double, over ground: Color) -> (dim: Self, bright: Self) {
        let bright = spendingAlpha(over: ground)
        // Asked of the two sides, not of the dim end: a dim end that happens to equal the
        // ground is a real, measured breath toward it. A semantic side has no RGB either,
        // and its composites were already `self` at both ends, so nothing moves for it.
        guard rgbComponents != nil, ground.rgbComponents != nil else { return (bright, bright) }
        return (dim: opacity(factor, over: ground), bright: bright)
    }

    /// The two ends of a breath between two colours chosen apart, as a cycle can draw
    /// them: `dim` and `bright`, or `bright` twice where either has no RGB.
    ///
    /// For a breath that is not one colour dimmed toward its ground, which
    /// ``breathEnds(dimmedTo:over:)`` builds: a switch's track to the accent, a tab's
    /// resting label to the accent, a swatch to the ink that reads on it. A cycle blends
    /// its two ends, and a blend with a side that has no RGB snaps to the heavier end
    /// (see ``lerp(_:_:phase:)``), so such a breath was a hard blink between its ends.
    /// Held at the bright end instead, it is still, as `breathEnds(dimmedTo:over:)`
    /// holds its own.
    ///
    /// Asked of the two ends, not of the palette: two RGB inks breathing over a page
    /// with no RGB are a measured breath, and move.
    ///
    /// A semantic side is left as it is. A blend with one returns `from` at every
    /// phase, so it does not blink.
    package static func breathEnds(dim: Color, bright: Color) -> (dim: Color, bright: Color) {
        if case .semantic = dim.value { return (dim, bright) }
        if case .semantic = bright.value { return (dim, bright) }
        guard dim.rgbComponents != nil, bright.rgbComponents != nil else { return (bright, bright) }
        return (dim, bright)
    }

    /// This colour mixed with another — SwiftUI's spelling of ``lerp(_:_:phase:)``.
    ///
    /// ```swift
    /// let halfway = Color.red.mix(with: .blue, by: 0.5)
    /// ```
    ///
    /// Exactly a two-stop gradient evaluated at `fraction`:
    /// `Gradient(colors: [self, rhs]).color(at: fraction)` is the same colour,
    /// because both are this one interpolation.
    ///
    /// ## The default is `.perceptual`, and a gradient's is not
    ///
    /// That asymmetry is SwiftUI's, kept rather than tidied: a bare
    /// ``Gradient`` interpolates in ``Gradient/ColorSpace/device`` and this
    /// mixes in ``Gradient/ColorSpace/perceptual``. So
    /// `Color.red.mix(with: .blue, by: 0.5)` and
    /// `Gradient(colors: [.red, .blue]).color(at: 0.5)` are NOT the same
    /// colour unless you say so — the first comes out of OKLab, the second out
    /// of encoded sRGB. Pass `in: .device`, or build the gradient with
    /// `colorSpace: .perceptual`, and they agree again.
    ///
    /// ## The ends, and colours with no RGB
    ///
    /// Both spaces follow ``lerp(_:_:phase:)``'s rule. At a fraction of 0 this is
    /// `self` and at 1 `rhs`, as spelled, so a terminal slot stays that slot. A
    /// side with no RGB (``Color/default``, or the terminal's own foreground or
    /// background before it has reported them) cannot be mixed, and the answer is
    /// the heavier end: `self` through ½, `rhs` past it.
    ///
    /// - Parameters:
    ///   - rhs: The colour to mix towards.
    ///   - fraction: How far towards `rhs` (0–1; clamped).
    ///   - colorSpace: Which space to mix in.
    /// - Returns: The mixture: RGB between the ends, an end as it is spelled, the
    ///   heavier end where a side has no RGB, or `self` if either side is
    ///   semantic.
    public func mix(
        with rhs: Color, by fraction: Double,
        in colorSpace: Gradient.ColorSpace = .perceptual
    ) -> Self {
        Self.interpolate(self, rhs, phase: fraction, in: colorSpace)
    }

    /// Two colours blended in a named space — the whole of what
    /// ``Gradient/ColorSpace`` decides.
    ///
    /// `.device` is ``lerp(_:_:phase:)`` exactly, so nothing that does not ask
    /// for a space changes by a byte. `.perceptual` goes through OKLab, where a
    /// straight line between two colours looks like one: the midpoint of red
    /// and blue stops being darker than either end, and blue to yellow stops
    /// passing through grey. Its ends, and a side with no RGB, follow `lerp`'s
    /// rule.
    ///
    /// - Parameters:
    ///   - from: The colour at `0`.
    ///   - to: The colour at `1`.
    ///   - phase: How far between them (0–1; clamped).
    ///   - space: Which space to blend in.
    /// - Returns: The blend: RGB between the ends, an end as it is spelled, the
    ///   heavier end where a side has no RGB, or `from` if either side is semantic.
    package static func interpolate(
        _ from: Color, _ to: Color, phase: Double, in space: Gradient.ColorSpace
    ) -> Color {
        guard space.isPerceptual else { return lerp(from, to, phase: phase) }
        let clamped = min(1, max(0, phase))
        let fromRGB: RGBTriple
        let toRGB: RGBTriple
        switch blendEnds(from, to, phase: clamped) {
        case .unresolved: return from
        case .decided(let answer): return answer
        case .mix(let lhs, let rhs): (fromRGB, toRGB) = (lhs, rhs)
        }
        let start = oklab(red: fromRGB.red, green: fromRGB.green, blue: fromRGB.blue)
        let end = oklab(red: toRGB.red, green: toRGB.green, blue: toRGB.blue)
        let blended = fromOKLab(
            l: start.l + (end.l - start.l) * clamped,
            a: start.a + (end.a - start.a) * clamped,
            b: start.b + (end.b - start.b) * clamped)
        var result = Self.rgb(blended.red, blended.green, blended.blue)
        // The fourth channel, interpolated linearly — alpha has no perceptual
        // space of its own, and OKLab has nothing to say about it. Both arms of
        // this function therefore agree about alpha even though they disagree
        // about colour, which is what a caller switching `colorSpace` expects.
        result.alpha = mixedByte(from.alpha, to.alpha, phase: clamped)
        return result
    }

    /// Linearly interpolates between two colours.
    ///
    /// Between the ends the result is RGB, mixed in encoded sRGB. The ends
    /// themselves come back as they are spelled: at phase 0 this is `from` and
    /// at 1 it is `to`, so `Color.lerp(.ansi(.red), x, phase: 0)` is still
    /// SGR 31, the terminal's own red, and not the RGB it measures as. Two equal
    /// colours keep their spelling at every phase, with only the alpha
    /// interpolated.
    ///
    /// A colour with no RGB (``Color/default``, or the terminal's own foreground
    /// or background before it has reported them) has nothing to mix: the
    /// terminal decides what it paints. A blend with such a side takes the
    /// heavier end instead, `from` through phase ½ and `to` past it, whole. The
    /// tie goes to `from`. A semantic (unresolved) side returns `from` at every
    /// phase.
    ///
    /// Used by the breathing focus indicator to smoothly fade between
    /// a dimmed and a full-brightness accent colour.
    ///
    /// ## Rounding
    ///
    /// To nearest, because that is the answer with the smallest average error —
    /// truncating biases every channel of every blend down by half a unit, and
    /// a "dim" derived by blending toward the background is therefore always a
    /// shade darker than it was asked to be. It also agreed with nothing else:
    /// `encodedChannel`, which is where the perceptual path and the
    /// linear-light compositing path both come out, has always rounded. Two
    /// answers to the same question was the only reason for the difference.
    ///
    /// - Parameters:
    ///   - from: The start colour (returned when `phase` is 0).
    ///   - to: The end colour (returned when `phase` is 1).
    ///   - phase: The interpolation factor (0–1, clamped; a `phase` of NaN
    ///     reads as 0).
    /// - Returns: The interpolated color: RGB between the ends, an end as it is
    ///   spelled, or the heavier end where a side has no RGB.
    public static func lerp(_ from: Color, _ to: Color, phase: Double) -> Color {
        let clamped = min(1, max(0, phase))
        let fromRGB: RGBTriple
        let toRGB: RGBTriple
        switch blendEnds(from, to, phase: clamped) {
        case .unresolved: return from
        case .decided(let answer): return answer
        case .mix(let start, let end): (fromRGB, toRGB) = (start, end)
        }

        var result = Self.rgb(
            mixedByte(fromRGB.red, toRGB.red, phase: clamped),
            mixedByte(fromRGB.green, toRGB.green, phase: clamped),
            mixedByte(fromRGB.blue, toRGB.blue, phase: clamped))
        // Alpha is a fourth channel and interpolates like the others. Both colour
        // animators go through here, so this is what makes a `withAnimation` fade
        // of a colour's own opacity work rather than snap.
        result.alpha = mixedByte(from.alpha, to.alpha, phase: clamped)
        return result
    }
}

// MARK: - Blend Ends

extension Color {
    /// One colour's RGB, as ``rgbComponents`` answers it.
    typealias RGBTriple = (red: UInt8, green: UInt8, blue: UInt8)

    /// What ``blendEnds(_:_:phase:)`` found.
    enum BlendEnds {
        /// A side is semantic: there is nothing to blend until a palette resolves
        /// it, and each blend keeps its own answer for that.
        case unresolved
        /// The ends are the answer, spelled as they are.
        case decided(Color)
        /// Mix these two.
        case mix(RGBTriple, RGBTriple)
    }

    /// What a blend of `from` toward `to` is when its ends decide it, or the two
    /// RGB triples to mix when they do not.
    ///
    /// One rule for ``lerp(_:_:phase:)``, ``interpolate(_:_:phase:in:)`` and
    /// ``compositing(_:over:)``, and so for ``opacity(_:over:)``, ``mix(with:by:in:)``
    /// and every gradient. In order:
    ///
    /// 1. Two `.rgb` ends mix, and nothing below is asked. Their arithmetic is what
    ///    it always was, byte for byte.
    /// 2. A `.semantic` side is `.unresolved`.
    /// 3. Equal ends are that colour, at the alpha between theirs.
    /// 4. Phase 0 is `from` and phase 1 is `to`, as spelled. A blend that is an end
    ///    has nothing to re-spell: a lerp of `.ansi(.red)` at 0 used to come back as
    ///    the RGB it measures as, a different colour on any terminal whose palette
    ///    is not xterm's.
    /// 5. A side with no RGB snaps: `from` through phase ½, `to` past it, whole,
    ///    alpha and all. The terminal decides what such a colour paints and has not
    ///    said, so there is no colour between the two to show. The tie goes to
    ///    `from`, which makes `opacity(0.5, over:)` keep the colour, as the
    ///    compositor's glyph contest keeps the source's glyph at ½.
    /// 6. Otherwise the two measured triples mix.
    ///
    /// - Parameter clamped: The phase, already clamped to 0…1.
    static func blendEnds(_ from: Color, _ to: Color, phase clamped: Double) -> BlendEnds {
        if case .rgb(let red, let green, let blue) = from.value,
            case .rgb(let toRed, let toGreen, let toBlue) = to.value
        {
            return .mix((red, green, blue), (toRed, toGreen, toBlue))
        }
        if case .semantic = from.value { return .unresolved }
        if case .semantic = to.value { return .unresolved }
        if from.value == to.value {
            var kept = from
            kept.alpha = mixedByte(from.alpha, to.alpha, phase: clamped)
            return .decided(kept)
        }
        if clamped == 0 { return .decided(from) }
        if clamped == 1 { return .decided(to) }
        guard let fromRGB = from.rgbComponents, let toRGB = to.rgbComponents else {
            return .decided(clamped <= 0.5 ? from : to)
        }
        return .mix(fromRGB, toRGB)
    }

    /// One channel `phase` of the way from `start` to `end`, rounded to nearest.
    ///
    /// Clamped as well as rounded: the arithmetic cannot leave 0…255 for a phase in
    /// 0…1, but `UInt8(_: Double)` traps if it ever did, and a trap is not an
    /// acceptable answer to a rounding question.
    static func mixedByte(_ start: UInt8, _ end: UInt8, phase clamped: Double) -> UInt8 {
        let value = Double(start) + (Double(end) - Double(start)) * clamped
        return UInt8.clampedByte(value)
    }
}

// MARK: - Internal Helpers

extension Color {
    /// Converts a 256-color palette index to RGB values.
    ///
    /// - Indices 0–15: the sixteen ANSI slots, at xterm's values. This is xterm's
    ///   table, not what a slot measures as: `rgbComponents` reads the terminal's
    ///   report for those, or has none
    /// - Indices 16–231: 6×6×6 colour cube
    /// - Indices 232–255: greyscale ramp
    package static func palette256ToRGB(_ index: UInt8) -> (red: UInt8, green: UInt8, blue: UInt8) {
        switch index {
        case 0...15:
            // A slot's raw value is its index, so every index here is a slot.
            guard let slot = ANSIColor(rawValue: index) else { return (0, 0, 0) }
            return slot.xtermRGB
        case 16...231:
            // 6×6×6 color cube: index = 16 + 36*r + 6*g + b (each 0–5)
            let cubeIndex = index - 16
            let cubeRed = cubeIndex / 36
            let cubeGreen = (cubeIndex % 36) / 6
            let cubeBlue = cubeIndex % 6
            func cubeChannel(_ cube: UInt8) -> UInt8 { cube == 0 ? 0 : UInt8(55 + Int(cube) * 40) }
            return (cubeChannel(cubeRed), cubeChannel(cubeGreen), cubeChannel(cubeBlue))
        default:
            // Grayscale ramp: 232–255 → 8, 18, 28, ..., 238
            let gray = UInt8(8 + Int(index - 232) * 10)
            return (gray, gray, gray)
        }
    }
}

// MARK: - Private Helpers

extension Color {
    /// Adjusts a colour's lightness by a relative percentage in HSL space.
    ///
    /// Positive values lighten (move toward 100), negative values darken
    /// (move toward 0). The adjustment is **relative** to the current position:
    ///
    /// - Lighten: `newLightness = lightness + (100 − lightness) × percentage`
    /// - Darken:  `newLightness = lightness × (1 − |percentage|)`
    ///
    /// This means 0.5 always moves halfway to the target extreme, regardless
    /// of the starting lightness. Hue and saturation are preserved.
    ///
    /// - Parameter percentage: The relative adjustment (−1 to 1).
    /// - Returns: The adjusted colour as HSL at this colour's alpha, or self if
    ///   semantic (unresolved).
    fileprivate func adjusted(by percentage: Double) -> Self {
        guard !percentage.isNaN, let (red, green, blue) = rgbComponents else {
            return self
        }

        let (hue, saturation, lightness) = Self.rgbToHSL(red: red, green: green, blue: blue)
        let clamped = min(1.0, max(-1.0, percentage))

        let newLightness: Double
        if clamped >= 0 {
            // Lighten: move toward 100
            newLightness = lightness + (100.0 - lightness) * clamped
        } else {
            // Darken: move toward 0
            newLightness = lightness * (1.0 + clamped)
        }

        // Carried, not composed: a lightness step is the same ink re-spelled, so
        // `Color.red.opacity(0.5).lighter()` is as faded as what it started from.
        // `Self.hsl` is a factory that never sees `self` and builds at 255, so
        // without this the alpha was not decided away but unreachable — and an
        // opaque result trips no emitter assertion, so the fade vanished silently.
        // §39 answered this same step for `Palette.scaled(_:by:)`. A semantic
        // colour never gets here: the guard above hands it back whole.
        return Self.hsl(hue, saturation, min(100, max(0, newLightness))).carryingAlpha(of: self)
    }
}
