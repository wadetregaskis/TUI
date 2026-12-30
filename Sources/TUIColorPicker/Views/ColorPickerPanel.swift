//  🖥️ TUI — A Terminal UI framework for Swift
//  ColorPickerPanel.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUICore
import TUIFoundation
import TUIStyling

// MARK: - Color Picker Panel

/// The full, modal colour editor — the terminal analogue of macOS's colour
/// panel. Where ``ColorPicker`` is a compact inline editor, this is the rich
/// surface: a live preview, tabs for the RGB / HSL / HSB / CMYK colour models
/// (one labelled ``Slider`` per channel), a tab of the palette's **semantic**
/// roles, and a tab showing the whole **256-colour** terminal palette as a
/// grid.
///
/// Like SwiftUI's colour panel it edits the bound ``Color`` **live** — every
/// change writes straight through `selection`, so a preview elsewhere updates
/// as you drag. **Done** keeps the result; **Cancel** — or any other
/// dismissal, `Esc` included — restores the colour the dialog opened with.
///
/// Present it with a `.modal`, which centres it on the screen and dims
/// everything behind it wherever it is attached:
///
/// ```swift
/// @State private var colour: Color = .rgb(80, 160, 255)
/// @State private var editing = false
///
/// Button("Edit colour…") { editing = true }
///     .modal(isPresented: $editing) {
///         ColorPickerPanel("Accent", selection: $colour, isPresented: $editing)
///     }
/// ```
///
/// Each channel edit rewrites `selection` as the corresponding concrete colour
/// (`.rgb`, or `.hsl` / `.hsb` / `.cmyk`, which all resolve to RGB). A non-RGB
/// input is read as its RGB: a 256-palette colour as xterm's value for its
/// index, and one of the terminal's sixteen slots as the colour the terminal
/// reported for it, or xterm's value while it has reported none;
/// a semantic colour has no fixed RGB and reads as black until edited.
public struct ColorPickerPanel {
    /// The title the app gave, or `nil` for TUI's own word for colour,
    /// read where the panel is drawn (``init(selection:supportsOpacity:isPresented:)``).
    private let title: String?
    private let titleSource: LocalizedTextSource?
    private let selection: Binding<Color>
    private let supportsOpacity: Bool
    private let isPresented: Binding<Bool>

    /// Which tab is currently showing.
    @State private var mode: Mode = .rgb

    /// Resolves a semantic ``selection`` to concrete RGB for the read-out.
    @Environment(\.palette) private var palette

    /// The language a subtree's `\.locale` names, which the default title is
    /// read in.
    @Environment(\.stringLanguage) private var language
    @Environment(\.locale) private var locale

    // Not public. Could be public, with a parameter that chooses the panel's tabs or the one it opens on, if an
    // app needs that.
    /// The editor tabs. The tabs' titles are TUI's words for them, in the
    /// app's language; `rawValue` is the English.
    package enum Mode: String, CaseIterable, Sendable {
        case rgb = "RGB"
        case hsl = "HSL"
        case hsb = "HSB"
        case cmyk = "CMYK"
        case semantic = "Semantic"
        case palette256 = "256"
        case greyscale = "Greyscale"
        case named = "Named"
        case webSafe = "Web Safe"
        case crayons = "Crayons"

        /// The channels of this colour model: a one-letter label and the
        /// slider's upper bound (the lower bound is always 0). Empty for tabs
        /// that aren't channel editors (``semantic``, ``palette256``).
        var channels: [(label: String, upperBound: Double)] {
            switch self {
            case .rgb: [("R", 255), ("G", 255), ("B", 255)]
            case .hsl: [("H", 360), ("S", 100), ("L", 100)]
            case .hsb: [("H", 360), ("S", 100), ("B", 100)]
            case .cmyk: [("C", 100), ("M", 100), ("Y", 100), ("K", 100)]
            case .semantic, .palette256, .greyscale, .named, .webSafe, .crayons: []
            }
        }
    }

    /// Creates a colour-picker panel with a localised title.
    ///
    /// A string **literal** binds here, so it is a lookup key — see
    /// ``LocalizedStringKey``. The title is not defaulted in this overload, or
    /// the two would be ambiguous where it is omitted.
    ///
    /// - Parameters:
    ///   - titleKey: The key for the dialog title.
    ///   - selection: The colour to edit. Rewritten live on every change;
    ///     restored to the opening value on Cancel / `Esc`.
    ///   - supportsOpacity: Whether the panel offers an opacity row. SwiftUI's
    ///     default, `true`.
    ///   - isPresented: Bound to the presenting `.modal`; Done and Cancel set
    ///     it false.
    public init(
        _ titleKey: LocalizedStringKey,
        selection: Binding<Color>,
        supportsOpacity: Bool = true,
        isPresented: Binding<Bool>
    ) {
        let resolved = titleKey.resolvedLocalizedTitle
        self.init(
            resolvedTitle: resolved.plain, titleSource: resolved.source, selection: selection,
            supportsOpacity: supportsOpacity, isPresented: isPresented)
    }

    /// Creates a colour-picker panel titled as written.
    ///
    /// Generic over `StringProtocol`, which is both SwiftUI's own spelling and
    /// what keeps a *literal* binding to the key overload above — see
    /// ``LocalizedStringKey`` for why the concrete-`String` spelling does not.
    /// A generic parameter cannot carry a default, so the defaulted title lives
    /// in ``init(selection:supportsOpacity:isPresented:)`` instead of here.
    ///
    /// - Parameters:
    ///   - title: The dialog title.
    ///   - selection: The colour to edit. Rewritten live on every change;
    ///     restored to the opening value on Cancel / `Esc`.
    ///   - supportsOpacity: Whether the panel offers an opacity row. SwiftUI's
    ///     default, `true`.
    ///   - isPresented: Bound to the presenting `.modal`; Done and Cancel set
    ///     it false.
    @_disfavoredOverload
    public init<S: StringProtocol>(
        _ title: S,
        selection: Binding<Color>,
        supportsOpacity: Bool = true,
        isPresented: Binding<Bool>
    ) {
        self.init(
            resolvedTitle: String(title), selection: selection, supportsOpacity: supportsOpacity,
            isPresented: isPresented)
    }

    /// The one initialiser the others forward to; a `nil` title is TUI's.
    private init(
        resolvedTitle: String?, titleSource: LocalizedTextSource? = nil, selection: Binding<Color>,
        supportsOpacity: Bool, isPresented: Binding<Bool>
    ) {
        self.title = resolvedTitle
        self.titleSource = titleSource
        self.selection = selection
        self.supportsOpacity = supportsOpacity
        self.isPresented = isPresented
    }

    /// Creates a colour-picker panel titled with TUI's word for colour —
    /// "Colour" in English, "Farbe" in German — in the app's language, or the
    /// language a subtree's `\.locale` names.
    ///
    /// The title's default lives here rather than on either titled overload:
    /// neither of those can carry it — a generic parameter cannot have a
    /// default, and defaulting the ``LocalizedStringKey`` one would make the
    /// two ambiguous wherever the title is omitted.
    ///
    /// - Parameters:
    ///   - selection: The colour to edit. Rewritten live on every change;
    ///     restored to the opening value on Cancel / `Esc`.
    ///   - supportsOpacity: Whether the panel offers an opacity row. SwiftUI's
    ///     default, `true`.
    ///   - isPresented: Bound to the presenting `.modal`; Done and Cancel set
    ///     it false.
    public init(
        selection: Binding<Color>,
        supportsOpacity: Bool = true,
        isPresented: Binding<Bool>
    ) {
        self.init(resolvedTitle: nil, selection: selection, supportsOpacity: supportsOpacity, isPresented: isPresented)
    }

    /// The views that make up this one.
    @MainActor @ViewBuilder public var body: some View {
        let panelTitle = titleSource?.relocalizedWords(language: language, locale: locale) ?? title
        _EditorPanelChrome(
            title: panelTitle ?? LocalizationKey.ColorPicker.title.word(in: language), edited: selection, isPresented: isPresented
        ) {
            _ColorPickerBody(selection: selection, supportsOpacity: supportsOpacity)
        }
    }
}
extension ColorPickerPanel: View {}

// MARK: - Pure helpers (parsing, conversions, read-outs)

@MainActor extension ColorPickerPanel {
    /// The palette roles offered on the semantic tab (see
    /// ``_ColorPickerBody``'s semantic editor for why selections snapshot the
    /// concrete colour rather than the semantic reference).
    ///
    /// The names are localisation KEYS, resolved where the row is built: a
    /// `String`-typed name could only ever bind the verbatim initialiser, so
    /// the nine roles read in English in every language.
    static let semanticColors: [(name: String, color: Color)] = [
        ("label.foreground", .palette.foreground),
        ("label.secondary", .palette.foregroundSecondary),
        ("label.accent", .palette.accent),
        ("label.success", .palette.success),
        ("label.warning", .palette.warning),
        ("label.error", .palette.error),
        ("label.info", .palette.info),
        ("label.border", .palette.border),
        ("label.background", .palette.background),
    ]

    /// Parses a typed/pasted channel value: reads the number in it, clamps to
    /// `range` (no digits → the lower bound; out of range → the nearer bound).
    /// Pure; tested.
    static func channelValue(parsing text: String, into range: ClosedRange<Double>) -> Double {
        let parsed = typedNumber(text) ?? range.lowerBound
        return max(range.lowerBound, min(range.upperBound, parsed))
    }

    /// Parses a typed/pasted percentage into a channel value: reads the number
    /// in it, clamps the percentage to 0…100, then scales to `upperBound`. Pure;
    /// tested.
    static func channelValue(parsingPercent text: String, upperBound: Double) -> Double {
        let percent = typedNumber(text) ?? 0
        return max(0, min(100, percent)) / 100 * upperBound
    }

    // macOS's colour panel measured 2026-11-22.
    /// The number typed in `text`, or `nil` where it holds no digit: its digits
    /// read by value, in any script, and a fraction after the first decimal
    /// separator; anything else — a `%`, a `°`, a space, a stray letter — passes
    /// over.
    ///
    /// By value because "٥٠" and "５０" are fifty: the filter this replaces kept
    /// every `isNumber` character ("½" and "Ⅷ" too) and handed them to `Double`,
    /// which reads ASCII alone, and the field went to its maximum.
    ///
    /// Fractions are taken, as macOS's colour panel takes them in every channel
    /// field (measured: "12.5" is 12.5/255 in an RGB field and 12.5%
    /// in an HSB one); the filter dropped the point, and "12.5" read as 125.
    /// Any of `decimalSeparators` starts the fraction, whatever the locale:
    /// no channel reaches a thousand, so none can be a grouping separator.
    static func typedNumber(_ text: String) -> Double? {
        var digits = 0.0
        var fractionDigits: Int?
        var sawDigit = false
        for character in text {
            if let digit = character.positionalDigitValue {
                sawDigit = true
                if let existing = fractionDigits {
                    if existing >= 18 { continue }
                    fractionDigits = existing + 1
                } else if digits >= 1e18 {
                    digits = 1e18
                    continue
                }
                digits = digits * 10 + Double(digit)
            } else if fractionDigits == nil, decimalSeparators.contains(character) {
                fractionDigits = 0
            }
        }
        guard sawDigit else { return nil }
        // One division at the end, so "12.5" is 125 / 10 — exactly 12.5 —
        // rather than a sum of tenths.
        return digits / pow(10, Double(fractionDigits ?? 0))
    }

    /// The characters that start a typed number's fraction: the full stop, the
    /// comma, and the Arabic decimal separator, U+066B.
    static let decimalSeparators: Set<Character> = [".", ",", "\u{066B}"]

    /// Parses a typed/pasted hex value (`0x…`, `#…`, or bare hex digits) into a
    /// `0…255` channel value, returning `nil` when no hex digits follow any
    /// prefix so live edits like `"0x"` do not slam a channel to zero. Pure; tested.
    static func parsedHexChannel(_ text: String) -> Double? {
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed.hasPrefix("0x") {
            trimmed.removeFirst(2)
        } else if trimmed.hasPrefix("#") {
            trimmed.removeFirst()
        }
        guard trimmed.contains(where: \.isHexDigit) else { return nil }
        // Capped as it accumulates, so a long paste cannot overflow.
        let value = trimmed.compactMap(\.hexDigitValue).reduce(0) { min($0 * 16 + $1, 256) }
        return Double(max(0, min(255, value)))
    }

    /// Parses a typed/pasted hex value (optionally `0x`/`#`-prefixed) into a
    /// 0…255 channel value: reads the hex digits by value (full-width ones
    /// too, as `Character.hexDigitValue` does), clamps. Pure; tested.
    static func channelValue(parsingHex text: String) -> Double {
        parsedHexChannel(text) ?? 0
    }

    // MARK: - Channel conversions
    //
    // The stateful ``_ChannelEditor`` seeds its sliders from the current colour
    // with ``channelValue(of:mode:index:)`` and pushes edits back through
    // ``color(from:mode:)`` — a one-way build from the *full* channel set. That
    // avoids the stateless round-trip's re-canonicalisation: an over-determined
    // model (CMYK, or HSL/HSB hue on a desaturated colour) keeps the exact
    // values you typed instead of being re-derived from the resulting RGB.

    /// Reads channel `index` of `color` in `mode`. Pure; unit-tested.
    static func channelValue(of color: Color, mode: Mode, index: Int) -> Double {
        let c = color.estimatedRGB ?? (0, 0, 0)
        switch mode {
        case .rgb:
            return Double([c.red, c.green, c.blue][index])
        case .hsl:
            let h = Color.rgbToHSL(red: c.red, green: c.green, blue: c.blue)
            return [h.hue, h.saturation, h.lightness][index]
        case .hsb:
            let h = Color.rgbToHSB(red: c.red, green: c.green, blue: c.blue)
            return [h.hue, h.saturation, h.brightness][index]
        case .cmyk:
            let k = Color.rgbToCMYK(red: c.red, green: c.green, blue: c.blue)
            return [k.cyan, k.magenta, k.yellow, k.black][index]
        case .semantic, .palette256, .greyscale, .named, .webSafe, .crayons:
            return 0  // no numeric channels; these tabs edit selection directly
        }
    }

    /// Builds a colour directly from a full set of `mode` channel values — the
    /// one-way push used by ``_ChannelEditor``. Unlike a read-modify-write
    /// round-trip it does not read any channel back out of the current colour,
    /// so over-determined models keep the exact values supplied: CMYK with
    /// `K=100` still carries its C/M/Y, equal C/M/Y don't collapse into `K`, and
    /// HSL/HSB hue survives a zero-saturation colour. Missing entries read as 0.
    /// Pure; unit-tested.
    static func color(from channels: [Double], mode: Mode) -> Color {
        func at(_ i: Int) -> Double { channels.indices.contains(i) ? channels[i] : 0 }
        // swiftlint:disable framework_colour_literal - content: the colour being edited, from its channels
        switch mode {
        case .rgb:
            let byte = { (v: Double) in v.isFinite ? UInt8.clampedByte(v) : UInt8(0) }
            return .rgb(byte(at(0)), byte(at(1)), byte(at(2)))
        case .hsl:
            return .hsl(at(0), at(1), at(2))
        case .hsb:
            return .hsb(at(0), at(1), at(2))
        case .cmyk:
            return .cmyk(at(0), at(1), at(2), at(3))
        case .semantic, .palette256, .greyscale, .named, .webSafe, .crayons:
            return .rgb(0, 0, 0)  // channelless tabs edit selection directly; unreachable here
        }
        // swiftlint:enable framework_colour_literal
    }

    // MARK: - Read-out formatting

    static func hexString(_ components: (red: UInt8, green: UInt8, blue: UInt8)?) -> String {
        guard let c = components else { return "#------" }
        return "#" + [c.red, c.green, c.blue].map { $0.digits(width: 2, radix: 16, uppercase: true) }.joined()
    }

    static func rgbString(_ components: (red: UInt8, green: UInt8, blue: UInt8)?) -> String {
        guard let c = components else { return "rgb(—, —, —)" }
        return "rgb(\(c.red), \(c.green), \(c.blue))"
    }
}

@MainActor extension ColorPickerPanel: ResolvesOwnEnvironment {
    package func resolveOwnEnvironment(_ environment: EnvironmentValues) {
        _palette.resolveEnvironment(environment)
        _language.resolveEnvironment(environment)
        _locale.resolveEnvironment(environment)
    }
}
