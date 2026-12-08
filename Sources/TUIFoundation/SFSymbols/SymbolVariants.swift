//  🖥️ TUI — A Terminal UI framework for Swift
//  SymbolVariants.swift
//
//  Choosing the filled / enclosed / struck-through cut of an SF Symbol, for a
//  whole subtree at once.
//
//  Cheap here in a way it is not on a raster platform: SF Symbols ships each
//  variant as its OWN NAME, and TUI resolves symbols by name. So a variant is
//  a name transform — "star" + `.circle.fill` is a lookup of "star.circle.fill"
//  — and the 8,466-name baked table already contains 2,454 `.fill` names, 647
//  `.circle.fill`, 271 `.square.fill` and 127 `.slash`.
//
//  Created by Wade Tregaskis
//  License: MIT

// MARK: - SymbolVariants

/// A variant of an SF Symbol — filled, enclosed in a shape, struck through — or
/// a combination.
///
/// Mirrors SwiftUI's `SymbolVariants`. Apply one with
/// ``View/symbolVariant(_:)``; it cascades, so a whole toolbar can switch to
/// filled symbols at once:
///
/// ```swift
/// VStack {
///     Label("Favourite", systemImage: "star")
///     Label("Inbox", systemImage: "tray")
/// }
/// .symbolVariant(.fill)          // star.fill, tray.fill
/// ```
///
/// Variants compose by chaining, and the chain reads the way the symbol is
/// named: `.circle.fill` is `"star.circle.fill"`.
///
/// - Note: When the requested variant does not exist — and many do not;
///   `"person.square.fill"` is absent while `"person.circle.fill"` is present —
///   the variant is drawn without its enclosing shape where that ships, as
///   SwiftUI draws it (`"person.fill"`), and the base symbol where it does
///   not. Falling back beats rendering nothing, and the caller keeps a glyph
///   of the right width either way.
public struct SymbolVariants: Hashable, Sendable {
    /// The enclosing shape, if any. Exclusive: a symbol is in a circle or a
    /// square, never both, and asking for a second one replaces the first.
    private enum Enclosure: Hashable, Sendable {
        case unenclosed
        case circle
        case square
        case rectangle

        /// The name component SF Symbols uses for this shape.
        var nameComponent: String {
            switch self {
            case .unenclosed: ""
            case .circle: ".circle"
            case .square: ".square"
            case .rectangle: ".rectangle"
            }
        }
    }

    private var enclosure: Enclosure
    private var isFilled: Bool
    private var isSlashed: Bool

    private init(enclosure: Enclosure = .unenclosed, filled: Bool = false, slashed: Bool = false) {
        self.enclosure = enclosure
        self.isFilled = filled
        self.isSlashed = slashed
    }

    // MARK: Standard variants

    /// No variant — the symbol as named.
    public static let none = Self()

    /// Enclosed in a circle.
    public static let circle = Self(enclosure: .circle)

    /// Enclosed in a square.
    public static let square = Self(enclosure: .square)

    /// Enclosed in a rectangle.
    public static let rectangle = Self(enclosure: .rectangle)

    /// Filled rather than outlined.
    public static let fill = Self(filled: true)

    /// Struck through with a slash — the conventional "off" or "muted" cut.
    public static let slash = Self(slashed: true)

    // MARK: Chaining

    /// This variant, additionally enclosed in a circle.
    public var circle: Self { adding(enclosure: .circle) }

    /// This variant, additionally enclosed in a square.
    public var square: Self { adding(enclosure: .square) }

    /// This variant, additionally enclosed in a rectangle.
    public var rectangle: Self { adding(enclosure: .rectangle) }

    /// This variant, additionally filled.
    public var fill: Self {
        var copy = self
        copy.isFilled = true
        return copy
    }

    /// This variant, additionally struck through.
    public var slash: Self {
        var copy = self
        copy.isSlashed = true
        return copy
    }

    private func adding(enclosure: Enclosure) -> Self {
        var copy = self
        copy.enclosure = enclosure
        return copy
    }

    // MARK: Queries

    /// Whether this variant includes `other`.
    ///
    /// ``none`` is included by everything: it asks for nothing, so nothing can
    /// fail to provide it.
    ///
    /// - Parameter other: The variant to look for.
    /// - Returns: Whether every component of `other` is present here.
    public func contains(_ other: Self) -> Bool {
        if other.isFilled && !isFilled { return false }
        if other.isSlashed && !isSlashed { return false }
        if other.enclosure != .unenclosed && other.enclosure != enclosure { return false }
        return true
    }

    /// What this variant appends to a symbol's base name.
    ///
    /// The component order is SF Symbols' own, and was read off the shipped name
    /// table rather than assumed: `bell.slash.circle.fill` exists,
    /// `star.fill.circle` and `star.fill.slash` do not. So: slash, then the
    /// enclosing shape, then fill.
    var nameSuffix: String {
        (isSlashed ? ".slash" : "") + enclosure.nameComponent + (isFilled ? ".fill" : "")
    }

    /// What this variant appends without its enclosing shape: the name looked
    /// up where ``nameSuffix``'s does not ship, as SwiftUI looks it up.
    var unenclosedNameSuffix: String {
        (isSlashed ? ".slash" : "") + (isFilled ? ".fill" : "")
    }
}

// MARK: - Environment

private struct SymbolVariantsKey: EnvironmentKey {
    static let defaultValue = SymbolVariants.none
}

extension EnvironmentValues {
    /// The SF Symbol variant applied to symbols in this environment. Set via
    /// ``View/symbolVariant(_:)``. Default: ``SymbolVariants/none``.
    public var symbolVariants: SymbolVariants {
        get { self[SymbolVariantsKey.self] }
        set { self[SymbolVariantsKey.self] = newValue }
    }
}

// MARK: - Modifier

extension View {
    /// Applies a variant to the SF Symbols within this view.
    ///
    /// ```swift
    /// Label("Muted", systemImage: "speaker")
    ///     .symbolVariant(.slash)          // speaker.slash
    /// ```
    ///
    /// - Parameter variant: The variant to apply.
    /// - Returns: A view whose symbols use the variant.
    nonisolated public func symbolVariant(_ variant: SymbolVariants) -> some View {
        environment(\.symbolVariants, variant)
    }
}

// MARK: - Icon

/// The icon half of ``Label/init(_:systemImage:)``, resolved at RENDER time.
///
/// Resolution has to be deferred: the variant lives in the environment, and an
/// initializer cannot read it. So the label stores the symbol's NAME and this
/// view turns it into a glyph while rendering, applying whatever variant is in
/// force at that point in the tree.
///
/// - Important: Framework infrastructure, public only because it appears in
///   ``Label``'s generic signature.
public struct _SymbolIcon {
    /// The base symbol name, without any variant suffix.
    let name: String

    @Environment(\.symbolVariants) private var variants

    /// Whether SF Symbols are drawn here (``EnvironmentValues/drawsSFSymbols``).
    @Environment(\.drawsSFSymbols) private var drawsSFSymbols

    #if canImport(Symbols)
        // Decisions A35.
        /// The pulse or breathe a `symbolEffect` above asks of this glyph;
        /// `nil` almost everywhere. Only where the Symbols
        /// framework is, as the effects are: elsewhere nothing can set it, and
        /// an icon reads nothing more than it did before them.
        @Environment(\.symbolGlyphEffect) private var effect
    #endif

    /// The content and behavior of this view.
    @MainActor public var body: some View {
        // Nothing at all where the symbol would not really draw. ``Label`` never
        // reaches this — it drops the icon *and* its gap up front — but
        // ``Image/init(systemName:)`` IS this view, with no title to fall back
        // to, so the check has to live where the glyph is emitted. Asked of the
        // base name, as ``Label`` asks it: the variant chooses the cut, not
        // whether there is a symbol.
        let drawn = SFSymbol.draws(named: name, drawingSymbols: drawsSFSymbols)
        let glyph = drawn ? Self.glyph(for: name, variants: variants) : ""
        #if canImport(Symbols)
            // One view whether or not an effect is set, not an `if`: a
            // conditional records its branch and allocates a branch identity
            // on every render, for every icon, to serve the rare one with an
            // effect. The glyph view draws a plain `Text` when there is none.
            return _SymbolEffectGlyph(glyph: glyph, effect: glyph.isEmpty ? nil : effect)
        #else
            return Text(verbatim: glyph)
        #endif
    }

    // Probe: `Tools/SwiftUIProbes/Symbol variants on varied names (H-75)/variants.out`.
    /// The glyph for `name` under `variants`, falling back as SwiftUI does:
    /// to the variant without its enclosing shape, then to the base symbol.
    ///
    /// Many combinations simply do not exist — `person.circle.fill` ships,
    /// `person.square.fill` does not — so a miss is ordinary rather than
    /// exceptional, and drawing a nearer cut is much better than drawing
    /// nothing: the label keeps its icon, its width, and its meaning.
    ///
    /// The order is SwiftUI's, measured: on a miss it drops only the
    /// enclosure and keeps slash and fill — `person` + `.square.fill` draws `person.fill`, `star` +
    /// `.slash.square.fill` draws `star.slash.fill`, `person` + `.slash.circle`
    /// draws `person.slash` — and draws the name as written where that misses
    /// too (`speaker.wave.2` + `.slash`). Whether SwiftUI then drops slash or
    /// fill as well the probe does not say (no case it drew needed it), so TUI
    /// goes straight to the name as written there.
    @MainActor static func glyph(for name: String, variants: SymbolVariants) -> String {
        let suffix = variants.nameSuffix
        if !suffix.isEmpty, let varied = SFSymbol.glyph(named: name + suffix) {
            return varied
        }
        let unenclosed = variants.unenclosedNameSuffix
        if unenclosed != suffix, !unenclosed.isEmpty, let varied = SFSymbol.glyph(named: name + unenclosed) {
            return varied
        }
        return SFSymbol.glyph(named: name) ?? ""
    }
}
extension _SymbolIcon: View {}

// MARK: - An icon that draws nothing

extension _SymbolIcon {
    /// Whether `icon` is an SF Symbol that will not draw where
    /// ``EnvironmentValues/drawsSFSymbols`` is `drawingSymbols`, and so draws
    /// nothing: an `Image(systemName:)` or this view, under any wrappers that
    /// draw their content unchanged (`.foregroundStyle`, `.symbolVariant`, an
    /// environment value — `DrawsContentUnchanged`).
    ///
    /// What ``Label``'s builder-spelled icon is asked, so `.iconOnly` shows the
    /// title in its place, as it does for ``Label/init(_:systemImage:)-(LocalizedStringKey,_)``.
    /// Asked of the base name, as ``body`` asks it. Any other icon — text, a
    /// picture, a stack, a wrapper that draws more than its content — counts
    /// as drawing something: only a symbol is known to vanish.
    ///
    /// The label's own value of `drawingSymbols`, not one a wrapper between it
    /// and the image sets: an `.environment(\.drawsSFSymbols, _:)` there is a
    /// wrapper this walk passes through, so the label and its icon could
    /// disagree. Set it on the label, or above it.
    @MainActor package static func drawsNothing(asIcon icon: any View, drawingSymbols: Bool) -> Bool {
        var current = icon
        while true {
            if let symbol = current as? _SymbolIcon {
                return !SFSymbol.draws(named: symbol.name, drawingSymbols: drawingSymbols)
            }
            if let image = current as? Image {
                guard case .symbol(let name) = image.content else { return false }
                return !SFSymbol.draws(named: name, drawingSymbols: drawingSymbols)
            }
            guard let wrapper = current as? any DrawsContentUnchanged else { return false }
            current = wrapper.wrappedContent
        }
    }
}

// MARK: - Environment without reflection

@MainActor extension _SymbolIcon: ResolvesOwnEnvironment {
    package func resolveOwnEnvironment(_ environment: EnvironmentValues) {
        _variants.resolveEnvironment(environment)
        _drawsSFSymbols.resolveEnvironment(environment)
        #if canImport(Symbols)
            _effect.resolveEnvironment(environment)
        #endif
    }
}
