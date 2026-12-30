//  🖥️ TUI — A Terminal UI framework for Swift
//  DragAndDrop.swift
//
//  `.draggable(_:)` / `.dropDestination(for:action:isTargeted:)` — modelled
//  on SwiftUI's current (Transferable-era) drag-and-drop API, with the
//  deliberate terminal deviations documented on each entry point: payloads
//  are unconstrained in-process values (CoreTransferable is Apple-only and a
//  terminal cannot reach the system pasteboard anyway), and the drop action
//  receives a ``DropInfo`` (cell coordinates + the modifiers held at
//  release) instead of a `CGPoint`.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUIView

// MARK: - Draggable

/// The view wrapper created by ``View/draggable(_:)``.
///
/// Renders its content and claims left presses over it: a press followed by
/// any cursor movement begins a drag session (the payload is evaluated
/// then), the drag preview follows the cursor as a floating overlay, and
/// release either drops on a targeted ``View/dropDestination(for:action:isTargeted:)``
/// or cancels. A press released without movement is a CLICK, forwarded to
/// the interactive child under the cursor — so a `Button` (or any control)
/// wrapped in `.draggable` still clicks, matching SwiftUI. Hover
/// transitions forward the same way, so the child keeps its hover
/// affordance. Only genuine drags (press + movement) are consumed here.
nonisolated package struct DraggableModifier<Content: View, Payload>: View {
    let content: Content
    let payload: () -> Payload
    let preview: AnyView?

    @MainActor package var body: Never {
        fatalError("DraggableModifier renders via Renderable")
    }
}

/// `DraggableModifier`'s `StateStorage` slots, by name.
private enum DraggableStateIndex {
    // Negative: the modifier renders its content at its own identity, and
    // 0... belongs to a composite content view's own @State. Range -180 in
    // `StateStorage.StateKey`'s reserved-range table.
    /// The focus id of its own stop, for Copy (`TransferKeys.ownStop`).
    static let ownStop = -180
}

@MainActor extension DraggableModifier: Renderable, Layoutable {
    package func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: TransferKeys.measureContext(context))
    }

    package func renderToBuffer(context: RenderContext) -> FrameBuffer {
        // The keyboard's way to the payload: Copy while the view holds the
        // focus (`TransferKeys`), on a stop of the content's or one of its own.
        let keys = TransferKeys.applies(in: context)
        let own =
            keys
            ? TransferKeys.ownStop(prefix: "draggable", propertyIndex: DraggableStateIndex.ownStop, context: context)
            : nil
        var buffer = TUIView.renderToBuffer(content, context: TransferKeys.contentContext(context, own: own))
        let stops = own.map { TransferKeys.stops(of: buffer, ownID: $0.id, context: context) } ?? []
        if !stops.isEmpty {
            let payload = self.payload
            TransferKeys.register("c", focusIDs: stops, context: context) { _, clipboard in
                clipboard.copy([payload()])
                return true
            }
        }

        guard !context.isMeasuring,
            let dispatcher = context.environment.mouseEventDispatcher,
            let session = context.environment.dragAndDropSession
        else { return buffer }

        // A view being carried has LEFT its place: it is in the user's hand,
        // floating at the cursor, and drawing it here as well would be one
        // thing shown twice. Row reordering has always worked this way (see
        // `RowReorderFeedback.cursor`); a `.draggable` row in a list that a
        // drag is transferring OUT of now reads the same, rather than sitting
        // there as if nothing were happening.
        //
        // Blank rather than absent: the view owns this space in the layout,
        // and a list closing up under the pointer mid-drag would move the very
        // rows the drop is aimed between. A `List` drawing a landing SLOT for
        // this same drag collapses the row around the blank instead, so the
        // list keeps its length — see `_ListCore.decorateForReorder`.
        //
        // The answer is the session's, which no memo keys on: the session
        // reports every change of it to the render cache
        // (`DragAndDropSession.renderInvalidation`), so a memo above this view
        // is not served the card while the card is in the hand.
        let identity = context.identity
        if session.isDragSource(identity) {
            buffer = FrameBuffer(
                lines: Array(
                    repeating: String.spaces(max(0, buffer.width)),
                    count: max(1, buffer.height)))
        }

        // A disabled view starts no drag, as its keys pick nothing up: no
        // handle, and no payload told to a container gathering a selection.
        // The environment's flag, so a `.disabled(true)` around this modifier
        // stops it and one inside it (`.disabled(true).draggable(x)`) does
        // not, which is SwiftUI's scoping, measured for `draggable(_:)` and
        // `onDrag(_:)` alike (`Tools/SwiftUIProbes/Drags and drops on a
        // disabled view (H-35)`) and the same as `onHover`'s.
        guard context.environment.isEnabled else { return buffer }

        // The floating preview: the explicit preview view when given, else
        // the content's own rendered buffer (regions/overlays stripped — the
        // preview is purely visual).
        var previewBuffer: FrameBuffer
        if let preview {
            previewBuffer = TUIView.renderToBuffer(preview, context: context)
        } else {
            previewBuffer = buffer
        }
        // Cut to its drag-preview content shape, where one covers it
        // (`contentShape(.dragPreview, _:)`).
        if let kept = previewBuffer.contentShapeRuns(.dragPreview) {
            previewBuffer = previewBuffer.clearing(keeping: kept)
        }
        previewBuffer.hitTestRegions = []
        previewBuffer.overlays = []

        let payload = self.payload
        let capturedPreview = previewBuffer
        // Told to a container gathering a selection this frame, and journalled so a
        // memo serving this view tells it too (decisions DRAG-SELECTION). The
        // picture goes with it: a selection's drag stacks the rows it shows.
        session.notePayload({ payload() }, preview: capturedPreview, for: identity)
        if let journal = context.recordingEffectJournal {
            let token = context.environment.keyChannelToken
            journal.append(
                EffectJournal.Entry(kind: Self.payloadKind, channelToken: token) { replay in
                    replay.environment.dragAndDropSession?.notePayload(
                        { payload() }, preview: capturedPreview, for: identity)
                })
        }
        let anchor = context.environment.dragPreviewAnchor
        let allowed = context.environment.allowedDragOperations
        // In a list row, whose list gathers its selection on the frame after
        // the drag begins (decisions DRAG-SELECTION).
        let inListRow = context.environment.listRowEditRestrictions?.currentRowIndex != nil
        let handle = _DragHandle.install(
            on: &buffer,
            context: context,
            dispatcher: dispatcher,
            focusID: own.flatMap { stops == [$0.id] ? $0.id : nil },
            onDragBegin: { _, grab in
                // A payload that turns out to be nothing — an `itemProvider`
                // that vends `nil` — starts no drag: the gesture goes on, and
                // carries nothing anywhere, as SwiftUI's does.
                let value = payload()
                guard !Self.isNilOptional(value) else { return }
                session.begin(
                    payload: value, preview: capturedPreview,
                    grabX: grab.x, grabY: grab.y, anchor: anchor, source: identity, allowedOperations: allowed)
                if inListRow { session.awaitSelectionGathering() }
            },
            onDragMove: { _ in session.dragMoved() },
            onDragEnd: { _ in
                let dropped = session.performDrop()
                FocusDebugLog.write("draggable drop performed=\(dropped)")
            })
        // The keyboard's pick-up: the chord on a stop of the view carries it
        // (A53-KEYBOARD-DRAG).
        if !stops.isEmpty, let focusManager = context.environment.focusManager {
            let chord = DragAndDropSession.carryChord
            TransferKeys.registerChord(chord, focusIDs: stops, context: context) { [weak focusManager] focused in
                let value = payload()
                guard let focusManager, !Self.isNilOptional(value) else { return false }
                return session.beginCarry(
                    payload: value, preview: capturedPreview, source: identity, allowedOperations: allowed,
                    origin: focused, handle: handle, focusManager: focusManager)
            }
        }
        // In a list row, which is no stop of its own, the list answers for it
        // on its cursor row: Copy, and its pick-up chord carries it.
        let drag = RowDrag(
            payload: {
                let value = payload()
                return Self.isNilOptional(value) ? nil : value
            },
            pickUp: { origin, focusManager in
                let value = payload()
                guard !Self.isNilOptional(value),
                    session.beginCarry(
                        payload: value, preview: capturedPreview, source: identity, allowedOperations: allowed,
                        origin: origin, handle: handle, focusManager: focusManager)
                else { return false }
                // Its list gathers the selection on the next frame, which the
                // keys behind the pick-up wait for.
                session.awaitSelectionGathering()
                return true
            })
        RowDragReporter.reportToListRow(drag, context: context)
        return buffer
    }
}

@MainActor extension DraggableModifier {
    /// The journal kind of a `.draggable`'s payload, told to a container
    /// gathering a selection.
    static var payloadKind: EffectJournal.Kind { EffectJournal.Kind("draggablePayload") }
}

extension DraggableModifier {
    /// Whether `value` is an optional holding nothing, whatever it wraps.
    fileprivate static func isNilOptional(_ value: Any) -> Bool {
        let mirror = Mirror(reflecting: value)
        return mirror.displayStyle == .optional && mirror.children.isEmpty
    }
}

// MARK: - Drop Destination

// Measured: `Tools/SwiftUIProbes/Drags and drops on a disabled view (H-35)`. The keyboard's
// drag: owner 2026-11-23, H35-DROP (c): a keyboard route or neither.
/// The view wrapper created by ``View/dropDestination(for:action:isTargeted:)``.
///
/// Renders its content and registers its on-screen rectangle as a drop
/// target for payloads of `Payload`. The region's own mouse handler is
/// inert (clicks fall through to the content) — the rectangle exists so the
/// active drag session can hit-test it.
///
/// Under `.disabled(true)` the pointer still drops here, as it does on
/// SwiftUI's: the destination is registered and takes the drop, the modifier
/// inside the disabled scope or outside it. So does a drag carried from the
/// keyboard, which reaches it though it is no focus stop; Paste does not,
/// since nothing focuses it.
nonisolated package struct DropDestinationModifier<Content: View, Payload>: View {
    let content: Content
    /// Whether the view takes drops at all. Off, it registers no zone, so a
    /// drag passes over it as over anything else.
    var isEnabled = true
    let action: ([Payload], DropInfo) -> Bool
    let isTargeted: (Bool) -> Void

    @MainActor package var body: Never {
        fatalError("DropDestinationModifier renders via Renderable")
    }
}

/// `DropDestinationModifier`'s `StateStorage` slots, by name.
private enum DropDestinationStateIndex {
    // Negative: the modifier renders its content at its own identity, and
    // 0... belongs to a composite content view's own @State. Range -190 in
    // `StateStorage.StateKey`'s reserved-range table.
    /// The focus id of its own stop, for Paste (`TransferKeys.ownStop`).
    static let ownStop = -190
}

/// Shared focus-stop and paste-key wiring for drop-target modifiers
/// (`DropDestinationModifier` and `ItemProviderDropModifier`).
@MainActor enum DropTargetWiring {
    struct Stops {
        let focusIDs: [String]
        let ownFocusID: String?
        let unfocusableStop: String?
    }

    static func render<Content: View>(
        _ content: Content, isEnabled: Bool, ownStopPrefix: String, ownStopPropertyIndex: Int,
        context: RenderContext, install: (inout FrameBuffer, Stops) -> Void
    ) -> FrameBuffer {
        let keys = isEnabled && TransferKeys.applies(in: context)
        let own =
            keys
            ? TransferKeys.ownStop(prefix: ownStopPrefix, propertyIndex: ownStopPropertyIndex, context: context)
            : nil
        var buffer = TUIView.renderToBuffer(content, context: TransferKeys.contentContext(context, own: own))
        guard !context.isMeasuring, isEnabled else { return buffer }
        let stops = own.map { TransferKeys.stops(of: buffer, ownID: $0.id, context: context) } ?? []
        let resolved = Stops(
            focusIDs: stops,
            ownFocusID: own.flatMap { stops == [$0.id] ? $0.id : nil },
            unfocusableStop: TransferKeys.unfocusableStop(own: own?.id, stops: stops, context: context))
        install(&buffer, resolved)
        return buffer
    }

    static func registerPaste(
        on stops: [String], context: RenderContext,
        handle: @escaping (String, ClipboardAccess) -> Bool
    ) {
        guard !stops.isEmpty else { return }
        TransferKeys.register("v", focusIDs: stops, context: context) { event, clipboard in
            let text: String?
            if case .paste(let pasted) = event.key { text = pasted } else { text = clipboard.read() }
            guard let text, !text.isEmpty else { return false }
            return handle(text, clipboard)
        }
    }
}

@MainActor extension DropDestinationModifier: Renderable, Layoutable {
    package func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: TransferKeys.measureContext(context))
    }

    package func renderToBuffer(context: RenderContext) -> FrameBuffer {
        // The keyboard's way to drop here: Paste while the view holds the
        // focus (`TransferKeys`), of what a focused `.draggable` copied, or
        // of text that reads as `Payload`.
        let action = self.action
        return DropTargetWiring.render(
            content, isEnabled: isEnabled, ownStopPrefix: "dropdestination",
            ownStopPropertyIndex: DropDestinationStateIndex.ownStop, context: context
        ) { buffer, resolved in
            DropTargetWiring.registerPaste(on: resolved.focusIDs, context: context) { text, clipboard in
                guard let items = clipboard.paste(text, as: Payload.self), !items.isEmpty else { return false }
                // Dropped from the keyboard.
                return action(items, .pasted(items))
            }
            DropZone.install(
                on: &buffer, context: context,
                // A selection's values (`DragItems`) land here where every one is
                // a `Payload`, all in one call, in the selection's order.
                accepts: { DragAndDropSession.items(of: $0).allSatisfy { $0 is Payload } },
                perform: { payload, info in
                    let typed = DragAndDropSession.items(of: payload).compactMap { $0 as? Payload }
                    guard !typed.isEmpty else { return false }
                    return action(typed, info)
                },
                setTargeted: isTargeted, focusIDs: resolved.focusIDs, ownFocusID: resolved.ownFocusID,
                unfocusableStop: resolved.unfocusableStop)
        }
    }
}

// MARK: - View Extensions

extension View {
    /// Makes this view draggable within the app, carrying `payload`.
    ///
    /// Press and move to begin the drag: the view's rendered appearance
    /// follows the cursor as a floating preview, and releasing over a
    /// matching ``View/dropDestination(for:action:isTargeted:)`` delivers
    /// the payload (evaluated lazily, at drag start).
    ///
    /// The whole view surface acts as the drag handle, but interactive
    /// children keep working: a press released without movement is delivered
    /// to the child under the cursor as an ordinary click (and hover rides
    /// through likewise), so `Button { … }.draggable(value)` both clicks and
    /// drags — matching SwiftUI. Only genuine drags are consumed.
    ///
    /// From the keyboard (TUI-specific): while the view holds the focus, Copy
    /// (⌘C, through ``EnvironmentValues/commandKey``) copies the payload, and
    /// Paste on a focused ``View/dropDestination(for:isEnabled:action:)`` drops
    /// it there. A view with focus stops of its own answers on those; one with
    /// none is given a stop, and reads ``EnvironmentValues/isFocused`` to show
    /// it.
    ///
    /// Differs from SwiftUI: the payload needs no `Transferable` conformance
    /// (CoreTransferable is Apple-only, and there is no system pasteboard to
    /// marshal through — drags stay inside the app; see
    /// <doc:DifferencesFromSwiftUI>).
    ///
    /// - Parameter payload: The value delivered on drop, evaluated when the
    ///   drag begins.
    /// - Returns: A draggable view.
    nonisolated public func draggable<Payload>(
        _ payload: @autoclosure @escaping () -> Payload
    ) -> some View {
        DraggableModifier(content: self, payload: payload, preview: nil)
    }

    /// Makes this view draggable, with a custom drag preview shown at the
    /// cursor instead of the view's own rendered appearance.
    ///
    /// - Parameters:
    ///   - payload: The value delivered on drop, evaluated at drag start.
    ///   - preview: The floating preview view.
    /// - Returns: A draggable view.
    nonisolated public func draggable<Payload, Preview: View>(
        _ payload: @autoclosure @escaping () -> Payload,
        @ViewBuilder preview: () -> Preview
    ) -> some View {
        DraggableModifier(content: self, payload: payload, preview: AnyView(preview()))
    }

    /// Marks this view as a destination for drags carrying `Payload` values.
    ///
    /// While a matching drag hovers over the view, `isTargeted` receives
    /// `true` (and `false` when it leaves or ends) — use it to highlight the
    /// zone. On release, `action` receives the dropped values and a
    /// ``DropInfo`` (the drop cell in the view's local space plus the
    /// modifiers held at release — a deliberate deviation from SwiftUI's
    /// `CGPoint`, since a terminal deals in cells and can observe modifiers
    /// throughout a drag; see <doc:DifferencesFromSwiftUI>); return whether the drop was accepted.
    ///
    /// - Parameters:
    ///   - payloadType: The payload type this destination accepts.
    ///   - action: Performs the drop; returns `true` if the values were taken.
    ///   - isTargeted: Observes whether a compatible drag is over the view.
    /// - Returns: A view that can receive drops.
    nonisolated public func dropDestination<Payload>(
        for payloadType: Payload.Type = Payload.self,
        action: @escaping ([Payload], DropInfo) -> Bool,
        isTargeted: @escaping (Bool) -> Void = { _ in }
    ) -> some View {
        DropDestinationModifier<Self, Payload>(
            content: self, action: action, isTargeted: isTargeted)
    }

    // Decisions A53: `DropSession` is handed out nowhere yet.
    /// Marks this view as a destination for drags carrying `Payload` values,
    /// which it takes while `isEnabled` — SwiftUI's
    /// `dropDestination(for:isEnabled:action:)`.
    ///
    /// ```swift
    /// Color.pink
    ///     .dropDestination(for: String.self, isEnabled: acceptsTitles) { titles, info in
    ///         model.add(titles, at: info.location)
    ///     }
    /// ```
    ///
    /// The action is handed a ``DropInfo`` where SwiftUI's is handed a
    /// ``DropSession``, which TUI has as a value and hands out nowhere yet;
    /// the drop's ``DropInfo/location`` is on both. A
    /// drop the action is called for is taken. From the keyboard (TUI-specific),
    /// Paste (⌘V, or the terminal's own paste) while the view holds the focus
    /// drops what a focused `.draggable` copied, or text that reads as
    /// `Payload`, at the view's first cell. While
    /// `isEnabled` is `false` the view is no destination at all: a drag
    /// passes over it as over anything else.
    ///
    /// - Parameters:
    ///   - payloadType: The payload type this destination accepts.
    ///   - isEnabled: Whether the view takes drops.
    ///   - action: Performs the drop, given the values and where they landed.
    /// - Returns: A view that can receive drops.
    nonisolated public func dropDestination<Payload>(
        for payloadType: Payload.Type = Payload.self, isEnabled: Bool = true,
        action: @escaping ([Payload], DropInfo) -> Void
    ) -> some View {
        DropDestinationModifier<Self, Payload>(
            content: self, isEnabled: isEnabled,
            action: { values, info in
                action(values, info)
                return true
            },
            isTargeted: { _ in })
    }
}

// MARK: - Seeing Through the Wrapper (the READ direction)

// Groups: `Tools/SwiftUIProbes/Modified groups (GROUP-WRAPPERS)/`.
/// Names its content so a container asking for a z-index or an alignment guide
/// can look through this wrapper instead of stopping at it. It also hands on
/// the members of a group it is written on, each inside a copy of it, as
/// SwiftUI puts a modifier written on a group round each member.
@MainActor extension DraggableModifier: ContentRewrapping {
    /// A copy of it round `view`, a member of the group it is written on.
    package func rewrapping<V: View>(_ view: V) -> any View { rewrappingFormRow(view) }

    /// Its content's geometry is its own — it registers a drag source over its content, where it is — so a guide
    /// inside it passes unmoved (``SingleContentWrapper/_keepsContentGeometry``).
    package static var _keepsContentGeometry: Bool { true }

    package var wrappedContent: Content { content }

    /// Its content is laid out in its own context (``SingleContentWrapper/wrappedContentContext(_:)``).
    package func wrappedContentContext(_ context: RenderContext) -> RenderContext? { context }
}

// Groups: `Tools/SwiftUIProbes/Modified groups (GROUP-WRAPPERS)/`.
/// Names its content so a container asking for a z-index or an alignment guide
/// can look through this wrapper instead of stopping at it. It also hands on
/// the members of a group it is written on, each inside a copy of it, as
/// SwiftUI puts a modifier written on a group round each member.
@MainActor extension DropDestinationModifier: ContentRewrapping {
    /// A copy of it round `view`, a member of the group it is written on.
    package func rewrapping<V: View>(_ view: V) -> any View { rewrappingFormRow(view) }

    package var wrappedContent: Content { content }

    /// Its content is laid out in its own context (``SingleContentWrapper/wrappedContentContext(_:)``).
    package func wrappedContentContext(_ context: RenderContext) -> RenderContext? { context }
}

// MARK: - Removal Transitions

/// Draws its content unchanged, at its own identity, so a removal transition
/// written inside it plays — see `DrawsContentUnchanged`.
@MainActor extension DropDestinationModifier: DrawsContentUnchanged {}

/// Hands the members of a group it is written on to the container round it,
/// each inside a copy of it (``ContentRewrapping``).
@MainActor extension DraggableModifier: ChildViewProvider where Content: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``ContentRewrapping`` wrapper.
@MainActor extension DraggableModifier: GridRowProviding where Content: GridRowProviding {}

/// Hands the members of a group it is written on to the container round it,
/// each inside a copy of it (``ContentRewrapping``).
@MainActor extension DropDestinationModifier: ChildViewProvider where Content: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``ContentRewrapping`` wrapper.
@MainActor extension DropDestinationModifier: GridRowProviding where Content: GridRowProviding {}
