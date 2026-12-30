//  🖥️ TUI — A Terminal UI framework for Swift
//  ColorEnvironment.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUIStyling

// MARK: - Foreground Style Environment

extension EnvironmentValues {
    // Made `@usableFromInline` in module split step A3.
    /// Environment key for the foreground style.
    ///
    /// When set via `.foregroundStyle(_:)` on any View, this value propagates
    /// down through the view hierarchy. Child views can read it from the
    /// render context to apply the colour.
    ///
    /// `@usableFromInline`, so internal rather than `private`, with its default: the
    /// `@inlinable` accessor reads it.
    @usableFromInline
    struct ForegroundStyleKey: EnvironmentKey, _InkEnvironmentKey {
        @usableFromInline static let defaultValue: Paint? = nil
    }

    /// What text and other content is painted with.
    ///
    /// Set via `.foregroundStyle(_:)` on any View; `nil` means nothing has
    /// been stated and the palette default applies.
    ///
    /// A ``Paint`` rather than a ``Color`` because a gradient goes here too,
    /// and it goes in the SAME slot: a leaf reads one key however it was
    /// styled, and an outer gradient with an inner colour has an unambiguous
    /// answer rather than two keys and no rule for ordering them. Anything that
    /// needs one colour — and most chrome does — asks for
    /// ``Paint/representative``, which makes each collapse visible where it
    /// happens.
    @inlinable
    public var foregroundStyle: Paint? {
        get { self[ForegroundStyleKey.self] }
        set { self[ForegroundStyleKey.self] = newValue }
    }

    private struct ForegroundStyleIsDefaultKey: EnvironmentKey {
        static let defaultValue = false
    }

    // Probe: Tools/SwiftUIProbes/Foreground style on controls (FGSWEEP)/fgsweep.out.
    /// Whether ``foregroundStyle`` is a container's default for the text it
    /// holds rather than a style the app stated: a form value's secondary tier
    /// (`View.defaultForegroundStyle(_:)`), which a `Text` draws in and a
    /// control's own drawing — a field's typed text, a button's label — does
    /// not, as in SwiftUI, where a grouped form greys a value's text and not a
    /// field's (measured on macOS 15.8).
    package var foregroundStyleIsDefault: Bool {
        get { self[ForegroundStyleIsDefaultKey.self] }
        set { self[ForegroundStyleIsDefaultKey.self] = newValue }
    }

    /// The foreground style the app stated, which a control's own drawing
    /// takes: ``foregroundStyle``, unless that is only a container's default
    /// (``foregroundStyleIsDefault``).
    package var statedForegroundStyle: Paint? {
        foregroundStyleIsDefault ? nil : foregroundStyle
    }
}

// MARK: - View Extension for foregroundStyle

extension View {
    /// Sets the foreground style for this view and its children.
    ///
    /// The style propagates through the view hierarchy via the environment.
    /// Child views that render text or other coloured content read
    /// `EnvironmentValues.foregroundStyle` and apply it.
    ///
    /// ## Example
    ///
    /// ```swift
    /// VStack {
    ///     Text("Red text")
    ///     Text("Also red")
    /// }
    /// .foregroundStyle(.red)
    /// ```
    ///
    /// A change to the colour inside ``withAnimation(_:_:)`` fades rather than
    /// jumping.
    ///
    /// > Note: `Text` has its own `foregroundStyle(_:) -> Text` overload, which
    ///   carries the colour *in the view value* rather than painting it. There
    ///   is no modifier there to ask the animator, so a colour set that way
    ///   changes at once. Wrap the text — `VStack { Text(…) }.foregroundStyle(…)`
    ///   — to fade it. `Text` is the most-rendered view in the framework and a
    ///   store lookup per `Text` would be paid by every app on every frame.
    ///
    /// - Parameter style: The colour or style to apply as the foreground style.
    /// - Returns: A view with the foreground style set.
    nonisolated public func foregroundStyle<S: ShapeStyle>(_ style: S) -> some View {
        _StyleEnvironmentView(
            content: self, style: style, slot: .foreground, fades: true, clearsLevels: true)
    }

    /// The colour spelling, so `.foregroundStyle(.red)` and
    /// `.foregroundStyle(.palette.accent)` keep inferring what they always did.
    ///
    /// `@_disfavoredOverload` is Apple's own answer to the same problem — see
    /// `tint`, which ships a generic `<S: ShapeStyle>` and a disfavoured
    /// `Color?` twin side by side. Without it a leading-dot member has to be
    /// found on `ShapeStyle` rather than on `Color`, and every static colour in
    /// the framework would need a `where Self == Color` forwarder to be
    /// reachable.
    @_disfavoredOverload
    nonisolated public func foregroundStyle(_ style: Color) -> some View {
        _StyleEnvironmentView(
            content: self, style: style, slot: .foreground, fades: true, clearsLevels: true)
    }

    /// `color` as the foreground style where the app states none: a control's
    /// or a container's own ink for text the app supplied — a link's accent, a
    /// caption's or a form value's secondary tier — which a
    /// ``View/foregroundStyle(_:)-(S)`` the app writes wins over, as it does in
    /// SwiftUI. It is a default (``EnvironmentValues/foregroundStyleIsDefault``):
    /// a `Text` below draws in it, and a control's own drawing — a field's typed
    /// text, a button's label — keeps its own colour, as it would with none.
    nonisolated package func defaultForegroundStyle(_ color: Color) -> some View {
        _StyleEnvironmentView(
            content: self, style: color, slot: .foreground, fades: true, clearsLevels: true,
            keepsStated: true)
    }
}

// MARK: - Background Style Environment

extension EnvironmentValues {
    /// Environment key for the default background style.
    private struct BackgroundStyleKey: EnvironmentKey, _InkEnvironmentKey {
        static let defaultValue: Paint? = nil
    }

    /// What ``View/background()`` and ``BackgroundStyle`` paint with.
    ///
    /// Set via ``View/backgroundStyle(_:)-(S)``; `nil` means nothing has been
    /// stated and the palette's own background applies.
    ///
    /// A ``Paint`` rather than SwiftUI's `AnyShapeStyle?`, for the reason
    /// ``foregroundStyle`` is one, and it is a correctness reason, not a
    /// performance one: the only publisher of either
    /// slot matches `.changed` alone, so a value the render memo cannot
    /// compare does not turn memoisation off below — it deadens the slot, and
    /// the subtree keeps the ink it was painted with. See ``Paint``.
    public var backgroundStyle: Paint? {
        get { self[BackgroundStyleKey.self] }
        set { self[BackgroundStyleKey.self] = newValue }
    }
}

extension View {
    /// Sets the background style for this view and its children.
    ///
    /// It paints nothing by itself: it names what ``View/background()`` and
    /// the ``ShapeStyle/background`` style will use, the way
    /// ``View/foregroundStyle(_:)-(S)`` names the ink rather than drawing it.
    ///
    /// ```swift
    /// VStack {
    ///     Text("Total").padding().background()
    /// }
    /// .backgroundStyle(LinearGradient(colors: [.rgb(20, 30, 60), .rgb(60, 20, 50)],
    ///                                 startPoint: .leading, endPoint: .trailing))
    /// ```
    ///
    /// - Parameter style: The style descendants should use as their background.
    /// - Returns: A view that publishes the style to its descendants.
    nonisolated public func backgroundStyle<S: ShapeStyle>(_ style: S) -> some View {
        _StyleEnvironmentView(
            content: self, style: style, slot: .background, fades: false, implicitIsBackground: true)
    }

    /// The colour spelling, so `.backgroundStyle(.red)` keeps inferring — the
    /// same `@_disfavoredOverload` pairing ``View/foregroundStyle(_:)-(S)`` needs, and
    /// for the same reason.
    @_disfavoredOverload
    nonisolated public func backgroundStyle(_ style: Color) -> some View {
        _StyleEnvironmentView(
            content: self, style: style, slot: .background, fades: false, implicitIsBackground: true)
    }
}

/// Publishes a resolved ``Paint`` into one environment slot for its subtree.
///
/// A plain `.environment(\.foregroundStyle, _)` would do neither of the two
/// things that make this a view rather than a one-liner: a style has to be
/// resolved where the palette is, and the memo has to be TOLD, or a subtree
/// below a scoped style change serves a buffer painted in the old one. That
/// second half is a known bug class — see `RenderContext`'s note on
/// `setting()` — so both style slots go through this one type rather than
/// through two copies of the bookkeeping.
nonisolated struct _StyleEnvironmentView<Content: View, S: ShapeStyle>: View {
    let content: Content
    let style: S

    /// Which slot to publish into.
    let slot: StyleSlot

    /// Whether a colour change here should FADE under ``withAnimation(_:_:)``.
    ///
    /// True for the foreground, which is the last stop before the ink. False
    /// for a background style, which is a default that something else paints —
    /// and `BackgroundModifier` already asks the animator when it does, so
    /// fading here as well would animate toward a moving target and drag the
    /// transition out.
    let fades: Bool

    /// Whether publishing this style clears the levels a
    /// ``View/foregroundStyle(_:_:)`` above named, so `.secondary` below derives
    /// from THIS primary — true for a single-style ``View/foregroundStyle(_:)-(S)``,
    /// and for the primary of a multi-level one, whose own levels are published
    /// below it.
    var clearsLevels = false

    /// Whether the current style — the static ``ShapeStyle/shadow(_:)``'s base
    /// — is the background style where this one resolves: true for a
    /// ``View/backgroundStyle(_:)-(S)``, as SwiftUI documents and draws it.
    var implicitIsBackground = false

    /// Whether a style already in force in the slot wins over this one, which
    /// then applies only where none is stated: a control's own default ink for
    /// text the app supplied (`View.defaultForegroundStyle(_:)`).
    var keepsStated = false

    @MainActor var body: Never {
        fatalError("_StyleEnvironmentView renders via Renderable")
    }

    @MainActor private func childContext(_ context: RenderContext) -> RenderContext {
        // A stated style stays as it is, and its own wrapper above already
        // tells the memos below when it changes.
        if keepsStated, context.environment[keyPath: slot.keyPath] != nil, !context.environment.foregroundStyleIsDefault {
            return context
        }
        // The same bookkeeping `EnvironmentModifier` does, and it is not
        // optional: a memoizing view below this one keys on the VIEW value,
        // which does not change when a style applied above it does, so without
        // this a scoped `.foregroundStyle` change serves a buffer rendered in
        // the old colour. Wrong pixels, not merely stale work — and there is a
        // test that says so.
        // The PAINT is what is tracked, not the style. A style is not required
        // to be `Equatable` — `ShapeStyle` carries no such refinement — and
        // `noteAppliedEnvironment` answers `.incomparable` for one that is not.
        //
        // What that answer would do here is NOT what this said until now. It
        // would not "set `hasUncomparableEnvironmentValue` and refuse every
        // memo store in the subtree": `noteAppliedEnvironment` never sets that
        // flag at all — the only writes are in `EnvironmentModifier` and
        // `TransformEnvironmentModifier` (the files of those names), each on
        // the strength of its own uncomparable arm, and this site has no
        // counterpart to it. Matching
        // `.changed` alone, the answer would fall through ignored and DEADEN
        // the slot for good (`previous.isComparable = false`,
        // RenderCache.swift:1079), so it could never answer `.changed` again
        // and the subtree below would keep the ink it was painted with. Wrong
        // pixels, not lost memoization — the same failure `5819aed2` fixed at
        // `ThemeModifier` and `ffbc51fa` at its style slots.
        //
        // A resolved `Paint` is `Equatable` by construction, which makes that
        // answer unreachable here rather than unhandled, as `ThemeModifier`'s
        // `some Equatable` parameter does by type. Tracking the resolved paint
        // also means a style that resolves to the same colour does not count as
        // a change, which is the right answer as well as the cheap one.
        // A view's `.foreground` is no style at all, as SwiftUI's is: the
        // default foreground, whatever is above, and the plain levels below it
        // (measured, macOS 15.8.3, `Tools/SwiftUIProbes/Text foregroundStyle
        // levels (TXTFG)/variants.out`). It publishes none — the palette's
        // foreground once any fade toward it has settled.
        let publishesNone = clearsLevels && style is ForegroundStyle
        var paint: Paint
        if publishesNone {
            paint = .color(context.environment.palette.foreground)
        } else if implicitIsBackground {
            var environment = context.environment
            environment.implicitStyleIsBackground = true
            paint = style._paint(in: environment)
        } else {
            paint = style._paint(in: context.environment)
        }
        let settled = paint
        // An image paint's pixels, asked for here, once for everything below
        // that draws with it (`ImagePaint`).
        paint = paint.materializingImages(in: context, owner: Self.self)
        // A ramp fades as a colour does: every stop and every number of the
        // geometry moves on its own store entry. See ``PaintAnimation``.
        if fades {
            paint = PaintAnimation.resolving(paint, owner: Self.self, context: context)
        }
        let published: Paint? = publishesNone && paint == settled ? nil : paint
        if let cache = context.renderCache,
            case .changed = cache.noteAppliedEnvironment(
                published.map { $0 as Any } ?? NoForegroundStyle(), identity: context.identity, keyPath: slot.keyPath,
                depth: context.environmentApplicationDepth)
        {
            // A paint moves no cell, so the memoized sizes below stay: only
            // the buffers, which hold the old ink, are dropped. A ramp that
            // rotates every frame used to re-measure every row on every walk.
            cache.clearAffected(by: context.identity, keepingSizes: true)
        }
        // A content level is marked with what it is a level of, so that a
        // view's level below it replaces it rather than fading it again, and a
        // text's own level below a level of no style is the palette's tier
        // (``EnvironmentValues/foregroundLevel``). A function of this wrapper's
        // type and of what is above it, whose own wrappers tell the memos below
        // of any change, so it needs no bookkeeping of its own here.
        let mark = clearsLevels
            ? published.flatMap { Self.levelMark(of: style, published: $0, in: context.environment) } : nil
        var childContext = context
        // Siblings that publish the same paint from the same environment — the
        // label of each of a list's links, in each measure and in the draw —
        // share the one table the first of them wrote (``DerivedEnvironments``):
        // each copied its parent's whole table to change these few entries.
        if let derivations = context.renderCache?.revalidation.derivedEnvironments,
            let tag = derivationTag(published: published, mark: mark)
        {
            childContext.environment = derivations.deriving(
                from: context.environment, key: ObjectIdentifier(StyleDerivation.self), tag: tag
            ) { publish(published, mark: mark, into: &$0) }
        } else {
            publish(published, mark: mark, into: &childContext.environment)
        }
        childContext.environmentApplicationDepth += 1
        return childContext
    }

    /// Writes what this wrapper publishes into `environment`, its parent's:
    /// `published` in the slot, and for a primary foreground the levels it
    /// clears and `mark`.
    private func publish(_ published: Paint?, mark: ForegroundLevelMark?, into environment: inout EnvironmentValues) {
        let markedAbove = clearsLevels && environment.foregroundLevel != nil
        environment[keyPath: slot.keyPath] = published
        guard clearsLevels else { return }
        if mark != nil || markedAbove {
            environment.foregroundLevel = mark
        }
        // Nil below whatever was set above — a constant for the subtree, so
        // there is no change for a memo below to be told of. A content level
        // keeps them: a level of `foregroundStyle(_:_:)`'s style is still within
        // it, and a `.secondary` below is still the one it named (measured,
        // `variants.out`).
        if !(style is HierarchicalShapeStyle) {
            environment.secondaryForegroundStyle = nil
            environment.tertiaryForegroundStyle = nil
        }
        // A primary foreground — the only style that clears the levels — is the
        // app's, or a container's default the controls below keep their own
        // colours under (``EnvironmentValues/statedForegroundStyle``).
        environment.foregroundStyleIsDefault = keepsStated
    }

    /// What ``publish(_:mark:into:)`` writes, spelled exactly in 64 bits, for
    /// ``DerivedEnvironments``: the slot, the flags the writes read, and the
    /// paint — none, or one colour by its five bytes (``Color/derivationBits``).
    /// `nil`, and so written as before, for anything else: a ramp, a shadow, an
    /// image, or a level's mark, none of which fits.
    ///
    /// Exact, never a hash: two wrappers with the same tag over the same parent
    /// make the same writes, so the second is handed the first's table. The
    /// tag names everything ``publish(_:mark:into:)`` reads but its parent — and
    /// the parent is what the memo finds the entry by.
    private func derivationTag(published: Paint?, mark: ForegroundLevelMark?) -> UInt64? {
        guard mark == nil else { return nil }
        let paintBits: UInt64
        switch published?.kind {
        case nil: paintBits = 0
        case .color(let colour): paintBits = 1 | colour.derivationBits << 1
        case .some: return nil
        }
        // The slot in bits 0 and 1: four cases.
        let flags =
            UInt64(slot.rawValue) | (clearsLevels ? 4 : 0) | (keepsStated ? 8 : 0)
            | (style is HierarchicalShapeStyle ? 16 : 0)
        return flags | paintBits << 5
    }

    /// The mark `style`, published as `paint` where `environment` is, leaves
    /// for the levels below it, or `nil` where it is not a level.
    private static func levelMark(
        of style: S, published paint: Paint, in environment: EnvironmentValues
    ) -> ForegroundLevelMark? {
        if let level = style as? HierarchicalShapeStyle {
            return ForegroundLevelMark(
                paint: paint, base: environment.levelBaseForegroundStyle, isBare: level.isBare(in: environment))
        }
        if let level = style as? any LevelOfAStyle {
            return ForegroundLevelMark(paint: paint, base: level.basePaint(in: environment), isBare: false)
        }
        // A view's `.foreground` partway through a fade to the palette's
        // foreground: the primary level of no style, as it is once settled.
        if style is ForegroundStyle {
            return ForegroundLevelMark(paint: paint, base: nil, isBare: true)
        }
        return nil
    }
}

/// The environment slot a ``_StyleEnvironmentView`` publishes into.
///
/// A case rather than the slot's key path, so that which slot a wrapper writes
/// can be told by a comparison that cannot be wrong: two key paths compare by
/// their getters' addresses, and `-deduplicate` folds getters that compile
/// alike (`key_path_identity`).
enum StyleSlot: UInt8 {
    case foreground, background, secondaryForeground, tertiaryForeground

    /// The slot's key path.
    var keyPath: WritableKeyPath<EnvironmentValues, Paint?> {
        switch self {
        case .foreground: \.foregroundStyle
        case .background: \.backgroundStyle
        case .secondaryForeground: \.secondaryForegroundStyle
        case .tertiaryForeground: \.tertiaryForegroundStyle
        }
    }
}

/// What a view's `.foregroundStyle(.foreground)` publishes, as the render
/// cache tracks it: no style, which a slot must tell apart from any paint.
private struct NoForegroundStyle: Equatable {}

/// The key a style wrapper's derived environment is kept under in
/// ``DerivedEnvironments``, apart from every other derivation's.
private enum StyleDerivation {}

extension Color {
    /// This colour's five bytes as one number, which names it exactly: equal
    /// bits, the same colour, and no two colours alike — a light/dark pair by
    /// its place in ``LightDarkColorTable``, which never changes once given.
    ///
    /// Read from the bytes, not built case by case, because every byte of a
    /// colour is written: its value is `_AllBytesDefined` (`AllBytesDefinedTests`)
    /// and its alpha the one byte after it, with no padding
    /// (`ColourAlphaStorageTests` pins the five bytes and the stride). Not a
    /// hash: 40 bits, and a key that may not collide.
    var derivationBits: UInt64 {
        withUnsafeBytes(of: self) { bytes in
            var bits: UInt64 = 0
            for unsafe byte in unsafe bytes.prefix(5) { bits = bits << 8 | UInt64(byte) }
            return bits
        }
    }
}

@MainActor extension _StyleEnvironmentView: Renderable {
    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        TUIView.renderToBuffer(content, context: childContext(context))
    }
}

@MainActor extension _StyleEnvironmentView: Layoutable {
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: childContext(context))
    }
}

// MARK: - Seeing Through the Wrapper

/// - Note: The style is re-applied around each member rather than once around
///   the pair, which is the same thing here: it publishes an environment value,
///   and an environment value reaches a subtree whether it was set one level up
///   or two.
@MainActor extension _StyleEnvironmentView: ContentRewrapping {
    var wrappedContent: Content { content }

    /// Its content's context: the style it publishes (``SingleContentWrapper/wrappedContentContext(_:)``).
    func wrappedContentContext(_ context: RenderContext) -> RenderContext? { childContext(context) }

    func rewrapping<V: View>(_ view: V) -> any View {
        _StyleEnvironmentView<V, S>(
            content: view, style: style, slot: slot, fades: fades, clearsLevels: clearsLevels,
            implicitIsBackground: implicitIsBackground, keepsStated: keepsStated)
    }
}

/// A `.foregroundStyle` on multi-view content applies to each MEMBER of it, not
/// to the content as a unit — so the members stay the enclosing container's own
/// children and it goes on laying them out as it would have unstyled.
///
/// Body deliberately empty: `ChildViewProvider` has the whole implementation
/// for a ``SingleContentWrapper``.
@MainActor extension _StyleEnvironmentView: ChildViewProvider where Content: ChildViewProvider {}

/// A `.foregroundStyle` on a `GridRow` belongs to the row's CELLS, and without
/// this the grid did not recognise the wrapped row as a row at all — it fell
/// into the "spans every column" branch and the cells left the lattice.
///
/// Body deliberately empty, as above: ``GridRowProviding`` has the whole
/// implementation for a ``SingleContentWrapper``.
@MainActor extension _StyleEnvironmentView: GridRowProviding where Content: GridRowProviding {}

// MARK: - Removal Transitions

/// Draws its content unchanged, at its own identity, so a removal transition
/// written inside it plays — see `DrawsContentUnchanged`.
@MainActor extension _StyleEnvironmentView: DrawsContentUnchanged {}
