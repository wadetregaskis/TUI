//  🖥️ TUI — A Terminal UI framework for Swift
//  BadgeModifier.swift
//
//  Created by LAYERED.work
//  License: MIT

/// A modifier that displays a decorative badge on a view.
///
/// Badges are typically used with List rows to show counts, status,
/// or other labels. The badge is rendered right-aligned and styled
/// with a dimmed foreground colour.
///
/// The badge value is stored in the environment and propagates to
/// child views. Badges automatically hide when:
/// - The count is 0 (for integer badges)
/// - The label is nil (for optional Text/String badges)
nonisolated package struct BadgeModifier<Content: View>: View {
    /// The content to apply the badge to.
    let content: Content

    /// The badge value (Int, Text, or String).
    let value: BadgeValue

    @MainActor package var body: Never {
        fatalError("BadgeModifier renders via Renderable")
    }
}

// MARK: - Badge Value

// Not public. Could be public if a custom row view needs to read the badge it was given.
/// Represents a badge value that can be Int or String.
@usableFromInline
package enum BadgeValue: Sendable {
    /// An integer badge (0 hides the badge).
    case int(Int)

    /// A String badge (nil hides the badge).
    case string(String?)

    /// Returns true if the badge should be hidden.
    @usableFromInline package var isHidden: Bool {
        switch self {
        case .int(let intValue):
            return intValue == 0
        case .string(let string):
            return string == nil || string?.isEmpty == true
        }
    }

    /// Returns the display text for the badge.
    @usableFromInline package var displayText: String {
        switch self {
        case .int(let intValue):
            return "\(intValue)"
        case .string(let string):
            return string ?? ""
        }
    }
}

// MARK: - Equatable

// Synthesized, so it compares every stored property. Not a hand-written `static func ==`: a package one
// joins the overloads that every `==` in the package's tests is checked against (TC3-API-COST).
extension BadgeModifier: Equatable where Content: Equatable {}

// Synthesized: the same case with the same payload. Not a hand-written `static func ==`: a public one
// joins the overloads that every `==` in an app's code is checked against (TC3-API-COST).
extension BadgeValue: Equatable {}

// MARK: - Badge Extraction

// Profiled: session-list-after.trace, 2026-07-31.
/// Type-erased peek at a ``BadgeModifier``'s value. A protocol conformance
/// check is a cached runtime lookup; the `Mirror` walk it replaces ran on
/// EVERY row of every `List` frame and profiled at 8% of a plain list render —
/// almost all of it for rows with no badge at all.
@MainActor
private protocol BadgeCarrying {
    var carriedBadgeValue: BadgeValue { get }
}

@MainActor extension BadgeModifier: BadgeCarrying {
    fileprivate var carriedBadgeValue: BadgeValue { value }
}

/// An environment write that may be a `.badgeProminence(_:)`: a row's badge
/// takes the one written nearest it, outside it.
@MainActor
private protocol BadgeProminenceWriting {
    /// The prominence this write sets, or `nil` where it writes something else.
    var writtenBadgeProminence: BadgeProminence? { get }
}

// Measured: `Tools/SwiftUIProbes/Badge prominence/badgeprom.swift`; decisions B72, B-LISTS-1.
/// A `.badgeProminence(_:)` written around a row's `.badge(_:)` is that
/// badge's: the badge sees the environment where `.badge(_:)` is written, as
/// any view does — measured on macOS 15.8:
/// `.badge(5).badgeProminence(.decreased)` draws the decreased badge,
/// `.badge(5).padding(.leading, 0).badgeProminence(.decreased)` too, and
/// `.badgeProminence(.decreased).badge(5)`, written inside the badge, the
/// standard one.
///
/// The write is recognised by its value's TYPE, not by comparing its key path
/// with `\.badgeProminence`: the environment has one value of that type, and
/// key-path equality compares getter addresses, which the linker's
/// deduplication can fold (the `key_path_identity` lint rule).
@MainActor extension EnvironmentModifier: BadgeProminenceWriting {
    fileprivate var writtenBadgeProminence: BadgeProminence? { value as? BadgeProminence }
}

/// A list row's badge as the list draws it: its value, and the prominence
/// written around the row's `.badge(_:)` — `nil` where none is, so the list's
/// own applies.
///
/// `@usableFromInline`, with its fields, for `LazyListRowContent`'s
/// `@inlinable` ``LazyListRowContent/badge``, which reads it in place.
@usableFromInline
package struct ListRowBadge: Sendable {
    @usableFromInline package let value: BadgeValue
    @usableFromInline package let prominence: BadgeProminence?

    package init(value: BadgeValue, prominence: BadgeProminence? = nil) {
        self.value = value
        self.prominence = prominence
    }
}

extension ListRowBadge {
    // Measured: `Tools/SwiftUIProbes/Badge prominence/badgeprom.swift`. Decisions B-LISTS-1; until
    // 2026-11-08 only environment writes kept the row badged.
    /// The badge a row carries and the prominence written around it, for a list,
    /// which draws both.
    ///
    /// Read through every single-content wrapper written after the `.badge(_:)`,
    /// as a `.tag(_:)` is (`View.selectionTag(as:)`): measured on macOS 15.8,
    /// `.badge(5).padding(.leading, 0)` still draws its badge, and so a padding,
    /// a frame, a foreground style or a gesture after it leaves the row badged. The
    /// outermost `.badge(_:)` wins where there are several, as on a single view;
    /// the `.badgeProminence(_:)` written nearest it outside it is its prominence.
    ///
    /// Gated by ``View/carriesBadge``, which answers from the row's type
    /// alone, so a row with no badge inside its wrappers walks none of them.
    @MainActor
    package static func extract<V: View>(from view: V) -> ListRowBadge? {
        guard V.carriesBadge else { return nil }
        var current: any View = view
        var prominence: BadgeProminence?
        while true {
            if let carrier = current as? any BadgeCarrying {
                return ListRowBadge(value: carrier.carriedBadgeValue, prominence: prominence)
            }
            if let written = (current as? any BadgeProminenceWriting)?.writtenBadgeProminence {
                prominence = written
            }
            guard let wrapper = current as? any SingleContentWrapper else { return nil }
            current = wrapper.wrappedContent
        }
    }
}

extension View {
    // Decisions B-LISTS-1: wrappers after a badge keep it.
    /// Whether ``ListRowBadge/extract(from:)`` could ever answer for a view of
    /// this type — a static property of the row TYPE, no instance needed.
    ///
    /// For a caller that defers building its rows (`List`'s windowed extraction,
    /// where an unchanged row is served from the render cache without being
    /// built), this is what makes the badge peek free for the overwhelmingly
    /// common badge-less row: `ListRowBadge.extract` needs the BUILT view, and
    /// building one every frame just to hear "no badge" was the last per-row
    /// construction left on the hit path.
    ///
    /// A `.badge(_:)` under single-content wrappers counts, so the
    /// answer walks the type's wrappers, through their content types — once per
    /// type: kept, and read after from ``BodyWitnessMemo``'s direct-mapped table,
    /// a shift, a mask and a comparison, which is what lets every row of every
    /// list ask it every frame.
    package static var carriesBadge: Bool {
        unsafe BodyWitnessMemo.answer(in: BodyWitnessMemo.listRowBadge, for: self) {
            if self is any BadgeCarrying.Type { return true }
            guard let wrapper = self as? any SingleContentWrapper.Type else { return false }
            return wrapper.wrappedContentCarriesBadge
        }
    }
}

extension SingleContentWrapper {
    /// ``View/carriesBadge`` of what wrappers of this type wrap, the
    /// existential opened to reach it.
    fileprivate static var wrappedContentCarriesBadge: Bool {
        WrappedContent.carriesBadge
    }
}

extension ListRowBadge {
    /// The badge a `List` ROW carries — ``ListRowBadge/extract(from:)``, but seeing
    /// past `ForEach`'s value memo.
    ///
    /// The two walks that read a row's badge off its view value — `_ListCore`'s
    /// child walk (a `ForEach` with a static row beside it) and `Section`'s — are
    /// handed the child as it comes out of `ForEach.makeChild`, which wraps an
    /// `Equatable`-element row in `_MemoizedRow`. That wrapper is `Renderable` and
    /// therefore *opaque* to the cast above, so the badge on every such row was
    /// simply not there: `List { Text("Inbox").badge(7); ForEach(names) {
    /// Text($0).badge(9) } }` drew the 7 and none of the 9s. This is the same
    /// wrapper-eats-metadata shape `_ListCore.sectionRow(of:)` goes through
    /// ``_ValueMemoWrapping`` for, and it goes through it the same way.
    ///
    /// The memo's TYPE is asked before its content, which is what keeps this free:
    /// ``_ValueMemoWrapping/memoizedContent`` BUILDS the row, and the whole point
    /// of the memo is that in steady state most rows are never built. A row whose
    /// static type cannot carry a badge — all but a `.badge(_:)`-outermost row —
    /// is answered by the type check alone, exactly as the windowed path's
    /// ``View/carriesBadge`` gate answers it there.
    ///
    /// Only a row that really IS badged is built here. Where the memo then misses,
    /// it builds that row a second time for its buffer — which is precisely what
    /// the windowed path already pays for a badged row
    /// (`ListRowBadge.extract(from: content(element))` beside the memoized render);
    /// where the memo hits, it builds nothing and this is the only build. So the
    /// two arrangements are priced alike, instead of the badge being cheap in one
    /// and absent in the other.
    @MainActor
    package static func extract(fromRow view: any View) -> ListRowBadge? {
        if let badge = extract(from: view) { return badge }
        guard let memo = view as? any _ValueMemoWrapping,
            memo.memoizedContentType.carriesBadge
        else { return nil }
        return extract(from: memo.memoizedContent)
    }
}

extension View {
    /// Whether ``ListRowBadge/extract(fromRow:)`` could answer for this view, asked without
    /// building anything: the row's own type, or behind `ForEach`'s value memo the
    /// row type the memo would build. `false` means the row has no badge.
    ///
    /// What a row the list draws only when it must (`LazyListRowContent.deferred(of:listRow:context:placedByRamp:)`)
    /// says up front, so a hug measure asking every row's width asks no
    /// badge-less row for its badge, which would draw it.
    package var rowCarriesBadge: Bool {
        if typeCarriesBadge { return true }
        guard let memo = self as? any _ValueMemoWrapping else { return false }
        return memo.memoizedContentType.carriesBadge
    }

    /// ``View/carriesBadge`` of this view's dynamic type, the existential
    /// opened to reach it.
    private var typeCarriesBadge: Bool {
        Self.carriesBadge
    }
}

// MARK: - Renderable

@MainActor extension BadgeModifier: Renderable {
    package func renderToBuffer(context: RenderContext) -> FrameBuffer {
        TUIView.renderToBuffer(content, context: badgeContext(context))
    }

    /// The context the content is drawn and measured in: `context` with the
    /// badge value in the environment.
    func badgeContext(_ context: RenderContext) -> RenderContext {
        context.withDerivedEnvironment(context.environment.setting(\EnvironmentValues.badgeValue, to: value))
    }
}

// MARK: - Layoutable

@MainActor extension BadgeModifier: Layoutable {
    /// Measures `content` under the *same* badge-bearing environment the render
    /// uses: a child that draws the badge (a tab, a list row) sizes differently
    /// with it set, so the plain context would under-measure.
    package func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: badgeContext(context))
    }
}

// MARK: - Seeing Through the Wrapper (the READ direction)

/// Names its content so a container asking for a z-index or an alignment guide
/// can look through this wrapper instead of stopping at it.
@MainActor extension BadgeModifier: SingleContentWrapper {
    package var wrappedContent: Content { content }

    /// Its content's context: the badge value it publishes
    /// (``SingleContentWrapper/wrappedContentContext(_:)``).
    package func wrappedContentContext(_ context: RenderContext) -> RenderContext? { badgeContext(context) }
}

/// A badge on several views is each one's, as SwiftUI's modifier on a `Group`
/// reaches each member: `Group { a; b }.badge(2)` in a `List` badges both
/// rows, and in an `HStack` lays them side by side, where it drew `a` over
/// `b`.
@MainActor extension BadgeModifier: ContentRewrapping {
    package func rewrapping<V: View>(_ view: V) -> any View {
        BadgeModifier<V>(content: view, value: value)
    }
}

/// Body deliberately empty: `ChildViewProvider` has the whole implementation
/// for a ``ContentRewrapping`` wrapper.
@MainActor extension BadgeModifier: ChildViewProvider where Content: ChildViewProvider {}

/// Each of a row's cells badged, as each member is.
@MainActor extension BadgeModifier: GridRowProviding where Content: GridRowProviding {}

// MARK: - Removal Transitions

/// Draws its content unchanged, at its own identity, so a removal transition
/// written inside it plays — see `DrawsContentUnchanged`.
@MainActor extension BadgeModifier: DrawsContentUnchanged {}

// MARK: - In a Form

// Measured: `Tools/SwiftUIProbes/Form rows`.
/// A badge written on a form row is the row's the form lays out, which keeps
/// its place, as SwiftUI's form keeps it (measured).
@MainActor extension BadgeModifier: FormRowRewrapping {
    package func rewrappingFormRow<V: View>(_ row: V) -> any View {
        BadgeModifier<V>(content: row, value: value)
    }
}
