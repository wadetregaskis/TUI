//  🖥️ TUI — A Terminal UI framework for Swift
//  HitTestingModifier.swift
//
//  Taking the MOUSE away from a view without taking its space or its drawing:
//  `allowsHitTesting(false)` leaves the view exactly as it looked and lets
//  clicks fall through to whatever is beneath.
//
//  `hidden()` is the same idea taken all the way: the view keeps its space
//  and loses everything else — its drawing, its mouse, its overlays.
//
//  ⚠️ Declaring a `View.hidden()` has one non-obvious consequence, found the
//  hard way. TUI conforms `Optional` to `View` (PrimitiveTypes+View.swift),
//  so `hidden` becomes a member reachable through an Optional — and inside a
//  swift-testing `#expect(…)` macro expansion, that is enough to derail the
//  implicit member `.hidden` in an `Optional<SomeEnum>` argument position. It
//  compiles clean and evaluates wrong. It is not specific to any TUI type:
//  a private `enum Fruit { case hidden, apple }` reproduces it, and renaming
//  this method to anything else makes it go away. Outside the macro, in a
//  non-Optional position, or with the case spelled out in full, resolution is
//  correct. So: inside `#expect`, write `SomeEnum.hidden`, not `.hidden`.
//  ScrollbarModifierWiringTests carries the one in-tree instance.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

// MARK: - allowsHitTesting()

extension View {
    // Owner ruling O-10 (a), 2026-11-21: a view drawn over a control takes its clicks.
    /// Controls whether this view can be the target of mouse input.
    ///
    /// Mirrors SwiftUI's `allowsHitTesting(_:)`. With `false` the view still
    /// draws and still occupies its space; clicks, drags and wheel events pass
    /// through it to whatever is beneath. A view drawn over a control takes
    /// the control's clicks where it draws, as in SwiftUI, and this is how to
    /// let them through.
    ///
    /// ```swift
    /// // A decorative overlay that must not swallow clicks.
    /// content.overlay(watermark.allowsHitTesting(false))
    /// ```
    ///
    /// This is not ``View/disabled(_:)``. A disabled control looks disabled and
    /// leaves the focus ring; a non-hit-testable one looks entirely normal and
    /// stays reachable by keyboard. Reach for this when the view is *decoration*
    /// that happens to sit over something interactive — not when an action is
    /// unavailable.
    ///
    /// - Parameter enabled: Whether the view may be hit. Default `true`.
    /// - Returns: A view whose hit regions are kept or dropped.
    nonisolated public func allowsHitTesting(_ enabled: Bool) -> some View {
        _HitTestingView(content: self, enabled: enabled)
    }
}

// MARK: - hidden()

extension View {
    /// Hides this view unconditionally, without giving up its space.
    ///
    /// Mirrors SwiftUI's `hidden()`. The view is laid out exactly as it would
    /// have been and then draws nothing: a hole the shape of the view, which
    /// takes no clicks, floats no pop-ups of its own, and is not somewhere Tab
    /// can land.
    ///
    /// ```swift
    /// // Both rows keep the same width; only one of them is legible.
    /// HStack { Text("total"); Text(amount).hidden() }
    /// ```
    ///
    /// ## What a hidden view still does
    ///
    /// Hiding takes away the PICTURE, not the view. As in SwiftUI, the subtree
    /// keeps its `@State`, fires `.onAppear` and `.task`, honours a
    /// `.keyboardShortcut` — a hidden button holding a shortcut is a real
    /// idiom — and, if it presents a `.sheet` or an `.alert`, that still
    /// presents. A presented panel is drawn over the whole screen rather than
    /// by this view, so hiding the presenter cannot un-present it.
    ///
    /// What goes with the picture is what belonged to it: the view's own cells,
    /// its clicks, its place in the focus ring, and any ANCHORED pop-up (a
    /// popover, an `.offset` child) — which is this view's drawing, displaced,
    /// and has nothing left to hang off. Nor can it be pointed at: a tap
    /// gesture, a hover or a `help(_:)` written round it hears nothing over it,
    /// and its help is no tooltip, in whichever order the modifiers are written.
    ///
    /// > Note: This is not ``View/dimmed()``. That one makes a
    /// > subtree genuinely inert — no focus, no keys, no shortcuts, no
    /// > presentation — because it exists to make content recede. `.hidden()`
    /// > only stops it being drawn.
    ///
    /// Reach for this when the layout must not move — a placeholder holding a
    /// column open, a value that appears later. To remove the space as well,
    /// leave the view out of the hierarchy (`if`/`else`) instead.
    ///
    /// - Returns: A view that occupies its space and shows nothing.
    nonisolated public func hidden() -> some View {
        _HiddenView(content: self)
    }
}

/// Renders `content` for its geometry only, then blanks it.
///
/// Blanking the *rendered* buffer rather than sizing a hole from
/// `sizeThatFits` is deliberate: measure and render are allowed to disagree
/// (a minimum can exceed a proposal), and a hidden view whose hole is a
/// different shape from the view it hides would move the layout — the one
/// thing this modifier promises not to do.
///
/// - Important: Framework infrastructure, created by ``View/hidden()``.
nonisolated private struct _HiddenView<Content: View>: View, Renderable, Layoutable {
    let content: Content

    @MainActor var body: Never { fatalError("_HiddenView renders via Renderable") }

    @MainActor func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: context)
    }

    @MainActor func renderToBuffer(context: RenderContext) -> FrameBuffer {
        // Rendered with focus SUPPRESSED rather than isolated. Everything a
        // subtree does happens while it renders, and a hidden view is not
        // inert — in SwiftUI it keeps its state, fires its lifecycle, honours
        // its `.keyboardShortcut` (a hidden button holding a shortcut is a real
        // idiom there) and can still present a sheet, because the sheet is
        // hosted by the window rather than drawn by the view. The one thing it
        // is not is somewhere Tab can land, having no picture to land on.
        //
        // Full isolation gets the focus part right and the rest wrong: it swaps
        // the focus manager, so a presentation's own section registration and
        // `grabInput` go to the throwaway too and the sheet draws with nothing
        // able to reach it. `isFocusSuppressed` is read by individual controls
        // and ignored by SECTIONS, which is exactly the split "hidden" needs —
        // and deliberately not what `.dimmed()` does, that one being inert on
        // purpose.
        //
        // Nor does glass in here join a container's shape: the shape would
        // reach across a view that is not there.
        var environment = context.environment.setting(\.isFocusSuppressed, to: true)
        environment.leaveGlassEffectContainer()
        // Nor is a help in here the help of a focused `.focusable()` view
        // round it: that view gathers the help its content draws
        // (`EnvironmentValues.focusStopHelp`), and this content still draws.
        // Gathered, it was the help key's and the status bar's, and stood in
        // front of the view's own help. A hidden view has no tooltip in
        // SwiftUI (measured, `Tools/SwiftUIProbes/What a hidden view keeps
        // (Q-B)/`), so its help reaches nobody's here either. Nor is a picture
        // in here one of that view's, whose Shift+F10 opens the Copy Image
        // menu of the one picture it holds
        // (`EnvironmentValues.focusStopPictures`): gathered, a hidden picture
        // was opened by it, its menu not drawn, having gone with this view's
        // drawing, and beside a shown one it made two, so that none opened.
        // Nor, for the same reasons, is it the list row's it is drawn in
        // (`EnvironmentValues.offersRowPictures`).
        if environment.focusStopHelp != nil { environment.focusStopHelp = nil }
        if environment.focusStopPictures != nil { environment.focusStopPictures = nil }
        if environment.offersRowPictures { environment.offersRowPictures = false }
        // Nor does it ask for frames for a picture it throws away (Opacity as
        // composition §92). Its content's requests go to a scheduler of its
        // own and its reads are counted, and both are handed on only if a
        // screen-level layer survives: a sheet presented from in here renders
        // in this same pass, and its demand cannot be told from the rest.
        let tracker = context.environment.volatileReadTracker
        let demandBefore = tracker?.demandingReads ?? 0
        let scheduler = context.environment.animationScheduler
        let ownScheduler = AnimationScheduler()
        if scheduler != nil { environment.animationScheduler = ownScheduler }
        let drawn = TUIView.renderToBuffer(content, context: context.withDerivedEnvironment(environment))
        if drawn.overlays.contains(where: \.isScreenLevel) {
            scheduler?.adopt(ownScheduler)
        } else if let tracker {
            tracker.discardReads(tracker.demandingReads - demandBefore)
        }
        // Spaces, not zero-width nothing: this is the same convention `Spacer`
        // uses for space that is occupied but blank, and it is what stops the
        // hole from collapsing in a stack. Hit regions and animated runs are
        // left behind by construction — a hidden view takes no clicks and has
        // no picture to animate.
        var hidden = FrameBuffer(emptyWithWidth: drawn.width, height: drawn.height)
        // A SCREEN-LEVEL layer is not this view's drawing, so hiding the view
        // does not hide it: a `.sheet` presented from inside a hidden subtree
        // still presents, as it does in SwiftUI. An ANCHORED layer — a popover,
        // an `.offset` child — IS this view's drawing, displaced, and goes with
        // it.
        hidden.overlays = drawn.overlays.filter { $0.isScreenLevel }
        // The geometry markers stay with the space, which stays: a hidden view
        // is still laid out where it was, and SwiftUI still answers where that
        // is (`HitTestRegion.geometryMarker(_:)`).
        if !drawn.hitTestRegions.isEmpty {
            hidden.hitTestRegions = drawn.hitTestRegions.filter(\.isGeometryMarker)
        }
        // Nor can it be pointed at from outside: SwiftUI's hidden view takes no
        // interaction, and has no tooltip (measured, `Tools/SwiftUIProbes/What
        // a hidden view keeps (Q-B)/`). So it says it is a content shape that
        // keeps no cell, and a tap, a hover, a help or a mouse handler written
        // round it registers over nothing (`FrameBuffer.frameHitRegions`). In
        // front, so a modifier round it finds this before any shape its
        // content carries.
        if drawn.width > 0, drawn.height > 0 {
            hidden.hitTestRegions.insert(
                contentsOf: HitTestRegion.contentShapeMarkers(
                    .interaction, keeping: Array(repeating: [], count: drawn.height), width: drawn.width,
                    height: drawn.height),
                at: 0)
        }
        return hidden
    }
}

/// Drops the hit regions of `content` when disabled.
///
/// - Important: Framework infrastructure, created by
///   ``View/allowsHitTesting(_:)``.
nonisolated private struct _HitTestingView<Content: View>: View, Renderable, Layoutable {
    let content: Content
    let enabled: Bool

    @MainActor var body: Never { fatalError("_HitTestingView renders via Renderable") }

    @MainActor func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: context)
    }

    @MainActor func renderToBuffer(context: RenderContext) -> FrameBuffer {
        var drawn = TUIView.renderToBuffer(content, context: context)
        guard !enabled else { return drawn }
        drawn.removeSubtreeHitTargets()
        // Nor do its cells take a click from a control they are drawn over:
        // a layer is hit where it draws, so a decoration over a button would
        // take the button's clicks (`FrameBuffer.clickShielding(under:at:)`)
        // but for this passage, which says nothing drawn here is hit.
        if drawn.width > 0, drawn.height > 0, !context.isMeasuring {
            drawn.hitTestRegions.removeAll(where: \.isClickPassage)
            drawn.hitTestRegions.append(.clickPassage(x: 0, y: 0, width: drawn.width, height: drawn.height))
        }
        return drawn
    }
}

extension FrameBuffer {
    /// Drops the hit targets of the subtree this buffer is the drawing of:
    /// ``View/allowsHitTesting(_:)`` with `false`, and a view faded below what
    /// SwiftUI hit-tests (`_OpacityView`).
    ///
    /// The regions of any ANCHORED overlay the subtree floated have to go
    /// too — a pop-up menu is carried in `overlays` rather than in the
    /// buffer's own lines, so clearing only the top level would leave a
    /// drop-down clickable underneath a view that just said it was not.
    ///
    /// A CENTRED one is exempt, for the reason `_HiddenView` above spells
    /// out: a `.sheet` presented from this subtree is not part of this
    /// subtree's hit area, it is a panel over the whole screen with its own
    /// buttons. Clearing its regions produced a dialog that drew perfectly
    /// and whose every button was dead — and the modifier the author wrote
    /// was about the page, not about the dialog it opens.
    ///
    /// Targets only: a geometry marker is not something to click, and a view
    /// that takes no clicks is still drawn where it is drawn.
    mutating func removeSubtreeHitTargets() {
        removeHitTargets()
        for index in overlays.indices where !overlays[index].isScreenLevel {
            overlays[index].content.removeHitTargets()
        }
    }
}

// MARK: - Seeing Through the Wrapper

/// - Note: Blanking each member is blanking the pair, and the geometry each
///   member reports is unchanged — which is the whole point of `.hidden()`.
@MainActor extension _HiddenView: ContentRewrapping {
    /// Its content's geometry is its own — it blanks the cells its content takes, where they are — so a guide
    /// inside it passes unmoved (``SingleContentWrapper/_keepsContentGeometry``).
    static var _keepsContentGeometry: Bool { true }

    var wrappedContent: Content { content }

    /// Its content is laid out in its own context (``SingleContentWrapper/wrappedContentContext(_:)``).
    func wrappedContentContext(_ context: RenderContext) -> RenderContext? { context }

    func rewrapping<V: View>(_ view: V) -> any View {
        _HiddenView<V>(content: view)
    }
}

/// Body deliberately empty: `ChildViewProvider` has the whole implementation
/// for a ``SingleContentWrapper``.
@MainActor extension _HiddenView: ChildViewProvider where Content: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``SingleContentWrapper``.
@MainActor extension _HiddenView: GridRowProviding where Content: GridRowProviding {}

/// - Note: Dropping each member's hit regions is dropping the pair's; there are
///   no regions belonging to the group itself.
@MainActor extension _HitTestingView: ContentRewrapping {
    var wrappedContent: Content { content }

    /// Its content is laid out in its own context (``SingleContentWrapper/wrappedContentContext(_:)``).
    func wrappedContentContext(_ context: RenderContext) -> RenderContext? { context }

    func rewrapping<V: View>(_ view: V) -> any View {
        _HitTestingView<V>(content: view, enabled: enabled)
    }
}

/// Body deliberately empty: `ChildViewProvider` has the whole implementation
/// for a ``SingleContentWrapper``.
@MainActor extension _HitTestingView: ChildViewProvider where Content: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``SingleContentWrapper``.
@MainActor extension _HitTestingView: GridRowProviding where Content: GridRowProviding {}

// MARK: - Removal Transitions

/// Draws its content unchanged, at its own identity, so a removal transition
/// written inside it plays — see `DrawsContentUnchanged`.
@MainActor extension _HitTestingView: DrawsContentUnchanged {}
