//  🖥️ TUI — A Terminal UI framework for Swift
//  DeviceEnvironment.swift
//
//  The environment values that describe the device and the user's display
//  settings: scale, contrast, size class, type size, layout direction. A
//  terminal fixes most of them, and every default here is what SwiftUI itself
//  reports on macOS, read off a SwiftUI build (macOS 15.8, 2026-10-03) rather
//  than assumed — except the size classes, which follow the terminal's size
//  as they would an iPhone's screen (deviation E6, at the end of this file).
//
//  Whether each one can be WRITTEN follows one rule: a write compiles only if
//  TUI honours it the way SwiftUI on macOS does. Where macOS's own views
//  ignore a write — a dynamic type size, a display scale — so do
//  TUI's, the value is a channel the app's own views can read, and it is
//  settable. Where macOS's views would change what they draw and TUI's
//  cannot yet — a right-to-left layout, a bolder legibility weight — the value
//  is read-only, so the write fails to compile instead of being ignored.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

// MARK: - The value types

/// The contrast the user has asked the colour scheme to have.
public enum ColorSchemeContrast: Hashable, CaseIterable, Sendable {
    /// SwiftUI's standard contrast.
    case standard

    /// The increased contrast an accessibility setting asks for.
    case increased
}

/// The font weight an accessibility setting asks text to be drawn at.
public enum LegibilityWeight: Hashable, Sendable {
    /// Text at its own weight.
    case regular

    /// Text a weight heavier than it asks for.
    case bold
}

/// The direction in which a layout runs.
public enum LayoutDirection: Hashable, CaseIterable, Sendable {
    /// Left to right: leading is the left edge.
    case leftToRight

    /// Right to left: leading is the right edge.
    case rightToLeft
}

/// A rough measure of how much room a view has: tight or roomy.
///
/// The terminal's size sets it: narrower than 80 columns or shorter than 24
/// rows is ``compact`` in that direction.
public enum UserInterfaceSizeClass: Hashable, Sendable {
    /// Tight for space.
    case compact

    /// Room to spare.
    case regular
}

// `Comparable` synthesized, the cases in declaration order: an explicit `<` is one more overload in every
// `a < b` an importer type-checks, and a synthesized one is none (Q-API-1, 2026-12-13).
/// A Dynamic Type size, the text size a user has asked for, smallest first.
public enum DynamicTypeSize: Hashable, Comparable, CaseIterable, Sendable {
    /// An extra small size.
    case xSmall
    /// A small size.
    case small
    /// A medium size.
    case medium
    /// A large size — the default.
    case large
    /// An extra large size.
    case xLarge
    /// An extra extra large size.
    case xxLarge
    /// An extra extra extra large size.
    case xxxLarge
    /// The first accessibility size.
    case accessibility1
    /// The second accessibility size.
    case accessibility2
    /// The third accessibility size.
    case accessibility3
    /// The fourth accessibility size.
    case accessibility4
    /// The fifth accessibility size.
    case accessibility5

    /// Whether this is one of the five accessibility sizes.
    public var isAccessibilitySize: Bool {
        self >= .accessibility1
    }

    /// The size's position from the smallest, for measuring how far apart two are.
    private var ordinal: Int {
        Self.allCases.firstIndex(of: self) ?? 0
    }

    /// The size in `range` closest to this one: this size if the range holds
    /// it, else the nearest bound.
    func clamped<R: RangeExpression>(to range: R) -> Self where R.Bound == Self {
        if range.contains(self) { return self }
        return Self.allCases.filter { range.contains($0) }
            .min { abs($0.ordinal - ordinal) < abs($1.ordinal - ordinal) } ?? self
    }
}

// MARK: - Keys

// MARK: - The values

extension EnvironmentValues {
    private struct ColorSchemeContrastKey: EnvironmentKey {
        static let defaultValue = ColorSchemeContrast.standard
    }

    // Owner's ruling P5 (c): Increase contrast read as Reduce Motion is.
    /// The contrast of the colour scheme: ``ColorSchemeContrast/increased``
    /// where the user asked for more, ``ColorSchemeContrast/standard`` — macOS's
    /// answer under the default setting — otherwise.
    ///
    /// A terminal reports no contrast setting, so the ask is the user's
    /// `TUI_INCREASE_CONTRAST=1` in the environment the app runs in, or the
    /// host's Increase contrast (GNOME's high contrast) where TUI is sure the
    /// user is at this machine, as for
    /// ``EnvironmentValues/accessibilityReduceMotion``.
    /// TUI's own drawing does not change with it: its palettes hold their
    /// contrast floors either way. Read-only, as in SwiftUI;
    /// `_colorSchemeContrast` writes it, as SwiftUI's does.
    public package(set) var colorSchemeContrast: ColorSchemeContrast {
        get { self[ColorSchemeContrastKey.self] }
        set { self[ColorSchemeContrastKey.self] = newValue }
    }

    /// ``colorSchemeContrast``, writable — SwiftUI's `_colorSchemeContrast`,
    /// for `.environment(_:_:)` in a preview or a test.
    public var _colorSchemeContrast: ColorSchemeContrast {
        get { colorSchemeContrast }
        set { colorSchemeContrast = newValue }
    }

    private struct DisplayScaleKey: EnvironmentKey {
        static let defaultValue: CGFloat = 1
    }

    /// The display scale, `1` unless something sets it.
    ///
    /// A cell is TUI's unit and there are no points to scale, so nothing
    /// TUI draws reads this — which is also what SwiftUI on macOS does with a
    /// written scale for text. It is settable so an app's own views can be told
    /// one.
    public var displayScale: CGFloat {
        get { self[DisplayScaleKey.self] }
        set { self[DisplayScaleKey.self] = newValue }
    }

    // Measurements are `Int`: "SwiftUI compatibility guide" §2.1.
    /// The size of the smallest thing the screen can draw: one cell.
    ///
    /// `Int`, because it is a measurement and TUI measures in whole
    /// cells — so `.frame(height: pixelLength)`, the
    /// hairline idiom, draws a one-row line. Read-only, as in SwiftUI.
    public var pixelLength: Int { 1 }

    private struct DynamicTypeSizeKey: EnvironmentKey {
        static let defaultValue = DynamicTypeSize.large
    }

    // Measured on macOS: a `.body` text under `.accessibility5` is the same
    // width it is under `.xSmall`.
    /// The Dynamic Type size, ``DynamicTypeSize/large`` unless something sets it.
    ///
    /// The terminal owns the font, so no size changes how TUI draws text —
    /// matching SwiftUI on macOS, which ignores it for text too. It is
    /// settable, and ``View/dynamicTypeSize(_:)-(DynamicTypeSize)`` sets it, for
    /// an app's own views to read.
    public var dynamicTypeSize: DynamicTypeSize {
        get { self[DynamicTypeSizeKey.self] }
        set { self[DynamicTypeSizeKey.self] = newValue }
    }

    private struct HorizontalSizeClassKey: EnvironmentKey {
        static let defaultValue: UserInterfaceSizeClass? = .regular
    }

    // A deliberate deviation, E6 in `Documentation/SwiftUI parity/Deliberate
    // deviations from SwiftUI.md` (owner, 2026-12-07); see
    // `init(sizeClassesOfTerminalWidth:height:)` below.
    /// The horizontal size class: ``UserInterfaceSizeClass/compact`` in a
    /// terminal narrower than 80 columns, ``UserInterfaceSizeClass/regular``
    /// otherwise, unless something sets it.
    ///
    /// It follows the terminal as it is resized, and a class written with
    /// `.environment(\.horizontalSizeClass, …)` wins over it. Where it is
    /// compact, TUI's views adapt as they would on a phone: a split view
    /// collapses to a stack and a popover becomes a sheet.
    ///
    /// - Note: Differs from SwiftUI: on macOS both size classes are always
    ///   regular. See <doc:DifferencesFromSwiftUI>.
    public var horizontalSizeClass: UserInterfaceSizeClass? {
        get { self[HorizontalSizeClassKey.self] }
        set { self[HorizontalSizeClassKey.self] = newValue }
    }

    // Made `@usableFromInline` in module split step A3.
    /// `@usableFromInline`, so internal rather than `private`, with its default: the
    /// `@inlinable` accessor reads it.
    @usableFromInline
    struct VerticalSizeClassKey: EnvironmentKey {
        @usableFromInline static let defaultValue: UserInterfaceSizeClass? = .regular
    }

    // A deliberate deviation, E6 (owner, 2026-12-07), as for
    // `horizontalSizeClass`.
    /// The vertical size class: ``UserInterfaceSizeClass/compact`` in a
    /// terminal shorter than 24 rows, ``UserInterfaceSizeClass/regular``
    /// otherwise, unless something sets it.
    ///
    /// It follows the terminal as it is resized, and a class written with
    /// `.environment(\.verticalSizeClass, …)` wins over it. Where it is
    /// compact, a sheet fills the screen, as it would on a phone held
    /// sideways.
    ///
    /// - Note: Differs from SwiftUI: on macOS both size classes are always
    ///   regular. See <doc:DifferencesFromSwiftUI>.
    @inlinable
    public var verticalSizeClass: UserInterfaceSizeClass? {
        get { self[VerticalSizeClassKey.self] }
        set { self[VerticalSizeClassKey.self] = newValue }
    }

    private struct LuminanceReducedKey: EnvironmentKey {
        static let defaultValue = false
    }

    /// Whether the display is dimmed to save power, as an always-on display is.
    ///
    /// `false` unless something sets it: a terminal is never dimmed by the
    /// system, and nothing TUI draws changes under it — nor does anything
    /// SwiftUI draws on macOS.
    public var isLuminanceReduced: Bool {
        get { self[LuminanceReducedKey.self] }
        set { self[LuminanceReducedKey.self] = newValue }
    }

    /// Whether the system will ask the device's owner to authenticate before
    /// revealing content from behind a system shield: `false`, as on macOS —
    /// a terminal has no such shield. Read-only, as in SwiftUI.
    public var isUserAuthenticationEnabled: Bool { false }

    /// The direction layouts run: always ``LayoutDirection/leftToRight``.
    ///
    /// Read-only, where SwiftUI's is settable: SwiftUI's stacks, alignments and
    /// insets mirror under a right-to-left direction, and TUI's do not yet,
    /// so a write would be accepted and ignored. Leaving the setter out makes it
    /// a compile error instead.
    public var layoutDirection: LayoutDirection { .leftToRight }

    private struct LegibilityWeightKey: EnvironmentKey {
        static let defaultValue: LegibilityWeight? = nil
    }

    // Bold drawn brighter: Terminal compatibility survey.
    // Measured on macOS: light → regular, regular → bold, bold stays bold.
    /// The weight the user has asked text to be drawn at: `nil` unless
    /// something sets it, meaning no preference — macOS's answer under the
    /// default setting, and a terminal reports none.
    ///
    /// Under ``LegibilityWeight/bold`` every piece of text TUI draws is a
    /// tier heavier — faint draws plain, plain draws bold, bold stays bold —
    /// as SwiftUI draws all of its text a weight heavier, control labels
    /// included. A terminal has three weights where a font has nine, so the
    /// step is one of those. What faint means other than a weight — a disabled
    /// control, ``View/dimmed()``, a redacted `.invalidated` figure — is not a
    /// weight, and stays faint; nor does anything that is not text, a border or
    /// a bar, get heavier. Some terminals draw bold as a brighter colour, which
    /// the heavier text inherits.
    public var legibilityWeight: LegibilityWeight? {
        get { self[LegibilityWeightKey.self] }
        set { self[LegibilityWeightKey.self] = newValue }
    }

    /// Whether this device can present a remote immersive space: `false`.
    /// Read-only, as in SwiftUI.
    public var supportsRemoteScenes: Bool { false }
}

// MARK: - Size classes from the terminal's size

// The size classes follow the terminal's size: compact under 80 columns across
// or 24 rows high, regular otherwise. A deliberate deviation from SwiftUI on
// macOS, where both are always `.regular`: the owner's ruling of 2026-12-07
// (the iOS list, question 3), superseding B3's "change no default" of
// 2026-10-12. Recorded as E6 in `Documentation/SwiftUI parity/Deliberate
// deviations from SwiftUI.md`.
extension UserInterfaceSizeClass {
    /// The fewest columns a terminal has for its width to be regular: 80, the
    /// width a terminal opens at, and the width TUI assumes where it knows none
    /// (``EnvironmentValues/terminalWidth``).
    package static let regularTerminalColumns = 80

    /// The fewest rows a terminal has for its height to be regular: 24, for
    /// the same reason (``EnvironmentValues/terminalHeight``).
    package static let regularTerminalRows = 24

    /// The class of a terminal `columns` wide.
    package static func ofTerminal(columns: Int) -> Self {
        columns < regularTerminalColumns ? .compact : .regular
    }

    /// The class of a terminal `rows` high.
    package static func ofTerminal(rows: Int) -> Self {
        rows < regularTerminalRows ? .compact : .regular
    }
}

extension EnvironmentValues {
    /// A root environment with the size classes of a terminal `width` ×
    /// `height` cells, for everything the app writes to go over.
    ///
    /// Holds only a compact class: a regular one is the keys' default, so a
    /// terminal at least 80 × 24 gives an empty environment, and a resize that
    /// crosses neither threshold changes nothing in it.
    package init(sizeClassesOfTerminalWidth width: Int, height: Int) {
        self.init()
        if UserInterfaceSizeClass.ofTerminal(columns: width) == .compact { horizontalSizeClass = .compact }
        if UserInterfaceSizeClass.ofTerminal(rows: height) == .compact { verticalSizeClass = .compact }
    }
}

// MARK: - Modifiers

extension View {
    /// Sets the Dynamic Type size for this view's subtree.
    ///
    /// Nothing TUI draws changes with it — the terminal owns the font — just
    /// as SwiftUI's text on macOS does not; views that read
    /// ``EnvironmentValues/dynamicTypeSize`` see it.
    ///
    /// - Parameter size: The size to set.
    /// - Returns: A view with the size set.
    nonisolated public func dynamicTypeSize(_ size: DynamicTypeSize) -> some View {
        environment(\.dynamicTypeSize, size)
    }

    /// Limits the Dynamic Type size for this view's subtree to a range.
    ///
    /// A size outside the range becomes the nearest size inside it, as in
    /// SwiftUI: under `...DynamicTypeSize.small`, a subtree that would have
    /// been ``DynamicTypeSize/large`` reads ``DynamicTypeSize/small``.
    ///
    /// - Parameter range: The sizes the subtree may have.
    /// - Returns: A view with the size limited to `range`.
    nonisolated public func dynamicTypeSize<T: RangeExpression>(_ range: T) -> some View
    where T.Bound == DynamicTypeSize {
        transformEnvironment(\.dynamicTypeSize) { $0 = $0.clamped(to: range) }
    }
}
