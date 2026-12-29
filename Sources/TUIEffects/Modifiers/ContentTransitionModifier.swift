//  🖥️ TUI — A Terminal UI framework for Swift
//  ContentTransitionModifier.swift
//
//  `contentTransition(_:)`: a change WITHIN a view, animated — each text's or
//  image's old drawing dissolving into its new one (`ContentDissolve`,
//  TUIFoundation).
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUIView

/// How a view that stays on screen shows a change to what it draws: a new
/// string in a `Text`, say, or a new picture in an `Image`.
///
/// Pick one for a part of your interface with the `contentTransition(_:)`
/// modifier, for example ``opacity`` or ``interpolate``.
///
/// > Tip: Only a change made under an ``Animation`` is animated; any other
/// > change is drawn at once, whatever the content transition.
///
/// ## In cells
///
/// Every transition but ``identity`` dissolves a `Text`'s or an `Image`'s old
/// drawing into its new one, cell by cell, through the opacity compositor: a cell's colours blend,
/// and its glyph changes half way. That IS `interpolate` here — a cell whose
/// character is the same in both keeps it and moves only its colours, which is
/// what SwiftUI's interpolation does for "matching glyph pairs", and anything
/// else uses an opacity animation, which is SwiftUI's own fallback.
/// `numericText` dissolves the changed digits too: SwiftUI promises its
/// rolling digits only "in certain environments". The symbol-effect content
/// transitions are not offered (they need the Symbols framework's types).
public struct ContentTransition: Equatable, Sendable {
    enum Storage: Equatable, Sendable {
        /// What an environment holds when nothing has said otherwise: a
        /// change is drawn at once.
        case unspecified
        case identity
        case opacity
        case interpolate
        case numericText(countsDown: Bool)
        case numericValue(Double)
    }

    let storage: Storage

    /// No transition: a change to the content is drawn at once.
    ///
    /// Give a part of your interface this with `contentTransition(_:)` to
    /// keep its changes still even when they are made inside
    /// ``withAnimation(_:_:)``.
    public static let identity = Self(storage: .identity)

    /// The old content fades out as the new content fades in.
    public static let opacity = Self(storage: .opacity)

    /// The old content morphs into the new wherever the two can be blended.
    ///
    /// A cell whose character is the same before and after keeps it and moves
    /// its colours; any other cell dissolves, as an opacity transition does.
    public static let interpolate = Self(storage: .interpolate)

    /// A transition for a `Text` that shows a number, made for digits that
    /// count up or down. In a terminal the digits that change dissolve.
    ///
    /// - Parameter countsDown: Whether the number is going down rather than
    ///   up.
    /// - Returns: The numeric content transition.
    public static func numericText(countsDown: Bool = false) -> Self {
        Self(storage: .numericText(countsDown: countsDown))
    }

    /// A transition for a `Text` that shows `value`, which works out from the
    /// change in `value` whether the number is counting up or down.
    ///
    /// ```swift
    /// Text("\(value)")
    ///     .contentTransition(.numericText(value: value))
    /// ```
    ///
    /// - Parameter value: The number the `Text` shows. When it changes, the
    ///   new value less the old one says which way the digits move.
    /// - Returns: The numeric content transition.
    public static func numericText(value: Double) -> Self {
        Self(storage: .numericValue(value))
    }

    /// Whether a change under this transition is drawn as a dissolve.
    var dissolves: Bool {
        switch storage {
        case .unspecified, .identity: false
        case .opacity, .interpolate, .numericText, .numericValue: true
        }
    }
}

extension EnvironmentValues {
    private struct ContentTransitionKey: EnvironmentKey {
        static let defaultValue = ContentTransition(storage: .unspecified)
    }

    /// How views here show a change to their content, set by
    /// ``View/contentTransition(_:)``.
    ///
    /// Unset, it is a value equal to none of the named transitions — as in
    /// SwiftUI, measured — and a change is drawn at once, as TUI has always
    /// drawn one.
    ///
    /// Each `Text` and `Image` reads it as it draws, as SwiftUI's leaf views
    /// do: under a transition that dissolves, it keeps its last drawing and
    /// dissolves a change made under an animation (see
    /// ``View/contentTransition(_:)``).
    public var contentTransition: ContentTransition {
        get { self[ContentTransitionKey.self] }
        set {
            self[ContentTransitionKey.self] = newValue
            // What the leaves read, which cannot see this type: written here,
            // by the one setter, so the two always agree.
            contentDissolves = newValue.dissolves
        }
    }

    private struct ContentTransitionAddsDrawingGroupKey: EnvironmentKey {
        static let defaultValue = false
    }

    /// Whether a content transition is drawn offscreen as one picture, which
    /// SwiftUI uses to hand the work to the graphics card.
    ///
    /// A rendering strategy with no visible contract: SwiftUI wraps the
    /// transition in a drawing group, which changes how it is composited and
    /// not what it shows. A terminal composites cells either way, so the value
    /// is kept for whoever reads it and draws the same thing.
    public var contentTransitionAddsDrawingGroup: Bool {
        get { self[ContentTransitionAddsDrawingGroupKey.self] }
        set { self[ContentTransitionAddsDrawingGroupKey.self] = newValue }
    }
}

extension View {
    /// Sets how the views in this one show a change to what they draw.
    ///
    /// A change made under an animation — inside
    /// ``withAnimation(_:_:)``, say — dissolves from the old drawing to the new
    /// one over the animation, rather than replacing it at once:
    ///
    /// ```swift
    /// Text("\(count)")
    ///     .contentTransition(.numericText(value: Double(count)))
    /// ```
    ///
    /// > Tip: A change made without an ``Animation`` is drawn at once, so this
    /// > modifier does nothing for it.
    ///
    /// Each `Text` and `Image` inside reads the transition and dissolves its
    /// own change, as SwiftUI's leaf views do, so an inner
    /// `contentTransition(.identity)` exempts its part. A view that is not a
    /// text or an image — a shape, a colour, a control's chrome — changes as
    /// it would without the modifier: an animatable one animates. A leaf keeps
    /// the size of its new content, so a drawing that shrinks loses its edges
    /// at once.
    ///
    /// - Parameter transition: How a change to the content is drawn.
    nonisolated public func contentTransition(_ transition: ContentTransition) -> some View {
        environment(\.contentTransition, transition)
    }
}
