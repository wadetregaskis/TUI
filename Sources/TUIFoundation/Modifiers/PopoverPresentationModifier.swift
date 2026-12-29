//  🖥️ TUI — A Terminal UI framework for Swift
//  PopoverPresentationModifier.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

// MARK: - PopoverAttachmentAnchor

/// Where a popover attaches to the view presenting it — SwiftUI's type of the
/// same name.
public enum PopoverAttachmentAnchor: Sendable, Equatable {
    /// Attach to a rectangle of the presenting view: `.rect(.bounds)`, the
    /// default, is the view's own frame, and `.rect(.rect(_:))` a rectangle in
    /// its cells. The popover is centred along the rectangle's edge that
    /// `arrowEdge` names — one wider than the rectangle starting where it
    /// starts, as a menu does — and flips around the rectangle when there is
    /// no room.
    case rect(Anchor<CellRect>.Source)

    /// Attach at a point within the presenting view's frame.
    case point(UnitPoint)

    // Not `==`: an explicit `==` is one more overload in every `a == b` an importer type-checks (Q-API-1, 2026-12-13).
    /// Two anchors attach a popover to the same place. Written out because
    /// `Anchor.Source` is not `Equatable` — SwiftUI's is not.
    @_implements(Equatable, ==(_:_:))
    public static func _isEqual(_ lhs: Self, _ rhs: Self) -> Bool {
        switch (lhs, rhs) {
        case (.rect(let left), .rect(let right)): left.geometry == right.geometry
        case (.point(let left), .point(let right)): left == right
        default: false
        }
    }
}

// MARK: - popover(…)

// `View.popover(isPresented:…)` and `popover(item:…)` are declared in
// TUIPresentation (`View+Popover.swift`), beside the sheet and the cover a
// popover adapts to in a compact size class (decisions A21).

// MARK: - Modifier

/// Presents `popover` as a bordered panel anchored to `content`.
nonisolated package struct PopoverPresentationModifier<Content: View, Popover: View>: View {
    let content: Content
    let isPresented: Binding<Bool>
    let popover: Popover
    let attachmentAnchor: PopoverAttachmentAnchor
    let arrowEdge: Edge

    /// The identity key of the item this popover is ABOUT, or `nil` for the
    /// `isPresented:` form. See ``ModalPresentationModifier/itemKey``: the two
    /// presenters key their presented content on exactly the same terms.
    var itemKey: String?

    /// Whether `isPresented` is state the presenter owns: a `@State` of the
    /// view whose body this popover is, so that every change to it reaches
    /// every memo holding the popover — they are that view's ancestors.
    ///
    /// Then a closed frame declares a render side effect only when it has a
    /// section to tear down — the first after the popover was up — as
    /// `.contextMenu`'s does, and the closed popover costs a memo above it
    /// nothing. `View.popover` leaves this off: an app's binding may be state
    /// anywhere, and a row memo keyed by its element cannot see such state
    /// change (a ForEach row capturing it), so a closed frame stored and
    /// served there would never show the popover. Every closed frame of such
    /// a popover declares, which keeps it out of every memo.
    var ownsPresentation = false

    /// The memberwise initialiser, spelled out because the synthesized one is
    /// internal and TUITabs makes these, for a tab's popovers, and
    /// TUIPickers, for a date picker's calendar.
    package init(
        content: Content,
        isPresented: Binding<Bool>,
        popover: Popover,
        attachmentAnchor: PopoverAttachmentAnchor,
        arrowEdge: Edge,
        itemKey: String? = nil,
        ownsPresentation: Bool = false
    ) {
        self.content = content
        self.isPresented = isPresented
        self.popover = popover
        self.attachmentAnchor = attachmentAnchor
        self.arrowEdge = arrowEdge
        self.itemKey = itemKey
        self.ownsPresentation = ownsPresentation
    }

    @MainActor package var body: Never {
        fatalError("PopoverPresentationModifier renders via Renderable")
    }
}

@MainActor extension PopoverPresentationModifier: Renderable {
    package func renderToBuffer(context: RenderContext) -> FrameBuffer {
        let contentContext = context.withChildIdentity(type: Content.self, index: 0)

        guard isPresented.wrappedValue else {
            if !context.isMeasuring { tearDownIfPresented(context: context) }
            let buffer = TUIView.renderToBuffer(content, context: contentContext)
            context.noteDepartureDrawnWhole(of: Content.self, at: contentContext.identity, by: Self.self)
            return buffer
        }
        let sectionID = Self.sectionID(context)

        var baseBuffer = TUIView.renderToBuffer(content, context: contentContext)
        guard !context.isMeasuring, context.environment.mouseEventDispatcher != nil else {
            return baseBuffer
        }

        // Presentation is a per-frame render side effect: a memoized replay
        // would skip the section registration and leave a popover that no
        // longer holds the keyboard.
        context.environment.volatileReadTracker?.recordRenderSideEffect()
        let isPresented = self.isPresented
        // Content that forbade interactive dismissal keeps Escape and the
        // outside click from closing it — the presenter's two gestures, and
        // SwiftUI's swipe-down in terminal form. A `Done` button inside, or
        // `@Environment(\.dismiss)`, still works; that is the point.
        let dismissIsDisabled =
            PresentationTraits.outermost(InteractiveDismissDisabling.self, of: popover)?
            .interactiveDismissIsDisabled ?? false
        // Through the gate, so content with a `dismissalConfirmationDialog` can
        // ask first — see `DismissalGate.forPresentation(context:propertyIndex:)`.
        let gate = DismissalGate.forPresentation(context: context, propertyIndex: StateIndex.dismissalGate)
        // A manual box at this identity, which nothing else hydrates: marked
        // so the end of the pass does not prune it and hand the content a new
        // gate — a new environment value — every frame.
        context.stateStorage?.markActive(context.identity)
        if ownsPresentation, let storage = context.stateStorage {
            storage.storage(for: Self.teardownKey(context), default: PopoverTeardown()).value.isPending = true
        }
        // Read again when the click arrives: the content, drawn, may forbid it
        // from further in than the trait above could see (`DismissalGate`).
        let dismiss = {
            guard !dismissIsDisabled, !gate.interactiveDismissIsDisabled else { return }
            gate.dismiss { isPresented.wrappedValue = false }
        }

        let focusManager = context.environment.focusManager
        focusManager?.registerSection(id: sectionID)
        // As a PRESENTED section: a sheet or menu opened from a control in the
        // popover holds the active section on top of it, and plain activation
        // took it back from that surface on every frame — see
        // `FocusManager.activatePresentedSection(id:)`.
        focusManager?.activatePresentedSection(id: sectionID)
        // Input-grabbing, so the app's chrome hotkeys don't fire behind it.
        focusManager?.markSectionModal(id: sectionID)
        // A popover holds arbitrary content, which may be entirely
        // non-focusable (a paragraph of text). Without this the end of the
        // render pass would hand the focus to whatever it could find — outside
        // the popover.
        focusManager?.markSectionFocusOptional(id: sectionID)
        // Closed with the sheet it was presented from: its binding set false
        // as the sheet goes, sooner than SwiftUI sets it. SwiftUI leaves it
        // true until the sheet is presented again, then clears it and does
        // not show the popover (`Tools/SwiftUIProbes/Stacked presentations
        // (HUNT-PRESENT)`, steps 16 and 17); the popover's state goes with the
        // sheet's content, so nothing is left to know it by then.
        focusManager?.noteClosingWithHost(id: sectionID) { isPresented.wrappedValue = false }
        context.environment.keyEventDispatcher!.grabInput(sectionID: sectionID)
        if PresentationTraits.preventTermination(of: popover) {
            context.environment.statusBar?.preventQuit()
        }
        // The popover's name for its Escape, until the content has drawn
        // (below): a claim, whose token names it as the popover's own. Made
        // where the content forbade interactive dismissal too, and the key
        // handled: Escape is the popover's either way — its content's cancel
        // button, or nothing (below). Left to fall through, it reached what
        // the app had bound Escape to behind the popover, live there: an
        // app-wide "⎋ back" took the page away from under it.
        let language = context.environment.stringLanguage
        let escapeClaim = context.environment.statusBar?.claimEscape(
            gate.escapeLabel(dismissal: .closePopover, in: language))
        // A claim that does not grab the input in the escape claim's sense,
        // which silences the focus path as an open drop-down menu does
        // (`InputHandler.focusPathHearsKeys`): a popover's content is views
        // with focus of their own, and their `onKeyPress` handlers heard
        // nothing while it was up — the compact date picker's calendar worked
        // its Return around that (decisions-D2C, "Found on the way"). The
        // app's chrome keys stay grounded behind it by its modal section,
        // above.
        context.environment.statusBar?.escapeClaimGrabsInput = false
        context.environment.keyEventDispatcher!.addHandler(sectionID: sectionID) { event in
            guard event.key == .escape else { return false }
            if dismissIsDisabled || gate.interactiveDismissIsDisabled, !gate.escapePressesCancelButton {
                return true
            }
            // The content's cancel button where it drew one, as on macOS
            // (`DismissalGate.escape`); an outside click still dismisses.
            gate.escape(isRepeat: event.phase == .repeat) { isPresented.wrappedValue = false }
            return true
        }

        // Keyed by the item, for the `item:` form — so a popover reopened for a
        // different row is a different view, with its own `@State`. See
        // ``ModalPresentationModifier``'s own keying for the whole reasoning.
        var popoverContext =
            (itemKey.map { context.withChildIdentity(erasedType: Popover.self, key: $0) }
            ?? context.withChildIdentity(type: Popover.self, index: 1))
            .withAvailableWidth(context.environment.terminalWidth)
            .withAvailableHeight(context.environment.overlayContentHeight)
        popoverContext.environment.activeFocusSectionID = sectionID
        // Where the content's state lies, for the frame it goes.
        notePresentedContent(at: popoverContext.identity, context: context)
        // Inside the view it was presented from, for the order its
        // `onDisappear`s run in (`LifecycleManager.notePresentedContent`).
        context.environment.lifecycle?.notePresentedContent(at: popoverContext.identity, inside: contentContext.identity)
        // Its `.toolbar`s draw their items themselves, in the popover: the
        // window's bars are inert while it is up, and a sheet it is over has
        // rows of its own.
        popoverContext.environment.hostToolbarsRoundTheirViews()
        // It holds the keyboard, so a sheet presented from it is a modal
        // (`LiveSheet.dock`).
        popoverContext.environment.isInModalPresentation = true
        popoverContext.leavePresenter()
        // `@Environment(\.dismiss)` inside the popover closes the POPOVER — the
        // same act as its Escape handler above. Left unset it would mean the
        // top-level dismissal, which is to quit the application.
        popoverContext.environment.isPresented = true
        // The same action every frame, or every memo in the popover keyed by
        // its environment missed on every frame (`DismissAction.forPresentation`).
        popoverContext.environment.dismiss = DismissAction.forPresentation(
            context: context, propertyIndex: StateIndex.dismiss
        ) {
            isPresented.wrappedValue = false
        }
        popoverContext.environment.dismissalGate = gate

        var panel = gate.drawingContent(context: context) {
            context.drawingPresentedContent(sectionID: sectionID) {
                panelView(context: context).renderPresentedDialog(
                    context: popoverContext,
                    capHeight: context.environment.overlayContentHeight)
            }
        }
        // Named for what Escape does, now the content has drawn: "cancel"
        // where it presses the content's cancel button, which may keep the
        // popover up. Unless the content claimed Escape for itself, whose
        // name stands — told by the claim's token, not its label: a popover
        // presented inside this one claims with the same "close popover".
        if let escapeClaim, gate.escapePressesCancelButton {
            context.environment.statusBar?.renameEscapeClaim(
                escapeClaim, to: gate.escapeLabel(dismissal: .closePopover, in: language))
        } else if let escapeClaim, dismissIsDisabled || gate.interactiveDismissIsDisabled {
            // No name for a way out that does nothing: the claim goes, and the
            // key stays — held by an item of the popover's own section that
            // shows nothing (`heldEscape`), which the bar's Escape items
            // outside it give way to.
            context.environment.statusBar?.withdrawEscapeClaim(escapeClaim)
            context.environment.statusBar?.holdEscape(inSection: sectionID)
        }
        guard !panel.isEmpty else { return baseBuffer }

        // The same screen-covering backdrop every menu presentation uses: a
        // click outside closes it, and the wheel still reaches the page. With
        // dismissal disabled the backdrop is still attached and `dismiss` is
        // the no-op above — so the click is SWALLOWED rather than passed
        // through. Letting it reach the page would be the opposite of what was
        // asked: the popover stays up and something behind it acts on a click
        // aimed at closing it.
        //
        // …but only OUTSIDE: a click inside the panel that nothing in it took
        // — its text, its border, a disabled button — is spent there, as one
        // inside a macOS popover is (`NSPopover.Behavior.transient` closes it
        // on interaction OUTSIDE the popover). It closed the popover.
        DropdownMenu.attachDismissBackdrop(
            to: &panel, context: context, spendsClicksInside: true, onDismiss: dismiss)

        var layer = OverlayLayer(offsetX: 0, offsetY: 0, content: panel, level: .popover, holdsInput: true)
        place(&layer, over: (width: baseBuffer.width, height: baseBuffer.height))
        baseBuffer.overlays.append(layer.presenting(popoverContext.identity))
        return baseBuffer
    }

    /// The section a presented popover's content is in. Distinct per
    /// instance, like every other presented surface's section (`modal-`,
    /// `alert-`, `contextmenu-`), so two popovers in one frame cannot share a
    /// section and steal each other's focus.
    private static func sectionID(_ context: RenderContext) -> String {
        "popover-\(context.identity.path)"
    }

    /// Where an ``ownsPresentation`` popover notes it has a section to tear
    /// down.
    private static func teardownKey(_ context: RenderContext) -> StateStorage.StateKey {
        StateStorage.StateKey(identity: context.identity, propertyIndex: StateIndex.teardown)
    }

    /// On a closed frame, tears down the section the popover left if it was
    /// just up — reverting the focus to the page's section and restoring its
    /// remembered focus — and declares that, a render side effect.
    ///
    /// A popover whose presentation is the app's binding cannot tell it was
    /// just up, so it does both on every closed frame (the deactivation is a
    /// no-op once the section is gone); one that owns its presentation knows,
    /// and does them once (``ownsPresentation``).
    ///
    /// Its content's state goes with it, once, as a dismissed sheet's does
    /// (``PopoverTeardown/contentIdentity``): under a view that keeps its
    /// subtree's state — a `List` row, a lazy stack's row — a popover opened
    /// again came back as it was left.
    private func tearDownIfPresented(context: RenderContext) {
        let teardown =
            (context.stateStorage?.existingStorage(for: Self.teardownKey(context)) as StateBox<PopoverTeardown>?)?
            .value
        if let teardown, let content = teardown.contentIdentity {
            context.stateStorage?.invalidateDescendants(of: content, includingItself: true)
            teardown.contentIdentity = nil
            teardown.itemKey = nil
        }
        teardown?.keptItems.dropAll(in: context.stateStorage)
        if ownsPresentation {
            guard let teardown, teardown.isPending else { return }
            teardown.isPending = false
        }
        context.environment.volatileReadTracker?.recordRenderSideEffect()
        context.environment.focusManager?.deactivateSection(id: Self.sectionID(context))
    }

    // The owner's ruling SHEET-ITEM-STATE.
    /// Notes, at the presenter's identity, where its content is drawn
    /// (``PopoverTeardown/contentIdentity``), from the first frame it is drawn
    /// there: the state that goes when the popover closes. For the `item:`
    /// form, presented for another item — another content, with state of its
    /// own — the content of the item it leaves is kept while the popover stays
    /// up (``KeptItemContents``), and
    /// every frame the items left behind are kept out of the pass's prune.
    private func notePresentedContent(at identity: ViewIdentity, context: RenderContext) {
        guard let storage = context.stateStorage else { return }
        let record = storage.storage(for: Self.teardownKey(context), default: PopoverTeardown()).value
        if record.itemKey != itemKey {
            if let itemKey {
                record.keptItems.leave(record.itemKey, drawnAt: record.contentIdentity, for: itemKey, context: context)
            } else if let old = record.contentIdentity {
                storage.invalidateDescendants(of: old, includingItself: true)
            }
            record.contentIdentity = nil
        }
        record.keptItems.retain(in: storage)
        record.itemKey = itemKey
        if record.contentIdentity == nil { record.contentIdentity = identity }
    }

    /// The popover's content in its panel: a border and a cell of breathing
    /// room, over the app background so the page cannot show through the gaps
    /// between what the content draws — the same opaque fill the drop-down
    /// menus rely on.
    ///
    /// A `presentationBackground` the content named takes the place of the
    /// page's background, filling the same panel.
    @ViewBuilder
    private func panelView(context: RenderContext) -> some View {
        let padded = popover.padding(EdgeInsets(horizontal: 1, vertical: 0))
        if let background = PresentationTraits.withBackground(padded, from: popover) {
            background.bordered(
                style: nil, colour: AnimatedColor(context.environment.palette.border), width: 1, insetsContent: true)
        } else {
            padded
                .background(context.environment.palette.background)
                .bordered(
                    style: nil, colour: AnimatedColor(context.environment.palette.border), width: 1,
                    insetsContent: true)
        }
    }

    /// Where the panel goes in the presenting view's own coordinate space.
    ///
    /// `anchorHeight` is what the compositor flips around when there is no room
    /// below, and what an enclosing `ScrollView` culls against — understating it
    /// lands the popover on the control that opened it, or throws it away
    /// entirely. See ``OverlayLayer/anchorHeight``.
    private func place(_ layer: inout OverlayLayer, over base: (width: Int, height: Int)) {
        let panel = layer.content
        // The rectangle the popover attaches to, in the presenting view's
        // cells. A unit point
        // resolves against the presenting view once, floored once: the
        // layout-parity rule, since a fraction of an extent is the one place a
        // fractional value belongs.
        let area: CellRect
        switch attachmentAnchor {
        case .rect(let source):
            area = source.value(origin: CellPoint(x: 0, y: 0), size: CellSize(width: base.width, height: base.height))
        case .point(let unit):
            // The one cell the point is in: a point on the trailing or bottom
            // edge is in the last. `Int(cells:)`, as `.point(UnitPoint)` is
            // the app's (CONC-5).
            func cell(_ unit: Double, of extent: Int) -> Int {
                min(max(0, Int(cells: (unit * Double(extent)).rounded(.down))), max(0, extent - 1))
            }
            area = CellRect(x: cell(unit.x, of: base.width), y: cell(unit.y, of: base.height), width: 1, height: 1)
        }

        // On the side asked for, and on the other where that has no room: the
        // layer is placed on the screen once it is known where this view is
        // (`OverlayLayer.placed(maxWidth:maxHeight:)`).
        switch arrowEdge {
        case .bottom, .top:
            // Centre on the rectangle, as a keyboard-opened menu centres on its
            // control — the popover reads as belonging to it rather than as
            // something that landed in the corner — and, wider than the
            // rectangle, start where it starts, as that menu and a tooltip do
            // (`MenuAnchor.centredWithin`, `TooltipPopover`). Clamped at the
            // view's edge instead, a wide popover lined up with its control's
            // leading edge where the rectangle was the view's bounds (a
            // `Link`'s) and hung centred off a link inside a `Text`, whose
            // rectangle lies within the view (owner, 2026-10-24).
            layer.offsetX = area.x + max(0, (area.width - panel.width) / 2)
            layer.offsetY = area.maxY
            layer.anchorHeight = area.height
            layer.opensAbove = arrowEdge == .top
        case .leading, .trailing:
            layer.offsetX = area.maxX
            layer.offsetY = area.y
            layer.besideAnchorWidth = area.width
            layer.opensLeading = arrowEdge == .leading
        }
    }
}

@MainActor extension PopoverPresentationModifier: Layoutable {
    /// The popover floats over the page, so the layout footprint is the
    /// presenting content — presented or not. Forwarding also keeps the
    /// section registration on the render pass.
    package func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(
            content, proposal: proposal,
            context: context.withChildIdentity(type: Content.self, index: 0))
    }
}

/// StateStorage property indices for ``PopoverPresentationModifier``, which
/// draws its content and its popover at child identities of its own. A free
/// enum because the modifier is generic.
private enum StateIndex {
    static let dismissalGate = 0
    /// What the popover keeps for its presentation (`PopoverTeardown`).
    static let teardown = 1
    /// The box its content's `\.dismiss` runs (`DismissAction.forPresentation`).
    static let dismiss = 2
}

/// What a popover keeps for its presentation, to tear down on the frame it
/// closes: a class, so the closed frame that tears it down changes it in
/// place rather than writing state while it draws.
@MainActor
private final class PopoverTeardown {
    /// Whether a popover that owns its presentation
    /// (``PopoverPresentationModifier/ownsPresentation``) has a section to
    /// tear down: presented since it last drew closed.
    var isPending = false

    /// Where the presented content is drawn, from the first frame it is drawn
    /// there until the popover closes — the subtree whose state goes then —
    /// or is presented for another item, which keeps it (``keptItems``).
    var contentIdentity: ViewIdentity?

    /// The item the popover was last presented for, for the `item:` form.
    var itemKey: String?

    /// The content of the items the `item:` form was presented for before the
    /// one it shows, kept while it stays up.
    var keptItems = KeptItemContents()
}
