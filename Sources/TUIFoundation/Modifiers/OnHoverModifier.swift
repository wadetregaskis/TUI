//  🖥️ TUI — A Terminal UI framework for Swift
//  OnHoverModifier.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUICore

// MARK: - On Hover Modifier

/// A modifier that fires a callback when the cursor enters or
/// leaves the wrapped view's hit region.
///
/// `OnHoverModifier` participates in TUI's hover state
/// machine, which lives in `MouseEventDispatcher`: bare
/// `.moved` events on the dispatcher synthesise `.entered` /
/// `.exited` transitions whenever the cursor crosses a region
/// boundary. The modifier registers a handler that reacts to
/// only those synthetic phases — never raw motion — and
/// surfaces them through a SwiftUI-compatible callback shape.
///
/// The modifier also calls
/// `MouseEventDispatcher.requestFeature(_:)` every frame with
/// `.motion`, so the terminal switches into any-event
/// mouse-tracking mode while the view is on screen. Once the
/// view disappears the request is no longer made and the
/// dispatcher relaxes back to whatever the base scene-level
/// ``MouseSupport`` configuration set.
nonisolated package struct OnHoverModifier<Content: View>: View {
    /// The content view.
    let content: Content

    /// Where the cells the callback is told are measured from: the view's
    /// own top-left (`.local`) or the terminal's (`.global`).
    var coordinateSpace: CoordinateSpace = .local

    /// Whether the callback reads where the pointer is, which asks the terminal
    /// to report it within the cell where it can. `.onHover` doesn't.
    var readsLocation = false

    /// Whether the pointer resting over the view enters it again when a
    /// reshape brings it back, as when something covering it goes — see
    /// `MouseEventDispatcher.registerHoverObserver(in:reentersAfterReshape:_:)`.
    var reentersAfterReshape = false

    /// The hover callback: told when the cursor enters the view's hit region,
    /// moves within it, and leaves it, with where it is. `.onHover` hears the
    /// crossings and not the moves.
    let observe: @MainActor (HoverTransition) -> Void

    @MainActor package var body: Never {
        fatalError("OnHoverModifier renders via Renderable")
    }
}

// MARK: - Renderable

@MainActor extension OnHoverModifier: Renderable {
    package func renderToBuffer(context: RenderContext) -> FrameBuffer {
        var buffer = TUIView.renderToBuffer(content, context: context)

        // SwiftUI parity (verified empirically on macOS 15): a hover callback
        // registered INSIDE a `.disabled(true)` scope never fires, while one
        // attached outside the disabled subtree (`.disabled(true).onHover`)
        // still does. Gating on the environment's `isEnabled` reproduces that
        // scoping exactly — the outer-attachment case renders this modifier
        // with an enabled environment.
        guard !context.isMeasuring,
              context.environment.isEnabled,
              let dispatcher = context.environment.mouseEventDispatcher
        else {
            return buffer
        }

        // Ask the dispatcher to enable motion reporting for this
        // frame — necessary because the terminal only emits
        // `.moved` events when motion tracking is active.
        dispatcher.requestFeature(.motion, in: context)
        if readsLocation { dispatcher.requestFeature(.subCellLocations, in: context) }

        let capturedObserve = observe
        // The dispatcher hands a handler cells local to its region; the
        // global ones are those plus the region's origin, which is known only
        // where the region was composited — so it is looked up when the event
        // comes, by the id the registration returns. A named space's are those
        // plus where the space's owner found this view (`PointerSpaceOrigin`).
        let space = coordinateSpace
        let spaceOrigin = PointerSpaceOrigin(
            named: space.isNamed ? [space] : [], global: space == .global, context: context)
        spaceOrigin?.stamp(into: &buffer, context: context)
        // On a canvas, its own space is in its square units.
        let unitsPerRow = readsLocation ? buffer.canvasUnitsPerRow ?? 1 : 1
        // An OBSERVER, not an ordinary region. This region goes on after the
        // content's, so on every cell it is the innermost match, and as an
        // ordinary region it took the `.entered` / `.exited` the wrapped
        // control needs for its own hover face — `Button("Save") {}.onHover { … }`
        // never lit up, where SwiftUI keeps both. See
        // `MouseEventDispatcher.registerHoverObserver(in:_:)`.
        let handlerID = dispatcher.registerHoverObserver(
            in: context, reentersAfterReshape: reentersAfterReshape
        ) { event in
            let location = event.location(in: space, origin: spaceOrigin, localUnitsPerRow: unitsPerRow)
            switch event.phase {
            case .entered:
                capturedObserve(.entered(location))
                return true
            case .exited:
                capturedObserve(.exited)
                return true
            case .moved:
                // Offered while the pointer stays inside; answering `false`
                // asks for no frame of its own — an action that changes state
                // asks for one through that state.
                capturedObserve(.moved(location))
                return false
            default:
                // Don't claim any non-hover event so other
                // siblings / parents still get a shot at it
                // (especially clicks and wheel scrolling).
                return false
            }
        }
        spaceOrigin?.handlerID = handlerID
        buffer.hitTestRegions += buffer.frameHitRegions(handlerID: handlerID)
        return buffer
    }
}

/// Where a registered region sits on the terminal, looked up when an event
/// arrives: the handler is built before the registration that names it, so the
/// id is filled in afterwards. A memo replaying the registration keeps the id,
/// and so the lookup.
final class RegionOrigin {
    private weak var dispatcher: MouseEventDispatcher?
    var handlerID: HitTestRegion.HandlerID?

    init(dispatcher: MouseEventDispatcher) {
        self.dispatcher = dispatcher
    }

    /// The region's top-left cell on the terminal, or `(0, 0)` while it has
    /// none.
    var offset: (x: Int, y: Int) {
        handlerID.flatMap { dispatcher?.regionOffset(for: $0) } ?? (x: 0, y: 0)
    }
}

// MARK: - Transitions

/// What a hover observer is told about the pointer, in its coordinate space.
enum HoverTransition {
    /// It came into the region, here.
    case entered(CGPoint)
    /// It moved here without leaving.
    case moved(CGPoint)
    /// It left.
    case exited
}

// MARK: - Hover Phase

// Cells for points: §2.2 of `Documentation/SwiftUI parity/SwiftUI compatibility guide.md`.
/// Where the pointer is over a view — SwiftUI's `HoverPhase`, as
/// ``View/onContinuousHover(coordinateSpace:perform:)`` hands it to its action.
///
/// The location is a `CGPoint`, as SwiftUI's is, measured in cells.
public enum HoverPhase: Equatable, Sendable {
    /// The pointer is over the view, at this location.
    case active(CGPoint)
    /// The pointer has left the view.
    case ended
}

// MARK: - Layoutable

@MainActor extension OnHoverModifier: Layoutable {
    /// Forwards measurement straight to the content — the
    /// hover modifier doesn't change layout.
    package func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: context)
    }
}

// MARK: - View Extension

extension View {
    /// Adds an action to perform when the cursor enters or leaves the view.
    ///
    /// ```swift
    /// Text("Hover me")
    ///     .onHover { isHovered in
    ///         print(isHovered ? "in" : "out")
    ///     }
    /// ```
    ///
    /// The action runs once each time the cursor crosses the view's edge, not for
    /// every move inside it.
    ///
    /// A hover effect may keep or enlarge the view's bounds, and the view stays
    /// hovered. It shouldn't shrink them so that they no longer hold the cursor:
    /// the action then hears that the cursor left, and doesn't hear it come back
    /// until the cursor next moves, which stops the view flickering between the
    /// two looks.
    ///
    /// > Note: Hover needs a terminal that reports mouse movement. This modifier
    ///   asks for that itself, whatever the scene's ``MouseSupport``.
    ///
    /// - Parameter action: A closure invoked with `true` when
    ///   the cursor enters and `false` when it leaves.
    /// - Returns: A view that reports cursor enter / exit
    ///   transitions to `action`.
    nonisolated public func onHover(perform action: @escaping @MainActor (Bool) -> Void) -> some View {
        OnHoverModifier(content: self) { transition in
            switch transition {
            case .entered: action(true)
            case .exited: action(false)
            case .moved: break
            }
        }
    }

    /// ``onHover(perform:)`` for a view that something else may cover and
    /// uncover under a pointer that stays put: the action hears the pointer
    /// leave as the cover comes, and enter again as it goes, where
    /// `.onHover` waits for the pointer to move (see its note on effects that
    /// shrink the view). For a view whose own hover changes nothing the
    /// pointer is over, or it would flicker.
    nonisolated package func onHover(
        reenteringWhenUncovered: Bool, perform action: @escaping @MainActor (Bool) -> Void
    ) -> some View {
        OnHoverModifier(content: self, reentersAfterReshape: reenteringWhenUncovered) { transition in
            switch transition {
            case .entered: action(true)
            case .exited: action(false)
            case .moved: break
            }
        }
    }

    // Owner's ruling of 2026-10-12: no deprecated SwiftUI API. No default
    // space: with one, a `@testable` import, which sees this, found
    // `.onContinuousHover { … }` ambiguous between it and the hidden pair
    // below, which takes any space.
    /// The hover action with its space given as a ``CoordinateSpace`` value —
    /// the form SwiftUI deprecated for the protocol one, internal here: what
    /// the public form attaches by.
    nonisolated func onContinuousHover(
        coordinateSpace: CoordinateSpace, perform action: @escaping @MainActor (HoverPhase) -> Void
    ) -> some View {
        OnHoverModifier(content: self, coordinateSpace: coordinateSpace, readsLocation: true) { transition in
            switch transition {
            case .entered(let location), .moved(let location): action(.active(location))
            case .exited: action(.ended)
            }
        }
    }

    /// Adds an action to perform when the pointer enters the view, moves
    /// within it, and leaves it — SwiftUI's `onContinuousHover`.
    ///
    /// ```swift
    /// @State private var hoverCell: CellPoint?
    ///
    /// Grid { … }
    ///     .onContinuousHover { phase in
    ///         switch phase {
    ///         case .active(let location): hoverCell = CellPoint(location)
    ///         case .ended: hoverCell = nil
    ///         }
    ///     }
    /// ```
    ///
    /// The action runs with ``HoverPhase/active(_:)`` when the pointer comes
    /// in and each time the terminal reports it moving within, and with
    /// ``HoverPhase/ended`` when it leaves. Most terminals report the pointer's
    /// cell, so a move is the pointer reaching another cell and the location a
    /// whole number; one in pixel reporting reports it within the cell. On a
    /// ``Canvas`` the local location is in the canvas's units, as what it draws
    /// is.
    /// Like ``View/onHover(perform:)`` it needs the terminal's any-event mouse
    /// reporting, which it asks for while the view is on screen, and a view
    /// inside `.disabled(true)` hears nothing.
    ///
    /// - Parameters:
    ///   - coordinateSpace: Where the location is measured from: the view's
    ///     own top-left cell (`.local`, the default) or the terminal's
    ///     (`.global`).
    ///   - action: The action, given the phase.
    /// - Returns: A view that reports the pointer over it to `action`.
    nonisolated public func onContinuousHover(
        coordinateSpace: some CoordinateSpaceProtocol = .local,
        perform action: @escaping @MainActor (HoverPhase) -> Void
    ) -> some View {
        onContinuousHover(coordinateSpace: coordinateSpace.coordinateSpace, perform: action)
    }
}

// MARK: - Closure Values

// SwiftUI's hover actions take a plain closure value, and a `@MainActor` method
// or closure value from a module built in the Swift 5 language mode, and TUI's
// `@MainActor` ones refuse the first and warn at the second (see
// MainActorClosureValues.swift in TUICore), so each has a twin here taking an
// `@isolated(any)` action, as `Button`'s do. Not disfavoured, as its
// `@MainActor` modifier isn't: disfavoured, it lost a Swift 5 module's
// `@MainActor` value, and its warning, to that modifier. A closure literal is
// still the main actor's wherever it is written. Hidden from the
// documentation, where it would only read as a duplicate.
extension View {
    /// As the modifier of the same shape taking a `@MainActor` action, for a
    /// closure value that is not one.
    @_documentation(visibility: private)
    nonisolated public func onHover(perform action: @escaping @isolated(any) (Bool) -> Void) -> some View {
        onHover(perform: MainActorClosure.assumedHandler(MainActorClosure.plainHandler(action)))
    }

    // `onContinuousHover(coordinateSpace:perform:)` again, as a pair of its
    // own that is not generic: the space is `any CoordinateSpaceProtocol`,
    // which takes every space the generic modifier does, `.local`, `.global`
    // and `.named(_:)` included, and with none given is local. Between two
    // overloads generic over the space, a Swift 5 client's closure value,
    // plain or a `@MainActor` one, took the `@MainActor` one and its warning
    // on 6.2.4 and 6.3.3 (6.4.3 took the twin): in statements always, and
    // inside a view builder of more than one view too once `ViewBuilder` lost
    // its `buildExpression` taking an optional, which SwiftUI's hasn't.
    // Between these two a value takes the twin and a literal the `@MainActor`
    // one, as with `onHover`, and a non-generic overload ranks above a generic
    // one, so every call reaches this pair, with a space or without (measured
    // in each language mode, in statements and in view builders of one view
    // and of several, on Xcode's and swift.org's 6.2.4, 6.3.3 and 6.4.3;
    // `CompileCorpusHandlerValues.swift` keeps it so). The generic modifier
    // stays as SwiftUI declares it, the one the documentation shows.

    /// As ``View/onContinuousHover(coordinateSpace:perform:)``.
    @_documentation(visibility: private)
    nonisolated public func onContinuousHover(
        coordinateSpace: any CoordinateSpaceProtocol = .local,
        perform action: @escaping @MainActor (HoverPhase) -> Void
    ) -> some View {
        onContinuousHover(coordinateSpace: coordinateSpace.coordinateSpace, perform: action)
    }

    /// As the modifier of the same shape taking a `@MainActor` action, for a
    /// closure value that is not one.
    @_documentation(visibility: private)
    nonisolated public func onContinuousHover(
        coordinateSpace: any CoordinateSpaceProtocol = .local,
        perform action: @escaping @isolated(any) (HoverPhase) -> Void
    ) -> some View {
        onContinuousHover(
            coordinateSpace: coordinateSpace.coordinateSpace, perform: MainActorClosure.assumedHandler(MainActorClosure.plainHandler(action)))
    }
}

// MARK: - Seeing Through the Wrapper (the READ direction)

// Groups: `Tools/SwiftUIProbes/Modified groups (GROUP-WRAPPERS)/`.
/// Names its content so a container asking for a z-index or an alignment guide
/// can look through this wrapper instead of stopping at it. It also hands on
/// the members of a group it is written on, each inside a copy of it, as
/// SwiftUI puts a modifier written on a group round each member.
@MainActor extension OnHoverModifier: ContentRewrapping {
    /// A copy of it round `view`, a member of the group it is written on.
    package func rewrapping<V: View>(_ view: V) -> any View { rewrappingFormRow(view) }

    package var wrappedContent: Content { content }

    /// Its content is laid out in its own context (``SingleContentWrapper/wrappedContentContext(_:)``).
    package func wrappedContentContext(_ context: RenderContext) -> RenderContext? { context }
}

/// A hover action written on a form row is the row's the form lays out, which
/// keeps its place, as SwiftUI's form keeps a modified row.
@MainActor extension OnHoverModifier: FormRowRewrapping {
    package func rewrappingFormRow<V: View>(_ row: V) -> any View {
        OnHoverModifier<V>(
            content: row, coordinateSpace: coordinateSpace, readsLocation: readsLocation, observe: observe)
    }
}

// MARK: - Removal Transitions

/// Draws its content unchanged, at its own identity, so a removal transition
/// written inside it plays — see `DrawsContentUnchanged`.
@MainActor extension OnHoverModifier: DrawsContentUnchanged {}

/// Hands the members of a group it is written on to the container round it,
/// each inside a copy of it (``ContentRewrapping``).
@MainActor extension OnHoverModifier: ChildViewProvider where Content: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``ContentRewrapping`` wrapper.
@MainActor extension OnHoverModifier: GridRowProviding where Content: GridRowProviding {}
