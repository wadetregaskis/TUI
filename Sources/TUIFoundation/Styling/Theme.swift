//  🖥️ TUI — A Terminal UI framework for Swift
//  Theme.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUICore
import TUIStyling
import TUIView

// MARK: - Theme

/// A bundle of styling defaults applied together with `.theme(_:)`.
///
/// A theme is **not** a new resolution mechanism — `.theme(_:)` expands into the
/// individual environment settings (palette, appearance, tint, a set of scoped
/// style entries, optional control styles, and indicator animation speeds), so
/// anything applied *closer* to
/// the content still overrides it. It's the convenient way to apply a consistent
/// set of customisations app-wide (or to any subtree).
///
/// ```swift
/// WindowGroup { ContentView() }.theme(.init(palette: AppleTerminalPalette(.ocean)))
/// // …or just one slice deeper:
/// DangerZone().tint(.red)
/// ```
///
/// A theme is not `Sendable`: the button, list and picker styles it holds need
/// not be, as a style may hold the app's model. Make one where it is applied,
/// or keep it in a main-actor property.
public struct Theme {
    /// The base palette.
    public var palette: any Palette
    /// The border appearance.
    public var appearance: Appearance
    /// An optional tint (overrides the palette's accent for the subtree).
    public var tint: Color?
    /// Scoped style entries the theme installs (e.g. "section headers bold",
    /// "default buttons green"). Applied in specificity order so the theme's
    /// more specific entries win over its broader ones; any deeper subtree
    /// modifier still wins by proximity.
    public var styles: [StyleCascade.Entry]
    /// The button style to install, or `nil` to keep the inherited/default style.
    public var buttonStyle: (any ButtonStyle)?
    /// The list style to install, or `nil` to keep the inherited/default style.
    public var listStyle: (any ListStyle)?
    /// The picker style to install, or `nil` to keep the inherited/default style.
    public var pickerStyle: (any PickerStyle)?
    /// How fast the theme's ambient indicators animate, per kind: each entry sets
    /// a speed as ``View/indicatorAnimationSpeed(_:for:)`` does.
    ///
    /// Applied broadest first, the entry naming the most kinds before the ones
    /// naming fewer, so the theme's narrower entries win where they overlap, as its
    /// scoped styles do; entries naming as many kinds apply in the order they are
    /// written. A kind no entry names keeps what it inherited, and a speed set
    /// closer to the content still wins.
    public var indicatorAnimationSpeeds: [IndicatorAnimationSpeeds.Entry]

    /// Makes a theme from a palette, a border appearance, and whichever of the
    /// optional settings it changes; an optional one left out changes nothing.
    public init(
        palette: any Palette,
        appearance: Appearance = .rounded,
        tint: Color? = nil,
        styles: [StyleCascade.Entry] = [],
        buttonStyle: (any ButtonStyle)? = nil,
        listStyle: (any ListStyle)? = nil,
        pickerStyle: (any PickerStyle)? = nil,
        indicatorAnimationSpeeds: [IndicatorAnimationSpeeds.Entry] = []
    ) {
        self.palette = palette
        self.appearance = appearance
        self.tint = tint
        self.styles = styles
        self.buttonStyle = buttonStyle
        self.listStyle = listStyle
        self.pickerStyle = pickerStyle
        self.indicatorAnimationSpeeds = indicatorAnimationSpeeds
    }

    // Not public. Could be public if an app needs a theme's palette with its tint folded in.
    /// The palette with the theme's tint folded into its accent — what the
    /// scene-level `.theme(_:)` applies so out-of-tree surfaces match.
    package var resolvedPalette: any Palette {
        if let tint { return TintedPalette(base: palette, tint: tint) }
        return palette
    }
}

// MARK: - Theme modifier

/// Expands a ``Theme`` into the individual environment settings for its content.
nonisolated package struct ThemeModifier<Content: View>: View {
    package let content: Content
    package let theme: Theme

    package init(content: Content, theme: Theme) {
        self.content = content
        self.theme = theme
    }

    /// Not used during rendering — ``Renderable`` conformance takes priority.
    @MainActor package var body: some View { content }

    // Making every shipped style conform was `3a7c1d27..bbac32c8`. The copy's
    // cost was measured 2026-10-08.
    /// A control style held so it can be compared with the next frame's — what
    /// ``ComparablePalette`` is for a palette, and for the same reason: the slot
    /// holds an existential the compiler cannot promise is `Equatable`, and
    /// ``note(_:_:)`` takes a value it can.
    ///
    /// The TYPE first, which is the cheap rejection; then by VALUE where the
    /// style can answer. The style protocols are public and carry no `Equatable`
    /// refinement — an app writes `struct MyStyle: ButtonStyle` and owes nothing
    /// more — so both halves are live. Every style this package ships conforms.
    ///
    /// A style that cannot answer by value is unequal to everything, as
    /// `StyleChain` holds it, and says so (`PartiallyComparable`): the slot is
    /// then `.incomparable`, and the memos below are declined rather than
    /// cleared every frame. Its type alone used to answer "equal", so a second
    /// style of one type that held something else — a badge, a colour — was
    /// served the buffer the first had drawn.
    ///
    /// The type alone used to be the whole answer, and that was the bug: two
    /// styles of one type then compared equal however differently they draw, so
    /// a style that HOLDS what it draws changed under a memoised subtree with
    /// nothing to notice, and the buffer painted by the one before was served.
    /// The justification for that read "the built-in styles are stateless
    /// singletons distinguished only by their type, so the type IS the value",
    /// which was never true of `_LinkButtonStyle` or `_ColorSwatchButtonStyle`
    /// and says nothing at all about an app's own.
    ///
    /// `Sendable` because ``note(_:_:)`` asks it of what it notes (it says why).
    /// The styles it holds are not, so it is main-actor isolated, which makes a
    /// value type `Sendable` whatever it holds, and its `==` and
    /// ``isComparable`` assert the main actor, which is where the render cache
    /// that asks them always runs.
    ///
    /// `==` converts the property to the `Any` that `isEqual(to:)` takes, a copy
    /// the release build keeps (31 more instructions across `==` and its closure
    /// on Xcode's 6.2.4): this runs once for each style a
    /// theme modifier sets, once for each theme modifier a walk reaches.
    @MainActor private struct ComparableStyle: Equatable, PartiallyComparable {
        /// `Any` rather than a generic parameter bound to
        /// `any ButtonStyle`, and that is load-bearing rather than laziness:
        /// inside a generic whose parameter is an existential, `type(of:)`
        /// answers the EXISTENTIAL metatype — `(any ButtonStyle).self` for every
        /// style alike — so the comparison below would report two unrelated
        /// styles as the same type and lose the floor entirely. Through an
        /// unconstrained existential it answers the dynamic type, which is what
        /// `styleToken(_:)` took before it and why it took it.
        /// (`ThemeStyleMemoTests` swaps two styles that cannot be compared by
        /// value, which is the arm where only the type answers.)
        let style: Any?

        // The same store from each: one existential conversion, the one the
        // call sites made themselves when this took `Any?`, and the spelling is what keeps it that cheap. An initialiser's parameter is
        // OWNED unless it says otherwise, so `init(_ style: (any
        // ButtonStyle)?)` made each call site copy the theme's style to pass
        // it, and the body copy it again into the box and destroy the
        // original; left out of line, Xcode's 6.2.4 `-O` also merged the
        // three into one function. `borrowing` passes the theme's own style
        // and `copy` makes the one copy, and `@inline(__always)` keeps that
        // at the call site: the release object's code is then the same as
        // with `init(_ style: Any?)` but for the source line numbers in its
        // traps (Theme.swift.o, otool, 2026-10-08; the owned spelling made
        // about three more calls per style, inlined or not).
        @inline(__always) init(_ style: borrowing (any ButtonStyle)?) { self.style = copy style }
        @inline(__always) init(_ style: borrowing (any ListStyle)?) { self.style = copy style }
        @inline(__always) init(_ style: borrowing (any PickerStyle)?) { self.style = copy style }

        nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
            MainActor.assumeIsolated {
                switch (lhs.style, rhs.style) {
                case (nil, nil):
                    true
                case (let lhs?, let rhs?):
                    // `isEqual(to:)` opens the first existential so `Self` is
                    // concrete and downcasts the second to it — the type check is
                    // therefore already inside it, and stands alone only for the
                    // style that cannot be compared at all.
                    type(of: lhs) == type(of: rhs)
                        && ((lhs as? any Equatable).map { $0.isEqual(to: rhs) } ?? false)
                default:
                    false
                }
            }
        }

        /// No style, or one that can be compared by value.
        nonisolated var isComparable: Bool {
            MainActor.assumeIsolated {
                guard let style else { return true }
                return style is any Equatable
            }
        }
    }

    @MainActor private func modifiedContext(_ context: RenderContext) -> RenderContext {
        // The same bookkeeping `EnvironmentModifier`, `TintModifier` and
        // `_StyleEnvironmentView` do, and not optional here either. The render
        // memo keys on identity, view value and size and deliberately carries
        // no environment, so a memoized subtree under a `.theme(…)` that
        // CHANGED serves the buffer painted in the old palette — wrong pixels,
        // not merely stale work. A theme driven by `@State` on an ancestor is
        // covered by accident, because that view's own invalidation reaches the
        // subtree; one driven by `@AppStorage`, a cousin's state or a plain box
        // is not.
        //
        // What is noted is the theme's INPUTS, never the `environment.palette`
        // assembled below: with a tint that slot holds a `TintedPalette`, and
        // the tint is noted on a slot of its own, so the BASE palette is the
        // whole of the rest of that question.
        //
        // `note` takes `some Equatable` rather than `Any`, which is the point
        // and not a tidy-up. `noteAppliedEnvironment` answers `.incomparable`
        // for a value it cannot compare, and a slot that has said so never
        // answers `.changed` again, so dropping that answer would deaden it and
        // leave the subtree the ink it was painted with. Taking a value the
        // compiler knows is `Equatable` keeps a raw value that cannot be compared
        // out — a build error rather than silently wrong pixels. The one way in
        // is a wrapper that says it cannot compare what it holds
        // (`PartiallyComparable`, a `ComparableStyle` around an app's style
        // that is not `Equatable`), and that answer is acted on below as
        // `EnvironmentModifier`'s arm acts on it: the memos under the theme
        // decline to store, through the tracker and the environment's flag.
        //
        // `theme.palette` is what needed the wrapper: it is `any Palette`, and
        // `Palette` carries no `Equatable` refinement — the shape ``ThemingGuide``
        // tells an app to write conforms to neither. `ComparablePalette` asks
        // `isSamePalette(as:)`, which is the id first, then by value where the
        // palette can answer, and through the derivation for the framework's own
        // wrappers. That is the same comparison `EnvironmentSnapshot` already
        // makes at the root, and it keeps memoization alive under a custom
        // palette instead of switching it off.
        //
        // The three control styles are the same shape of question and get the
        // same shape of answer — `ComparableStyle`, the type first and then by
        // value where the style can answer.
        //
        // `& Sendable` is a workaround for one compiler, and NOT a statement
        // that anything here crosses an actor. Swift 6.3's `-O` pipeline (and
        // only it: 6.3's `-Onone`, Xcode's 6.2.4 and 6.4.0 build it either
        // way) promotes the `var`s this nested function captures from their
        // box to the stack by CLONING it, and 6.3's clone drops the function's
        // main-actor isolation. Region isolation then sees a parameter of a
        // nonisolated function captured by the main-actor autoclosure that
        // `noteAppliedEnvironment` takes, and fails the release build with
        // "sending 'value' risks causing data races". A `Sendable` value is
        // not region-tracked, so the clone has nothing to report; every value
        // noted here is `Sendable` (a style through `ComparableStyle`), and `Sendable` is a
        // marker protocol, so the generated code is the same.
        var incomparable = false
        if let cache = context.renderCache {
            var changed = false
            var movedCells = false
            func note(
                _ value: some Equatable & Sendable, _ keyPath: PartialKeyPath<EnvironmentValues>,
                movesCells: Bool = false
            ) {
                switch cache.noteAppliedEnvironment(
                    value, identity: context.identity, keyPath: keyPath,
                    depth: context.environmentApplicationDepth)
                {
                case .changed:
                    changed = true
                    movedCells = movedCells || movesCells
                case .incomparable:
                    incomparable = true
                case .first, .unchanged:
                    break
                }
            }
            note(theme.appearance, \EnvironmentValues.appearance)
            note(ComparablePalette(theme.palette), \EnvironmentValues.palette)
            note(theme.tint, \EnvironmentValues.tint)
            note(theme.styles, \EnvironmentValues.styleCascade, movesCells: true)
            note(ComparableStyle(theme.buttonStyle), \EnvironmentValues.buttonStyle, movesCells: true)
            note(ComparableStyle(theme.listStyle), \EnvironmentValues.listStyle, movesCells: true)
            note(ComparableStyle(theme.pickerStyle), \EnvironmentValues.pickerStyle, movesCells: true)
            note(theme.indicatorAnimationSpeeds, \EnvironmentValues.indicatorAnimationSpeeds)
            if changed {
                // Most of a theme is ink, and ink keeps the sizes below it, as
                // `TintModifier` and `_StyleEnvironmentView` keep theirs. The
                // control styles and the style cascade are NOT ink: a plain
                // button has neither brackets nor padding, and a cascaded
                // `textCase` turns "ß" into "SS". Kept across one of those, a
                // memoized size is the old style's size, laid out as the new one.
                cache.clearAffected(by: context.identity, keepingSizes: !movedCells)
            }
        }

        var environment = context.environment
        if incomparable {
            // `EnvironmentModifier`'s two routes: a memo above the theme hears
            // through the tracker, one below it through the flag.
            context.environment.volatileReadTracker?.recordRenderSideEffect()
            environment.hasUncomparableEnvironmentValue = true
            // And its third: a measure below keeps its body for the draw (`BodyKeep`).
            context.renderCache?.bodyKeep.noteUnservableEnvironment()
        }
        environment.appearance = theme.appearance
        if let tint = theme.tint {
            let basePalette = (theme.palette as? TintedPalette)?.base ?? theme.palette
            environment.tint = tint
            environment.tintPaint = .color(tint.resolve(with: basePalette))
            environment.palette = TintedPalette(base: basePalette, tint: tint)
        } else {
            TintedPalette.applyBasePalette(theme.palette, to: &environment)
        }
        // As `.buttonStyle(_:)` installs one, ending a custom primitive style
        // further out, which a button asks first: written to `buttonStyle`
        // alone, the theme's style lost to an outer `.buttonStyle(.glass)`.
        if let buttonStyle = theme.buttonStyle { environment.installedButtonAppearance = buttonStyle }
        if let listStyle = theme.listStyle { environment.listStyle = listStyle }
        if let pickerStyle = theme.pickerStyle { environment.pickerStyle = pickerStyle }
        // Install the theme's scoped entries, broad-first so its more specific
        // ones win within the bundle; deeper subtree entries still win by proximity.
        // Sorted only where they are not in that order already, since a sort is a
        // new array every pass, and appended in one copy of the cascade rather
        // than one an entry (hunt H-93, FSTY-9). `sorted(by:)` is stable, so
        // entries already in order are the order it would give them.
        let styles = theme.styles
        let inOrder = zip(styles, styles.dropFirst()).allSatisfy { $0.scope.specificity <= $1.scope.specificity }
        environment.styleCascade = environment.styleCascade.appending(
            contentsOf: inOrder ? styles : styles.sorted { $0.scope.specificity < $1.scope.specificity })
        if !theme.indicatorAnimationSpeeds.isEmpty {
            environment.indicatorAnimationSpeeds = Self.applying(
                theme.indicatorAnimationSpeeds, to: environment.indicatorAnimationSpeeds)
        }
        var modified = context.withDerivedEnvironment(environment)
        modified.environmentApplicationDepth += 1
        return modified
    }
}

@MainActor extension ThemeModifier {
    /// `inherited`, with `entries` set over it broadest first: the entry naming the
    /// most kinds before the ones naming fewer, and entries naming as many kinds in
    /// the order they are written. The speed counterpart of the specificity order
    /// the theme's scoped styles are installed in.
    static func applying(
        _ entries: [IndicatorAnimationSpeeds.Entry], to inherited: IndicatorAnimationSpeeds
    ) -> IndicatorAnimationSpeeds {
        let ordered = entries.enumerated().sorted { lhs, rhs in
            let lhsKinds = lhs.element.indicators.rawValue.nonzeroBitCount
            let rhsKinds = rhs.element.indicators.rawValue.nonzeroBitCount
            return lhsKinds != rhsKinds ? lhsKinds > rhsKinds : lhs.offset < rhs.offset
        }
        var speeds = inherited
        for (_, entry) in ordered {
            speeds.set(entry.speed, for: entry.indicators)
        }
        return speeds
    }
}

@MainActor extension ThemeModifier: Renderable {
    package func renderToBuffer(context: RenderContext) -> FrameBuffer {
        TUIView.renderToBuffer(content, context: modifiedContext(context))
    }
}

@MainActor extension ThemeModifier: Layoutable {
    package func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: modifiedContext(context))
    }
}

extension View {
    /// Applies a ``Theme`` to this view's subtree — its palette, appearance,
    /// tint, scoped style defaults, and any control styles. Anything applied
    /// closer to the content overrides the theme's value for that slice.
    nonisolated public func theme(_ theme: Theme) -> some View {
        ThemeModifier(content: self, theme: theme)
    }
}

// MARK: - Seeing Through the Wrapper

/// - Note: An environment value reaches a subtree whether it was set one level
///   up or two, so publishing it around each member is the same thing as
///   publishing it once around the pair. What changes is only that the members
///   stay the enclosing container's own children.
@MainActor extension ThemeModifier: ContentRewrapping {
    package var wrappedContent: Content { content }

    /// Its content's context: the theme it publishes (``SingleContentWrapper/wrappedContentContext(_:)``).
    package func wrappedContentContext(_ context: RenderContext) -> RenderContext? { modifiedContext(context) }

    package func rewrapping<V: View>(_ view: V) -> any View {
        ThemeModifier<V>(content: view, theme: theme)
    }
}

/// Body deliberately empty: `ChildViewProvider` has the whole implementation
/// for a ``SingleContentWrapper``.
@MainActor extension ThemeModifier: ChildViewProvider where Content: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``SingleContentWrapper``.
@MainActor extension ThemeModifier: GridRowProviding where Content: GridRowProviding {}

// MARK: - Removal Transitions

/// Draws its content unchanged, at its own identity, so a removal transition
/// written inside it plays — see `DrawsContentUnchanged`.
@MainActor extension ThemeModifier: DrawsContentUnchanged {}
